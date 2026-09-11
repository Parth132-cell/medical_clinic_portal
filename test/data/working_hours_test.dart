// test/data/working_hours_test.dart
// ─────────────────────────────────────────────────────────────────────────────
//  `WorkingHours` feeds three things that a patient sees directly: the bookable
//  slot list, the "you'll be seen at ~16:20" estimate, and the "we reopen at
//  17:00" line on the tracking page. An off-by-one here is not a cosmetic bug —
//  it tells someone to come to a closed clinic.
//
//  The split-shift day (09:00–13:00, 17:00–20:00) is the case worth testing
//  hardest, because it is both the product's default and the shape that a
//  naive open/close pair gets wrong.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:doctor_portal/data/models/working_hours.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2026-09-07 is a Monday; the following days run Tue…Sun in order.
DateTime _monday([int hour = 0, int minute = 0]) =>
    DateTime(2026, 9, 7, hour, minute);
DateTime _tuesday([int hour = 0, int minute = 0]) =>
    DateTime(2026, 9, 8, hour, minute);
DateTime _sunday([int hour = 0, int minute = 0]) =>
    DateTime(2026, 9, 13, hour, minute);

void main() {
  test('the fixture dates really are the weekdays they claim to be', () {
    expect(_monday().weekday, DateTime.monday);
    expect(_tuesday().weekday, DateTime.tuesday);
    expect(_sunday().weekday, DateTime.sunday);
  });

  group('WorkingWindow', () {
    test('containsMinute is inclusive of the start and exclusive of the end',
        () {
      const w = WorkingWindow(startMinutes: 9 * 60, endMinutes: 13 * 60);
      expect(w.containsMinute(9 * 60), isTrue);
      expect(w.containsMinute(9 * 60 - 1), isFalse);
      // 13:00 is when the doctor stops, so it is not a minute they are working.
      expect(w.containsMinute(13 * 60), isFalse);
      expect(w.containsMinute(13 * 60 - 1), isTrue);
    });

    test('rejects inverted, negative and overlong windows', () {
      expect(
        const WorkingWindow(startMinutes: 600, endMinutes: 540).isValid,
        isFalse,
      );
      expect(
        const WorkingWindow(startMinutes: -1, endMinutes: 600).isValid,
        isFalse,
      );
      expect(
        const WorkingWindow(startMinutes: 0, endMinutes: 24 * 60 + 1).isValid,
        isFalse,
      );
      // A zero-length window is not a window.
      expect(
        const WorkingWindow(startMinutes: 600, endMinutes: 600).isValid,
        isFalse,
      );
    });

    test('formats as a zero-padded 24-hour label', () {
      const w = WorkingWindow(startMinutes: 9 * 60 + 5, endMinutes: 13 * 60);
      expect(w.label, '09:05–13:00');
      expect(WorkingWindow.formatMinutes(0), '00:00');
      expect(WorkingWindow.formatMinutes(23 * 60 + 59), '23:59');
    });
  });

  group('default schedule', () {
    final schedule = WorkingHours.defaultSchedule;

    test('is Mon–Sat with a lunch break, closed Sunday', () {
      expect(schedule.isWorkingDay(_monday()), isTrue);
      expect(schedule.isWorkingDay(_sunday()), isFalse);
      expect(schedule.windowsOn(_monday()).length, 2);
      expect(schedule.windowsOn(_sunday()), isEmpty);
    });

    test('is closed during the afternoon break', () {
      expect(schedule.isOpenAt(_monday(10, 0)), isTrue);
      expect(schedule.isOpenAt(_monday(14, 30)), isFalse);
      expect(schedule.isOpenAt(_monday(18, 0)), isTrue);
      expect(schedule.isOpenAt(_monday(21, 0)), isFalse);
      expect(schedule.isOpenAt(_sunday(10, 0)), isFalse);
    });

    test('minutesOn sums both windows', () {
      expect(schedule.minutesOn(_monday()), 4 * 60 + 3 * 60);
      expect(schedule.minutesOn(_sunday()), 0);
    });
  });

  group('slotsOn', () {
    final schedule = WorkingHours.defaultSchedule;

    test('fills both windows and never crosses the break', () {
      final slots = schedule.slotsOn(_monday(), const Duration(minutes: 10));
      // 240 minutes / 10 + 180 minutes / 10.
      expect(slots.length, 42);
      expect(slots.first, _monday(9, 0));
      expect(slots[23], _monday(12, 50)); // last morning slot
      expect(slots[24], _monday(17, 0)); // first evening slot
      expect(slots.last, _monday(19, 50));
      // Nothing is offered during the break.
      expect(
        slots.where((s) => s.hour >= 13 && s.hour < 17),
        isEmpty,
      );
    });

    test('drops a slot that would overrun its window', () {
      // 50-minute slots: 240/50 = 4 full slots (the 200–240 remainder is only
      // 40 minutes, so a fifth would run past 13:00), and 180/50 = 3.
      final slots = schedule.slotsOn(_monday(), const Duration(minutes: 50));
      expect(slots.length, 7);
      expect(slots[3], _monday(11, 30));
      expect(slots[4], _monday(17, 0));
      expect(slots.last, _monday(18, 40));
    });

    test('returns nothing on a closed day or for a non-positive slot', () {
      expect(schedule.slotsOn(_sunday(), const Duration(minutes: 10)), isEmpty);
      expect(schedule.slotsOn(_monday(), Duration.zero), isEmpty);
      expect(
        schedule.slotsOn(_monday(), const Duration(minutes: -5)),
        isEmpty,
      );
    });

    test('a slot longer than every window yields nothing', () {
      expect(schedule.slotsOn(_monday(), const Duration(hours: 5)), isEmpty);
    });

    test('does not mutate the schedule it reads from', () {
      // slotsOn and nextOpening both sort the day's windows. Sorting the
      // stored list in place would corrupt a shared schedule — and would throw
      // outright on the const lists that defaultSchedule is built from.
      final custom = WorkingHours({
        DateTime.monday: const [
          WorkingWindow(startMinutes: 17 * 60, endMinutes: 20 * 60),
          WorkingWindow(startMinutes: 9 * 60, endMinutes: 13 * 60),
        ],
      });
      custom.slotsOn(_monday(), const Duration(minutes: 30));
      // The caller's list is still in the order they supplied.
      expect(custom.byWeekday[DateTime.monday]!.first.startMinutes, 17 * 60);
    });

    test('sorts out-of-order windows in the result', () {
      final custom = WorkingHours({
        DateTime.monday: const [
          WorkingWindow(startMinutes: 17 * 60, endMinutes: 18 * 60),
          WorkingWindow(startMinutes: 9 * 60, endMinutes: 10 * 60),
        ],
      });
      final slots = custom.slotsOn(_monday(), const Duration(minutes: 60));
      expect(slots, [_monday(9, 0), _monday(17, 0)]);
    });
  });

  group('nextOpening', () {
    final schedule = WorkingHours.defaultSchedule;

    test('returns the moment itself when the clinic is already open', () {
      expect(schedule.nextOpening(_monday(10, 15)), _monday(10, 15));
    });

    test('treats the exact opening minute as open', () {
      // The boundary a queue estimate lands on constantly. Reporting 17:00 for
      // a patient standing there at 09:00 sharp would be wrong by eight hours.
      expect(schedule.nextOpening(_monday(9, 0)), _monday(9, 0));
      expect(schedule.nextOpening(_monday(17, 0)), _monday(17, 0));
    });

    test('jumps the lunch break', () {
      expect(schedule.nextOpening(_monday(13, 0)), _monday(17, 0));
      expect(schedule.nextOpening(_monday(14, 30)), _monday(17, 0));
      expect(schedule.nextOpening(_monday(16, 59)), _monday(17, 0));
    });

    test('rolls to the next working day after closing', () {
      expect(schedule.nextOpening(_monday(20, 0)), _tuesday(9, 0));
      expect(schedule.nextOpening(_monday(23, 30)), _tuesday(9, 0));
    });

    test('skips a closed day entirely', () {
      // Sunday is closed, so anything on Sunday resolves to Monday morning.
      expect(schedule.nextOpening(_sunday(10, 0)), DateTime(2026, 9, 14, 9, 0));
    });

    test('returns null for an empty schedule instead of guessing', () {
      expect(WorkingHours.empty.nextOpening(_monday(10, 0)), isNull);
    });

    test('returns null when the only open day is beyond the search window', () {
      final sundayOnly = WorkingHours({
        DateTime.sunday: const [
          WorkingWindow(startMinutes: 9 * 60, endMinutes: 10 * 60),
        ],
      });
      expect(sundayOnly.nextOpening(_monday(10, 0), searchDays: 3), isNull);
      expect(sundayOnly.nextOpening(_monday(10, 0), searchDays: 7), isNotNull);
    });
  });

  group('serialisation', () {
    test('round-trips through toJson', () {
      final json = WorkingHours.defaultSchedule.toJson();
      final parsed = WorkingHours.fromJson(json);
      expect(parsed.byWeekday.keys.toSet(), {1, 2, 3, 4, 5, 6});
      expect(parsed.windowsOn(_monday()), [
        const WorkingWindow(startMinutes: 9 * 60, endMinutes: 13 * 60),
        const WorkingWindow(startMinutes: 17 * 60, endMinutes: 20 * 60),
      ]);
      expect(parsed.isWorkingDay(_sunday()), isFalse);
    });

    test('parses the Map shape the database returns for sparse weekdays', () {
      final parsed = WorkingHours.fromJson({
        '1': [
          {'start': 540, 'end': 780},
        ],
        '6': [
          {'start': 600, 'end': 720},
        ],
      });
      expect(parsed.byWeekday.keys.toSet(), {1, 6});
      expect(parsed.windowsOn(_monday()).single.endMinutes, 780);
    });

    test('parses the List shape the database returns for dense weekdays', () {
      // RTDB collapses contiguous integer keys starting at 0 into a JSON array,
      // so index 0 is a null hole and the real weekdays start at index 1.
      final parsed = WorkingHours.fromJson({
        0: null,
        1: [
          {'start': 540, 'end': 780},
        ],
        2: [
          {'start': 540, 'end': 780},
        ],
      });
      expect(parsed.byWeekday.keys.toSet(), {1, 2});
      expect(parsed.isWorkingDay(_monday()), isTrue);
      expect(parsed.isWorkingDay(_tuesday()), isTrue);
    });

    test('discards out-of-range weekdays and invalid windows', () {
      // Junk in the database must not become a schedule that books patients
      // into a day that does not exist.
      final parsed = WorkingHours.fromJson({
        '0': [
          {'start': 540, 'end': 780},
        ],
        '8': [
          {'start': 540, 'end': 780},
        ],
        'x': [
          {'start': 540, 'end': 780},
        ],
        '3': [
          {'start': 780, 'end': 540}, // inverted
        ],
        '4': [
          {'start': 540, 'end': 780},
          {'start': 900, 'end': 900}, // zero length
        ],
      });
      expect(parsed.byWeekday.keys.toSet(), {4});
      expect(parsed.byWeekday[4]!.length, 1);
    });

    test('an empty or null payload is an empty schedule, not a crash', () {
      expect(WorkingHours.fromJson(null).byWeekday, isEmpty);
      expect(WorkingHours.fromJson(const {}).byWeekday, isEmpty);
    });
  });
}
