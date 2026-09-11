// lib/services/models.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Single source of truth for every data model.
//
//  HISTORY:
//    Originally there were two divergent definitions of these models — one
//    here, one inside clinic_controller.dart. They disagreed on:
//      • RecordStatus: `{ registered, confirmed }` here vs `{ pending,
//        confirmed }` in the controller.
//      • Prescription timestamp: `confirmedAt` here vs `createdAt` in the
//        controller.
//      • PatientRecord.fromJson: `id` read from the map here vs injected as a
//        `{required String id}` named parameter in the controller.
//    main.dart worked around this with a `hide` clause.
//
//  The controller now does `export 'models.dart'`, so the authoritative
//  definitions live here and there is exactly ONE set. The enum/field choices
//  below follow the controller (which is what the app actually ships):
//      • RecordStatus keeps `{ pending, confirmed }` — these are the raw
//        strings already persisted in Firebase, so existing rows keep parsing.
//      • Prescription keeps `createdAt` — that is what live code writes.
//    Backward compatibility is preserved for any older row:
//      • `status: 'registered'` → pending
//      • `prescription.confirmedAt` → createdAt
// ─────────────────────────────────────────────────────────────────────────────

import '../core/utils/date_x.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ENUMS
// ─────────────────────────────────────────────────────────────────────────────

enum RecordStatus { pending, confirmed }

enum FollowUpStatus { none, upcoming, today, overdue }

// ─────────────────────────────────────────────────────────────────────────────
// PATIENT RECORD
// ─────────────────────────────────────────────────────────────────────────────

class PatientRecord {
  PatientRecord({
    required this.id,
    required this.patientId,
    required this.appointmentNumber,
    required this.createdAt,
    required this.patientName,
    required this.age,
    required this.address,
    required this.phoneNumber,
    required this.caseDescription,
    required this.caseType,
    required this.status,
    this.prescription,
    this.pdfBase64,
    this.followUpDate,
    this.isFollowUp = false,
    this.reminderSent = false,
  });

  final String id;
  final String patientId;
  final String appointmentNumber;
  final DateTime createdAt;
  final String patientName;
  final int age;
  final String address;
  final String phoneNumber;
  final String caseDescription;
  final String caseType;
  final RecordStatus status;
  final Prescription? prescription;
  final String? pdfBase64;
  final DateTime? followUpDate;
  final bool isFollowUp;
  final bool reminderSent;

  // ── Computed properties ───────────────────────────────────────────────────

  String get statusLabel =>
      status == RecordStatus.confirmed ? 'Confirmed' : 'Pending';

  String get formattedCreatedAt => formatDateTime(createdAt);

  String? get formattedFollowUpDate =>
      followUpDate != null ? formatDate(followUpDate!) : null;

  FollowUpStatus get followUpStatus {
    if (followUpDate == null) return FollowUpStatus.none;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime(
      followUpDate!.year,
      followUpDate!.month,
      followUpDate!.day,
    );
    if (due.isBefore(today)) return FollowUpStatus.overdue;
    if (due.isAtSameMomentAs(today)) return FollowUpStatus.today;
    return FollowUpStatus.upcoming;
  }

  // ── Serialisation ─────────────────────────────────────────────────────────

  Map<String, dynamic> toJson() => {
    'patientId': patientId,
    'patientName': patientName,
    'age': age,
    'address': address,
    'phoneNumber': phoneNumber,
    'caseDescription': caseDescription,
    'caseType': caseType,
    'status': status.name,
    'createdAt': createdAt.toIso8601String(),
    'appointmentNumber': appointmentNumber,
    'reminderSent': reminderSent,
    if (prescription != null) 'prescription': prescription!.toJson(),
    if (pdfBase64 != null) 'pdfBase64': pdfBase64,
    if (followUpDate != null) 'followUpDate': followUpDate!.toIso8601String(),
    'isFollowUp': isFollowUp,
  };

  /// The controller injects the Firebase push key as `id` (it lives in the
  /// path, not the payload), hence the required named parameter.
  factory PatientRecord.fromJson(
    Map<String, dynamic> json, {
    required String id,
  }) {
    return PatientRecord(
      id: id,
      patientId: json['patientId'] as String? ?? '',
      patientName: json['patientName'] as String? ?? '',
      age: (json['age'] as num?)?.toInt() ?? 0,
      address: json['address'] as String? ?? '',
      phoneNumber: json['phoneNumber'] as String? ?? '',
      caseDescription: json['caseDescription'] as String? ?? '',
      caseType: json['caseType'] as String? ?? 'New Case',
      status: _parseStatus(json['status'] as String?),
      createdAt: parseFlexibleDate(json['createdAt']),
      appointmentNumber: json['appointmentNumber'] as String? ?? '',
      prescription: json['prescription'] == null
          ? null
          : Prescription.fromJson(
              Map<String, dynamic>.from(json['prescription'] as Map),
            ),
      pdfBase64: json['pdfBase64'] as String?,
      followUpDate: json['followUpDate'] == null
          ? null
          : parseFlexibleDate(json['followUpDate']),
      isFollowUp: json['isFollowUp'] as bool? ?? false,
      reminderSent: json['reminderSent'] as bool? ?? false,
    );
  }

  PatientRecord copyWith({
    RecordStatus? status,
    Prescription? prescription,
    String? pdfBase64,
    DateTime? followUpDate,
    bool? isFollowUp,
    bool? reminderSent,
    bool clearFollowUp = false,
  }) {
    return PatientRecord(
      id: id,
      patientId: patientId,
      appointmentNumber: appointmentNumber,
      createdAt: createdAt,
      patientName: patientName,
      age: age,
      address: address,
      phoneNumber: phoneNumber,
      caseDescription: caseDescription,
      caseType: caseType,
      status: status ?? this.status,
      prescription: prescription ?? this.prescription,
      pdfBase64: pdfBase64 ?? this.pdfBase64,
      followUpDate: clearFollowUp ? null : (followUpDate ?? this.followUpDate),
      isFollowUp: isFollowUp ?? this.isFollowUp,
      reminderSent: reminderSent ?? this.reminderSent,
    );
  }

  static RecordStatus _parseStatus(String? value) {
    switch (value) {
      case 'confirmed':
        return RecordStatus.confirmed;
      case 'pending':
      case 'registered': // backwards compat with older writes
      default:
        return RecordStatus.pending;
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PRESCRIPTION
// ─────────────────────────────────────────────────────────────────────────────

class Prescription {
  Prescription({
    required this.doctorNotes,
    required this.medicines,
    required this.consultationFee,
    required this.createdAt,
  });

  final String doctorNotes;
  final List<PrescriptionMedicine> medicines;
  final double consultationFee;

  /// Live code writes `createdAt`; keep that so new rows round-trip cleanly.
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'doctorNotes': doctorNotes,
    'medicines': medicines.map((m) => m.toJson()).toList(),
    'consultationFee': consultationFee,
    'createdAt': createdAt.toIso8601String(),
  };

  factory Prescription.fromJson(Map<String, dynamic> json) {
    return Prescription(
      doctorNotes: json['doctorNotes'] as String? ?? '',
      medicines: (json['medicines'] as List<dynamic>? ?? [])
          .map(
            (m) => PrescriptionMedicine.fromJson(
              Map<String, dynamic>.from(m as Map),
            ),
          )
          .toList(),
      consultationFee: (json['consultationFee'] as num?)?.toDouble() ?? 0,
      // Accept the older 'confirmedAt' key if it exists.
      createdAt: parseFlexibleDate(json['createdAt'] ?? json['confirmedAt']),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PRESCRIPTION MEDICINE
// ─────────────────────────────────────────────────────────────────────────────

class PrescriptionMedicine {
  PrescriptionMedicine({required this.name, required this.dosage});

  final String name;
  final String dosage;

  Map<String, dynamic> toJson() => {'name': name, 'dosage': dosage};

  factory PrescriptionMedicine.fromJson(Map<String, dynamic> json) =>
      PrescriptionMedicine(
        name: json['name'] as String? ?? '',
        dosage: json['dosage'] as String? ?? '',
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// PATIENT HISTORY
// ─────────────────────────────────────────────────────────────────────────────

class PatientHistory {
  PatientHistory({
    required this.phoneNumber,
    required this.patientName,
    required this.visits,
  });

  final String phoneNumber;
  final String patientName;

  /// Sorted newest-first by the controller before it is constructed.
  final List<PatientRecord> visits;

  int get visitCount => visits.length;
  bool get isReturning => visits.length > 1;

  double get totalFeePaid =>
      visits.fold(0, (sum, v) => sum + (v.prescription?.consultationFee ?? 0));

  PatientRecord? get lastVisit => visits.isNotEmpty ? visits.first : null;
}

// ─────────────────────────────────────────────────────────────────────────────
// DASHBOARD STATS
// ─────────────────────────────────────────────────────────────────────────────

class DashboardStats {
  DashboardStats({
    required this.totalToday,
    required this.followUpsToday,
    required this.pendingCases,
    required this.completedCases,
    required this.totalRevenue,
    required this.totalPrescriptions,
  });

  final int totalToday;
  final int followUpsToday;
  final int pendingCases;
  final int completedCases;
  final double totalRevenue;
  final int totalPrescriptions;
}
