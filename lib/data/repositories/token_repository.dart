// lib/data/repositories/token_repository.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Transaction-safe daily token allocation.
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
//  THE FIX:
//    A per-clinic, per-day, per-doctor counter incremented inside an RTDB
//    `runTransaction`. The server resolves concurrent increments, so each
//    caller receives a distinct number even under simultaneous writes.
//
//  DAILY RESET:
//    The counter is keyed by `dateKey` (`20260908`), so a new day starts at a
//    fresh node and the first token of the day is 1. No cron job, no cleanup
//    step, no clock skew between clients to reconcile.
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
  });

  /// 1-based position for this doctor on this day.
  final int sequence;

  final String dateKey;
  final String doctorId;

  /// Human-facing token, e.g. `20260908-014`.
  final String displayNumber;

  @override
  String toString() => displayNumber;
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
  Future<AllocatedToken> allocate({
    required String clinicId,
    String? doctorId,
    DateTime? when,
  }) async {
    final day = when ?? DateTime.now();
    final key = dateKeyOf(day);
    final doctor = (doctorId == null || doctorId.isEmpty)
        ? generalDoctorId
        : doctorId;

    final ref = FirebasePaths.tokenCounter(clinicId, key, doctor);

    final TransactionResult result;
    try {
      result = await ref.runTransaction((current) {
        final currentValue = (current as num?)?.toInt() ?? 0;
        return Transaction.success(currentValue + 1);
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

    final sequence = (result.snapshot.value as num?)?.toInt() ?? 1;

    return AllocatedToken(
      sequence: sequence,
      dateKey: key,
      doctorId: doctor,
      // Matches the legacy `YYYYMMDD-NNN` shape so existing screens, PDFs and
      // WhatsApp templates render unchanged.
      displayNumber: '$key-${sequence.toString().padLeft(3, '0')}',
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
    final snap = await FirebasePaths.tokenCounter(
      clinicId,
      key,
      doctor,
    ).get();
    return (snap.value as num?)?.toInt() ?? 0;
  }
}
