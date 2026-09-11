// lib/platform_bridge/firebase_bridge.dart
import 'package:flutter/foundation.dart';
import 'package:firebase_storage/firebase_storage.dart';
import '../core/errors/app_failure.dart';
import '../data/firebase_paths.dart';
import '../services/clinic_controller.dart';
import '../services/pdf_builder.dart';
// `dart.library.js_interop` rather than the older `dart.library.html`: the
// latter is unavailable when compiling to WebAssembly.
import 'pdf_saver_stub.dart' if (dart.library.js_interop) 'pdf_saver_web.dart';

class FirebaseBridge {
  // ── Store PDF — upload to Storage ────────────────────────────────────────
  //
  // Previously this spawned an un-awaited helper that swallowed every error
  // into a `debugPrint`, so a clinic whose Storage bucket was misconfigured
  // would silently accumulate prescriptions with no stored PDF and nobody
  // would ever find out. The upload is still non-blocking for the caller —
  // confirming a prescription must not fail because Storage is down — but the
  // failure now propagates so the caller can record and surface it.
  static Future<void> storePrescriptionPdf(
    String clinicId,
    PatientRecord record,
  ) async {
    if (record.prescription == null) return;

    final Uint8List pdfBytes;
    try {
      pdfBytes = await PdfBuilder.buildPrescription(record);
    } catch (e, s) {
      throw AppFailure(
        FailureKind.unknown,
        'The prescription PDF could not be generated.',
        cause: e,
        stackTrace: s,
      );
    }

    try {
      final ref = FirebaseStorage.instance.ref(
        FirebasePaths.prescriptionPdfPath(clinicId, record.id),
      );
      await ref.putData(
        pdfBytes,
        SettableMetadata(contentType: 'application/pdf'),
      );
    } on FirebaseException catch (e, s) {
      throw AppFailure(
        e.code == 'unauthorized'
            ? FailureKind.permission
            : FailureKind.network,
        'The prescription was saved, but its PDF could not be uploaded '
        '(${e.code}). It can still be opened and printed from this device.',
        cause: e,
        stackTrace: s,
      );
    } catch (e, s) {
      throw AppFailure(
        FailureKind.network,
        'The prescription was saved, but its PDF could not be uploaded. '
        'It can still be opened and printed from this device.',
        cause: e,
        stackTrace: s,
      );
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

    // Always regenerate the PDF from the record data we already have, so this
    // works even if the Storage upload failed or Storage is offline.
    final Uint8List pdfBytes = await PdfBuilder.buildPrescription(record);

    await PdfSaver.saveAndOpen(
      pdfBytes,
      filename: 'prescription_${record.appointmentNumber}.pdf',
    );
  }
}
