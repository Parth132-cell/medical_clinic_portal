// lib/platform_bridge/firebase_bridge.dart
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:firebase_storage/firebase_storage.dart';
import '../services/clinic_controller.dart';
import '../services/pdf_builder.dart';
import 'pdf_saver_stub.dart' if (dart.library.html) 'pdf_saver_web.dart';

class FirebaseBridge {
  // ── Store PDF — upload to Storage in background (best-effort) ────────────
  static Future<void> storePrescriptionPdf(
    String clinicId,
    PatientRecord record,
  ) async {
    if (record.prescription == null) return;
    // Fire and forget — don't let storage failure block anything
    _uploadInBackground(clinicId, record);
  }

  static void _uploadInBackground(String clinicId, PatientRecord record) async {
    try {
      final Uint8List pdfBytes = await PdfBuilder.buildPrescription(record);
      final ref = FirebaseStorage.instance.ref(
        'clinics/$clinicId/prescriptions/${record.id}.pdf',
      );
      await ref.putData(
        pdfBytes,
        SettableMetadata(contentType: 'application/pdf'),
      );
      debugPrint('[FirebaseBridge] PDF uploaded successfully');
    } catch (e) {
      debugPrint('[FirebaseBridge] PDF upload failed (non-critical): $e');
    }
  }

  // ── Open PDF — always build locally, never depend on Storage ─────────────
  static Future<void> openPrescriptionPdf(
    String clinicId,
    PatientRecord record,
  ) async {
    if (record.prescription == null) {
      debugPrint('[FirebaseBridge] No prescription on record');
      return;
    }

    try {
      // Always regenerate PDF from the record data we already have
      // This works even if Storage upload failed or Storage is offline
      final Uint8List pdfBytes = await PdfBuilder.buildPrescription(record);

      await PdfSaver.saveAndOpen(
        pdfBytes,
        filename: 'prescription_${record.appointmentNumber}.pdf',
      );
    } catch (e) {
      debugPrint('[FirebaseBridge] PDF open failed: $e');
    }
  }
}
