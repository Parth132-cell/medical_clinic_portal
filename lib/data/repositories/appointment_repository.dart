// lib/data/repositories/appointment_repository.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The appointment book.
//
//  ENFORCEMENT (security finding S5):
//    Every method guards both dimensions before touching the database —
//    `require(permission)` for the role, `requireSameClinic` for the tenant.
//    The clinic id is never taken from the argument: it comes from the
//    `AuthContext`, and an object carrying a different one is rejected rather
//    than quietly written into the caller's own tenant.
//
//  WHY THE STATUS MACHINE IS ENFORCED HERE AND NOT IN THE UI:
//    Two receptionists can act on the same booking at the same time. The screen
//    that offers "Check in" was built from a snapshot that may already be stale,
//    so the transition is re-validated at the write, against the value currently
//    in the database — see [_transition].
//
//  QUERY SHAPE:
//    RTDB has one index per query, so the book is ordered by `scheduledAt`
//    (epoch millis) and every view is a range on it. A per-doctor day view
//    filters in memory after the range, because RTDB cannot order by one child
//    and filter on another — and a single clinic-day is a few dozen rows, not a
//    scan worth avoiding.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

import '../../core/errors/app_failure.dart';
import '../../core/rbac/permission.dart';
import '../../core/rbac/permission_matrix.dart';
import '../../core/utils/date_x.dart';
import '../../core/utils/id_gen.dart';
import '../../core/utils/phone_x.dart';
import '../firebase_paths.dart';
import '../models/appointment.dart';
import '../models/doctor.dart';
import '../models/queue_state.dart';
import 'token_repository.dart';

/// What the caller supplies to book. Separate from [Appointment] so a create
/// cannot pretend to set an id, a status, a token or a consultation timestamp.
class AppointmentDraft {
  const AppointmentDraft({
    required this.patientName,
    required this.patientPhone,
    required this.doctorId,
    required this.scheduledAt,
    this.doctorName = '',
    this.patientAge,
    this.durationMinutes,
    this.caseDescription = '',
    this.caseType = '',
    this.notes = '',
    this.source = AppointmentSource.reception,
  });

  final String patientName;
  final String patientPhone;
  final String doctorId;
  final String doctorName;
  final DateTime scheduledAt;
  final int? patientAge;
  final int? durationMinutes;
  final String caseDescription;
  final String caseType;
  final String notes;
  final AppointmentSource source;
}

class AppointmentRepository {
  const AppointmentRepository({
    TokenRepository tokens = const TokenRepository(),
  }) : _tokens = tokens;

  final TokenRepository _tokens;

  // ── Reads ─────────────────────────────────────────────────────────────────

  /// Every booking whose slot falls on [day], earliest first.
  ///
  /// Includes cancelled and completed ones: the day view has tabs for them, and
  /// a receptionist asking "what happened to Mrs Shah's 10:20" needs the
  /// cancelled row to still be there.
  Stream<List<Appointment>> watchDay(AuthContext context, DateTime day) {
    PermissionGuard.require(context, Permission.appointmentView);
    final from = startOfDay(day);
    final to = from.add(const Duration(days: 1));
    return _rangeQuery(context.clinicId, from, to).onValue.map(
      (event) => _parseList(event.snapshot.value, context.clinicId),
    );
  }

  /// Bookings from [from] (inclusive) to [to] (exclusive).
  Stream<List<Appointment>> watchRange(
    AuthContext context,
    DateTime from,
    DateTime to,
  ) {
    PermissionGuard.require(context, Permission.appointmentView);
    return _rangeQuery(context.clinicId, from, to).onValue.map(
      (event) => _parseList(event.snapshot.value, context.clinicId),
    );
  }

  Future<List<Appointment>> readDay(AuthContext context, DateTime day) async {
    PermissionGuard.require(context, Permission.appointmentView);
    final from = startOfDay(day);
    final to = from.add(const Duration(days: 1));
    try {
      final snap = await _rangeQuery(context.clinicId, from, to).get();
      return _parseList(snap.value, context.clinicId);
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'load the appointment book');
    }
  }

  /// Still-expected bookings from now to [days] ahead.
  Future<List<Appointment>> readUpcoming(
    AuthContext context, {
    int days = 30,
  }) async {
    PermissionGuard.require(context, Permission.appointmentView);
    final now = DateTime.now();
    try {
      final snap = await _rangeQuery(
        context.clinicId,
        startOfDay(now),
        startOfDay(now).add(Duration(days: days)),
      ).get();
      return _parseList(snap.value, context.clinicId)
          .where((a) => a.status.isActive)
          .toList();
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'load upcoming appointments');
    }
  }

  Future<Appointment?> read(AuthContext context, String appointmentId) async {
    PermissionGuard.require(context, Permission.appointmentView);
    if (appointmentId.trim().isEmpty) return null;
    try {
      final snap = await FirebasePaths.appointment(
        context.clinicId,
        appointmentId,
      ).get();
      return _parseOne(snap.value, appointmentId, context.clinicId);
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'load that appointment');
    }
  }

  /// One patient's whole booking history, most recent first.
  ///
  /// Keyed on the phone-derived patient id rather than the name, because names
  /// are retyped differently every visit and a history that splits on a typo is
  /// worse than no history.
  Future<List<Appointment>> readPatientHistory(
    AuthContext context,
    String patientId,
  ) async {
    PermissionGuard.require(context, Permission.appointmentView);
    if (patientId.trim().isEmpty) return const [];
    try {
      final snap = await FirebasePaths.appointments(context.clinicId)
          .orderByChild('patientId')
          .equalTo(patientId.trim())
          .get();
      final list = _parseList(snap.value, context.clinicId);
      return list.reversed.toList();
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'load that patient\'s appointment history');
    }
  }

  // ── Writes ────────────────────────────────────────────────────────────────

  /// Books an appointment and returns the stored record, which carries its id.
  ///
  /// [doctor] is optional and used only for its consultation length and its
  /// display name — passing it saves a read on the common path where the caller
  /// already has the doctor in hand.
  Future<Appointment> create(
    AuthContext context,
    AppointmentDraft draft, {
    Doctor? doctor,
  }) async {
    PermissionGuard.require(context, Permission.appointmentCreate);

    final name = draft.patientName.trim();
    if (name.isEmpty) {
      throw const AppFailure.validation('The appointment needs a patient name.');
    }
    if (!isDialablePhone(draft.patientPhone)) {
      throw const AppFailure.validation(
        'Enter a phone number with at least 10 digits — it is how the patient '
        'is reminded and how their history is matched.',
      );
    }
    final doctorId = draft.doctorId.trim().isEmpty
        ? TokenRepository.generalDoctorId
        : draft.doctorId.trim();

    final minutes =
        draft.durationMinutes ??
        doctor?.consultationMinutes ??
        Appointment.defaultDurationMinutes;
    if (minutes <= 0 || minutes > 8 * 60) {
      throw const AppFailure.validation(
        'Appointment length must be between 1 minute and 8 hours.',
      );
    }

    final now = DateTime.now();
    final appointment = Appointment(
      // Generated here, never taken from the draft, so a caller cannot overwrite
      // an existing booking by supplying an id that already exists.
      id: newId(),
      clinicId: context.clinicId,
      patientId: patientKeyOf(name: name, phone: draft.patientPhone),
      patientName: name,
      patientPhone: draft.patientPhone.trim(),
      patientAge: draft.patientAge,
      doctorId: doctorId,
      doctorName: (draft.doctorName.trim().isEmpty
          ? (doctor?.displayName ?? '')
          : draft.doctorName.trim()),
      scheduledAt: draft.scheduledAt,
      durationMinutes: minutes,
      createdAt: now,
      status: AppointmentStatus.scheduled,
      caseDescription: draft.caseDescription.trim(),
      caseType: draft.caseType.trim(),
      notes: draft.notes.trim(),
      source: draft.source,
      createdByUserId: context.userId,
      updatedAt: now,
    );

    try {
      await FirebasePaths.appointment(
        context.clinicId,
        appointment.id,
      ).set(appointment.toJson());
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'book that appointment');
    }
    return appointment;
  }

  /// Edits the details of a booking without moving it.
  ///
  /// Deliberately cannot change the status, the token or the consultation
  /// timestamps — those have their own methods, each with its own guard.
  Future<void> updateDetails(
    AuthContext context,
    Appointment appointment, {
    String? patientName,
    String? patientPhone,
    int? patientAge,
    String? caseDescription,
    String? caseType,
    String? notes,
  }) async {
    PermissionGuard.requireSameClinic(context, appointment.clinicId);
    PermissionGuard.require(context, Permission.appointmentCreate);

    if (appointment.status.isTerminal) {
      throw AppFailure.conflict(
        'This appointment is ${appointment.status.label.toLowerCase()} and can '
        'no longer be edited.',
      );
    }

    final name = (patientName ?? appointment.patientName).trim();
    if (name.isEmpty) {
      throw const AppFailure.validation('The appointment needs a patient name.');
    }
    final phone = (patientPhone ?? appointment.patientPhone).trim();
    if (!isDialablePhone(phone)) {
      throw const AppFailure.validation(
        'Enter a phone number with at least 10 digits.',
      );
    }

    final updates = <String, Object?>{
      'patientName': name,
      'patientPhone': phone,
      'patientAge': patientAge ?? appointment.patientAge,
      // Recomputed, because it is derived from the name and phone that were
      // just edited. Leaving it stale would strand the booking under the old
      // patient's history.
      'patientId': patientKeyOf(name: name, phone: phone),
      'caseDescription': (caseDescription ?? appointment.caseDescription).trim(),
      'caseType': (caseType ?? appointment.caseType).trim(),
      'notes': (notes ?? appointment.notes).trim(),
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    };

    try {
      await FirebasePaths.appointment(
        appointment.clinicId,
        appointment.id,
      ).update(updates);
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'save that appointment');
    }
  }

  /// Moves a booking to a new slot, optionally to a different doctor.
  ///
  /// WHY THIS IS AN IN-PLACE MOVE AND NOT A NEW ROW:
  ///   The `rescheduled` status and the `rescheduledFromId` / `rescheduledToId`
  ///   pair exist for the case where the clinic wants the old slot to stay
  ///   visible — see [rescheduleAsNew]. A plain "the 10:20 is now the 11:00"
  ///   correction should not litter the book with a cancelled twin, so the
  ///   common path edits the row.
  Future<void> reschedule(
    AuthContext context,
    Appointment appointment, {
    required DateTime scheduledAt,
    String? doctorId,
    String? doctorName,
    int? durationMinutes,
  }) async {
    PermissionGuard.requireSameClinic(context, appointment.clinicId);
    PermissionGuard.require(context, Permission.appointmentReschedule);

    if (appointment.status.isTerminal) {
      throw AppFailure.conflict(
        'This appointment is ${appointment.status.label.toLowerCase()} and can '
        'no longer be moved. Book a new one instead.',
      );
    }
    if (appointment.status.occupiesQueue) {
      throw const AppFailure.conflict(
        'This patient has already checked in. Move them in the queue rather '
        'than rescheduling the booking.',
      );
    }

    final minutes = durationMinutes ?? appointment.durationMinutes;
    if (minutes <= 0 || minutes > 8 * 60) {
      throw const AppFailure.validation(
        'Appointment length must be between 1 minute and 8 hours.',
      );
    }

    final updates = <String, Object?>{
      'scheduledAt': scheduledAt.millisecondsSinceEpoch,
      'dateKey': dateKeyOf(scheduledAt),
      'durationMinutes': minutes,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    };
    if (doctorId != null && doctorId.trim().isNotEmpty) {
      updates['doctorId'] = doctorId.trim();
      updates['doctorName'] = doctorName?.trim() ?? '';
    }

    try {
      await FirebasePaths.appointment(
        appointment.clinicId,
        appointment.id,
      ).update(updates);
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'move that appointment');
    }
  }

  /// Supersedes [appointment] with a new booking, keeping both rows linked.
  ///
  /// Used when the clinic needs the original slot to remain on the record —
  /// a patient who has moved three times is a different conversation from one
  /// who booked once.
  Future<Appointment> rescheduleAsNew(
    AuthContext context,
    Appointment appointment, {
    required DateTime scheduledAt,
    String? doctorId,
    String? doctorName,
    Doctor? doctor,
  }) async {
    PermissionGuard.requireSameClinic(context, appointment.clinicId);
    PermissionGuard.require(context, Permission.appointmentReschedule);
    _assertTransition(appointment.status, AppointmentStatus.rescheduled);

    final replacement = await create(
      context,
      AppointmentDraft(
        patientName: appointment.patientName,
        patientPhone: appointment.patientPhone,
        patientAge: appointment.patientAge,
        doctorId: doctorId ?? appointment.doctorId,
        doctorName: doctorName ?? appointment.doctorName,
        scheduledAt: scheduledAt,
        durationMinutes: appointment.durationMinutes,
        caseDescription: appointment.caseDescription,
        caseType: appointment.caseType,
        notes: appointment.notes,
        source: appointment.source,
      ),
      doctor: doctor,
    );

    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      // The replacement exists before the original is closed. If this second
      // write fails the patient still has a valid booking, which is the failure
      // mode worth having — the reverse would leave them with none.
      await FirebasePaths.appointment(appointment.clinicId, appointment.id)
          .update({
            'status': AppointmentStatus.rescheduled.wireValue,
            'rescheduledToId': replacement.id,
            'updatedAt': now,
          });
      await FirebasePaths.appointment(context.clinicId, replacement.id).update({
        'rescheduledFromId': appointment.id,
      });
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'move that appointment');
    }
    return replacement;
  }

  Future<void> cancel(
    AuthContext context,
    Appointment appointment, {
    String reason = '',
  }) async {
    PermissionGuard.requireSameClinic(context, appointment.clinicId);
    PermissionGuard.require(context, Permission.appointmentCancel);
    await _transition(
      context,
      appointment,
      AppointmentStatus.cancelled,
      extra: {'cancelledReason': reason.trim()},
      action: 'cancel that appointment',
    );
  }

  /// The clinic re-confirmed the slot with the patient.
  Future<void> markConfirmed(AuthContext context, Appointment appointment) {
    PermissionGuard.require(context, Permission.appointmentCreate);
    return _transition(
      context,
      appointment,
      AppointmentStatus.confirmed,
      action: 'confirm that appointment',
    );
  }

  /// Accepts a booking the patient requested, or promotes one off the waitlist.
  Future<void> accept(AuthContext context, Appointment appointment) {
    PermissionGuard.require(context, Permission.appointmentCreate);
    return _transition(
      context,
      appointment,
      AppointmentStatus.scheduled,
      action: 'accept that appointment',
    );
  }

  /// The patient is at reception.
  ///
  /// This is where the token is allocated — not at booking time. A token is a
  /// position in today's physical queue, so handing one out for next Tuesday's
  /// appointment would either collide with today's numbering or have to be
  /// reissued on arrival anyway.
  ///
  /// A token allocation failure does NOT block the check-in: a patient standing
  /// at the desk must be admitted even when the counter is unreachable, so the
  /// booking is checked in without a number and the desk can retry.
  Future<Appointment> checkIn(
    AuthContext context,
    Appointment appointment,
  ) async {
    PermissionGuard.requireSameClinic(context, appointment.clinicId);
    PermissionGuard.require(context, Permission.queueManage);
    _assertTransition(appointment.status, AppointmentStatus.checkedIn);

    // Only allocate when this booking has no number yet. The `isEmpty` check
    // alone is not enough, though: two receptionists checking the same patient
    // in at once both read an empty number and both allocate. Passing the
    // booking id as the claim closes that — the counter transaction hands the
    // second caller back the number the first was given, so the patient is
    // never called by a token nobody is holding.
    //
    // It also survives the retry case: if the transition write below fails
    // after the token was reserved, checking in again returns the same number
    // instead of burning a second one.
    AllocatedToken? token;
    if (appointment.appointmentNumber.isEmpty) {
      try {
        token = await _tokens.allocate(
          clinicId: context.clinicId,
          doctorId: appointment.doctorId,
          claimId: appointment.id,
          when: DateTime.now(),
        );
      } on AppFailure {
        // Check-in is not blocked by an unreachable counter — the patient is
        // standing at the desk. They are queued without a number, and the
        // caller says so. See `AppointmentsScreen._handle`.
        token = null;
      }
    }

    final now = DateTime.now();
    final extra = <String, Object?>{
      'checkedInAt': now.millisecondsSinceEpoch,
      'queue': 'waiting',
    };
    if (token != null) {
      extra['appointmentNumber'] = token.displayNumber;
      extra['tokenSequence'] = token.sequence;
    }

    await _transition(
      context,
      appointment,
      AppointmentStatus.checkedIn,
      extra: extra,
      action: 'check that patient in',
    );

    return appointment.copyWith(
      status: AppointmentStatus.checkedIn,
      checkedInAt: now,
      queue: QueueState.waiting,
      appointmentNumber: token?.displayNumber,
      tokenSequence: token?.sequence,
      updatedAt: now,
    );
  }

  /// The doctor called the patient in.
  Future<void> startConsultation(
    AuthContext context,
    Appointment appointment,
  ) async {
    PermissionGuard.require(context, Permission.queueConsult);
    await _transition(
      context,
      appointment,
      AppointmentStatus.inConsultation,
      extra: {
        'consultationStartedAt': DateTime.now().millisecondsSinceEpoch,
        'queue': 'inConsultation',
      },
      action: 'start that consultation',
    );
  }

  /// The consultation finished.
  ///
  /// [recordId] links the booking to the `records/{id}` row the prescription
  /// lives in, which is what keeps the new appointment book and the legacy
  /// prescription store in step.
  Future<void> completeConsultation(
    AuthContext context,
    Appointment appointment, {
    String? recordId,
  }) async {
    PermissionGuard.require(context, Permission.queueConsult);
    final extra = <String, Object?>{
      'consultationEndedAt': DateTime.now().millisecondsSinceEpoch,
      'queue': 'completed',
    };
    if (recordId != null && recordId.isNotEmpty) extra['recordId'] = recordId;
    await _transition(
      context,
      appointment,
      AppointmentStatus.completed,
      extra: extra,
      action: 'complete that consultation',
    );
  }

  /// The patient never turned up, or left before being seen.
  Future<void> markNoShow(AuthContext context, Appointment appointment) {
    PermissionGuard.require(context, Permission.queueManage);
    return _transition(
      context,
      appointment,
      AppointmentStatus.noShow,
      extra: {'queue': 'noShow'},
      action: 'mark that patient as a no-show',
    );
  }

  // ── Internals ─────────────────────────────────────────────────────────────

  /// Applies a status change, re-checking the machine against the value
  /// currently stored rather than the one the caller is holding.
  ///
  /// WHY THE RE-READ: the button that triggered this was drawn from a snapshot.
  /// Between the draw and the tap, the doctor may have completed the
  /// consultation from their own device. Validating against the stale snapshot
  /// would let the second actor overwrite the first.
  Future<void> _transition(
    AuthContext context,
    Appointment appointment,
    AppointmentStatus next, {
    Map<String, Object?> extra = const {},
    required String action,
  }) async {
    PermissionGuard.requireSameClinic(context, appointment.clinicId);
    _assertTransition(appointment.status, next);

    final ref = FirebasePaths.appointment(
      appointment.clinicId,
      appointment.id,
    );

    try {
      final snap = await ref.child('status').get();
      if (!snap.exists) {
        throw const AppFailure.notFound('That appointment no longer exists.');
      }
      final current = Appointment.parseStatus(snap.value as String?);
      if (current != appointment.status) {
        _assertTransition(current, next, wasConcurrent: true);
      }

      await ref.update({
        ...extra,
        'status': next.wireValue,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      });
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, action);
    }
  }

  static void _assertTransition(
    AppointmentStatus from,
    AppointmentStatus to, {
    bool wasConcurrent = false,
  }) {
    if (from.canTransitionTo(to)) return;
    throw AppFailure.conflict(
      wasConcurrent
          ? 'Someone else already moved this appointment to '
                '${from.label.toLowerCase()}. Refresh and try again.'
          : 'An appointment that is ${from.label.toLowerCase()} cannot become '
                '${to.label.toLowerCase()}.',
    );
  }

  /// `orderByChild('scheduledAt')` + a range, which is the only shape RTDB can
  /// serve without downloading the whole book. Requires the `.indexOn` in
  /// `database.rules.json` — without it Firebase falls back to a client-side
  /// filter and logs a warning, which works but does not scale.
  static Query _rangeQuery(String clinicId, DateTime from, DateTime to) {
    return FirebasePaths.appointments(clinicId)
        .orderByChild('scheduledAt')
        .startAt(from.millisecondsSinceEpoch.toDouble())
        .endBefore(to.millisecondsSinceEpoch.toDouble());
  }

  static List<Appointment> _parseList(Object? value, String clinicId) {
    if (value is! Map) return const [];
    final list = <Appointment>[];
    value.forEach((key, child) {
      if (child is! Map) return;
      list.add(
        Appointment.fromJson(
          Map<String, dynamic>.from(child),
          id: key.toString(),
          clinicId: clinicId,
        ),
      );
    });
    // RTDB returns query results in key order when handed back as a Map, so the
    // range ordering is lost. Re-sorted here, and by id as a tiebreak so two
    // bookings in the same slot keep a stable order between rebuilds.
    list.sort((a, b) {
      final byTime = a.scheduledAt.compareTo(b.scheduledAt);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
    return list;
  }

  static Appointment? _parseOne(Object? value, String id, String clinicId) {
    if (value is! Map) return null;
    return Appointment.fromJson(
      Map<String, dynamic>.from(value),
      id: id,
      clinicId: clinicId,
    );
  }

  static AppFailure _wrap(FirebaseException e, StackTrace s, String action) {
    final kind = e.code == 'permission-denied'
        ? FailureKind.permission
        : FailureKind.network;
    return AppFailure(
      kind,
      kind == FailureKind.permission
          ? 'You are not allowed to $action.'
          : 'Could not $action. Check your connection and try again.',
      cause: e,
      stackTrace: s,
    );
  }
}

/// A stable per-patient key.
///
/// Matches the scheme the shipped app uses in `ClinicController.registerPatient`
/// (two letters of the name + the last four phone digits) so a patient's
/// walk-in records and their bookings resolve to the same id. Kept as a
/// top-level function rather than a private helper because the queue and
/// analytics repositories need to produce the identical key.
String patientKeyOf({required String name, required String phone}) {
  final trimmed = name.trim();
  final prefix = trimmed.length >= 2
      ? trimmed.substring(0, 2).toUpperCase()
      : trimmed.toUpperCase().padRight(2, 'X');
  final digits = digitsOnly(phone);
  final tail = digits.length >= 4
      ? digits.substring(digits.length - 4)
      : digits.padLeft(4, '0');
  return '$prefix$tail';
}
