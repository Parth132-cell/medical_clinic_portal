// lib/services/models.dart
//
// All models are IDENTICAL to your existing main.dart models.
// Zero changes — just moved to a separate file for cleanliness.

// ─────────────────────────────────────────────────────────────────────────────
// ENUMS
// ─────────────────────────────────────────────────────────────────────────────

enum RecordStatus { registered, confirmed }

enum FollowUpStatus { overdue, today, upcoming, none }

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

  String get statusLabel =>
      status == RecordStatus.confirmed ? '✓ Confirmed' : '○ Waiting';

  String get formattedCreatedAt {
    final dt = createdAt;
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day}/${dt.month}/${dt.year} ${dt.hour}:$mm';
  }

  String? get formattedFollowUpDate {
    if (followUpDate == null) return null;
    final dt = followUpDate!;
    return '${dt.day}/${dt.month}/${dt.year}';
  }

  FollowUpStatus get followUpStatus {
    if (followUpDate == null) return FollowUpStatus.none;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final fud = DateTime(
      followUpDate!.year,
      followUpDate!.month,
      followUpDate!.day,
    );
    if (fud.isBefore(today)) return FollowUpStatus.overdue;
    if (fud.isAtSameMomentAs(today)) return FollowUpStatus.today;
    return FollowUpStatus.upcoming;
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

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'patientId': patientId,
      'appointmentNumber': appointmentNumber,
      'createdAt': createdAt.toIso8601String(),
      'patientName': patientName,
      'age': age,
      'address': address,
      'phoneNumber': phoneNumber,
      'caseDescription': caseDescription,
      'caseType': caseType,
      'status': status.name,
      'prescription': prescription?.toJson(),
      'pdfBase64': pdfBase64,
      'followUpDate': followUpDate?.toIso8601String(),
      'isFollowUp': isFollowUp,
      'reminderSent': reminderSent,
    };
  }

  factory PatientRecord.fromJson(Map<String, dynamic> json) {
    return PatientRecord(
      id: json['id'] as String,
      patientId: json['patientId'] as String,
      appointmentNumber: json['appointmentNumber'] as String,
      // Firestore may return Timestamp or String
      createdAt: _parseDateTime(json['createdAt']),
      patientName: json['patientName'] as String,
      age: json['age'] as int,
      address: json['address'] as String,
      phoneNumber: json['phoneNumber'] as String,
      caseDescription: json['caseDescription'] as String,
      caseType: json['caseType'] as String,
      status: RecordStatus.values.byName(json['status'] as String),
      prescription: json['prescription'] == null
          ? null
          : Prescription.fromJson(
              json['prescription'] as Map<String, dynamic>,
            ),
      pdfBase64: json['pdfBase64'] as String?,
      followUpDate: json['followUpDate'] == null
          ? null
          : _parseDateTime(json['followUpDate']),
      isFollowUp: json['isFollowUp'] as bool? ?? false,
      reminderSent: json['reminderSent'] as bool? ?? false,
    );
  }

  /// Handles both Firestore Timestamp objects and ISO string dates.
  static DateTime _parseDateTime(dynamic value) {
    if (value == null) return DateTime.now();
    // Firestore Timestamp
    if (value is DateTime) return value;
    // cloud_firestore Timestamp type
    try {
      // Timestamp has a toDate() method
      return (value as dynamic).toDate() as DateTime;
    } catch (_) {}
    // ISO string fallback
    return DateTime.parse(value.toString());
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
    required this.confirmedAt,
  });

  final String doctorNotes;
  final List<PrescriptionMedicine> medicines;
  final double consultationFee;
  final DateTime confirmedAt;

  Map<String, dynamic> toJson() => {
        'doctorNotes': doctorNotes,
        'medicines': medicines.map((m) => m.toJson()).toList(),
        'consultationFee': consultationFee,
        'confirmedAt': confirmedAt.toIso8601String(),
      };

  factory Prescription.fromJson(Map<String, dynamic> json) {
    return Prescription(
      doctorNotes: json['doctorNotes'] as String,
      medicines: (json['medicines'] as List<dynamic>)
          .map((e) => PrescriptionMedicine.fromJson(e as Map<String, dynamic>))
          .toList(),
      consultationFee: (json['consultationFee'] as num).toDouble(),
      confirmedAt: PatientRecord._parseDateTime(json['confirmedAt']),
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

  factory PrescriptionMedicine.fromJson(Map<String, dynamic> json) {
    return PrescriptionMedicine(
      name: json['name'] as String,
      dosage: json['dosage'] as String,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// DASHBOARD STATS
// ─────────────────────────────────────────────────────────────────────────────

class DashboardStats {
  const DashboardStats({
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
  List<PatientRecord> visits;

  int get visitCount => visits.length;
  bool get isReturning => visits.length > 1;

  double get totalFeePaid => visits
      .where((r) => r.prescription != null)
      .fold(0.0, (sum, r) => sum + r.prescription!.consultationFee);

  PatientRecord? get lastVisit => visits.isNotEmpty ? visits.first : null;
}
