// test/core/pin_hasher_test.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The PIN hasher is the one piece of Step 4 whose failure mode is silent: a
//  broken salt or a broken comparison still lets everyone sign in, so nothing
//  looks wrong until the `users` node leaks. These tests pin the three
//  properties that make the upgrade worth anything at all:
//
//    1. a correct PIN verifies and a wrong one does not      (it works)
//    2. the same PIN hashes differently for two users        (per-user salt)
//    3. a legacy shared-salt digest still verifies           (nobody is locked
//                                                             out by the change)
//
//  Iteration counts are lowered where the test is about behaviour rather than
//  cost — 50,000 rounds × every case would make the suite slow enough that
//  people stop running it.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:doctor_portal/core/auth/app_prefs.dart';
import 'package:doctor_portal/core/auth/pin_hasher.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fast enough to keep the suite responsive, real enough to exercise the loop.
const int _fast = 1000;

void main() {
  group('PinHasher round-trip', () {
    test('a correct PIN verifies', () async {
      final record = await PinHasher.hash('417382', iterations: _fast);
      expect(await PinHasher.verify('417382', record), isTrue);
    });

    test('a wrong PIN does not verify', () async {
      final record = await PinHasher.hash('417382', iterations: _fast);
      expect(await PinHasher.verify('417383', record), isFalse);
      expect(await PinHasher.verify('', record), isFalse);
      expect(await PinHasher.verify('4173820', record), isFalse);
    });

    test('the default iteration count works end to end', () async {
      // Runs the real parameters once, so a change to defaultIterations that
      // breaks derivation cannot pass on the fast path alone.
      final record = await PinHasher.hash('908172');
      expect(record.iterations, PinHasher.defaultIterations);
      expect(await PinHasher.verify('908172', record), isTrue);
      expect(await PinHasher.verify('908173', record), isFalse);
    });
  });

  group('per-user salt', () {
    test('the same PIN produces different hashes for two users', () async {
      // This is the whole point of the change. If these ever match, one
      // precomputed table covers every account on the platform again.
      final a = await PinHasher.hash('123456', iterations: _fast);
      final b = await PinHasher.hash('123456', iterations: _fast);
      expect(a.salt, isNot(b.salt));
      expect(a.hash, isNot(b.hash));
    });

    test('generateSalt does not repeat', () {
      final salts = List.generate(200, (_) => PinHasher.generateSalt());
      expect(salts.toSet().length, 200);
    });

    test('a fixed salt is reproducible', () async {
      // Verification depends on re-deriving from the stored salt, so the same
      // (pin, salt, iterations) must always give the same output.
      const salt = 'Zm9yLXRlc3Rpbmctb25seQ';
      final a = await PinHasher.hash('246810', salt: salt, iterations: _fast);
      final b = await PinHasher.hash('246810', salt: salt, iterations: _fast);
      expect(a.hash, b.hash);
    });

    test('changing the iteration count changes the derived hash', () async {
      const salt = 'Zm9yLXRlc3Rpbmctb25seQ';
      final a = await PinHasher.hash('246810', salt: salt, iterations: _fast);
      final b = await PinHasher.hash(
        '246810',
        salt: salt,
        iterations: _fast + 1,
      );
      expect(a.hash, isNot(b.hash));
    });

    test('a record with an unknown algorithm never verifies', () async {
      // Fail closed. An unrecognised algorithm means we cannot check the
      // credential, which is not the same as the credential being correct.
      final real = await PinHasher.hash('555444', iterations: _fast);
      final tampered = PinHashRecord(
        hash: real.hash,
        salt: real.salt,
        iterations: real.iterations,
        algorithm: 'plaintext',
      );
      expect(await PinHasher.verify('555444', tampered), isFalse);
    });
  });

  group('legacy migration', () {
    test('a legacy digest from the shipped app still verifies', () async {
      // Built the way app_prefs.dart builds it, not the way pin_hasher.dart
      // does, so the two implementations are proved to agree.
      const pin = '135790';
      final shipped = sha256
          .convert(utf8.encode('${pin}clinic_salt_v1'))
          .toString();
      expect(PinHasher.verifyLegacy(pin, shipped), isTrue);
      expect(PinHasher.verifyLegacy('135791', shipped), isFalse);
    });

    test('agrees with the hashPin still used by the device-PIN flow', () {
      // The legacy role-PIN screens have not been migrated yet. Until they
      // are, both code paths must produce the same digest or existing devices
      // are locked out.
      const pin = '864209';
      expect(PinHasher.legacyHashOf(pin), hashPin(pin));
      expect(verifyPin(pin, PinHasher.legacyHashOf(pin)), isTrue);
    });

    test('an empty legacy hash never verifies', () {
      // An account with no credential must not be unlockable by any PIN.
      expect(PinHasher.verifyLegacy('123456', ''), isFalse);
    });

    test('a legacy hash is not accepted by the modern verifier', () async {
      // The two schemes must not be interchangeable, or an attacker who can
      // write a `pinHash` field could downgrade an account to plain SHA-256.
      final record = PinHashRecord(
        hash: PinHasher.legacyHashOf('112233'),
        salt: PinHasher.legacySalt,
        iterations: _fast,
      );
      expect(await PinHasher.verify('112233', record), isFalse);
    });
  });

  group('PinHashRecord serialisation', () {
    test('round-trips through JSON', () async {
      final record = await PinHasher.hash('778899', iterations: _fast);
      final parsed = PinHashRecord.fromJson(record.toJson());
      expect(parsed, isNotNull);
      expect(parsed!.hash, record.hash);
      expect(parsed.salt, record.salt);
      expect(parsed.iterations, record.iterations);
      expect(await PinHasher.verify('778899', parsed), isTrue);
    });

    test('returns null for a legacy-only user, signalling the fallback', () {
      // Null is how StaffRepository.verifyPin decides to try verifyLegacy.
      expect(PinHashRecord.fromJson({'legacyPinHash': 'abc'}), isNull);
      expect(PinHashRecord.fromJson({'pinHash': '', 'pinSalt': 'x'}), isNull);
      expect(PinHashRecord.fromJson({'pinHash': 'x', 'pinSalt': ''}), isNull);
      expect(PinHashRecord.fromJson(const {}), isNull);
    });

    test('defaults a missing iteration count rather than deriving zero rounds',
        () {
      final parsed = PinHashRecord.fromJson({'pinHash': 'h', 'pinSalt': 's'});
      expect(parsed!.iterations, PinHasher.defaultIterations);
      expect(parsed.algorithm, 'pbkdf2-sha256');
    });

    test('toJson writes no plaintext PIN under any key', () async {
      final record = await PinHasher.hash('192837', iterations: _fast);
      expect(record.toJson().values.join('|'), isNot(contains('192837')));
    });
  });
}
