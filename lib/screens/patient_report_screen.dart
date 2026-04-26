// lib/screens/patient_report_screen.dart
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../services/clinic_controller.dart';
import '../services/patient_report_builder.dart';

// ─── Colours ─────────────────────────────────────────────────────────────────
class _C {
  static const primary = Color(0xFF2D5BFF);
  static const primaryLight = Color(0xFFF0F4FF);
  static const success = Color(0xFF00B894);
  static const successLight = Color(0xFFE8F8F5);
  static const warning = Color(0xFFFF6B35);
  static const error = Color(0xFFE74C3C);
  static const errorLight = Color(0xFFFDEDED);
  static const textPrimary = Color(0xFF1F2937);
  static const textSecondary = Color(0xFF6B7280);
  static const border = Color(0xFFE5E7EB);
  static const background = Color(0xFFF8F9FF);
  static const surface = Color(0xFFFFFFFF);
}

// ─── Period type ──────────────────────────────────────────────────────────────
enum _PeriodType { weekly, monthly, custom }

extension _PeriodTypeX on _PeriodType {
  String get label {
    switch (this) {
      case _PeriodType.weekly:
        return 'Weekly';
      case _PeriodType.monthly:
        return 'Monthly';
      case _PeriodType.custom:
        return 'Custom Range';
    }
  }

  IconData get icon {
    switch (this) {
      case _PeriodType.weekly:
        return Icons.view_week_outlined;
      case _PeriodType.monthly:
        return Icons.calendar_month_outlined;
      case _PeriodType.custom:
        return Icons.date_range_outlined;
    }
  }
}

enum _ReportState { idle, generating, done, error }

// ─────────────────────────────────────────────────────────────────────────────
class PatientReportScreen extends StatefulWidget {
  const PatientReportScreen({super.key, required this.controller});
  final ClinicController controller;

  @override
  State<PatientReportScreen> createState() => _PatientReportScreenState();
}

class _PatientReportScreenState extends State<PatientReportScreen> {
  _PeriodType _period = _PeriodType.weekly;
  _ReportState _state = _ReportState.idle;
  String _errorMessage = '';

  DateTime? _customFrom;
  DateTime? _customTo;

  late DateTime _previewFrom;
  late DateTime _previewTo;

  Uint8List? _pdfBytes;

  @override
  void initState() {
    super.initState();
    _updatePreviewDates();
  }

  void _updatePreviewDates() {
    final now = DateTime.now();
    switch (_period) {
      case _PeriodType.weekly:
        _previewFrom = now.subtract(const Duration(days: 6));
        _previewTo = now;
        break;
      case _PeriodType.monthly:
        _previewFrom = DateTime(now.year, now.month, 1);
        _previewTo = now;
        break;
      case _PeriodType.custom:
        _previewFrom = _customFrom ?? now.subtract(const Duration(days: 6));
        _previewTo = _customTo ?? now;
        break;
    }
  }

  String get _reportLabel {
    switch (_period) {
      case _PeriodType.weekly:
        return 'Weekly Patient Report';
      case _PeriodType.monthly:
        return 'Monthly Patient Report';
      case _PeriodType.custom:
        return 'Patient Report';
    }
  }

  // FIX 7: controller.records returns List<PatientRecord>.
  //        Previously the screen imported models with a hide clause that hid
  //        PatientRecord, making the type unresolvable here. Now fixed.
  int get _patientCountPreview {
    final records = widget.controller.records; // List<PatientRecord>
    final start = DateTime(
      _previewFrom.year,
      _previewFrom.month,
      _previewFrom.day,
    );
    final end = DateTime(
      _previewTo.year,
      _previewTo.month,
      _previewTo.day,
      23,
      59,
      59,
    );
    return records
        .where(
          (r) =>
              r.createdAt.isAfter(start.subtract(const Duration(seconds: 1))) &&
              r.createdAt.isBefore(end.add(const Duration(seconds: 1))),
        )
        .length;
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      initialDateRange: DateTimeRange(
        start: _customFrom ?? now.subtract(const Duration(days: 6)),
        end: _customTo ?? now,
      ),
      helpText: 'Select Report Date Range',
      saveText: 'Confirm',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(
            primary: _C.primary,
            onPrimary: Colors.white,
            surface: _C.surface,
          ),
        ),
        child: child!,
      ),
    );
    if (range != null) {
      setState(() {
        _customFrom = range.start;
        _customTo = range.end;
        _pdfBytes = null;
        _state = _ReportState.idle;
        _updatePreviewDates();
      });
    }
  }

  Future<void> _generate() async {
    if (_period == _PeriodType.custom &&
        (_customFrom == null || _customTo == null)) {
      await _pickCustomRange();
      if (_customFrom == null || _customTo == null) return;
    }

    setState(() {
      _state = _ReportState.generating;
      _errorMessage = '';
      _pdfBytes = null;
    });

    try {
      _updatePreviewDates();
      final builder = PatientReportBuilder(
        clinicCode: widget.controller.clinicId,
        allRecords: widget.controller.records,
      );
      final bytes = await builder.buildReport(
        from: _previewFrom,
        to: _previewTo,
        reportLabel: _reportLabel,
      );
      setState(() {
        _pdfBytes = bytes;
        _state = _ReportState.done;
      });
    } catch (e) {
      setState(() {
        _state = _ReportState.error;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _openPdf() async {
    if (_pdfBytes == null) return;
    await Printing.layoutPdf(
      onLayout: (_) async => _pdfBytes!,
      name:
          '${_reportLabel.replaceAll(' ', '_')}_'
          '${_fmtFilename(_previewFrom)}_${_fmtFilename(_previewTo)}.pdf',
    );
  }

  Future<void> _sharePdf() async {
    if (_pdfBytes == null) return;
    await Printing.sharePdf(
      bytes: _pdfBytes!,
      filename:
          '${_reportLabel.replaceAll(' ', '_')}_'
          '${_fmtFilename(_previewFrom)}_${_fmtFilename(_previewTo)}.pdf',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _C.background,
      appBar: AppBar(
        title: const Text('Patient Reports'),
        backgroundColor: _C.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildPeriodSelector(),
                const SizedBox(height: 20),
                if (_period == _PeriodType.custom) ...[
                  _buildCustomRangePicker(),
                  const SizedBox(height: 20),
                ],
                _buildPreviewCard(),
                const SizedBox(height: 20),
                _buildGenerateButton(),
                if (_state == _ReportState.error) ...[
                  const SizedBox(height: 16),
                  _buildErrorBanner(),
                ],
                if (_state == _ReportState.done && _pdfBytes != null) ...[
                  const SizedBox(height: 20),
                  _buildSuccessBanner(),
                  const SizedBox(height: 16),
                  _buildPdfPreview(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Period selector ────────────────────────────────────────────────────────
  Widget _buildPeriodSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Select Report Period',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: _C.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: _PeriodType.values.map((p) {
            final isSelected = _period == p;
            return Expanded(
              child: GestureDetector(
                onTap: () => setState(() {
                  _period = p;
                  _pdfBytes = null;
                  _state = _ReportState.idle;
                  _updatePreviewDates();
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.symmetric(
                    vertical: 16,
                    horizontal: 8,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? _C.primary : _C.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected ? _C.primary : _C.border,
                      width: isSelected ? 2 : 1,
                    ),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: _C.primary.withValues(alpha: 0.2),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ]
                        : [],
                  ),
                  child: Column(
                    children: [
                      Icon(
                        p.icon,
                        color: isSelected ? Colors.white : _C.textSecondary,
                        size: 26,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        p.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isSelected ? Colors.white : _C.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ── Custom range picker ────────────────────────────────────────────────────
  Widget _buildCustomRangePicker() {
    return Card(
      color: _C.surface,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Custom Date Range',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: _C.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _DateBox(
                    label: 'From',
                    date: _customFrom,
                    onTap: _pickCustomRange,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Icon(Icons.arrow_forward, color: _C.textSecondary),
                ),
                Expanded(
                  child: _DateBox(
                    label: 'To',
                    date: _customTo,
                    onTap: _pickCustomRange,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _pickCustomRange,
                icon: const Icon(Icons.edit_calendar, size: 18),
                label: const Text('Change Dates'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _C.primary,
                  side: const BorderSide(color: _C.primary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Preview card ───────────────────────────────────────────────────────────
  Widget _buildPreviewCard() {
    final count = _patientCountPreview;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _C.primaryLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _C.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(
              color: _C.primary,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.picture_as_pdf_outlined,
              color: Colors.white,
              size: 26,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _reportLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: _C.primary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_fmtDisplay(_previewFrom)}  →  ${_fmtDisplay(_previewTo)}',
                  style: const TextStyle(fontSize: 12, color: _C.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  count == 0
                      ? 'No patients found in this period'
                      : '$count patient${count == 1 ? '' : 's'} will be included',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: count == 0 ? _C.warning : _C.success,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Generate button ────────────────────────────────────────────────────────
  Widget _buildGenerateButton() {
    final isLoading = _state == _ReportState.generating;
    return SizedBox(
      height: 52,
      child: FilledButton.icon(
        onPressed: isLoading ? null : _generate,
        style: FilledButton.styleFrom(
          backgroundColor: _C.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        icon: isLoading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.picture_as_pdf_outlined),
        label: Text(
          isLoading ? 'Generating PDF…' : 'Generate Report PDF',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  // ── Success banner ─────────────────────────────────────────────────────────
  Widget _buildSuccessBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: _C.successLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _C.success.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: _C.success, size: 22),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Report generated successfully!',
              style: TextStyle(fontWeight: FontWeight.w600, color: _C.success),
            ),
          ),
          TextButton.icon(
            onPressed: _openPdf,
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('Open / Print'),
            style: TextButton.styleFrom(foregroundColor: _C.success),
          ),
          TextButton.icon(
            onPressed: _sharePdf,
            icon: const Icon(Icons.download_outlined, size: 16),
            label: const Text('Download'),
            style: TextButton.styleFrom(foregroundColor: _C.primary),
          ),
        ],
      ),
    );
  }

  // ── Error banner ───────────────────────────────────────────────────────────
  Widget _buildErrorBanner() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _C.errorLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _C.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: _C.error, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _errorMessage.isNotEmpty
                  ? _errorMessage
                  : 'Failed to generate report. Please try again.',
              style: const TextStyle(color: _C.error, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  // ── Inline PDF preview ────────────────────────────────────────────────────
  Widget _buildPdfPreview() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Preview',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: _C.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          height: 600,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _C.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: PdfPreview(
              build: (_) async => _pdfBytes!,
              allowPrinting: true,
              allowSharing: true,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
              pdfFileName:
                  '${_reportLabel.replaceAll(' ', '_')}_'
                  '${_fmtFilename(_previewFrom)}_${_fmtFilename(_previewTo)}.pdf',
            ),
          ),
        ),
      ],
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────
  String _fmtDisplay(DateTime d) {
    const m = [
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
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }

  String _fmtFilename(DateTime d) =>
      '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
}

// ─── Date display box ─────────────────────────────────────────────────────────
class _DateBox extends StatelessWidget {
  const _DateBox({
    required this.label,
    required this.date,
    required this.onTap,
  });
  final String label;
  final DateTime? date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const m = [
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
    final display = date != null
        ? '${date!.day} ${m[date!.month - 1]} ${date!.year}'
        : 'Not selected';
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: _C.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: date != null ? _C.primary : _C.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                color: _C.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              display,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: date != null ? _C.primary : _C.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
