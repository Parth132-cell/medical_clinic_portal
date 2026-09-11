// lib/core/auth/pin_hasher.dart
// ─────────────────────────────────────────────────────────────────────────────
//  PIN hashing for staff accounts.
//
//  WHAT THE SHIPPED APP DOES (see `hashPin` in app_prefs.dart):
//      sha256(pin + 'clinic_salt_v1')
//
//  Two problems with that, in order of severity:
//
//    1. The salt is a single constant shared by every user of every clinic, so
//       one precomputed table covers the entire platform. A 6-digit PIN has
//       only 1,000,000 possibilities — that table is ~30 MB and builds in
//       seconds.
//    2. Plain SHA-256 is designed to be fast. On a commodity GPU the whole
//       6-digit keyspace falls in well under a second.
//
//  WHAT THIS DOES INSTEAD:
//    PBKDF2-HMAC-SHA256 with a per-user 16-byte random salt and a deliberately
//    large iteration count. Per-user salt kills the shared table; the iteration
//    count raises the cost of each individual guess.
//
//  WHAT THIS IS STILL NOT:
//    A 6-digit PIN is a convenience factor for a shared device in a clinic, not
//    a strong secret — no KDF makes 10^6 possibilities strong. The real control
//    is that nobody should be able to read the hash at all: the `users` node
//    must be unreadable by clients (see database.rules.json, step 14). Treat
//    this as defence in depth for the day those rules are wrong.
//
//  MIGRATION:
//    Existing devices hold a legacy hash in SharedPreferences and in the
//    clinic's `pins` node. [verifyLegacy] still accepts those, so no user is
//    locked out. When a legacy PIN verifies, the caller should re-hash it with
//    [hash] and store the upgraded record — see `StaffRepository.verifyPin`.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
// Also re-exports Uint8List, so `dart:typed_data` is not imported separately.
import 'package:flutter/foundation.dart';

/// The parameters a stored hash was produced with. Persisted alongside the
/// hash so the iteration count can be raised later without invalidating
/// existing records.
class PinHashRecord {
  const PinHashRecord({
    required this.hash,
    required this.salt,
    required this.iterations,
    this.algorithm = 'pbkdf2-sha256',
  });

  /// Base64 of the derived key.
  final String hash;

  /// Base64 of the per-user random salt.
  final String salt;

  final int iterations;
  final String algorithm;

  Map<String, dynamic> toJson() => {
    'pinHash': hash,
    'pinSalt': salt,
    'pinIterations': iterations,
    'pinAlgorithm': algorithm,
  };

  /// Returns null when [json] holds no modern hash — that is the signal to fall
  /// back to [PinHasher.verifyLegacy].
  static PinHashRecord? fromJson(Map<String, dynamic> json) {
    final hash = json['pinHash'] as String?;
    final salt = json['pinSalt'] as String?;
    if (hash == null || hash.isEmpty || salt == null || salt.isEmpty) {
      return null;
    }
    return PinHashRecord(
      hash: hash,
      salt: salt,
      iterations: (json['pinIterations'] as num?)?.toInt() ??
          PinHasher.defaultIterations,
      algorithm: json['pinAlgorithm'] as String? ?? 'pbkdf2-sha256',
    );
  }
}

class PinHasher {
  const PinHasher._();

  /// Chosen so that a single verification stays responsive on a low-end clinic
  /// tablet (~100–250 ms) while multiplying the cost of an offline brute force
  /// by the same factor. Stored per record, so raising it later is safe.
  static const int defaultIterations = 50000;

  static const int _saltBytes = 16;

  /// The salt baked into every legacy hash. Kept here, and nowhere else, so
  /// that the one place it still appears is the migration path.
  static const String legacySalt = 'clinic_salt_v1';

  static final Random _secure = Random.secure();

  static String generateSalt() {
    final bytes = Uint8List.fromList(
      List<int>.generate(_saltBytes, (_) => _secure.nextInt(256)),
    );
    return base64Url.encode(bytes);
  }

  /// Derives a hash for [pin] under [salt].
  ///
  /// Runs on a background isolate where one is available. On web `compute` is
  /// synchronous, so this blocks the frame for the duration — callers show a
  /// progress indicator while awaiting it.
  static Future<PinHashRecord> hash(
    String pin, {
    String? salt,
    int iterations = defaultIterations,
  }) async {
    final useSalt = salt ?? generateSalt();
    final derived = await compute(
      _derive,
      _DeriveRequest(pin: pin, salt: useSalt, iterations: iterations),
    );
    return PinHashRecord(
      hash: derived,
      salt: useSalt,
      iterations: iterations,
    );
  }

  /// True when [pin] matches [record].
  static Future<bool> verify(String pin, PinHashRecord record) async {
    if (record.algorithm != 'pbkdf2-sha256') return false;
    final derived = await compute(
      _derive,
      _DeriveRequest(
        pin: pin,
        salt: record.salt,
        iterations: record.iterations,
      ),
    );
    return _constantTimeEquals(derived, record.hash);
  }

  /// Verifies against the original `sha256(pin + 'clinic_salt_v1')` scheme.
  ///
  /// Only for unlocking accounts created before per-user salts existed. A
  /// successful call here should be followed by re-hashing with [hash].
  static bool verifyLegacy(String pin, String legacyHash) {
    if (legacyHash.isEmpty) return false;
    return _constantTimeEquals(legacyHashOf(pin), legacyHash);
  }

  /// The legacy digest, exposed so the migration path and its tests do not each
  /// re-implement it.
  static String legacyHashOf(String pin) =>
      sha256.convert(utf8.encode('$pin$legacySalt')).toString();

  /// Compares without leaking the position of the first difference through
  /// timing. Overkill for a local comparison, but this function is the one that
  /// would move server-side first.
  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

class _DeriveRequest {
  const _DeriveRequest({
    required this.pin,
    required this.salt,
    required this.iterations,
  });
  final String pin;
  final String salt;
  final int iterations;
}

/// PBKDF2-HMAC-SHA256, one output block (32 bytes — exactly the hash length, so
/// no block concatenation is needed).
///
/// Top-level because `compute` can only run a top-level or static function.
String _derive(_DeriveRequest req) {
  final password = utf8.encode(req.pin);
  final salt = utf8.encode(req.salt);
  final hmac = Hmac(sha256, password);

  // U1 = PRF(password, salt || INT_BE(1))
  final firstInput = Uint8List(salt.length + 4)
    ..setRange(0, salt.length, salt)
    ..[salt.length + 3] = 1;

  var u = hmac.convert(firstInput).bytes;
  final result = Uint8List.fromList(u);

  for (var i = 1; i < req.iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < result.length; j++) {
      result[j] ^= u[j];
    }
  }
  return base64Url.encode(result);
}
