// test/data/staff_validation_test.dart
// ─────────────────────────────────────────────────────────────────────────────
//  `StaffRepository.validatePin` is the only thing standing between a clinic
//  and a front desk where every PIN is `000000`. It is a pure static function,
//  so it is tested directly — no Firebase, no fakes.
//
//  On the size of the blocklist: it is deliberately tiny, and these tests pin
//  that deliberateness. Removing a few hundred of 10^6 possibilities does not
//  change an offline attack; what it stops is the handful of patterns people
//  actually pick. A longer list would only push staff toward writing the PIN
//  on a sticky note, which is a worse outcome than `246813`.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:doctor_portal/core/errors/app_failure.dart';
import 'package:doctor_portal/data/repositories/staff_repository.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher get _rejected => throwsA(
  isA<AppFailure>().having((f) => f.kind, 'kind', FailureKind.validation),
);

void main() {
  group('PIN length and alphabet', () {
    test('accepts exactly six digits', () {
      expect(() => StaffRepository.validatePin('417382'), returnsNormally);
      expect(StaffRepository.pinLength, 6);
    });

    test('rejects anything that is not six characters', () {
      for (final pin in ['', '4', '41738', '4173829', '00000000']) {
        expect(() => StaffRepository.validatePin(pin), _rejected, reason: pin);
      }
    });

    test('rejects non-digits, including whitespace and unicode digits', () {
      for (final pin in ['41a382', '4173 2', '417-82', '4１7382', '४१७३८२']) {
        expect(() => StaffRepository.validatePin(pin), _rejected, reason: pin);
      }
    });

    test('does not trim — a PIN with a space is a typo, not a PIN', () {
      expect(() => StaffRepository.validatePin(' 41738'), _rejected);
      expect(() => StaffRepository.validatePin('41738 '), _rejected);
    });
  });

  group('weak patterns', () {
    test('rejects a repeated digit', () {
      for (var d = 0; d <= 9; d++) {
        final pin = '$d' * 6;
        expect(() => StaffRepository.validatePin(pin), _rejected, reason: pin);
      }
    });

    test('rejects an ascending run', () {
      expect(() => StaffRepository.validatePin('123456'), _rejected);
      expect(() => StaffRepository.validatePin('456789'), _rejected);
      expect(() => StaffRepository.validatePin('012345'), _rejected);
    });

    test('rejects a descending run', () {
      expect(() => StaffRepository.validatePin('654321'), _rejected);
      expect(() => StaffRepository.validatePin('987654'), _rejected);
      expect(() => StaffRepository.validatePin('543210'), _rejected);
    });

    test('does not reject a run that wraps, because it does not wrap', () {
      // '789012' is not consecutive: 9 → 0 is a step of -9, not +1. Treating it
      // as sequential would reject a perfectly ordinary PIN.
      expect(() => StaffRepository.validatePin('789012'), returnsNormally);
    });

    test('allows a partial run', () {
      // Only a run across the whole PIN is refused. '123457' is fine; being
      // stricter starts rejecting more real choices than weak ones.
      expect(() => StaffRepository.validatePin('123457'), returnsNormally);
      expect(() => StaffRepository.validatePin('112233'), returnsNormally);
      expect(() => StaffRepository.validatePin('121212'), returnsNormally);
      expect(() => StaffRepository.validatePin('100000'), returnsNormally);
    });

    test('the blocklist stays small', () {
      // Guards against someone later adding rules that reject a large slice of
      // the keyspace, which would shrink it far more than it hardens it.
      var rejectedCount = 0;
      for (var n = 0; n < 1000000; n++) {
        try {
          StaffRepository.validatePin(n.toString().padLeft(6, '0'));
        } on AppFailure {
          rejectedCount++;
        }
      }
      // 10 repeats + 5 ascending + 5 descending.
      expect(rejectedCount, 20);
    });
  });

  group('failure messages', () {
    test('say what to do, not what the rule is called', () {
      // Staff read these at a shared tablet with a queue behind them.
      String messageFor(String pin) {
        try {
          StaffRepository.validatePin(pin);
          return '';
        } on AppFailure catch (e) {
          return e.message;
        }
      }

      expect(messageFor('123'), contains('6 digits'));
      expect(messageFor('111111'), contains('same digit repeated'));
      expect(messageFor('123456'), contains('consecutive'));
    });
  });
}
