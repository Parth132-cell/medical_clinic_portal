// lib/data/repositories/token_repository.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Transaction-safe, duplicate-safe daily token allocation.
//
//  THE BUG THIS REPLACES:
//    `ClinicController.registerPatient` built its appointment number by
//    counting the records it had already loaded into memory:
//
//        final todayCount = records.where(isToday).length + 1;
//
//    Two receptionists registering at the same moment both read the same count
//    and both produced the same token. There was no transaction, and the count
//    also depended on the client having finished its initial sync.
//
//  THE FIX, PART ONE — CONCURRENCY:
//    A per-clinic, per-day, per-doctor counter incremented inside an RTDB
//    `runTransaction`. The server resolves concurrent increments, so each
//    caller receives a distinct number even under simultaneous writes.
//
//  THE FIX, PART TWO — DUPLICATES:
//    A transaction alone makes numbers *distinct*; it does not make allocation
//    *idempotent*. Two failure modes remain, and both are ordinary at a front
//    desk:
//
//      · The receptionist taps "Check in" twice, or two of them tap it on the
//        same booking. Both calls allocate, and the second overwrites the
//        first — the patient was called by a number nobody is holding.
//      · Allocation succeeds, the write that stores the number fails (dropped
//        connection mid-request), and the retry allocates a *second* number
//        for the same patient.
//
//    So a caller may pass a `claimId` — a stable identifier for the thing being
//    numbered, such as the appointment id. The claim is recorded in the *same*
//    transaction that increments the counter, and a second allocation under the
//    same claim returns the number already issued instead of minting a new one.
//    Retry as often as you like: one claim, one token.
//
//  NODE SHAPE:
//    tokenCounters/{dateKey}/{doctorId} =
//        { "issued": 14, "claims": { "<claimId>": 14, ... } }
//
//    Step 4 wrote a bare integer here. Both shapes are read (`issuedOf`), and
//    the first allocation of a day that finds a bare integer migrates it, so no
//    backfill is needed and a clinic mid-day when this ships keeps counting
//    from where it was rather than restarting at 1.
//
//  DAILY RESET:
//    The counter is keyed by `dateKey` (`20260908`), so a new day starts at a
//    fresh node and the first token of the day is 1. No cron job, no cleanup
//    step, no clock skew between clients to reconcile. The claims map is scoped
//    to that same node, so it is discarded with it — the map only ever holds
//    one day of one doctor's check-ins.
//
//  SCOPE OF A TOKEN NUMBER:
//    `displayNumber` is unique per (day, doctor), NOT per day. Two doctors both
//    seeing patients on the same morning each start at 001. That is how clinics
//    actually number — "number 7 for Dr. Shah" — and it is why the counter is
//    per-doctor at all. Anything that needs a single continuous daily sequence
//    (the legacy walk-in register does) allocates against [generalDoctorId].
// ─────────────────────────────────────────────────────────────────────────────

import 'package:firebase_database/firebase_database.dart';

import '../../core/errors/app_failure.dart';
import '../../core/utils/date_x.dart';
import '../firebase_paths.dart';

/// The result of allocating one token.
class AllocatedToken {
  const AllocatedToken({
    required this.sequence,
    required this.dateKey,
    required this.doctorId,
    required this.displayNumber,
    this.reused = false,
  });

  /// 1-based position for this doctor on this day.
  final int sequence;

  final String dateKey;
  final String doctorId;

  /// Human-facing token, e.g. `20260908-014`.
  final String displayNumber;

  /// True when this call did not mint a new number — an earlier allocation
  /// under the same `claimId` had already been issued and was returned again.
  ///
  /// Callers do not normally branch on this. It exists so a caller that expects
  /// to be the first allocator (and finds it is not) can say so, and so the
  /// property is observable in tests.
  final bool reused;

  @override
  String toString() => displayNumber;
}

/// The value stored at one `tokenCounters/{dateKey}/{doctorId}` node, and the
/// pure arithmetic performed on it.
///
/// Split out from [TokenRepository] deliberately: this is the part with all the
/// edge cases — legacy migration, claim reuse, the claims ceiling — and keeping
/// it free of Firebase means it can be tested exhaustively without a database.
/// [TokenRepository.allocate] is then just "run [next] inside a transaction".
class TokenCounterNode {
  const TokenCounterNode._();

  static const String issuedField = 'issued';
  static const String claimsField = 'claims';

  /// Ceiling on how many claims one doctor-day node will remember.
  ///
  /// Every transaction attempt downloads the whole node, so the claims map is
  /// not free. A busy doctor sees on the order of 100 patients a day, which is
  /// a few KB; this cap exists only to bound the pathological case (a client
  /// stuck in a retry loop with fresh ids). Past the cap allocation keeps
  /// working and only idempotency degrades — a token is always issued.
  static const int maxClaims = 500;

  /// Keys RTDB rejects, plus control characters.
  static final RegExp _illegalKeyChars = RegExp(r'[.$#\[\]/\x00-\x1F\x7F]');

  /// Makes [raw] safe to use as a database key, or returns null when there is
  /// nothing usable left.
  ///
  /// Every id this is called with today is base62 ([newId], RTDB push keys) and
  /// passes through untouched. The substitution is a guard against a future
  /// caller passing something with a `/` or a `.` in it, which RTDB would
  /// reject outright. Two ids differing only in illegal characters would
  /// collapse to one claim — acceptable, because that cannot arise from the id
  /// generators in this codebase.
  static String? sanitiseClaimId(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.replaceAll(_illegalKeyChars, '_').trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  /// How many tokens have been handed out at this node.
  ///
  /// Accepts both the current map shape and the bare integer step 4 wrote.
  static int issuedOf(Object? raw) {
    if (raw is num) return raw.toInt(); // legacy shape
    if (raw is Map) {
      final value = raw[issuedField];
      if (value is num) return value.toInt();
    }
    return 0;
  }

  /// The claim → sequence map at this node. Empty for the legacy shape.
  static Map<String, int> claimsOf(Object? raw) {
    if (raw is! Map) return const {};
    final claims = raw[claimsField];
    if (claims is! Map) return const {};
    final out = <String, int>{};
    claims.forEach((key, value) {
      if (value is num) out['$key'] = value.toInt();
    });
    return out;
  }

  /// The sequence already issued under [claimId], or null if there is none.
  static int? sequenceForClaim(Object? raw, String claimId) =>
      claimsOf(raw)[claimId];

  /// Computes the next state of the node.
  ///
  /// With no [claimId] this is a plain increment. With one, an existing claim
  /// short-circuits: the node is returned unchanged and the sequence already
  /// issued is reported, which is what makes allocation idempotent.
  static TokenStep next(Object? raw, {String? claimId}) {
    final issued = issuedOf(raw);
    final claims = claimsOf(raw);

    if (claimId != null) {
      final existing = claims[claimId];
      if (existing != null) {
        // Deliberately writes the node back unchanged rather than aborting the
        // transaction: an aborted transaction gives the caller no committed
        // snapshot to read the sequence from, and RTDB does not send a write
        // for data that did not change.
        return TokenStep(
          value: _encode(issued, claims),
          sequence: existing,
          reused: true,
        );
      }
    }

    final sequence = issued + 1;
    final nextClaims = Map<String, int>.from(claims);
    if (claimId != null && nextClaims.length < maxClaims) {
      nextClaims[claimId] = sequence;
    }
    return TokenStep(
      value: _encode(sequence, nextClaims),
      sequence: sequence,
      reused: false,
    );
  }

  static Map<String, Object?> _encode(int issued, Map<String, int> claims) => {
    issuedField: issued,
    claimsField: claims,
  };
}

/// One computed step of a token counter: the value to store, and the sequence
/// that step corresponds to.
class TokenStep {
  const TokenStep({
    required this.value,
    required this.sequence,
    required this.reused,
  });

  /// What to write back at the node.
  final Object? value;

  /// The 1-based token this step yields.
  final int sequence;

  /// True when [sequence] came from an existing claim rather than an increment.
  final bool reused;
}

class TokenRepository {
  const TokenRepository();

  /// Shared bucket used when a clinic has not configured per-doctor queues.
  /// Keeps single-doctor clinics (the current shape of the product) on one
  /// continuous daily sequence, exactly as the legacy numbering behaved.
  static const String generalDoctorId = '_general';

  /// Atomically reserves the next token for [doctorId] on [when]'s date.
  ///
  /// Safe to call concurrently: RTDB retries the transaction until it commits
  /// against an unmodified value, so no two callers observe the same sequence.
  ///
  /// Pass [claimId] — the appointment id, the record id, whatever stably
  /// identifies the thing being numbered — to make the call idempotent. Two
  /// allocations under one claim yield one token, so a double tap at the desk
  /// or a retry after a dropped write cannot hand the same patient two numbers
  /// or strand a number nobody holds. Omitting it allocates unconditionally,
  /// which is only appropriate when the caller genuinely wants a fresh number
  /// every time.
  Future<AllocatedToken> allocate({
    required String clinicId,
    String? doctorId,
    String? claimId,
    DateTime? when,
  }) async {
    final day = when ?? DateTime.now();
    final key = dateKeyOf(day);
    final doctor = (doctorId == null || doctorId.isEmpty)
        ? generalDoctorId
        : doctorId;
    final claim = TokenCounterNode.sanitiseClaimId(claimId);

    final ref = FirebasePaths.tokenCounter(clinicId, key, doctor);

    // Set on every attempt; the last one to run is the one that committed.
    var reused = false;

    final TransactionResult result;
    try {
      result = await ref.runTransaction((current) {
        final step = TokenCounterNode.next(current, claimId: claim);
        reused = step.reused;
        return Transaction.success(step.value);
      });
    } catch (e, s) {
      throw AppFailure(
        FailureKind.network,
        'Could not reserve a token number. Check your connection and retry.',
        cause: e,
        stackTrace: s,
      );
    }

    if (!result.committed) {
      throw const AppFailure(
        FailureKind.conflict,
        'Token allocation was interrupted. Please try again.',
      );
    }

    // Read the sequence back out of what actually committed rather than
    // trusting the callback's local variable: the callback can run several
    // times, and only the committed value is authoritative.
    final committed = result.snapshot.value;
    final sequence = claim == null
        ? TokenCounterNode.issuedOf(committed)
        : TokenCounterNode.sequenceForClaim(committed, claim) ??
              TokenCounterNode.issuedOf(committed);

    return AllocatedToken(
      sequence: sequence,
      dateKey: key,
      doctorId: doctor,
      // Matches the legacy `YYYYMMDD-NNN` shape so existing screens, PDFs and
      // WhatsApp templates render unchanged.
      displayNumber: '$key-${sequence.toString().padLeft(3, '0')}',
      reused: reused,
    );
  }

  /// Reads the current counter without incrementing it. Used by dashboards to
  /// show "N patients registered today" without burning a token.
  Future<int> currentCount({
    required String clinicId,
    String? doctorId,
    DateTime? when,
  }) async {
    final key = dateKeyOf(when ?? DateTime.now());
    final doctor = (doctorId == null || doctorId.isEmpty)
        ? generalDoctorId
        : doctorId;
    final snap = await FirebasePaths.tokenCounter(clinicId, key, doctor).get();
    return TokenCounterNode.issuedOf(snap.value);
  }
}
