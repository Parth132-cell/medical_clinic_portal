// lib/data/models/appointment.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Appointment — the canonical booking.
//
//  THREE SEPARATE THINGS, DELIBERATELY NOT ONE:
//    · Appointment  — "Mrs Shah is booked with Dr Rao at 10:20 on Tuesday".
//    · QueueEntry   — where she is in today's physical queue (step 7).
//    · PatientRecord — the legacy visit + prescription blob, still the live
//      store for the register → prescribe → confirm flow.
//
//    They are separate because their lifetimes differ. A booking survives being
//    skipped in the queue; a queue entry is meaningless tomorrow; and a
//    prescription must stay readable long after both.
//
//  THE LEGACY FLOW IS UNTOUCHED:
//    `clinics/{id}/records` keeps its shape and its screens. Appointments are a
//    NEW node alongside it. A clinic that never opens the appointment book
//    behaves exactly as it does today.
//
//  THE STATUS MACHINE:
//    Transitions are declared in one place ([AppointmentStatusX.canTransitionTo])
//    rather than being re-checked at each call site, because the interesting
//    property is not "can I do this here" but "is the set of legal moves
//    closed" — which is only inspectable if it is written down once.
// ─────────────────────────────────────────────────────────────────────────────

import '../../core/utils/date_x.dart';
import 'queue_state.dart';

/// The ten states a booking can be in.
///
/// `requested` and `waitlisted` exist for the patient-portal work in Phase 2,
/// where a booking arrives from outside the clinic and must be confirmed by a
/// human before it occupies a slot. They are reachable today only through the
/// repository, so no current screen has to know about them.
enum AppointmentStatus {
  /// Asked for by the patient, not yet accepted by the clinic.
  requested,

  /// Accepted and holding a slot.
  scheduled,

  /// The clinic re-confirmed with the patient (the reminder was acknowledged).
  confirmed,

  /// Patient is physically at reception. This is what puts them in the queue.
  checkedIn,

  /// With the doctor now.
  inConsultation,

  /// Consultation finished.
  completed,

  /// Called off before it happened.
  cancelled,

  /// The slot passed with the patient checked in but never seen — or never
  /// arrived at all.
  noShow,

  /// Superseded by a new booking. The replacement's id is on
  /// [Appointment.rescheduledToId], so the trail is followable.
  rescheduled,

  /// The clinic is full for that doctor and the patient agreed to wait for a
  /// cancellation.
  waitlisted,
}

extension AppointmentStatusX on AppointmentStatus {
  String get wireValue => name;

  String get label {
    switch (this) {
      case AppointmentStatus.requested:
        return 'Requested';
      case AppointmentStatus.scheduled:
        return 'Scheduled';
      case AppointmentStatus.confirmed:
        return 'Confirmed';
      case AppointmentStatus.checkedIn:
        return 'Checked In';
      case AppointmentStatus.inConsultation:
        return 'In Consultation';
      case AppointmentStatus.completed:
        return 'Completed';
      case AppointmentStatus.cancelled:
        return 'Cancelled';
      case AppointmentStatus.noShow:
        return 'No Show';
      case AppointmentStatus.rescheduled:
        return 'Rescheduled';
      case AppointmentStatus.waitlisted:
        return 'Waitlisted';
    }
  }

  /// Nothing further can happen to the booking.
  ///
  /// Used to keep terminal appointments out of "today's work" counts and to
  /// refuse edits that would resurrect a closed booking.
  bool get isTerminal {
    switch (this) {
      case AppointmentStatus.completed:
      case AppointmentStatus.cancelled:
      case AppointmentStatus.noShow:
      case AppointmentStatus.rescheduled:
        return true;
      case AppointmentStatus.requested:
      case AppointmentStatus.scheduled:
      case AppointmentStatus.confirmed:
      case AppointmentStatus.checkedIn:
      case AppointmentStatus.inConsultation:
      case AppointmentStatus.waitlisted:
        return false;
    }
  }

  /// The booking still expects the patient to turn up, so it belongs on the
  /// day's working list and counts against a doctor's slot capacity.
  bool get isActive => !isTerminal;

  /// The patient is in the building and part of today's physical flow.
  bool get occupiesQueue =>
      this == AppointmentStatus.checkedIn ||
      this == AppointmentStatus.inConsultation;

  /// This booking has consumed, or still expects to consume, the doctor's time —
  /// so its slot must not be offered to anyone else.
  ///
  /// WHY THIS IS NOT `isActive`:
  ///   They answer different questions and disagree on two states.
  ///
  ///   · `completed` is terminal but **does** hold its slot. A patient was
  ///     genuinely seen in that time; offering it again puts a second patient
  ///     into a slot the doctor has already spent, and leaves the day book
  ///     reading like a double-booking.
  ///   · `waitlisted` is active but does **not** hold one. That status means the
  ///     clinic was full and the patient agreed to wait for a cancellation —
  ///     they are a backup, not a holder. Letting them block the slot they are
  ///     queued for is self-defeating: when the real booking cancels and frees
  ///     the slot, the waitlist entry would keep it unbookable.
  ///
  ///   `cancelled`, `noShow` and `rescheduled` release their slot, which is the
  ///   whole reason those rows are kept rather than deleted: the time becomes
  ///   bookable again while the history stays intact.
  bool get occupiesSlot {
    switch (this) {
      case AppointmentStatus.requested:
      case AppointmentStatus.scheduled:
      case AppointmentStatus.confirmed:
      case AppointmentStatus.checkedIn:
      case AppointmentStatus.inConsultation:
      case AppointmentStatus.completed:
        return true;
      case AppointmentStatus.waitlisted:
      case AppointmentStatus.cancelled:
      case AppointmentStatus.noShow:
      case AppointmentStatus.rescheduled:
        return false;
    }
  }

  /// Legal next states.
  ///
  /// WHY A WHITELIST AND NOT A BLACKLIST: the states that must never be
  /// reachable are the ones that lose data — `completed` → `scheduled` would
  /// hide a consultation that happened, and `cancelled` → `checkedIn` would
  /// admit a patient the clinic told not to come. Enumerating what IS allowed
  /// makes those absences visible in review.
  Set<AppointmentStatus> get allowedNext {
    switch (this) {
      case AppointmentStatus.requested:
        return const {
          AppointmentStatus.scheduled,
          AppointmentStatus.waitlisted,
          AppointmentStatus.cancelled,
          AppointmentStatus.rescheduled,
        };
      case AppointmentStatus.waitlisted:
        return const {
          AppointmentStatus.scheduled,
          AppointmentStatus.cancelled,
          AppointmentStatus.rescheduled,
        };
      case AppointmentStatus.scheduled:
        return const {
          AppointmentStatus.confirmed,
          AppointmentStatus.checkedIn,
          AppointmentStatus.cancelled,
          AppointmentStatus.noShow,
          AppointmentStatus.rescheduled,
        };
      case AppointmentStatus.confirmed:
        return const {
          AppointmentStatus.checkedIn,
          AppointmentStatus.cancelled,
          AppointmentStatus.noShow,
          AppointmentStatus.rescheduled,
        };
      case AppointmentStatus.checkedIn:
        // No `cancelled` from here: a patient who is present and then leaves is
        // a no-show, and recording it as a cancellation would flatter the
        // clinic's own statistics.
        return const {
          AppointmentStatus.inConsultation,
          AppointmentStatus.noShow,
          AppointmentStatus.rescheduled,
        };
      case AppointmentStatus.inConsultation:
        // `checkedIn` is reachable again because a doctor who starts the wrong
        // patient must be able to put them back without inventing a completed
        // consultation.
        return const {
          AppointmentStatus.completed,
          AppointmentStatus.checkedIn,
        };
      case AppointmentStatus.completed:
      case AppointmentStatus.cancelled:
      case AppointmentStatus.noShow:
      case AppointmentStatus.rescheduled:
        return const {};
    }
  }

  bool canTransitionTo(AppointmentStatus next) =>
      next == this || allowedNext.contains(next);
}

/// Where the booking came from. Kept because a clinic's no-show rate is only
/// interpretable if self-booked and desk-booked appointments can be told apart.
enum AppointmentSource { reception, doctor, patientPortal, importedLegacy }

extension AppointmentSourceX on AppointmentSource {
  String get wireValue => name;

  String get label {
    switch (this) {
      case AppointmentSource.reception:
        return 'Front desk';
      case AppointmentSource.doctor:
        return 'Doctor';
      case AppointmentSource.patientPortal:
        return 'Patient portal';
      case AppointmentSource.importedLegacy:
        return 'Walk-in record';
    }
  }
}

class Appointment {
  const Appointment({
    required this.id,
    required this.clinicId,
    required this.patientId,
    required this.patientName,
    required this.patientPhone,
    required this.doctorId,
    required this.doctorName,
    required this.scheduledAt,
    required this.createdAt,
    required this.status,
    this.durationMinutes = defaultDurationMinutes,
    this.patientAge,
    this.caseDescription = '',
    this.caseType = '',
    this.appointmentNumber = '',
    this.tokenSequence,
    this.queue,
    this.notes = '',
    this.cancelledReason = '',
    this.source = AppointmentSource.reception,
    this.createdByUserId = '',
    this.updatedAt,
    this.checkedInAt,
    this.consultationStartedAt,
    this.consultationEndedAt,
    this.rescheduledFromId,
    this.rescheduledToId,
    this.recordId,
  });

  /// Used when neither the doctor's configured consultation length nor a
  /// caller-supplied duration is available.
  static const int defaultDurationMinutes = 10;

  final String id;
  final String clinicId;

  /// Stable per-patient key, shared with the legacy records' `patientId` scheme
  /// so a patient's walk-in history and their bookings line up.
  final String patientId;
  final String patientName;
  final String patientPhone;

  /// Denormalised onto the booking on purpose. The alternative is a join on
  /// every list render, and RTDB has no joins — one slow appointment list would
  /// become N doctor reads. The cost is that renaming a doctor does not rewrite
  /// history, which is the correct behaviour anyway: the booking records who
  /// was scheduled at the time.
  final String doctorId;
  final String doctorName;

  final DateTime scheduledAt;
  final int durationMinutes;

  final DateTime createdAt;
  final AppointmentStatus status;

  final int? patientAge;
  final String caseDescription;
  final String caseType;

  /// Human-facing token, e.g. `20260908-014`, allocated by [TokenRepository]
  /// when the patient checks in — not at booking time, because a token is a
  /// position in today's physical queue and a booking may be weeks away.
  final String appointmentNumber;
  final int? tokenSequence;

  /// Live queue state, when the appointment is part of today's flow.
  final QueueState? queue;

  final String notes;
  final String cancelledReason;

  final AppointmentSource source;

  /// Who booked it. `legacy:doctor` / `legacy:receptionist` for a shared-PIN
  /// device — see `Session.signInWithDeviceRole`.
  final String createdByUserId;

  final DateTime? updatedAt;
  final DateTime? checkedInAt;
  final DateTime? consultationStartedAt;
  final DateTime? consultationEndedAt;

  /// Set on the replacement and on the superseded booking respectively, so a
  /// reschedule chain can be walked in either direction.
  final String? rescheduledFromId;
  final String? rescheduledToId;

  /// Links to `records/{recordId}` once the consultation produces one, which is
  /// what keeps the new book and the legacy prescription store in step.
  final String? recordId;

  Duration get duration => Duration(minutes: durationMinutes);

  DateTime get scheduledEnd => scheduledAt.add(duration);

  /// The day bucket this booking belongs to: `20260908`.
  String get dateKey => dateKeyOf(scheduledAt);

  bool get isToday => isSameDay(scheduledAt, DateTime.now());

  /// Measured length of the consultation, once it has both ends.
  ///
  /// This is the raw material for the step-9 waiting-time estimate, which is
  /// why it is recorded on the booking rather than derived from queue events
  /// that get cleaned up.
  Duration? get consultationDuration {
    final start = consultationStartedAt;
    final end = consultationEndedAt;
    if (start == null || end == null) return null;
    final delta = end.difference(start);
    // A negative or absurd span means the clocks disagreed, not that the
    // consultation took -3 minutes. Discarded rather than fed to the estimator.
    if (delta.isNegative || delta > const Duration(hours: 8)) return null;
    return delta;
  }

  /// Still expected, and its slot has already passed.
  bool get isOverdue =>
      status.isActive &&
      !status.occupiesQueue &&
      scheduledEnd.isBefore(DateTime.now());

  String get timeLabel => formatTimeOfDay(scheduledAt);
  String get dateLabel => formatDate(scheduledAt);
  String get dateTimeLabel => formatDateTime(scheduledAt);

  Appointment copyWith({
    String? patientName,
    String? patientPhone,
    int? patientAge,
    String? doctorId,
    String? doctorName,
    DateTime? scheduledAt,
    int? durationMinutes,
    AppointmentStatus? status,
    String? caseDescription,
    String? caseType,
    String? appointmentNumber,
    int? tokenSequence,
    QueueState? queue,
    String? notes,
    String? cancelledReason,
    DateTime? updatedAt,
    DateTime? checkedInAt,
    DateTime? consultationStartedAt,
    DateTime? consultationEndedAt,
    String? rescheduledFromId,
    String? rescheduledToId,
    String? recordId,
  }) {
    return Appointment(
      id: id,
      clinicId: clinicId,
      patientId: patientId,
      patientName: patientName ?? this.patientName,
      patientPhone: patientPhone ?? this.patientPhone,
      patientAge: patientAge ?? this.patientAge,
      doctorId: doctorId ?? this.doctorId,
      doctorName: doctorName ?? this.doctorName,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      createdAt: createdAt,
      status: status ?? this.status,
      caseDescription: caseDescription ?? this.caseDescription,
      caseType: caseType ?? this.caseType,
      appointmentNumber: appointmentNumber ?? this.appointmentNumber,
      tokenSequence: tokenSequence ?? this.tokenSequence,
      queue: queue ?? this.queue,
      notes: notes ?? this.notes,
      cancelledReason: cancelledReason ?? this.cancelledReason,
      source: source,
      createdByUserId: createdByUserId,
      updatedAt: updatedAt ?? this.updatedAt,
      checkedInAt: checkedInAt ?? this.checkedInAt,
      consultationStartedAt:
          consultationStartedAt ?? this.consultationStartedAt,
      consultationEndedAt: consultationEndedAt ?? this.consultationEndedAt,
      rescheduledFromId: rescheduledFromId ?? this.rescheduledFromId,
      rescheduledToId: rescheduledToId ?? this.rescheduledToId,
      recordId: recordId ?? this.recordId,
    );
  }

  Map<String, dynamic> toJson() => {
    'patientId': patientId,
    'patientName': patientName,
    'patientPhone': patientPhone,
    'patientAge': patientAge,
    'doctorId': doctorId,
    'doctorName': doctorName,
    // Epoch millis, not ISO strings: RTDB can only range-query on an ordered
    // scalar, and `orderByChild('scheduledAt').startAt(...)` is how the day and
    // upcoming views avoid downloading the whole book.
    'scheduledAt': scheduledAt.millisecondsSinceEpoch,
    'durationMinutes': durationMinutes,
    'dateKey': dateKey,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'status': status.wireValue,
    'caseDescription': caseDescription,
    'caseType': caseType,
    'appointmentNumber': appointmentNumber,
    'tokenSequence': tokenSequence,
    'queue': queue?.name,
    'notes': notes,
    'cancelledReason': cancelledReason,
    'source': source.wireValue,
    'createdByUserId': createdByUserId,
    'updatedAt': updatedAt?.millisecondsSinceEpoch,
    'checkedInAt': checkedInAt?.millisecondsSinceEpoch,
    'consultationStartedAt': consultationStartedAt?.millisecondsSinceEpoch,
    'consultationEndedAt': consultationEndedAt?.millisecondsSinceEpoch,
    'rescheduledFromId': rescheduledFromId,
    'rescheduledToId': rescheduledToId,
    'recordId': recordId,
  };

  /// What a patient following a tracking link may see.
  ///
  /// No name, no phone number, no case description, no notes. A tracking link
  /// is readable by anyone who has it, so this carries only the facts needed to
  /// answer "is it nearly my turn" — see security finding S8.
  Map<String, dynamic> toPublicJson() => {
    'appointmentNumber': appointmentNumber,
    'doctorName': doctorName,
    'scheduledAt': scheduledAt.millisecondsSinceEpoch,
    'status': status.wireValue,
    'queue': queue?.name,
  };

  factory Appointment.fromJson(
    Map<String, dynamic> json, {
    required String id,
    required String clinicId,
  }) {
    final created = parseFlexibleDate(json['createdAt']);
    return Appointment(
      id: id,
      clinicId: clinicId,
      patientId: json['patientId'] as String? ?? '',
      patientName: json['patientName'] as String? ?? '',
      patientPhone: json['patientPhone'] as String? ?? '',
      patientAge: (json['patientAge'] as num?)?.toInt(),
      doctorId: json['doctorId'] as String? ?? '',
      doctorName: json['doctorName'] as String? ?? '',
      // Falls back to `createdAt` rather than to now: a booking with a corrupt
      // slot time should sort where it was made, not jump to the top of today.
      scheduledAt: parseFlexibleDate(json['scheduledAt'], fallback: created),
      durationMinutes:
          (json['durationMinutes'] as num?)?.toInt() ?? defaultDurationMinutes,
      createdAt: created,
      status: parseStatus(json['status'] as String?),
      caseDescription: json['caseDescription'] as String? ?? '',
      caseType: json['caseType'] as String? ?? '',
      appointmentNumber: json['appointmentNumber'] as String? ?? '',
      tokenSequence: (json['tokenSequence'] as num?)?.toInt(),
      queue: parseQueueState(json['queue'] as String?),
      notes: json['notes'] as String? ?? '',
      cancelledReason: json['cancelledReason'] as String? ?? '',
      source: parseSource(json['source'] as String?),
      createdByUserId: json['createdByUserId'] as String? ?? '',
      updatedAt: _optionalDate(json['updatedAt']),
      checkedInAt: _optionalDate(json['checkedInAt']),
      consultationStartedAt: _optionalDate(json['consultationStartedAt']),
      consultationEndedAt: _optionalDate(json['consultationEndedAt']),
      rescheduledFromId: _optionalString(json['rescheduledFromId']),
      rescheduledToId: _optionalString(json['rescheduledToId']),
      recordId: _optionalString(json['recordId']),
    );
  }

  static DateTime? _optionalDate(dynamic v) =>
      v == null ? null : parseFlexibleDate(v);

  static String? _optionalString(dynamic v) {
    final s = v as String?;
    return (s == null || s.isEmpty) ? null : s;
  }

  /// Unknown values become `scheduled`, not an exception.
  ///
  /// A status written by a newer client version must never make the appointment
  /// list throw on an older one; showing the booking as still expected is the
  /// safe direction to be wrong in, because it keeps the patient visible.
  static AppointmentStatus parseStatus(String? value) {
    for (final s in AppointmentStatus.values) {
      if (s.wireValue == value) return s;
    }
    return AppointmentStatus.scheduled;
  }

  static AppointmentSource parseSource(String? value) {
    for (final s in AppointmentSource.values) {
      if (s.wireValue == value) return s;
    }
    return AppointmentSource.reception;
  }

  static QueueState? parseQueueState(String? value) {
    for (final s in QueueState.values) {
      if (s.name == value) return s;
    }
    return null;
  }
}
