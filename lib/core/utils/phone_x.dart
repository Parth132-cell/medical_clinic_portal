// lib/core/utils/phone_x.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Phone number normalisation.
//
//  Replaces the hardcoded `'91'` prefix that was inlined in
//  `ClinicController.sendWhatsAppReminder`. The default country code now comes
//  from `AppConfig.defaultCountryCode`, which itself defaults to '91' — so
//  existing installations behave identically unless they opt out.
// ─────────────────────────────────────────────────────────────────────────────

import '../config/app_config.dart';

/// Strips every non-digit character. `'+91 98765-43210'` → `'919876543210'`.
String digitsOnly(String raw) => raw.replaceAll(RegExp(r'\D'), '');

/// A stable key for grouping visits by patient, independent of how the number
/// was typed. Returns an empty string when there are no digits at all.
String phoneKeyOf(String raw) => digitsOnly(raw);

/// True when the number has enough digits to plausibly be dialable.
bool isDialablePhone(String raw) => digitsOnly(raw).length >= 10;

/// Full international number without a leading `+`, ready for a wa.me link.
///
/// Returns null when the number is too short to dial, so callers are forced to
/// handle the invalid case instead of sending a message into the void.
String? toDialingNumber(String raw, {String? countryCode}) {
  final digits = digitsOnly(raw);
  if (digits.length < 10) return null;
  final cc = countryCode ?? AppConfig.defaultCountryCode;
  if (cc.isEmpty) return digits;
  return digits.startsWith(cc) ? digits : '$cc$digits';
}

/// Masks all but the last [visible] digits: `'9876543210'` → `'••••••3210'`.
///
/// Used on the public queue-tracking page and in audit logs so a phone number
/// is never rendered in full to an unauthenticated viewer.
String maskPhone(String raw, {int visible = 4}) {
  final digits = digitsOnly(raw);
  if (digits.length <= visible) return digits;
  final tail = digits.substring(digits.length - visible);
  return '${'•' * (digits.length - visible)}$tail';
}
