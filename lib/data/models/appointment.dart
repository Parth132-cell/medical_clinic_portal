// lib/data/models/appointment.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Appointment model — the canonical booking, distinct from the visit record
//  and from the queue entry.
//
//  The shipped app stores a patient's visit inside `records/{recordId}`. This
//  model is the Phase-1 evolution: a booking has a patient, a doctor, a
//  scheduled slot and a status, and each appointment also owns a QueueEntry
//  (see queue_state.dart) for the live flow.
// ─────────────────────────────────────────────────────────────────────────────

import 'queue_state.dart';

enum AppointmentStatus {
  scheduled, // booked, awaiting arrival
  checkedIn, // patient present at reception
  inConsultation, // with the doctor now
  completed, // done — prescription issued
  cancelled, // patient or clinic called it off
  noShow, // patient never turned up
}

extension AppointmentStatusX on AppointmentStatus {
  String get wireValue => name;
  String get label {
    switch (this) {
      case AppointmentStatus.scheduled:
        return 'Scheduled';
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
    }
  }
}

class Appointment {
  Appointment({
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
    this.caseDescription = '',
    this.appointmentNumber = '',
    this.queue,
    this.notes = '',
    this.cancelledReason = '',
  });

  final String id;
  final String clinicId;
  final String patientId;
  final String patientName;
  final String patientPhone;
  final String doctorId;
  final String doctorName;
  final DateTime scheduledAt;
  final DateTime createdAt;
  final AppointmentStatus status;
  final String caseDescription;

  /// Human-facing token, e.g. `20260908-014`. Kept for continuity with the
  /// existing appointmentNumber in the legacy records; new bookings get one
  /// from the transactional token registry.
  final String appointmentNumber;

  /// Live queue state, when the appointment is part of the flow.
  final QueueState? queue;

  final String notes;
  final String cancelledReason;

  Appointment copyWith({
    DateTime? scheduledAt,
    AppointmentStatus? status,
    String? caseDescription,
    String? appointmentNumber,
    QueueState? queue,
    String? notes,
    String? cancelledReason,
  }) {
    return Appointment(
      id: id,
      clinicId: clinicId,
      patientId: patientId,
      patientName: patientName,
      patientPhone: patientPhone,
      doctorId: doctorId,
      doctorName: doctorName,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      createdAt: createdAt,
      status: status ?? this.status,
      caseDescription: caseDescription ?? this.caseDescription,
      appointmentNumber: appointmentNumber ?? this.appointmentNumber,
      queue: queue ?? this.queue,
      notes: notes ?? this.notes,
      cancelledReason: cancelledReason ?? this.cancelledReason,
    );
  }

  Map<String, dynamic> toJson() => {
    'clinicId': clinicId,
    'patientId': patientId,
    'patientName': patientName,
    'patientPhone': patientPhone,
    'doctorId': doctorId,
    'doctorName': doctorName,
    'scheduledAt': scheduledAt.millisecondsSinceEpoch,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'status': status.wireValue,
    'caseDescription': caseDescription,
    'appointmentNumber': appointmentNumber,
    'queue': queue?.name,
    'notes': notes,
    'cancelledReason': cancelledReason,
  };

  factory Appointment.fromJson(
    Map<String, dynamic> json, {
    required String id,
    required String clinicId,
  }) {
    return Appointment(
      id: id,
      clinicId: clinicId,
      patientId: json['patientId'] as String? ?? '',
      patientName: json['patientName'] as String? ?? '',
      patientPhone: json['patientPhone'] as String? ?? '',
      doctorId: json['doctorId'] as String? ?? '',
      doctorName: json['doctorName'] as String? ?? '',
      scheduledAt: _epoch(json['scheduledAt']),
      createdAt: _epoch(json['createdAt']),
      status: _status(json['status'] as String?),
      caseDescription: json['caseDescription'] as String? ?? '',
      appointmentNumber: json['appointmentNumber'] as String? ?? '',
      queue: _queue(json['queue'] as String?),
      notes: json['notes'] as String? ?? '',
      cancelledReason: json['cancelledReason'] as String? ?? '',
    );
  }

  static DateTime _epoch(dynamic v) {
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    return DateTime.tryParse(v?.toString() ?? '') ?? DateTime.now();
  }

  static AppointmentStatus _status(String? value) {
    switch (value) {
      case 'scheduled':
        return AppointmentStatus.scheduled;
      case 'checkedIn':
        return AppointmentStatus.checkedIn;
      case 'inConsultation':
        return AppointmentStatus.inConsultation;
      case 'completed':
        return AppointmentStatus.completed;
      case 'cancelled':
        return AppointmentStatus.cancelled;
      case 'noShow':
        return AppointmentStatus.noShow;
      default:
        return AppointmentStatus.scheduled;
    }
  }

  static QueueState? _queue(String? value) {
    switch (value) {
      case 'waiting':
        return QueueState.waiting;
      case 'notified':
        return QueueState.notified;
      case 'ready':
        return QueueState.ready;
      case 'inConsultation':
        return QueueState.inConsultation;
      case 'completed':
        return QueueState.completed;
      case 'skipped':
        return QueueState.skipped;
      case 'noShow':
        return QueueState.noShow;
      default:
        return null;
    }
  }
}
