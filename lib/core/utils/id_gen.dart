// lib/core/utils/id_gen.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Identifier generation.
//
//  WHY NOT `DateTime.now().millisecondsSinceEpoch.toString()`:
//    That is what the shipped app uses for record ids. Two receptionists
//    registering in the same millisecond collide, and the id leaks the exact
//    registration time. These generators use `Random.secure()` so ids are
//    collision-resistant and carry no information.
//
//  WHICH ONE TO USE:
//    `newId()`          — internal database keys. Not user-visible.
//    `secureToken()`    — anything that appears in a URL a stranger could
//                         guess: queue tracking links, prescription
//                         verification. Longer, and drawn only from the secure
//                         generator.
//    `shortCode()`      — human-readable, unambiguous codes people type or read
//                         aloud. Excludes characters that look alike.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:math';

const String _alphanumeric =
    'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

/// Characters that survive being read over the phone or copied off a printout.
/// Omits `0/O`, `1/I/L`, `2/Z`, `5/S`, `8/B` — the pairs people actually
/// confuse when reading a clinic code or a token back to a receptionist.
const String _unambiguous = 'ACDEFGHJKMNPQRTUVWXY34679';

final Random _secure = Random.secure();

String _draw(int length, String alphabet) {
  final buffer = StringBuffer();
  for (var i = 0; i < length; i++) {
    buffer.write(alphabet[_secure.nextInt(alphabet.length)]);
  }
  return buffer.toString();
}

/// A database key. 20 chars of base62 ≈ 119 bits — far beyond any collision
/// risk at clinic scale, and cheap to generate.
String newId({int length = 20}) => _draw(length, _alphanumeric);

/// A token that will be published in a URL.
///
/// Length is the security control here: a queue tracking link is readable by
/// anyone who has it, so it must not be enumerable. 32 chars of base62 ≈ 190
/// bits. See also the expiry and revocation on tracking tokens — the token
/// alone is never the only protection.
String secureToken({int length = 32}) => _draw(length, _alphanumeric);

/// A code a human will read, type or dictate. Grouped with a dash for
/// legibility: `ACDE-3F7H`.
String shortCode({int length = 8, int groupSize = 4}) {
  final raw = _draw(length, _unambiguous);
  if (groupSize <= 0 || groupSize >= length) return raw;
  final parts = <String>[];
  for (var i = 0; i < raw.length; i += groupSize) {
    parts.add(raw.substring(i, min(i + groupSize, raw.length)));
  }
  return parts.join('-');
}

/// Normalises a code a user typed so `acde-3f7h`, `ACDE3F7H` and `acde 3f7h`
/// all resolve to the same stored value.
String normaliseShortCode(String input) =>
    input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
