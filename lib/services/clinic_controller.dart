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

import '../core/errors/app_failure.dart';
import '../core/utils/date_x.dart';
import '../core/utils/phone_x.dart';
import '../data/firebase_paths.dart';
import '../data/repositories/token_repository.dart';
import 'models.dart';
export 'models.dart'; // single source of truth — see models.dart header
import '../platform_bridge/firebase_bridge.dart'; // for openPrescription / PDF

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
  // Paths are built by FirebasePaths so the clinic prefix can never be
  // forgotten or mistyped at a call site.
  DatabaseReference get _recordsRef => FirebasePaths.records(clinicId);

  StreamSubscription<DatabaseEvent>? _recordsSub;
  Timer? _timeoutTimer;

  // ─────────────────────────────────────────────────────────────────────────
  // INITIALISE — start listening to Firebase
  // ─────────────────────────────────────────────────────────────────────────
  void initialize() {
    // Re-entrant: the connection-error screen calls this again on Retry, and
    // without cancelling first every retry would leak another listener onto the
    // same path.
    _recordsSub?.cancel();
    _recordsSub = null;
    _timeoutTimer?.cancel();

    isLoading = true;
    _error = null;
    notifyListeners();

    // ── Timeout guard: if Firebase doesn't respond in 10s, stop loading ──
    _timeoutTimer = Timer(const Duration(seconds: 10), () {
      if (isLoading) {
        isLoading = false;
        _error = 'Connection timed out. Check your internet or Firebase setup.';
        notifyListeners();
      }
    });

    _recordsSub = _recordsRef.onValue.listen(
      (event) {
        _timeoutTimer?.cancel(); // ← cancel timeout on success
        final raw = event.snapshot.value;
        if (raw == null) {
          records = [];
        } else {
          final map = Map<String, dynamic>.from(raw as Map);
          records = map.entries.map((e) {
            return PatientRecord.fromJson(
              Map<String, dynamic>.from(e.value as Map),
              id: e.key,
            );
          }).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        }
        isLoading = false;
        _error = null;
        notifyListeners();
      },
      onError: (Object err) {
        _timeoutTimer?.cancel(); // ← cancel timeout on error too
        _error = err.toString();
        isLoading = false;
        notifyListeners();
      },
    );
  }

  @override
  void dispose() {
    _recordsSub?.cancel();
    _timeoutTimer?.cancel();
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

      // Appointment number: allocated through a Firebase transaction so that
      // two receptionists registering simultaneously can never be handed the
      // same token. Previously this counted today's records in local memory,
      // which both raced and depended on the initial sync having completed.
      //
      // The record's own key is the claim, so a retry inside this call cannot
      // burn two numbers on one patient.
      //
      // No doctorId is passed: this is the walk-in register, which has no
      // doctor selection, so it allocates against the shared `_general` bucket
      // and keeps one continuous daily sequence — exactly the legacy
      // behaviour. The per-doctor counters are driven by the appointment book's
      // check-in path, where a doctor is actually known.
      String appointmentNumber;
      try {
        final token = await const TokenRepository().allocate(
          clinicId: clinicId,
          claimId: newRef.key,
          when: now,
        );
        appointmentNumber = token.displayNumber;
        _tokenWarning = null;
      } catch (e) {
        // If the transaction fails (offline, permission), fall back to the old
        // local-count behaviour rather than blocking the registration — a
        // possibly-duplicated token is far less harmful than a patient who
        // cannot be registered at all.
        //
        // But this number is NOT duplicate-safe: it is derived from whatever
        // this device happens to have synced, so a second device registering in
        // the same minute can produce the same one. That used to disappear into
        // a debugPrint, leaving the desk to discover the collision when two
        // patients answered to the same call. It now surfaces in the UI.
        debugPrint(
          '[ClinicController] token transaction failed, using local count: $e',
        );
        final todayStr = dateKeyOf(now);
        final todayCount =
            records.where((r) => isSameDay(r.createdAt, now)).length + 1;
        appointmentNumber =
            '$todayStr-${todayCount.toString().padLeft(3, '0')}';
        _tokenWarning =
            'Token $appointmentNumber was issued offline and may repeat a '
            'number already given out. Check it against the queue before '
            'calling the patient.';
      }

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

    // Generate and upload the PDF. This is intentionally NOT awaited: the
    // prescription is already saved, and Storage being down must never make
    // confirming a prescription fail. But the failure is no longer swallowed —
    // it lands in `pdfUploadWarning` so the UI can show it.
    final record = records.firstWhere((r) => r.id == recordId);
    final updated = record.copyWith(
      status: RecordStatus.confirmed,
      prescription: prescription,
    );
    _pdfUploadWarning = null;
    unawaited(
      FirebaseBridge.storePrescriptionPdf(clinicId, updated).catchError((
        Object e,
      ) {
        debugPrint('[ClinicController] prescription PDF upload failed: $e');
        _pdfUploadWarning = e is AppFailure ? e.message : e.toString();
        notifyListeners();
      }),
    );
  }

  /// Set when the most recent prescription PDF failed to upload to Storage.
  /// The prescription itself was still saved — the PDF can be regenerated on
  /// demand from the record. Cleared on the next successful confirm.
  String? _pdfUploadWarning;
  String? get pdfUploadWarning => _pdfUploadWarning;

  void clearPdfUploadWarning() {
    if (_pdfUploadWarning == null) return;
    _pdfUploadWarning = null;
    notifyListeners();
  }

  /// Set when a registration fell back to a locally-counted token because the
  /// counter transaction could not be reached.
  ///
  /// Unlike [pdfUploadWarning], which reports something that can be redone
  /// later, this one needs a human: the number on the patient's slip may
  /// already belong to someone else, and only the desk can tell. Cleared on the
  /// next registration that allocates properly.
  String? _tokenWarning;
  String? get tokenWarning => _tokenWarning;

  void clearTokenWarning() {
    if (_tokenWarning == null) return;
    _tokenWarning = null;
    notifyListeners();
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
    // Country code now comes from AppConfig (defaults to '91'), so a clinic
    // outside India can be deployed without editing this file.
    final phone = toDialingNumber(record.phoneNumber);
    if (phone == null) return false;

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
