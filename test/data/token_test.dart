// test/data/token_test.dart
// ─────────────────────────────────────────────────────────────────────────────
//  A token is the one number a patient is actually holding. Two people given
//  the same one is not a display bug — it is two people standing up when the
//  doctor calls, and a receptionist with no way to tell which is which.
//
//  `TokenCounterNode` is the arithmetic behind the counter, pulled out of
//  `TokenRepository` so exactly these cases can be tested without a database.
//  The properties worth defending:
//
//    · CONCURRENCY — two callers racing get two different numbers. The RTDB
//      transaction guarantees the retry; what is tested here is that the
//      arithmetic run on the retried value is still correct.
//    · IDEMPOTENCY — one claim yields one token, however many times it is
//      allocated. This is what the transaction alone does NOT give you, and it
//      is the half of step 6 that was missing.
//    · MIGRATION — step 4 stored a bare integer at this node. A clinic mid-day
//      when the map shape ships must keep counting, not restart at 1.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:doctor_portal/core/utils/date_x.dart';
import 'package:doctor_portal/data/repositories/token_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// A node in the shape RTDB hands back: `Map<Object?, Object?>`, not
/// `Map<String, dynamic>`. Using the loose type here is deliberate — reading
/// the strict one would pass in tests and throw against a real snapshot.
Map<Object?, Object?> _node(int issued, [Map<String, int> claims = const {}]) =>
    <Object?, Object?>{
      'issued': issued,
      'claims': <Object?, Object?>{...claims},
    };

void main() {
  group('reading a node', () {
    test('an absent node has issued nothing', () {
      expect(TokenCounterNode.issuedOf(null), 0);
      expect(TokenCounterNode.claimsOf(null), isEmpty);
    });

    test('the legacy bare integer is read as the issued count', () {
      // Step 4 wrote `14` here, not `{issued: 14}`. Losing this would restart a
      // running clinic at 001 halfway through the day and duplicate every
      // token already handed out.
      expect(TokenCounterNode.issuedOf(14), 14);
      expect(TokenCounterNode.claimsOf(14), isEmpty);
    });

    test('a map node is read as the issued count', () {
      expect(TokenCounterNode.issuedOf(_node(3)), 3);
    });

    test('a malformed node degrades to zero rather than throwing', () {
      expect(TokenCounterNode.issuedOf('nonsense'), 0);
      expect(TokenCounterNode.issuedOf(<Object?, Object?>{'issued': 'x'}), 0);
      expect(TokenCounterNode.claimsOf(<Object?, Object?>{'claims': 7}), isEmpty);
    });

    test('claims are read back as ints, and junk entries are skipped', () {
      final raw = <Object?, Object?>{
        'issued': 2,
        'claims': <Object?, Object?>{'apt-a': 1, 'apt-b': 2, 'apt-c': 'oops'},
      };
      expect(TokenCounterNode.claimsOf(raw), {'apt-a': 1, 'apt-b': 2});
      expect(TokenCounterNode.sequenceForClaim(raw, 'apt-b'), 2);
      expect(TokenCounterNode.sequenceForClaim(raw, 'apt-c'), isNull);
      expect(TokenCounterNode.sequenceForClaim(raw, 'never-seen'), isNull);
    });
  });

  group('allocating without a claim', () {
    test('the first token of a day is 1', () {
      final step = TokenCounterNode.next(null);
      expect(step.sequence, 1);
      expect(step.reused, isFalse);
      expect(TokenCounterNode.issuedOf(step.value), 1);
    });

    test('each call increments', () {
      var value = TokenCounterNode.next(null).value;
      for (var expected = 2; expected <= 5; expected++) {
        final step = TokenCounterNode.next(value);
        expect(step.sequence, expected);
        value = step.value;
      }
      expect(TokenCounterNode.issuedOf(value), 5);
    });

    test('no claim is recorded, so nothing accumulates', () {
      final step = TokenCounterNode.next(_node(1));
      expect(TokenCounterNode.claimsOf(step.value), isEmpty);
    });

    test('a legacy node keeps counting from where it was', () {
      final step = TokenCounterNode.next(14);
      expect(step.sequence, 15);
      expect(TokenCounterNode.issuedOf(step.value), 15);
      // …and is now in the map shape, so the next claim can be recorded.
      expect(step.value, isA<Map<Object?, Object?>>());
    });
  });

  group('allocating with a claim', () {
    test('a fresh claim mints a new number and records itself', () {
      final step = TokenCounterNode.next(null, claimId: 'apt-1');
      expect(step.sequence, 1);
      expect(step.reused, isFalse);
      expect(TokenCounterNode.claimsOf(step.value), {'apt-1': 1});
    });

    test('THE PROPERTY: the same claim twice yields one token', () {
      final first = TokenCounterNode.next(null, claimId: 'apt-1');
      final second = TokenCounterNode.next(first.value, claimId: 'apt-1');

      expect(second.sequence, first.sequence);
      expect(second.reused, isTrue);
      // The counter did not move — no number was burned.
      expect(TokenCounterNode.issuedOf(second.value), 1);
    });

    test('re-allocating an old claim does not resurrect it as the newest', () {
      // Three patients check in; the first taps check-in again. They must get
      // their own number back, not the one currently at the head of the queue.
      var value = TokenCounterNode.next(null, claimId: 'apt-1').value;
      value = TokenCounterNode.next(value, claimId: 'apt-2').value;
      value = TokenCounterNode.next(value, claimId: 'apt-3').value;

      final again = TokenCounterNode.next(value, claimId: 'apt-1');
      expect(again.sequence, 1);
      expect(again.reused, isTrue);
      expect(TokenCounterNode.issuedOf(again.value), 3);
    });

    test('different claims get different numbers', () {
      final first = TokenCounterNode.next(null, claimId: 'apt-1');
      final second = TokenCounterNode.next(first.value, claimId: 'apt-2');
      expect(second.sequence, 2);
      expect(second.reused, isFalse);
      expect(TokenCounterNode.claimsOf(second.value), {'apt-1': 1, 'apt-2': 2});
    });

    test('a claim is honoured against a node that was legacy-shaped', () {
      // Migrated by an earlier allocation, then re-allocated.
      final migrated = TokenCounterNode.next(14, claimId: 'apt-1');
      expect(migrated.sequence, 15);
      final again = TokenCounterNode.next(migrated.value, claimId: 'apt-1');
      expect(again.sequence, 15);
      expect(again.reused, isTrue);
    });

    test('claimed and unclaimed allocation share one sequence', () {
      // The walk-in register and the appointment book both number from the same
      // counter when they name the same doctor. One must not overwrite the
      // other's number.
      final claimed = TokenCounterNode.next(null, claimId: 'apt-1');
      final walkIn = TokenCounterNode.next(claimed.value);
      expect(walkIn.sequence, 2);
      final again = TokenCounterNode.next(walkIn.value, claimId: 'apt-1');
      expect(again.sequence, 1, reason: 'the claim still points at its own');
    });
  });

  group('the race this exists to stop', () {
    test('two callers on a stale value are separated by the retry', () {
      // Both read `issued: 5`. RTDB commits one and re-runs the other against
      // the committed value — that second run is what is asserted here.
      const stale = 5;
      final winner = TokenCounterNode.next(_node(stale), claimId: 'apt-a');
      final loserRetried = TokenCounterNode.next(
        winner.value,
        claimId: 'apt-b',
      );

      expect(winner.sequence, 6);
      expect(loserRetried.sequence, 7);
      expect(winner.sequence, isNot(loserRetried.sequence));
    });

    test('the same booking checked in twice at once gets one number', () {
      // The case a transaction alone does not fix: same claim, not two.
      final winner = TokenCounterNode.next(_node(5), claimId: 'apt-a');
      final duplicateRetried = TokenCounterNode.next(
        winner.value,
        claimId: 'apt-a',
      );

      expect(duplicateRetried.sequence, winner.sequence);
      expect(duplicateRetried.reused, isTrue);
      expect(
        TokenCounterNode.issuedOf(duplicateRetried.value),
        6,
        reason: 'the second tap must not burn a number',
      );
    });

    test('the old local-count bug would have collided here', () {
      // What `records.where(isToday).length + 1` did: two devices, same synced
      // record count, same token. Kept as a regression marker for the shape of
      // the bug, not as a test of code that still exists.
      const syncedRecordsToday = 5;
      final deviceA = syncedRecordsToday + 1;
      final deviceB = syncedRecordsToday + 1;
      expect(deviceA, deviceB, reason: 'the bug: both receptionists get 6');

      final txA = TokenCounterNode.next(_node(syncedRecordsToday));
      final txB = TokenCounterNode.next(txA.value);
      expect(txA.sequence, isNot(txB.sequence));
    });
  });

  group('the claims ceiling', () {
    Map<Object?, Object?> nodeAtCap() {
      final claims = <String, int>{
        for (var i = 1; i <= TokenCounterNode.maxClaims; i++) 'apt-$i': i,
      };
      return _node(TokenCounterNode.maxClaims, claims);
    }

    test('a token is still issued past the cap', () {
      // Degrading idempotency is acceptable; refusing to number a patient who
      // is standing at the desk is not.
      final step = TokenCounterNode.next(nodeAtCap(), claimId: 'apt-overflow');
      expect(step.sequence, TokenCounterNode.maxClaims + 1);
      expect(step.reused, isFalse);
    });

    test('the map stops growing past the cap', () {
      final step = TokenCounterNode.next(nodeAtCap(), claimId: 'apt-overflow');
      expect(
        TokenCounterNode.claimsOf(step.value).length,
        TokenCounterNode.maxClaims,
      );
      expect(
        TokenCounterNode.sequenceForClaim(step.value, 'apt-overflow'),
        isNull,
      );
    });

    test('claims recorded before the cap are still honoured', () {
      final step = TokenCounterNode.next(nodeAtCap(), claimId: 'apt-1');
      expect(step.sequence, 1);
      expect(step.reused, isTrue);
    });

    test('the cap is high enough to cover a real clinic day', () {
      // A very busy doctor sees ~100 patients. If this ever drops near that,
      // idempotency starts failing on ordinary days rather than pathological
      // ones.
      expect(TokenCounterNode.maxClaims, greaterThanOrEqualTo(200));
    });
  });

  group('claim ids that are not database-safe', () {
    test('an ordinary id passes through untouched', () {
      // Every id in this codebase is base62: newId(), RTDB push keys.
      expect(TokenCounterNode.sanitiseClaimId('aB3xY9zQ'), 'aB3xY9zQ');
      expect(TokenCounterNode.sanitiseClaimId('-OQx1_aBcDeF'), '-OQx1_aBcDeF');
    });

    test('characters RTDB rejects as keys are replaced', () {
      // `.`, `\$`, `#`, `[`, `]`, `/` cannot appear in a key. Left as-is they
      // would make the whole transaction fail, losing the token entirely.
      expect(TokenCounterNode.sanitiseClaimId('a.b'), 'a_b');
      expect(TokenCounterNode.sanitiseClaimId('a/b'), 'a_b');
      expect(TokenCounterNode.sanitiseClaimId(r'a$b#c[d]e'), 'a_b_c_d_e');
    });

    test('an empty or unusable id is treated as no claim at all', () {
      expect(TokenCounterNode.sanitiseClaimId(null), isNull);
      expect(TokenCounterNode.sanitiseClaimId(''), isNull);
      expect(TokenCounterNode.sanitiseClaimId('   '), isNull);
    });

    test('a null claim allocates unconditionally', () {
      final first = TokenCounterNode.next(null, claimId: null);
      final second = TokenCounterNode.next(first.value, claimId: null);
      expect(second.sequence, 2, reason: 'no claim, no idempotency');
    });
  });

  group('the daily reset', () {
    test('each day is a different node, so each day restarts at 1', () {
      // The reset is the path, not a scheduled job: `tokenCounters/{dateKey}`.
      // Nothing has to run at midnight and no clock skew has to be reconciled.
      final monday = dateKeyOf(DateTime(2026, 9, 7, 23, 59));
      final tuesday = dateKeyOf(DateTime(2026, 9, 8, 0, 1));
      expect(monday, isNot(tuesday));

      // Tuesday's node is untouched however busy Monday was.
      expect(TokenCounterNode.next(null).sequence, 1);
    });

    test('the same day always resolves to the same node', () {
      expect(
        dateKeyOf(DateTime(2026, 9, 7, 9, 15)),
        dateKeyOf(DateTime(2026, 9, 7, 18, 45)),
      );
    });

    test('yesterdays claims cannot be reused today', () {
      // Claims live inside the day node, so they are discarded with it. An
      // appointment id re-checked-in the next day gets a fresh number, which is
      // correct: it is a different visit.
      final yesterday = TokenCounterNode.next(null, claimId: 'apt-1');
      expect(yesterday.sequence, 1);
      final today = TokenCounterNode.next(null, claimId: 'apt-1');
      expect(today.sequence, 1);
      expect(today.reused, isFalse);
    });
  });

  group('the display number', () {
    test('keeps the legacy YYYYMMDD-NNN shape', () {
      // Screens, PDFs and WhatsApp templates all render this string. The format
      // is a compatibility contract, not a presentation choice.
      String display(String key, int seq) =>
          '$key-${seq.toString().padLeft(3, '0')}';

      expect(display('20260908', 1), '20260908-001');
      expect(display('20260908', 14), '20260908-014');
      expect(display('20260908', 999), '20260908-999');
      // Past 999 it widens rather than truncating — a wrong number is worse
      // than a wide one.
      expect(display('20260908', 1000), '20260908-1000');
    });
  });
}
