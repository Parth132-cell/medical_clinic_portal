// lib/services/pdf_builder.dart
// ─────────────────────────────────────────────────────────────────────────────
//  PdfBuilder — generates a professional prescription PDF from a PatientRecord
//
//  Requires in pubspec.yaml:
//    pdf: ^3.10.0
//    printing: ^5.12.0   (optional — only needed if you want print dialog)
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'clinic_controller.dart';

class PdfBuilder {
  PdfBuilder._();

  /// Builds and returns the PDF bytes for a confirmed prescription.
  static Future<Uint8List> buildPrescription(PatientRecord record) async {
    assert(
      record.prescription != null,
      'buildPrescription called on a record with no prescription',
    );

    final rx = record.prescription!;
    final doc = pw.Document();

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (pw.Context ctx) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // ── Header ──────────────────────────────────────────────────
              _header(),
              pw.SizedBox(height: 12),
              _divider(),
              pw.SizedBox(height: 12),

              // ── Patient info ─────────────────────────────────────────────
              _sectionTitle('Patient Information'),
              pw.SizedBox(height: 6),
              _infoGrid([
                ['Name', record.patientName],
                ['Patient ID', record.patientId],
                ['Age', '${record.age} years'],
                ['Phone', record.phoneNumber],
                ['Address', record.address],
                ['Appointment No.', record.appointmentNumber],
                ['Date', record.formattedCreatedAt],
              ]),
              pw.SizedBox(height: 16),

              // ── Case ─────────────────────────────────────────────────────
              _sectionTitle('Chief Complaint / Case'),
              pw.SizedBox(height: 6),
              _box(record.caseDescription),
              pw.SizedBox(height: 16),

              // ── Doctor notes ─────────────────────────────────────────────
              if (rx.doctorNotes.isNotEmpty) ...[
                _sectionTitle('Doctor\'s Notes & Diagnosis'),
                pw.SizedBox(height: 6),
                _box(rx.doctorNotes),
                pw.SizedBox(height: 16),
              ],

              // ── Medicines ────────────────────────────────────────────────
              _sectionTitle('Prescription (Rx)'),
              pw.SizedBox(height: 8),
              _medicinesTable(rx.medicines),
              pw.SizedBox(height: 16),

              // ── Follow-up ────────────────────────────────────────────────
              if (record.followUpDate != null) ...[
                _sectionTitle('Follow-up Appointment'),
                pw.SizedBox(height: 6),
                _highlightBox(
                  'Please visit on: ${record.formattedFollowUpDate}',
                ),
                pw.SizedBox(height: 16),
              ],

              // ── Fee ──────────────────────────────────────────────────────
              _divider(),
              pw.SizedBox(height: 10),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.end,
                children: [
                  pw.Text(
                    'Consultation Fee: Rs ${rx.consultationFee.toStringAsFixed(0)}',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 24),

              // ── Signature area ───────────────────────────────────────────
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.end,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Container(
                        width: 120,
                        height: 1,
                        color: PdfColors.grey600,
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Doctor\'s Signature',
                        style: const pw.TextStyle(
                          fontSize: 10,
                          color: PdfColors.grey700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              pw.Spacer(),

              // ── Footer ───────────────────────────────────────────────────
              _divider(),
              pw.SizedBox(height: 6),
              pw.Center(
                child: pw.Text(
                  'This prescription was generated digitally. '
                  'Prescription No: ${record.appointmentNumber}',
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey600,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  // ── Widget helpers ────────────────────────────────────────────────────────

  static pw.Widget _header() {
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        // Clinic logo placeholder (cross icon)
        pw.Container(
          width: 48,
          height: 48,
          decoration: pw.BoxDecoration(
            color: PdfColors.blue50,
            shape: pw.BoxShape.circle,
          ),
          child: pw.Center(
            child: pw.Text(
              '+',
              style: pw.TextStyle(
                fontSize: 28,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blue700,
              ),
            ),
          ),
        ),
        pw.SizedBox(width: 14),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'Medical Clinic Portal',
              style: pw.TextStyle(
                fontSize: 20,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blue800,
              ),
            ),
            pw.Text(
              'Official Prescription Document',
              style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey700),
            ),
          ],
        ),
      ],
    );
  }

  static pw.Widget _divider() {
    return pw.Container(height: 1, color: PdfColors.blue200);
  }

  static pw.Widget _sectionTitle(String title) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: pw.BoxDecoration(
        color: PdfColors.blue50,
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Text(
        title,
        style: pw.TextStyle(
          fontWeight: pw.FontWeight.bold,
          fontSize: 11,
          color: PdfColors.blue800,
        ),
      ),
    );
  }

  static pw.Widget _infoGrid(List<List<String>> rows) {
    return pw.Table(
      columnWidths: {
        0: const pw.FixedColumnWidth(130),
        1: const pw.FlexColumnWidth(),
      },
      children: rows.map((row) {
        return pw.TableRow(
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Text(
                row[0],
                style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 10,
                  color: PdfColors.grey700,
                ),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Text(row[1], style: const pw.TextStyle(fontSize: 10)),
            ),
          ],
        );
      }).toList(),
    );
  }

  static pw.Widget _box(String text) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Text(text, style: const pw.TextStyle(fontSize: 10)),
    );
  }

  static pw.Widget _highlightBox(String text) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: PdfColors.orange50,
        border: pw.Border.all(color: PdfColors.orange300),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 10,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.orange900,
        ),
      ),
    );
  }

  static pw.Widget _medicinesTable(List<PrescriptionMedicine> medicines) {
    const headerStyle = pw.TextStyle(color: PdfColors.white);
    const cellStyle = pw.TextStyle(fontSize: 10);

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey300),
      columnWidths: {
        0: const pw.FixedColumnWidth(28),
        1: const pw.FlexColumnWidth(2),
        2: const pw.FlexColumnWidth(3),
      },
      children: [
        // Header row
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.blue700),
          children: [
            _cell('#', style: headerStyle, isHeader: true),
            _cell('Medicine', style: headerStyle, isHeader: true),
            _cell('Dosage / Instructions', style: headerStyle, isHeader: true),
          ],
        ),
        // Data rows
        ...medicines.asMap().entries.map((e) {
          final isEven = e.key % 2 == 0;
          return pw.TableRow(
            decoration: pw.BoxDecoration(
              color: isEven ? PdfColors.white : PdfColors.blue50,
            ),
            children: [
              _cell('${e.key + 1}', style: cellStyle),
              _cell(e.value.name, style: cellStyle),
              _cell(e.value.dosage, style: cellStyle),
            ],
          );
        }),
      ],
    );
  }

  static pw.Widget _cell(
    String text, {
    pw.TextStyle? style,
    bool isHeader = false,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: pw.Text(
        text,
        style:
            style ??
            pw.TextStyle(
              fontWeight: isHeader ? pw.FontWeight.bold : pw.FontWeight.normal,
              fontSize: isHeader ? 10 : 10,
            ),
      ),
    );
  }
}
