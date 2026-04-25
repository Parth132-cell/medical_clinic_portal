// lib/services/clinic_controller.dart
// ─────────────────────────────────────────────────────────────────────────────
//  ClinicController — Firebase-backed state for one clinic
//
//  All data lives under:  clinics/{clinicId}/records/{recordId}
//  This guarantees complete data isolation between different clinics.
//
//  Usage:
//    final controller = ClinicController(clinicId: 'DRSHAH01')..initialize();
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models.dart';
import '../platform_bridge/firebase_bridge.dart'; // for openPrescription / PDF

// ─────────────────────────────────────────────────────────────────────────────
// MODELS
// ─────────────────────────────────────────────────────────────────────────────

enum RecordStatus { pending, confirmed }

enum FollowUpStatus { none, upcoming, today, overdue }

// ── PatientRecord ─────────────────────────────────────────────────────────────
class PatientRecord {
  PatientRecord({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.age,
    required this.address,
    required this.phoneNumber,
    required this.caseDescription,
    required this.caseType,
    required this.status,
    required this.createdAt,
    required this.appointmentNumber,
    this.prescription,
    this.followUpDate,
    this.reminderSent = false,
  });

  final String id;
  final String patientId;
  final String patientName;
  final int age;
  final String address;
  final String phoneNumber;
  final String caseDescription;
  final String caseType; // 'New Case' | 'Follow-up'
  final RecordStatus status;
  final DateTime createdAt;
  final String appointmentNumber;
  final Prescription? prescription;
  final DateTime? followUpDate;
  final bool reminderSent;

  // ── Computed properties ───────────────────────────────────────────────────

  String get statusLabel =>
      status == RecordStatus.confirmed ? 'Confirmed' : 'Pending';

  String get formattedCreatedAt => _formatDateTime(createdAt);

  String? get formattedFollowUpDate =>
      followUpDate != null ? _formatDate(followUpDate!) : null;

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

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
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
    };
    // Only add non-null optional fields
    if (prescription != null) map['prescription'] = prescription!.toJson();
    if (followUpDate != null)
      map['followUpDate'] = followUpDate!.toIso8601String();
    return map;
  }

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
      status: RecordStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => RecordStatus.pending,
      ),
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      appointmentNumber: json['appointmentNumber'] as String? ?? '',
      prescription: json['prescription'] != null
          ? Prescription.fromJson(
              Map<String, dynamic>.from(json['prescription'] as Map),
            )
          : null,
      followUpDate: json['followUpDate'] != null
          ? DateTime.tryParse(json['followUpDate'] as String)
          : null,
      reminderSent: json['reminderSent'] as bool? ?? false,
    );
  }

  PatientRecord copyWith({
    RecordStatus? status,
    Prescription? prescription,
    DateTime? followUpDate,
    bool? reminderSent,
    bool clearFollowUp = false,
  }) {
    return PatientRecord(
      id: id,
      patientId: patientId,
      patientName: patientName,
      age: age,
      address: address,
      phoneNumber: phoneNumber,
      caseDescription: caseDescription,
      caseType: caseType,
      status: status ?? this.status,
      createdAt: createdAt,
      appointmentNumber: appointmentNumber,
      prescription: prescription ?? this.prescription,
      followUpDate: clearFollowUp ? null : (followUpDate ?? this.followUpDate),
      reminderSent: reminderSent ?? this.reminderSent,
    );
  }
}

// ── Prescription ──────────────────────────────────────────────────────────────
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
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

// ── PrescriptionMedicine ──────────────────────────────────────────────────────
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

// ── PatientHistory ────────────────────────────────────────────────────────────
class PatientHistory {
  PatientHistory({
    required this.phoneNumber,
    required this.patientName,
    required this.visits,
  });

  final String phoneNumber;
  final String patientName;
  final List<PatientRecord> visits; // sorted newest first

  int get visitCount => visits.length;
  bool get isReturning => visits.length > 1;

  double get totalFeePaid =>
      visits.fold(0, (sum, v) => sum + (v.prescription?.consultationFee ?? 0));
}

// ── DashboardStats ────────────────────────────────────────────────────────────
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

// ─────────────────────────────────────────────────────────────────────────────
// CLINIC CONTROLLER
// ─────────────────────────────────────────────────────────────────────────────
class ClinicController extends ChangeNotifier {
  ClinicController({required this.clinicId});

  final String clinicId;

  // ── State ─────────────────────────────────────────────────────────────────
  bool isLoading = true;
  List<PatientRecord> records = [];
  String? _error;
  String? get error => _error;

  // ── Firebase refs ─────────────────────────────────────────────────────────
  // ALL data lives under clinics/{clinicId}/ — never a shared path.
  DatabaseReference get _root =>
      FirebaseDatabase.instance.ref('clinics/$clinicId');

  DatabaseReference get _recordsRef => _root.child('records');

  StreamSubscription<DatabaseEvent>? _recordsSub;

  // ─────────────────────────────────────────────────────────────────────────
  // INITIALISE — start listening to Firebase
  // ─────────────────────────────────────────────────────────────────────────
  void initialize() {
    isLoading = true;
    notifyListeners();

    _recordsSub = _recordsRef.onValue.listen(
      (event) {
        final raw = event.snapshot.value;
        if (raw == null) {
          records = [];
        } else {
          final map = Map<String, dynamic>.from(raw as Map);
          records =
              map.entries.map((e) {
                  return PatientRecord.fromJson(
                    Map<String, dynamic>.from(e.value as Map),
                    id: e.key,
                  );
                }).toList()
                // newest first
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        }
        isLoading = false;
        _error = null;
        notifyListeners();
      },
      onError: (Object err) {
        _error = err.toString();
        isLoading = false;
        notifyListeners();
      },
    );
  }

  @override
  void dispose() {
    _recordsSub?.cancel();
    super.dispose();
  }

  Future<void> registerPatient({
    required String patientName,
    required int age,
    required String address,
    required String phoneNumber,
    required String caseDescription,
    required String caseType,
  }) async {
    try {
      final newRef = _recordsRef.push();
      final now = DateTime.now();
      final namePrefix = patientName.length >= 2
          ? patientName.substring(0, 2).toUpperCase()
          : patientName.toUpperCase().padRight(2, 'X');
      final phoneSuffix = phoneNumber.replaceAll(RegExp(r'\D'), '');
      final phonePart = phoneSuffix.length >= 4
          ? phoneSuffix.substring(phoneSuffix.length - 4)
          : phoneSuffix.padLeft(4, '0');
      final patientId = '$namePrefix$phonePart';

      // Appointment number: YYYYMMDD + sequence (count of today's records + 1)
      final todayStr =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      final todayCount =
          records
              .where(
                (r) =>
                    r.createdAt.year == now.year &&
                    r.createdAt.month == now.month &&
                    r.createdAt.day == now.day,
              )
              .length +
          1;
      final appointmentNumber =
          '$todayStr-${todayCount.toString().padLeft(3, '0')}';
      // ... all existing ID generation logic unchanged ...

      final record = PatientRecord(
        id: newRef.key!,
        patientId: patientId,
        patientName: patientName,
        age: age,
        address: address,
        phoneNumber: phoneNumber,
        caseDescription: caseDescription,
        caseType: caseType,
        status: RecordStatus.pending,
        createdAt: now,
        appointmentNumber: appointmentNumber,
      );

      await newRef.set(record.toJson());
    } catch (e, stack) {
      debugPrint('[ClinicController] registerPatient failed: $e\n$stack');
      rethrow; // so the UI can show the error
    }
  }
  // ─────────────────────────────────────────────────────────────────────────
  // REGISTER PATIENT — receptionist creates a new record

  // ─────────────────────────────────────────────────────────────────────────
  // CONFIRM PRESCRIPTION — doctor fills in prescription and confirms
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> confirmPrescription({
    required String recordId,
    required String doctorNotes,
    required List<PrescriptionMedicine> medicines,
    required double consultationFee,
  }) async {
    final prescription = Prescription(
      doctorNotes: doctorNotes,
      medicines: medicines,
      consultationFee: consultationFee,
      createdAt: DateTime.now(),
    );

    await _recordsRef.child(recordId).update({
      'status': RecordStatus.confirmed.name,
      'prescription': prescription.toJson(),
    });

    // Also generate and store PDF (via platform bridge)
    final record = records.firstWhere((r) => r.id == recordId);
    final updated = record.copyWith(
      status: RecordStatus.confirmed,
      prescription: prescription,
    );
    FirebaseBridge.storePrescriptionPdf(
      clinicId,
      updated,
    ).catchError((e) => debugPrint('[FirebaseBridge] PDF failed: $e'));
  }

  // ─────────────────────────────────────────────────────────────────────────
  // FOLLOW-UP MANAGEMENT
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> setFollowUp({
    required String recordId,
    required DateTime followUpDate,
  }) async {
    await _recordsRef.child(recordId).update({
      'followUpDate': followUpDate.toIso8601String(),
    });
  }

  Future<void> clearFollowUp(String recordId) async {
    await _recordsRef.child(recordId).update({'followUpDate': null});
  }

  // ─────────────────────────────────────────────────────────────────────────
  // REMINDERS
  // ─────────────────────────────────────────────────────────────────────────

  /// Opens WhatsApp with a pre-filled follow-up reminder message.
  /// Returns true if launched, false if phone number is invalid.
  bool sendWhatsAppReminder(PatientRecord record) {
    final digits = record.phoneNumber.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10) return false;

    // Use 91 (India) prefix if not already present
    final phone = digits.startsWith('91') ? digits : '91$digits';
    final followUpText = record.followUpDate != null
        ? 'Your follow-up appointment is scheduled for ${record.formattedFollowUpDate}.'
        : 'Please contact us to schedule your follow-up appointment.';

    final message = Uri.encodeComponent(
      'Dear ${record.patientName},\n\n'
      '$followUpText\n\n'
      'Appointment No: ${record.appointmentNumber}\n\n'
      'Please visit us on time. For any queries, contact the clinic.\n\n'
      'Thank you.',
    );

    final url = Uri.parse('https://wa.me/$phone?text=$message');
    launchUrl(url, mode: LaunchMode.externalApplication);
    return true;
  }

  /// Marks the reminder as sent in Firebase.
  Future<void> sendFollowUpReminder(PatientRecord record) async {
    sendWhatsAppReminder(record);
    await _recordsRef.child(record.id).update({'reminderSent': true});
  }

  // ─────────────────────────────────────────────────────────────────────────
  // OPEN PRESCRIPTION PDF
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> openPrescription(PatientRecord record) async {
    await FirebaseBridge.openPrescriptionPdf(clinicId, record);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // QUERIES — used by UI widgets
  // ─────────────────────────────────────────────────────────────────────────

  DashboardStats getDashboardStats() {
    final now = DateTime.now();
    final todayRecords = records.where(
      (r) =>
          r.createdAt.year == now.year &&
          r.createdAt.month == now.month &&
          r.createdAt.day == now.day,
    );

    final confirmed = records.where((r) => r.status == RecordStatus.confirmed);
    final followUpsToday = records
        .where(
          (r) =>
              r.followUpDate != null &&
              r.followUpStatus == FollowUpStatus.today,
        )
        .length;

    return DashboardStats(
      totalToday: todayRecords.length,
      followUpsToday: followUpsToday,
      pendingCases: records
          .where((r) => r.status == RecordStatus.pending)
          .length,
      completedCases: confirmed.length,
      totalRevenue: confirmed.fold(
        0,
        (sum, r) => sum + (r.prescription?.consultationFee ?? 0),
      ),
      totalPrescriptions: confirmed.where((r) => r.prescription != null).length,
    );
  }

  /// Returns all records that have a follow-up scheduled for today or overdue.
  List<PatientRecord> getTodayFollowUps() {
    return records
        .where(
          (r) =>
              r.followUpDate != null &&
              (r.followUpStatus == FollowUpStatus.today ||
                  r.followUpStatus == FollowUpStatus.overdue),
        )
        .toList()
      ..sort((a, b) => a.followUpDate!.compareTo(b.followUpDate!));
  }

  /// Returns the visit history for a phone number.
  /// Returns null if the patient has never visited.
  PatientHistory? getPatientHistory(String phoneNumber) {
    final normalized = phoneNumber.replaceAll(RegExp(r'\D'), '');
    if (normalized.isEmpty) return null;

    final visits =
        records
            .where(
              (r) => r.phoneNumber.replaceAll(RegExp(r'\D'), '') == normalized,
            )
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    if (visits.isEmpty) return null;

    return PatientHistory(
      phoneNumber: phoneNumber,
      patientName: visits.first.patientName,
      visits: visits,
    );
  }

  /// Returns a map of phone → PatientHistory for all patients who have visited.
  Map<String, PatientHistory> getAllPatientHistories() {
    final Map<String, List<PatientRecord>> grouped = {};

    for (final record in records) {
      final key = record.phoneNumber.replaceAll(RegExp(r'\D'), '');
      if (key.isNotEmpty) {
        grouped.putIfAbsent(key, () => []).add(record);
      }
    }

    final Map<String, PatientHistory> result = {};
    grouped.forEach((phone, visits) {
      visits.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      result[phone] = PatientHistory(
        phoneNumber: phone,
        patientName: visits.first.patientName,
        visits: visits,
      );
    });

    return result;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// DATE FORMATTING HELPERS
// ─────────────────────────────────────────────────────────────────────────────
const _months = [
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

String _formatDate(DateTime dt) =>
    '${dt.day} ${_months[dt.month - 1]} ${dt.year}';

String _formatDateTime(DateTime dt) {
  final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
  final ampm = dt.hour >= 12 ? 'PM' : 'AM';
  final min = dt.minute.toString().padLeft(2, '0');
  return '${_formatDate(dt)}, $hour:$min $ampm';
}
