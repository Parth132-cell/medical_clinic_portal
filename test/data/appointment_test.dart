// test/data/appointment_test.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The appointment book's three load-bearing pure functions.
//
//  WHY THE STATUS MACHINE IS TESTED AS A CLOSED SET, NOT CASE BY CASE:
//    The interesting property is not "can I check this patient in" — it is that
//    the moves which lose clinical information are unreachable from anywhere.
//    A per-case test passes while a new status quietly opens a path back out of
//    `completed`. So the tests below enumerate the terminal states and assert
//    that *nothing* leads out of them, and walk every state to assert that
//    nothing leads *into* `completed` except an actual consultation.
//
//  WHY patientKeyOf MATTERS MORE THAN IT LOOKS:
//    It is the join between a patient's walk-in records and their bookings. If
//    it is not stable across the spelling and formatting variations a front desk
//    actually produces, a patient's history silently splits in two and the
//    doctor sees half of it.
//
//  WHY slotsFrom IS TESTED AND THE CONTROLLER IS NOT:
//    `slotsFrom` is static and pure — doctor, day, bookings in; free slots out.
//    That is where the booking-collision logic lives, so it is directly
//    testable without Firebase. The controller around it is subscription
//    plumbing.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:doctor_portal/data/models/appointment.dart';
import 'package:doctor_portal/data/models/doctor.dart';
import 'package:doctor_portal/data/models/working_hours.dart';
import 'package:doctor_portal/data/repositories/appointment_repository.dart';
import 'package:doctor_portal/features/appointments/appointment_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2026-09-07 is a Monday.
DateTime _monday([int hour = 0, int minute = 0]) =>
    DateTime(2026, 9, 7, hour, minute);

/// A doctor working Monday 09:00–11:00 in 30-minute slots — four slots, small
/// enough to assert the whole list by hand.
Doctor _doctor({String id = 'doc-1', int minutes = 30}) => Doctor(
  id: id,
  clinicId: 'c1',
  name: 'Rao',
  consultationMinutes: minutes,
  workingHours: const WorkingHours({
    DateTime.monday: [WorkingWindow(startMinutes: 9 * 60, endMinutes: 11 * 60)],
  }),
);

Appointment _booking({
  String id = 'a1',
  String doctorId = 'doc-1',
  required DateTime at,
  int minutes = 30,
  AppointmentStatus status = AppointmentStatus.scheduled,
  String name = 'Asha Shah',
  String phone = '9876543210',
}) => Appointment(
  id: id,
  clinicId: 'c1',
  patientId: patientKeyOf(name: name, phone: phone),
  patientName: name,
  patientPhone: phone,
  doctorId: doctorId,
  doctorName: 'Rao',
  scheduledAt: at,
  durationMinutes: minutes,
  createdAt: _monday(8),
  status: status,
);

void main() {
  test('the fixture date really is a Monday', () {
    expect(_monday().weekday, DateTime.monday);
  });

  // ── The status machine ────────────────────────────────────────────────────

  group('AppointmentStatus transitions', () {
    const terminal = [
      AppointmentStatus.completed,
      AppointmentStatus.cancelled,
      AppointmentStatus.noShow,
      AppointmentStatus.rescheduled,
    ];

    test('isTerminal agrees with having no legal next state', () {
      for (final status in AppointmentStatus.values) {
        expect(
          status.isTerminal,
          status.allowedNext.isEmpty,
          reason:
              '${status.name}: isTerminal and allowedNext disagree, so one of '
              'them is lying to the UI.',
        );
      }
    });

    test('nothing leads out of a terminal state', () {
      for (final from in terminal) {
        for (final to in AppointmentStatus.values) {
          if (to == from) continue;
          expect(
            from.canTransitionTo(to),
            isFalse,
            reason: '${from.name} → ${to.name} must be refused.',
          );
        }
      }
    });

    test('a status can always transition to itself, so a retry is idempotent', () {
      for (final status in AppointmentStatus.values) {
        expect(status.canTransitionTo(status), isTrue);
      }
    });

    test('completed is reachable only from inConsultation', () {
      // The point: a booking cannot be marked done without a consultation
      // having been started, which is what makes the measured consultation
      // duration — and therefore the step-9 ETA — trustworthy.
      for (final from in AppointmentStatus.values) {
        final allowed = from.canTransitionTo(AppointmentStatus.completed);
        expect(
          allowed,
          from == AppointmentStatus.inConsultation ||
              from == AppointmentStatus.completed,
          reason: '${from.name} → completed',
        );
      }
    });

    test('checkedIn is reachable only from scheduled, confirmed or a '
        'mis-started consultation', () {
      for (final from in AppointmentStatus.values) {
        final allowed = from.canTransitionTo(AppointmentStatus.checkedIn);
        expect(
          allowed,
          from == AppointmentStatus.scheduled ||
              from == AppointmentStatus.confirmed ||
              from == AppointmentStatus.inConsultation ||
              from == AppointmentStatus.checkedIn,
          reason: '${from.name} → checkedIn',
        );
      }
    });

    test('a cancelled booking can never be checked in', () {
      expect(
        AppointmentStatus.cancelled.canTransitionTo(AppointmentStatus.checkedIn),
        isFalse,
      );
    });

    test('a patient who is present cannot be recorded as a cancellation', () {
      // Leaving after arriving is a no-show. Recording it as a cancellation
      // would flatter the clinic's own no-show rate.
      expect(
        AppointmentStatus.checkedIn.canTransitionTo(
          AppointmentStatus.cancelled,
        ),
        isFalse,
      );
      expect(
        AppointmentStatus.checkedIn.canTransitionTo(AppointmentStatus.noShow),
        isTrue,
      );
    });

    test('requested cannot jump straight to confirmed', () {
      // It has no slot yet. The UI must offer "Accept" (→ scheduled), which is
      // why the card has a separate accept action.
      expect(
        AppointmentStatus.requested.canTransitionTo(
          AppointmentStatus.confirmed,
        ),
        isFalse,
      );
      expect(
        AppointmentStatus.requested.canTransitionTo(
          AppointmentStatus.scheduled,
        ),
        isTrue,
      );
    });

    test('occupiesQueue is exactly the two in-building states', () {
      for (final status in AppointmentStatus.values) {
        expect(
          status.occupiesQueue,
          status == AppointmentStatus.checkedIn ||
              status == AppointmentStatus.inConsultation,
          reason: status.name,
        );
      }
    });

    test('occupiesSlot and isActive deliberately disagree on two states', () {
      // If these two ever collapse into each other, one of the two bugs they
      // were separated to fix has come back.
      final disagree = AppointmentStatus.values
          .where((s) => s.occupiesSlot != s.isActive)
          .toSet();
      expect(disagree, {
        // Terminal, but the doctor's time was genuinely spent.
        AppointmentStatus.completed,
        // Active, but a backup waiting for someone else's cancellation.
        AppointmentStatus.waitlisted,
      });
    });

    test('an unknown status on the wire becomes scheduled, not an exception', () {
      // Keeping the patient visible is the safe direction to be wrong in: a
      // newer client writing a status an older one cannot parse must not make
      // the day book throw.
      expect(Appointment.parseStatus('teleported'), AppointmentStatus.scheduled);
      expect(Appointment.parseStatus(null), AppointmentStatus.scheduled);
      expect(Appointment.parseStatus('noShow'), AppointmentStatus.noShow);
    });

    test('every status round-trips through its wire value', () {
      for (final status in AppointmentStatus.values) {
        expect(Appointment.parseStatus(status.wireValue), status);
      }
    });
  });

  // ── The patient key ───────────────────────────────────────────────────────

  group('patientKeyOf', () {
    test('is stable across the formatting a front desk actually types', () {
      final canonical = patientKeyOf(name: 'Asha Shah', phone: '9876543210');
      expect(patientKeyOf(name: 'Asha Shah', phone: '98765 43210'), canonical);
      expect(patientKeyOf(name: 'Asha Shah', phone: '+91 9876543210'), canonical);
      expect(patientKeyOf(name: 'Asha Shah', phone: '(987) 654-3210'), canonical);
    });

    test('is case-insensitive and ignores surrounding whitespace', () {
      final canonical = patientKeyOf(name: 'Asha Shah', phone: '9876543210');
      expect(patientKeyOf(name: 'asha shah', phone: '9876543210'), canonical);
      expect(patientKeyOf(name: '  Asha Shah  ', phone: '9876543210'), canonical);
    });

    test('uses the first two letters of the name and the last four digits', () {
      expect(patientKeyOf(name: 'Asha Shah', phone: '9876543210'), 'AS3210');
    });

    test('two different patients on the same number still collide, which is '
        'why the name is part of the key', () {
      // A shared family phone is normal. The name prefix is what keeps a mother
      // and son on one number from sharing a history.
      expect(
        patientKeyOf(name: 'Asha', phone: '9876543210'),
        isNot(patientKeyOf(name: 'Rohit', phone: '9876543210')),
      );
    });

    test('degrades rather than throws on short input', () {
      // Validation refuses these before they reach the database, but the key
      // function must not be the thing that throws if one slips through an
      // import.
      expect(patientKeyOf(name: 'A', phone: '12'), 'AX0012');
      expect(patientKeyOf(name: '', phone: ''), 'XX0000');
    });
  });

  // ── Filters ───────────────────────────────────────────────────────────────

  group('AppointmentFilter', () {
    test('every status is matched by exactly one non-"all" filter', () {
      // A booking that falls through every tab is invisible to the desk; one
      // that appears in two inflates both counts.
      for (final status in AppointmentStatus.values) {
        final a = _booking(at: _monday(9), status: status);
        final matched = AppointmentFilter.values
            .where((f) => f != AppointmentFilter.all && f.matches(a))
            .toList();
        expect(matched.length, 1, reason: '${status.name} matched $matched');
      }
    });

    test('all matches everything', () {
      for (final status in AppointmentStatus.values) {
        expect(
          AppointmentFilter.all.matches(_booking(at: _monday(9), status: status)),
          isTrue,
        );
      }
    });

    test('"Expected" is the active set', () {
      expect(
        AppointmentFilter.active.matches(
          _booking(at: _monday(9), status: AppointmentStatus.checkedIn),
        ),
        isTrue,
      );
      expect(
        AppointmentFilter.active.matches(
          _booking(at: _monday(9), status: AppointmentStatus.cancelled),
        ),
        isFalse,
      );
    });

    test('no-shows and reschedules sit with cancellations', () {
      for (final status in [
        AppointmentStatus.cancelled,
        AppointmentStatus.noShow,
        AppointmentStatus.rescheduled,
      ]) {
        expect(
          AppointmentFilter.cancelled.matches(
            _booking(at: _monday(9), status: status),
          ),
          isTrue,
          reason: status.name,
        );
      }
    });
  });

  // ── Slot availability ─────────────────────────────────────────────────────

  group('AppointmentController.slotsFrom', () {
    test('offers every slot in the working window when nothing is booked', () {
      final slots = AppointmentController.slotsFrom(
        _doctor(),
        _monday(),
        const [],
      );
      expect(slots, [_monday(9), _monday(9, 30), _monday(10), _monday(10, 30)]);
    });

    test('an active booking removes its own slot and nothing else', () {
      final slots = AppointmentController.slotsFrom(_doctor(), _monday(), [
        _booking(at: _monday(9, 30)),
      ]);
      expect(slots, [_monday(9), _monday(10), _monday(10, 30)]);
    });

    test('a cancelled or no-show booking frees its slot again', () {
      // This is the whole point of tracking them separately rather than
      // deleting the row: the slot becomes sellable, the history does not.
      for (final status in [
        AppointmentStatus.cancelled,
        AppointmentStatus.noShow,
        AppointmentStatus.rescheduled,
      ]) {
        final slots = AppointmentController.slotsFrom(_doctor(), _monday(), [
          _booking(at: _monday(9, 30), status: status),
        ]);
        expect(slots, contains(_monday(9, 30)), reason: status.name);
      }
    });

    test('a completed booking still holds its slot', () {
      // Someone was genuinely seen then. Re-offering it would double-book a
      // slot that has already been consumed.
      final slots = AppointmentController.slotsFrom(_doctor(), _monday(), [
        _booking(at: _monday(9, 30), status: AppointmentStatus.completed),
      ]);
      expect(slots, isNot(contains(_monday(9, 30))));
    });

    test('a waitlisted patient does not block the slot they are waiting for', () {
      // The waitlist exists for when the clinic is full: the patient is a
      // backup for someone else's slot. If their own row blocked that slot,
      // the cancellation they are waiting for could never free it.
      final slots = AppointmentController.slotsFrom(_doctor(), _monday(), [
        _booking(at: _monday(9, 30), status: AppointmentStatus.waitlisted),
      ]);
      expect(slots, contains(_monday(9, 30)));
    });

    test('a requested booking does hold its slot until it is refused', () {
      // Unlike a waitlist entry, a request is asking for that specific time.
      // Offering it to a second patient while the first waits for an answer
      // creates the double-booking the clinic then has to apologise for.
      final slots = AppointmentController.slotsFrom(_doctor(), _monday(), [
        _booking(at: _monday(9, 30), status: AppointmentStatus.requested),
      ]);
      expect(slots, isNot(contains(_monday(9, 30))));
    });

    test('another doctor\'s booking does not block this doctor', () {
      final slots = AppointmentController.slotsFrom(_doctor(), _monday(), [
        _booking(at: _monday(9, 30), doctorId: 'doc-2'),
      ]);
      expect(slots, contains(_monday(9, 30)));
    });

    test('a long booking blocks every slot it overlaps', () {
      // A 45-minute booking at 09:00 runs to 09:45, so the 09:30 slot — which
      // would run 09:30–10:00 — overlaps it and must go.
      final slots = AppointmentController.slotsFrom(_doctor(), _monday(), [
        _booking(at: _monday(9), minutes: 45),
      ]);
      expect(slots, [_monday(10), _monday(10, 30)]);
    });

    test('a booking that ends exactly when a slot starts does not block it', () {
      // Touching is not overlapping. Off by one here loses a slot a day.
      final slots = AppointmentController.slotsFrom(_doctor(), _monday(), [
        _booking(at: _monday(9), minutes: 30),
      ]);
      expect(slots, contains(_monday(9, 30)));
    });

    test('excludeId lets an edited booking keep the slot it already has', () {
      // Without this, opening a booking and saving it unchanged would find its
      // own slot taken, so it could never be left where it is.
      final existing = _booking(id: 'a1', at: _monday(9, 30));
      final without = AppointmentController.slotsFrom(_doctor(), _monday(), [
        existing,
      ]);
      expect(without, isNot(contains(_monday(9, 30))));

      final with_ = AppointmentController.slotsFrom(
        _doctor(),
        _monday(),
        [existing],
        excludeId: 'a1',
      );
      expect(with_, contains(_monday(9, 30)));
    });

    test('excludeId drops only the named booking', () {
      final slots = AppointmentController.slotsFrom(
        _doctor(),
        _monday(),
        [
          _booking(id: 'a1', at: _monday(9)),
          _booking(id: 'a2', at: _monday(10)),
        ],
        excludeId: 'a1',
      );
      expect(slots, contains(_monday(9)));
      expect(slots, isNot(contains(_monday(10))));
    });

    test('a day the doctor does not work offers nothing', () {
      // Tuesday: the fixture schedule has Monday only.
      final slots = AppointmentController.slotsFrom(
        _doctor(),
        DateTime(2026, 9, 8),
        const [],
      );
      expect(slots, isEmpty);
    });

    test('a doctor with no schedule offers nothing rather than throwing', () {
      final slots = AppointmentController.slotsFrom(
        const Doctor(id: 'doc-1', clinicId: 'c1', name: 'Rao'),
        _monday(),
        const [],
      );
      expect(slots, isEmpty);
    });
  });

  // ── Derived booking state ─────────────────────────────────────────────────

  group('Appointment', () {
    test('isOverdue only fires while the patient is still expected', () {
      final past = DateTime.now().subtract(const Duration(hours: 2));

      expect(_booking(at: past).isOverdue, isTrue);

      // Already in the building: not the desk's problem any more, it is the
      // doctor's. Showing it as overdue would put it on the wrong to-do list.
      expect(
        _booking(at: past, status: AppointmentStatus.checkedIn).isOverdue,
        isFalse,
      );
      expect(
        _booking(at: past, status: AppointmentStatus.completed).isOverdue,
        isFalse,
      );
      expect(
        _booking(at: past, status: AppointmentStatus.cancelled).isOverdue,
        isFalse,
      );

      final future = DateTime.now().add(const Duration(hours: 2));
      expect(_booking(at: future).isOverdue, isFalse);
    });

    test('a booking is not overdue until its slot has fully elapsed', () {
      // Mid-slot is on time, not late.
      final startedJustNow = DateTime.now().subtract(
        const Duration(minutes: 5),
      );
      expect(_booking(at: startedJustNow, minutes: 30).isOverdue, isFalse);
    });

    test('consultationDuration discards impossible spans', () {
      final base = _booking(at: _monday(9));

      expect(base.consultationDuration, isNull);

      expect(
        base
            .copyWith(
              consultationStartedAt: _monday(9),
              consultationEndedAt: _monday(9, 12),
            )
            .consultationDuration,
        const Duration(minutes: 12),
      );

      // Clocks that disagree must not feed the step-9 estimator a negative
      // consultation length.
      expect(
        base
            .copyWith(
              consultationStartedAt: _monday(9, 30),
              consultationEndedAt: _monday(9),
            )
            .consultationDuration,
        isNull,
      );

      // A doctor who forgot to press "finish" until the next morning.
      expect(
        base
            .copyWith(
              consultationStartedAt: _monday(9),
              consultationEndedAt: _monday(23),
            )
            .consultationDuration,
        isNull,
      );
    });

    test('toPublicJson carries no patient-identifying information', () {
      // A tracking link is readable by anyone who has it. This is the payload
      // that goes out over it, so the assertion is on the exact key set:
      // adding a field cannot pass silently.
      final json = _booking(
        at: _monday(9),
        name: 'Asha Shah',
        phone: '9876543210',
      ).copyWith(appointmentNumber: '20260907-004').toPublicJson();

      expect(json.keys.toSet(), {
        'appointmentNumber',
        'doctorName',
        'scheduledAt',
        'status',
        'queue',
      });

      final serialised = json.toString();
      expect(serialised, isNot(contains('Asha')));
      expect(serialised, isNot(contains('Shah')));
      expect(serialised, isNot(contains('9876543210')));
      expect(serialised, isNot(contains('AS3210')));
    });

    test('a booking round-trips through JSON', () {
      final original = _booking(
        at: _monday(9, 30),
        status: AppointmentStatus.checkedIn,
      ).copyWith(
        appointmentNumber: '20260907-004',
        tokenSequence: 4,
        caseDescription: 'Fever, three days',
        checkedInAt: _monday(9, 25),
      );

      final restored = Appointment.fromJson(
        original.toJson(),
        id: original.id,
        clinicId: original.clinicId,
      );

      expect(restored.scheduledAt, original.scheduledAt);
      expect(restored.status, original.status);
      expect(restored.appointmentNumber, '20260907-004');
      expect(restored.tokenSequence, 4);
      expect(restored.patientId, original.patientId);
      expect(restored.caseDescription, 'Fever, three days');
      expect(restored.checkedInAt, _monday(9, 25));
      expect(restored.durationMinutes, original.durationMinutes);
    });

    test('a corrupt scheduledAt falls back to createdAt, not to now', () {
      // A booking with an unreadable slot time should sort where it was made
      // rather than jumping to the top of today's list.
      final json = _booking(at: _monday(9)).toJson();
      json['scheduledAt'] = 'not a date';

      final restored = Appointment.fromJson(json, id: 'a1', clinicId: 'c1');
      expect(restored.scheduledAt, _monday(8));
    });

    test('dateKey buckets by the slot day', () {
      expect(_booking(at: _monday(9, 30)).dateKey, '20260907');
    });
  });
}
