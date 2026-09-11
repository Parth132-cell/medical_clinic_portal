// lib/data/models/doctor.dart
// ─────────────────────────────────────────────────────────────────────────────
//  A doctor practising at a clinic.
//
//  WHY THIS EXISTS NOW:
//    The shipped app has exactly one implicit doctor — the device with the
//    doctor PIN. Everything downstream in Phase 1 needs a real identity:
//      · tokens reset per doctor per day        (step 6)
//      · the queue is per doctor                (steps 7–8)
//      · the waiting-time estimate averages a  (step 9)
//        specific doctor's consultations
//      · a prescription must print the         (step 15)
//        prescriber's qualification and
//        medical-council registration number
//
//  MIGRATION:
//    Clinics that have been running single-doctor keep working: the token and
//    queue repositories fall back to `TokenRepository.generalDoctorId` when no
//    doctorId is supplied, so nothing breaks before a clinic adds its doctors.
//
//  RELATIONSHIP TO ClinicUser:
//    A `Doctor` is the professional profile; a `ClinicUser` is the login. They
//    are separate because a clinic may list a visiting consultant who never
//    signs in, and because deactivating a login must not erase the prescriber
//    details printed on prescriptions already issued.
// ─────────────────────────────────────────────────────────────────────────────

import 'working_hours.dart';

class Doctor {
  const Doctor({
    required this.id,
    required this.clinicId,
    required this.name,
    this.userId,
    this.qualification = '',
    this.registrationNumber = '',
    this.specialization = '',
    this.phone = '',
    this.email = '',
    this.roomNumber = '',
    this.signatureUrl = '',
    this.photoUrl = '',
    this.consultationMinutes = defaultConsultationMinutes,
    this.workingHours = WorkingHours.empty,
    this.active = true,
    this.createdAt,
  });

  /// Fallback slot length before a clinic has configured one, and before the
  /// estimator has enough completed consultations to average. Documented in the
  /// ETA fallback chain (step 9) so a new clinic still gets a sensible number.
  static const int defaultConsultationMinutes = 10;

  final String id;
  final String clinicId;
  final String name;

  /// The login this doctor uses, when they have one. Null for a consultant who
  /// is listed but never signs in.
  final String? userId;

  /// Printed under the doctor's name on a prescription, e.g. `MBBS, MD`.
  final String qualification;

  /// Medical-council registration number. Legally required on a prescription in
  /// most jurisdictions this product targets, which is why prescribing warns
  /// when it is blank rather than silently printing nothing.
  final String registrationNumber;

  final String specialization;
  final String phone;
  final String email;
  final String roomNumber;

  /// Storage URL of the scanned signature placed on the prescription PDF.
  final String signatureUrl;
  final String photoUrl;

  /// The clinic's own expectation for this doctor, used for booking slot length
  /// and as the ETA seed. Once real consultations accumulate, the measured
  /// rolling average takes precedence (step 9).
  final int consultationMinutes;

  final WorkingHours workingHours;

  /// Deactivating hides a doctor from new bookings without touching the
  /// history, the prescriptions they issued, or their queue records.
  final bool active;

  final DateTime? createdAt;

  Duration get consultationDuration => Duration(minutes: consultationMinutes);

  /// `Dr. Anita Shah` — added once here so the PDF, the queue card and the
  /// tracking page cannot disagree about the honorific.
  String get displayName {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '';
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('dr.') || lower.startsWith('dr ')) return trimmed;
    return 'Dr. $trimmed';
  }

  /// `Dr. Anita Shah, MBBS, MD` for the prescription header.
  String get nameWithQualification => qualification.trim().isEmpty
      ? displayName
      : '$displayName, ${qualification.trim()}';

  /// A prescription is not legally complete without the prescriber's
  /// registration number. Surfaced as a warning at prescribe time, not a block:
  /// refusing to save a consultation the doctor has already given would lose
  /// clinical data over a settings field.
  bool get canPrescribeCleanly => registrationNumber.trim().isNotEmpty;

  Doctor copyWith({
    String? name,
    String? userId,
    String? qualification,
    String? registrationNumber,
    String? specialization,
    String? phone,
    String? email,
    String? roomNumber,
    String? signatureUrl,
    String? photoUrl,
    int? consultationMinutes,
    WorkingHours? workingHours,
    bool? active,
  }) {
    return Doctor(
      id: id,
      clinicId: clinicId,
      name: name ?? this.name,
      userId: userId ?? this.userId,
      qualification: qualification ?? this.qualification,
      registrationNumber: registrationNumber ?? this.registrationNumber,
      specialization: specialization ?? this.specialization,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      roomNumber: roomNumber ?? this.roomNumber,
      signatureUrl: signatureUrl ?? this.signatureUrl,
      photoUrl: photoUrl ?? this.photoUrl,
      consultationMinutes: consultationMinutes ?? this.consultationMinutes,
      workingHours: workingHours ?? this.workingHours,
      active: active ?? this.active,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'userId': userId,
    'qualification': qualification,
    'registrationNumber': registrationNumber,
    'specialization': specialization,
    'phone': phone,
    'email': email,
    'roomNumber': roomNumber,
    'signatureUrl': signatureUrl,
    'photoUrl': photoUrl,
    'consultationMinutes': consultationMinutes,
    'workingHours': workingHours.toJson(),
    'active': active,
    'createdAt': (createdAt ?? DateTime.now()).millisecondsSinceEpoch,
  };

  /// What a patient tracking their place in the queue is allowed to see.
  ///
  /// Name and room only. Not the phone number, not the email, not the
  /// registration number — a tracking link is readable by anyone who has it.
  Map<String, dynamic> toPublicJson() => {
    'name': displayName,
    'specialization': specialization,
    'roomNumber': roomNumber,
  };

  factory Doctor.fromJson(
    Map<String, dynamic> json, {
    required String id,
    required String clinicId,
  }) {
    return Doctor(
      id: id,
      clinicId: clinicId,
      name: json['name'] as String? ?? '',
      userId: (json['userId'] as String?)?.isEmpty ?? true
          ? null
          : json['userId'] as String?,
      qualification: json['qualification'] as String? ?? '',
      registrationNumber: json['registrationNumber'] as String? ?? '',
      specialization: json['specialization'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      email: json['email'] as String? ?? '',
      roomNumber: json['roomNumber'] as String? ?? '',
      signatureUrl: json['signatureUrl'] as String? ?? '',
      photoUrl: json['photoUrl'] as String? ?? '',
      consultationMinutes: (json['consultationMinutes'] as num?)?.toInt() ??
          defaultConsultationMinutes,
      workingHours: WorkingHours.fromJson(json['workingHours'] as Map?),
      active: json['active'] as bool? ?? true,
      createdAt: _epoch(json['createdAt']),
    );
  }

  static DateTime? _epoch(dynamic v) {
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    if (v is String) return DateTime.tryParse(v);
    return null;
  }
}
