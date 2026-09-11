// lib/core/utils/date_x.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Date formatting + date-key helpers.
//
//  The `formatDate` / `formatDateTime` functions are moved verbatim out of
//  `clinic_controller.dart` (where they were private) so that the models can
//  use them after the model unification. Output strings are unchanged, so every
//  existing screen and PDF renders exactly the same text as before.
// ─────────────────────────────────────────────────────────────────────────────

const List<String> kMonthsShort = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const List<String> kWeekdaysLong = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// `8 Sep 2026`
String formatDate(DateTime dt) =>
    '${dt.day} ${kMonthsShort[dt.month - 1]} ${dt.year}';

/// `8 Sep 2026, 3:05 PM`
String formatDateTime(DateTime dt) {
  final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
  final ampm = dt.hour >= 12 ? 'PM' : 'AM';
  final min = dt.minute.toString().padLeft(2, '0');
  return '${formatDate(dt)}, $hour:$min $ampm';
}

/// `3:05 PM`
String formatTimeOfDay(DateTime dt) {
  final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
  final ampm = dt.hour >= 12 ? 'PM' : 'AM';
  final min = dt.minute.toString().padLeft(2, '0');
  return '$hour:$min $ampm';
}

/// `Monday, 8 Sep 2026`
String formatLongDate(DateTime dt) =>
    '${kWeekdaysLong[dt.weekday - 1]}, ${dt.day} ${kMonthsShort[dt.month - 1]} ${dt.year}';

/// Sortable, index-friendly day key: `20260908`.
///
/// Used as the Firebase child key for per-day token counters and appointment
/// buckets, so it must stay stable and zero-padded.
String dateKeyOf(DateTime dt) =>
    '${dt.year}${dt.month.toString().padLeft(2, '0')}${dt.day.toString().padLeft(2, '0')}';

/// Midnight of the given day, discarding any time component.
DateTime startOfDay(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

/// True when both instants fall on the same calendar day.
bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// True when the instant falls on today's calendar day.
bool isToday(DateTime dt) => isSameDay(dt, DateTime.now());

/// Parses the mixture of formats that exist in the database.
///
/// Legacy rows store ISO-8601 strings; rows written by the newer repositories
/// store epoch milliseconds as an int so they can be range-queried. Both are
/// accepted, and an unparseable value falls back to [fallback] (defaulting to
/// now) rather than throwing — a malformed timestamp must never take down the
/// patient list.
DateTime parseFlexibleDate(dynamic value, {DateTime? fallback}) {
  if (value == null) return fallback ?? DateTime.now();
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is num) return DateTime.fromMillisecondsSinceEpoch(value.toInt());
  return DateTime.tryParse(value.toString()) ?? fallback ?? DateTime.now();
}
