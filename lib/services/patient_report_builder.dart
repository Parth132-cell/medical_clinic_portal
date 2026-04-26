// lib/services/patient_report_builder.dart
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

// FIX: Import from clinic_controller.dart — NOT models.dart.
// The entire app hides PatientRecord/RecordStatus/Prescription/PrescriptionMedicine
// from models.dart and uses the versions re-exported by clinic_controller.dart.
// Importing models.dart here caused a type mismatch when controller.records
// (List<PatientRecord from clinic_controller>) was passed into allRecords
// (List<PatientRecord from models>) — two incompatible types with the same name.
import 'clinic_controller.dart';

// ─── Colour palette ──────────────────────────────────────────────────────────
const _kPrimary = PdfColor.fromInt(0xFF2D5BFF);
const _kSecondary = PdfColor.fromInt(0xFF1DD1A1);
const _kSuccess = PdfColor.fromInt(0xFF00B894);
const _kWarning = PdfColor.fromInt(0xFFFF6B35);
const _kError = PdfColor.fromInt(0xFFE74C3C);
const _kText = PdfColor.fromInt(0xFF1F2937);
const _kSubtext = PdfColor.fromInt(0xFF6B7280);
const _kBorder = PdfColor.fromInt(0xFFE5E7EB);
// FIX 1: Removed unused _kBg constant.

// ─── FIX 2: PdfColors.white70 does not exist in the pdf package.
//            Using a manual semi-transparent white alternative.
const _kWhiteSoft = PdfColor.fromInt(0xCCFFFFFF); // white at ~80% opacity

// ─────────────────────────────────────────────────────────────────────────────
class PatientReportBuilder {
  PatientReportBuilder({required this.clinicCode, required this.allRecords});

  final String clinicCode;
  final List<PatientRecord> allRecords;

  Future<Uint8List> buildReport({
    required DateTime from,
    required DateTime to,
    required String reportLabel,
  }) async {
    final records = _filterRecords(from, to);

    final doc = pw.Document(
      title: '$reportLabel — $clinicCode',
      author: 'Medical Clinic Portal',
    );

    // Page 1: Cover / Summary
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (ctx) => _buildCoverPage(ctx, records, from, to, reportLabel),
      ),
    );

    // Page 2+: Patient detail table
    if (records.isNotEmpty) {
      final chunks = _chunk(records, 18);
      for (int i = 0; i < chunks.length; i++) {
        doc.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(36),
            build: (ctx) => _buildPatientTablePage(
              ctx,
              chunks[i],
              pageNum: i + 2,
              totalPages: chunks.length + 1,
              from: from,
              to: to,
              reportLabel: reportLabel,
            ),
          ),
        );
      }
    }

    return doc.save();
  }

  // ── Filter records by date range ──────────────────────────────────────────
  List<PatientRecord> _filterRecords(DateTime from, DateTime to) {
    final start = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day, 23, 59, 59);
    return allRecords
        .where(
          (r) =>
              r.createdAt.isAfter(start.subtract(const Duration(seconds: 1))) &&
              r.createdAt.isBefore(end.add(const Duration(seconds: 1))),
        )
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  // ── Cover / Summary page ──────────────────────────────────────────────────
  pw.Widget _buildCoverPage(
    pw.Context ctx,
    List<PatientRecord> records,
    DateTime from,
    DateTime to,
    String reportLabel,
  ) {
    final totalPatients = records.length;
    final confirmed = records
        .where((r) => r.status == RecordStatus.confirmed)
        .length;
    final pending = totalPatients - confirmed;
    final totalRevenue = records.fold<double>(
      0,
      (sum, r) => sum + (r.prescription?.consultationFee ?? 0),
    );
    final followUps = records.where((r) => r.followUpDate != null).length;
    final newCases = records.where((r) => r.caseType == 'New Case').length;
    final returnCases = totalPatients - newCases;

    // Medicine frequency map
    final medicineFreq = <String, int>{};
    for (final r in records) {
      for (final m in r.prescription?.medicines ?? <PrescriptionMedicine>[]) {
        medicineFreq[m.name] = (medicineFreq[m.name] ?? 0) + 1;
      }
    }
    final topMedicines = medicineFreq.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        // ── Header banner ─────────────────────────────────────────────────
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          decoration: const pw.BoxDecoration(
            color: _kPrimary,
            borderRadius: pw.BorderRadius.all(pw.Radius.circular(12)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'Medical Clinic Portal',
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Text(
                reportLabel,
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 26,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 4),
              // FIX 3: Replaced PdfColors.white70 (does not exist) with _kWhiteSoft
              pw.Text(
                'Clinic: $clinicCode   |   ${_fmt(from)} to ${_fmt(to)}',
                style: const pw.TextStyle(color: _kWhiteSoft, fontSize: 11),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Generated: ${_fmtFull(DateTime.now())}',
                style: const pw.TextStyle(color: _kWhiteSoft, fontSize: 10),
              ),
            ],
          ),
        ),

        pw.SizedBox(height: 24),

        // ── Summary heading ───────────────────────────────────────────────
        pw.Text(
          'Summary',
          style: pw.TextStyle(
            fontSize: 16,
            fontWeight: pw.FontWeight.bold,
            color: _kText,
          ),
        ),
        pw.SizedBox(height: 12),

        // FIX 4: pw.Wrap does NOT exist in the pdf package.
        //        Replaced with two manual pw.Row layouts (3 + 4 boxes).
        pw.Row(
          children: [
            _statBox('Total Patients', '$totalPatients', _kPrimary),
            pw.SizedBox(width: 10),
            _statBox('Confirmed', '$confirmed', _kSuccess),
            pw.SizedBox(width: 10),
            _statBox('Pending', '$pending', _kWarning),
            pw.SizedBox(width: 10),
            _statBox(
              'Total Revenue',
              'Rs ${totalRevenue.toStringAsFixed(0)}',
              _kSecondary,
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          children: [
            _statBox('New Cases', '$newCases', _kPrimary),
            pw.SizedBox(width: 10),
            _statBox('Return Cases', '$returnCases', _kWarning),
            pw.SizedBox(width: 10),
            _statBox('Follow-ups', '$followUps', _kError),
            pw.SizedBox(width: 10),
            pw.Expanded(child: pw.SizedBox()), // spacer to balance row
          ],
        ),

        pw.SizedBox(height: 24),

        // ── Top medicines table ───────────────────────────────────────────
        if (topMedicines.isNotEmpty) ...[
          pw.Text(
            'Most Prescribed Medicines',
            style: pw.TextStyle(
              fontSize: 14,
              fontWeight: pw.FontWeight.bold,
              color: _kText,
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Table(
            border: pw.TableBorder.all(color: _kBorder, width: 0.5),
            columnWidths: {
              0: const pw.FlexColumnWidth(1),
              1: const pw.FixedColumnWidth(60),
              2: const pw.FixedColumnWidth(80),
            },
            children: [
              _tableHeaderRow(['Medicine Name', 'Count', 'Rx Share']),
              ...topMedicines.take(10).map((e) {
                final pct = totalPatients > 0
                    ? ((e.value / totalPatients) * 100).toStringAsFixed(1)
                    : '0.0';
                return _tableDataRow([e.key, '${e.value}', '$pct%']);
              }),
            ],
          ),
        ],

        pw.Spacer(),
        _footer(1, records.isEmpty ? 1 : (records.length / 18).ceil() + 1),
      ],
    );
  }

  // ── Patient detail table page ─────────────────────────────────────────────
  pw.Widget _buildPatientTablePage(
    pw.Context ctx,
    List<PatientRecord> records, {
    required int pageNum,
    required int totalPages,
    required DateTime from,
    required DateTime to,
    required String reportLabel,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        // Mini header
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: const pw.BoxDecoration(
            color: _kPrimary,
            borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                '$reportLabel — Patient Details',
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              // FIX 3 (again): PdfColors.white70 replaced with _kWhiteSoft
              pw.Text(
                '${_fmt(from)} to ${_fmt(to)}',
                style: const pw.TextStyle(color: _kWhiteSoft, fontSize: 10),
              ),
            ],
          ),
        ),

        pw.SizedBox(height: 16),

        // Patient table
        pw.Table(
          border: pw.TableBorder.all(color: _kBorder, width: 0.5),
          columnWidths: {
            0: const pw.FixedColumnWidth(24), // #
            1: const pw.FlexColumnWidth(2), // Name
            2: const pw.FixedColumnWidth(28), // Age
            3: const pw.FlexColumnWidth(1.4), // Phone
            4: const pw.FlexColumnWidth(2.4), // Case
            5: const pw.FixedColumnWidth(46), // Status
            6: const pw.FixedColumnWidth(38), // Fee
            7: const pw.FixedColumnWidth(48), // Date
          },
          children: [
            _tableHeaderRow([
              '#',
              'Patient Name',
              'Age',
              'Phone',
              'Case Description',
              'Status',
              'Fee',
              'Date',
            ]),
            ...records.asMap().entries.map((entry) {
              final i = entry.key;
              final r = entry.value;
              final isEven = i % 2 == 0;
              final fee = r.prescription?.consultationFee;
              return pw.TableRow(
                decoration: pw.BoxDecoration(
                  color: isEven
                      ? PdfColors.white
                      : const PdfColor.fromInt(0xFFF8F9FF),
                ),
                children: [
                  _cell('${i + 1}', align: pw.TextAlign.center),
                  _cell(r.patientName),
                  _cell('${r.age}', align: pw.TextAlign.center),
                  _cell(r.phoneNumber),
                  _cell(
                    r.caseDescription.length > 38
                        ? '${r.caseDescription.substring(0, 38)}…'
                        : r.caseDescription,
                  ),
                  _statusCell(r.status),
                  _cell(
                    fee != null ? 'Rs ${fee.toStringAsFixed(0)}' : '-',
                    align: pw.TextAlign.right,
                  ),
                  _cell(_fmtShort(r.createdAt), align: pw.TextAlign.center),
                ],
              );
            }),
          ],
        ),

        pw.Spacer(),
        _footer(pageNum, totalPages),
      ],
    );
  }

  // ── Widgets ───────────────────────────────────────────────────────────────

  // FIX 4 follow-up: _statBox now uses pw.Expanded so rows fill evenly
  pw.Widget _statBox(String label, String value, PdfColor color) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: PdfColors.white,
          border: pw.Border.all(color: color, width: 1),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 18,
                fontWeight: pw.FontWeight.bold,
                color: color,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              label,
              style: const pw.TextStyle(fontSize: 8, color: _kSubtext),
            ),
          ],
        ),
      ),
    );
  }

  pw.TableRow _tableHeaderRow(List<String> labels) {
    return pw.TableRow(
      decoration: const pw.BoxDecoration(color: _kPrimary),
      children: labels
          .map(
            (l) => pw.Padding(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 5,
                vertical: 6,
              ),
              child: pw.Text(
                l,
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 7,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  // FIX 5: Renamed _tableRow → _tableDataRow to avoid clash with pw.TableRow
  pw.TableRow _tableDataRow(List<String> cells) {
    return pw.TableRow(children: cells.map((c) => _cell(c)).toList());
  }

  pw.Widget _cell(String text, {pw.TextAlign align = pw.TextAlign.left}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      child: pw.Text(
        text,
        textAlign: align,
        style: const pw.TextStyle(fontSize: 8, color: _kText),
      ),
    );
  }

  pw.Widget _statusCell(RecordStatus status) {
    final isConfirmed = status == RecordStatus.confirmed;
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: pw.BoxDecoration(
          color: isConfirmed
              ? const PdfColor.fromInt(0xFFE8F8F5)
              : const PdfColor.fromInt(0xFFFFF5F0),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        ),
        child: pw.Text(
          isConfirmed ? 'Confirmed' : 'Pending',
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: 7,
            fontWeight: pw.FontWeight.bold,
            color: isConfirmed ? _kSuccess : _kWarning,
          ),
        ),
      ),
    );
  }

  pw.Widget _footer(int current, int total) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.only(top: 8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _kBorder, width: 0.5)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Medical Clinic Portal — Clinic: $clinicCode',
            style: const pw.TextStyle(fontSize: 8, color: _kSubtext),
          ),
          pw.Text(
            'Page $current of $total',
            style: const pw.TextStyle(fontSize: 8, color: _kSubtext),
          ),
        ],
      ),
    );
  }

  // ── Date helpers ──────────────────────────────────────────────────────────
  String _fmt(DateTime d) {
    const months = [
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
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  String _fmtShort(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _fmtFull(DateTime d) {
    const months = [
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
    return '${d.day} ${months[d.month - 1]} ${d.year}, '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  List<List<T>> _chunk<T>(List<T> list, int size) {
    final chunks = <List<T>>[];
    for (int i = 0; i < list.length; i += size) {
      chunks.add(
        list.sublist(i, i + size > list.length ? list.length : i + size),
      );
    }
    return chunks;
  }
}
