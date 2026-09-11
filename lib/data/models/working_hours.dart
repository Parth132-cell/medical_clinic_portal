// lib/data/models/working_hours.dart
// ─────────────────────────────────────────────────────────────────────────────
//  When a doctor is available.
//
//  Used by three things downstream, which is why it is its own model rather
//  than a few fields on `Doctor`:
//    · appointment booking      — which slots exist on a given day (step 5)
//    · the waiting-time estimate — when the queue will actually be worked
//      through, so an ETA never lands after closing time (step 9)
//    · the public tracking page  — "the clinic reopens at 16:00"
//
//  Times are minutes since local midnight. Not DateTime: a schedule is a
//  recurring weekly rule, and binding it to a date makes daylight-saving and
//  timezone handling the caller's problem on every read.
// ─────────────────────────────────────────────────────────────────────────────

/// One continuous open period, e.g. 09:00–13:00.
class WorkingWindow {
  const WorkingWindow({required this.startMinutes, required this.endMinutes});

  final int startMinutes;
  final int endMinutes;

  Duration get duration => Duration(minutes: endMinutes - startMinutes);

  bool get isValid =>
      startMinutes >= 0 && endMinutes <= 24 * 60 && startMinutes < endMinutes;

  bool containsMinute(int minuteOfDay) =>
      minuteOfDay >= startMinutes && minuteOfDay < endMinutes;

  static String formatMinutes(int minutes) {
    final h = (minutes ~/ 60).toString().padLeft(2, '0');
    final m = (minutes % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  String get label =>
      '${formatMinutes(startMinutes)}–${formatMinutes(endMinutes)}';

  Map<String, dynamic> toJson() => {'start': startMinutes, 'end': endMinutes};

  factory WorkingWindow.fromJson(Map<String, dynamic> json) => WorkingWindow(
    startMinutes: (json['start'] as num?)?.toInt() ?? 0,
    endMinutes: (json['end'] as num?)?.toInt() ?? 0,
  );

  @override
  bool operator ==(Object other) =>
      other is WorkingWindow &&
      other.startMinutes == startMinutes &&
      other.endMinutes == endMinutes;

  @override
  int get hashCode => Object.hash(startMinutes, endMinutes);
}

/// A weekly schedule. Keys are `DateTime.weekday` values: 1 = Monday … 7 =
/// Sunday. A weekday absent from the map is a day off.
class WorkingHours {
  const WorkingHours(this.byWeekday);

  final Map<int, List<WorkingWindow>> byWeekday;

  static const WorkingHours empty = WorkingHours({});

  /// Mon–Sat, 09:00–13:00 and 17:00–20:00 — the split-shift pattern most
  /// clinics in this product's target market actually run. Only a starting
  /// point; every clinic edits it.
  static WorkingHours get defaultSchedule {
    const morning = WorkingWindow(startMinutes: 9 * 60, endMinutes: 13 * 60);
    const evening = WorkingWindow(startMinutes: 17 * 60, endMinutes: 20 * 60);
    return const WorkingHours({
      1: [morning, evening],
      2: [morning, evening],
      3: [morning, evening],
      4: [morning, evening],
      5: [morning, evening],
      6: [morning, evening],
    });
  }

  List<WorkingWindow> windowsOn(DateTime day) =>
      byWeekday[day.weekday] ?? const <WorkingWindow>[];

  /// [windowsOn] sorted earliest-first, as a fresh list.
  ///
  /// The copy is not an optimisation to skip. Sorting the stored list in place
  /// mutates a schedule the caller still holds, and throws outright when the
  /// list is `const` — which every list in [defaultSchedule] is.
  List<WorkingWindow> _sortedWindowsOn(DateTime day) =>
      List<WorkingWindow>.of(windowsOn(day))..sort(_byStart);

  bool isWorkingDay(DateTime day) => windowsOn(day).isNotEmpty;

  bool isOpenAt(DateTime moment) {
    final minute = moment.hour * 60 + moment.minute;
    return windowsOn(moment).any((w) => w.containsMinute(minute));
  }

  /// The next moment at or after [from] that falls inside a window, looking up
  /// to [searchDays] ahead. Null when the schedule is empty.
  ///
  /// The ETA calculator uses this so a queue that will not be worked through
  /// before the lunch break reports "resumes 17:00" rather than a time when the
  /// doctor is not there.
  DateTime? nextOpening(DateTime from, {int searchDays = 14}) {
    for (var offset = 0; offset <= searchDays; offset++) {
      final day = DateTime(from.year, from.month, from.day + offset);
      for (final w in _sortedWindowsOn(day)) {
        // Built from the date parts rather than `day.add(...)` so a window is
        // anchored to the wall clock. Adding a Duration across a DST boundary
        // would shift 09:00 to 08:00 or 10:00.
        final start = _at(day, w.startMinutes);
        final end = _at(day, w.endMinutes);
        // `!start.isAfter(from)` rather than `from.isAfter(start)`: at exactly
        // 09:00 the clinic IS open, and reporting the evening window instead
        // would be wrong by the length of the whole morning.
        if (!start.isAfter(from) && from.isBefore(end)) return from;
        if (start.isAfter(from)) return start;
      }
    }
    return null;
  }

  /// Total minutes worked on [day].
  int minutesOn(DateTime day) =>
      windowsOn(day).fold(0, (sum, w) => sum + w.duration.inMinutes);

  /// Slot start times on [day] for a consultation of [slot]. Used by the
  /// appointment booker; a slot that would overrun its window is dropped.
  List<DateTime> slotsOn(DateTime day, Duration slot) {
    if (slot.inMinutes <= 0) return const [];
    final result = <DateTime>[];
    for (final w in _sortedWindowsOn(day)) {
      var cursor = w.startMinutes;
      while (cursor + slot.inMinutes <= w.endMinutes) {
        result.add(_at(day, cursor));
        cursor += slot.inMinutes;
      }
    }
    return result;
  }

  /// [minutes] past local midnight on [day], as a wall-clock time.
  static DateTime _at(DateTime day, int minutes) =>
      DateTime(day.year, day.month, day.day, 0, minutes);

  static int _byStart(WorkingWindow a, WorkingWindow b) =>
      a.startMinutes.compareTo(b.startMinutes);

  Map<String, dynamic> toJson() => byWeekday.map(
    (weekday, windows) =>
        MapEntry(weekday.toString(), windows.map((w) => w.toJson()).toList()),
  );

  factory WorkingHours.fromJson(Map<dynamic, dynamic>? json) {
    if (json == null || json.isEmpty) return WorkingHours.empty;
    final map = <int, List<WorkingWindow>>{};
    json.forEach((key, value) {
      final weekday = int.tryParse(key.toString());
      // RTDB returns a List when keys are contiguous integers from 0, and a Map
      // otherwise. Both shapes have to parse, or a clinic's schedule silently
      // disappears depending on which days it happens to work.
      if (weekday == null || weekday < 1 || weekday > 7) return;
      if (value is! List) return;
      final windows = value
          .whereType<Object>()
          .map((e) => WorkingWindow.fromJson(Map<String, dynamic>.from(e as Map)))
          .where((w) => w.isValid)
          .toList();
      if (windows.isNotEmpty) map[weekday] = windows;
    });
    return WorkingHours(map);
  }
}
