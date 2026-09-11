// test/core/id_gen_test.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Identifier generation.
//
//  `secureToken` is the one with a security consequence: it becomes the whole
//  of a queue tracking URL, so if it were short, predictable, or drawn from a
//  non-cryptographic generator, a stranger could enumerate other patients'
//  links. These tests assert the properties that keep that from being true.
//
//  What they cannot assert is randomness quality — a statistical test would be
//  flaky and would still not prove much. The real guarantee is that these draw
//  from `Random.secure()`, which is a code review property, not a test one.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:doctor_portal/core/utils/id_gen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('newId', () {
    test('is the requested length and base62', () {
      expect(newId().length, 20);
      expect(newId(length: 8).length, 8);
      expect(newId(), matches(RegExp(r'^[a-zA-Z0-9]{20}$')));
    });

    test('does not repeat across a large sample', () {
      final ids = List.generate(5000, (_) => newId());
      expect(ids.toSet().length, 5000);
    });

    test('leaks no timestamp', () {
      // The shipped app used millisecondsSinceEpoch as a record id, so two ids
      // generated moments apart shared a long prefix and disclosed the exact
      // registration time. Consecutive ids must now share nothing.
      final a = newId();
      final b = newId();
      expect(a.substring(0, 8), isNot(b.substring(0, 8)));
    });
  });

  group('secureToken', () {
    test('is long enough not to be enumerable', () {
      // 32 base62 characters ≈ 190 bits. Anything materially shorter makes a
      // public tracking link guessable.
      expect(secureToken().length, 32);
      expect(secureToken(), matches(RegExp(r'^[a-zA-Z0-9]{32}$')));
    });

    test('is URL-safe, since it is pasted straight into a link', () {
      // Percent-encoding a token must never change it, or the link that
      // reaches the patient stops matching the token that was stored.
      for (var i = 0; i < 200; i++) {
        final token = secureToken();
        expect(Uri.encodeComponent(token), token);
      }
    });

    test('does not repeat across a large sample', () {
      final tokens = List.generate(5000, (_) => secureToken());
      expect(tokens.toSet().length, 5000);
    });
  });

  group('shortCode', () {
    test('groups for legibility', () {
      final code = shortCode();
      expect(code, matches(RegExp(r'^[ACDEFGHJKMNPQRTUVWXY34679]{4}-'
          r'[ACDEFGHJKMNPQRTUVWXY34679]{4}$')));
      expect(code.length, 9);
    });

    test('omits every character pair people confuse when reading aloud', () {
      // 0/O, 1/I/L, 2/Z, 5/S, 8/B. A receptionist reading a code down the
      // phone must not have to say "zero, not the letter O".
      final sample = List.generate(400, (_) => shortCode()).join();
      for (final c in const ['0', 'O', '1', 'I', 'L', '2', 'Z', '5', 'S',
          '8', 'B']) {
        expect(sample, isNot(contains(c)), reason: 'ambiguous character $c');
      }
    });

    test('honours a custom length and grouping', () {
      expect(shortCode(length: 6, groupSize: 3).length, 7); // ABC-DEF
      expect(shortCode(length: 6, groupSize: 2), matches(RegExp(r'^\w\w-\w\w-\w\w$')));
    });

    test('skips grouping when a group would span the whole code', () {
      expect(shortCode(length: 4, groupSize: 4), isNot(contains('-')));
      expect(shortCode(length: 4, groupSize: 9), isNot(contains('-')));
      expect(shortCode(length: 4, groupSize: 0), isNot(contains('-')));
    });

    test('a trailing partial group is kept, not dropped', () {
      // length 5, groups of 2 → 'AB-CD-E'. Dropping the remainder would
      // silently weaken the code.
      final code = shortCode(length: 5, groupSize: 2);
      expect(code.replaceAll('-', '').length, 5);
    });
  });

  group('normaliseShortCode', () {
    test('makes every way a human might type a code resolve the same', () {
      const canonical = 'ACDE3F7H';
      for (final typed in [
        'ACDE-3F7H',
        'acde-3f7h',
        'acde 3f7h',
        '  ACDE3F7H  ',
        'ACDE_3F7H',
        'acde.3f7h',
      ]) {
        expect(normaliseShortCode(typed), canonical, reason: typed);
      }
    });

    test('normalising a generated code strips only the separator', () {
      final code = shortCode();
      expect(normaliseShortCode(code), code.replaceAll('-', ''));
      expect(normaliseShortCode(code).length, 8);
    });

    test('an empty or punctuation-only input normalises to empty', () {
      // The caller must reject this rather than look up an empty code.
      expect(normaliseShortCode(''), isEmpty);
      expect(normaliseShortCode('---'), isEmpty);
    });
  });
}
