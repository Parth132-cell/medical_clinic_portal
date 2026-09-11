// lib/features/prescriptions/medicine_row.dart
// ─────────────────────────────────────────────────────────────────────────────
//  One medicine line, its draft model and the fallback catalog.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../services/medicine_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// MEDICINE ROW & DRAFTS
// ─────────────────────────────────────────────────────────────────────────────
class MedicineEntryDraft {
  MedicineEntryDraft({this.medicine, this.dosage});
  String? medicine;
  String? dosage;
}

class MedicineRow extends StatefulWidget {
  const MedicineRow({
    super.key,
    required this.draft,
    required this.onChanged,
    required this.onDelete,
    required this.clinicCode,
  });
  final MedicineEntryDraft draft;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  /// Needed so the dropdown reads THIS clinic's medicine list and never
  /// another tenant's.
  final String clinicCode;

  @override
  State<MedicineRow> createState() => _MedicineRowState();
}

class _MedicineRowState extends State<MedicineRow> {
  // Held in state so the row does not resubscribe to Firebase every time the
  // parent rebuilds (which happens on each dosage/medicine change).
  late Stream<List<String>> _medicineNames;

  MedicineEntryDraft get draft => widget.draft;
  VoidCallback get onChanged => widget.onChanged;
  VoidCallback get onDelete => widget.onDelete;

  @override
  void initState() {
    super.initState();
    _medicineNames = MedicineService(
      clinicCode: widget.clinicCode,
    ).medicineNamesStream();
  }

  @override
  void didUpdateWidget(covariant MedicineRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clinicCode != widget.clinicCode) {
      _medicineNames = MedicineService(
        clinicCode: widget.clinicCode,
      ).medicineNamesStream();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.of(context).size.width < 600;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: isNarrow
          ? Column(
              children: [
                _medicineDropdown(),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: _dosageDropdown()),
                    IconButton(
                      onPressed: onDelete,
                      icon: const Icon(
                        Icons.delete_outline,
                        color: AppColors.warning,
                      ),
                    ),
                  ],
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: _medicineDropdown()),
                const SizedBox(width: 8),
                Expanded(child: _dosageDropdown()),
                IconButton(
                  onPressed: onDelete,
                  icon: const Icon(
                    Icons.delete_outline,
                    color: AppColors.warning,
                  ),
                  tooltip: 'Remove medicine',
                ),
              ],
            ),
    );
  }

  /// Medicine picker backed by the clinic's own Firebase list, managed from
  /// the Medicine Manager screen. `medicineCatalog` is only the fallback for a
  /// clinic that has not added any medicines yet (or while the first snapshot
  /// is still in flight), so an empty list never leaves the doctor unable to
  /// prescribe.
  Widget _medicineDropdown() {
    return StreamBuilder<List<String>>(
      stream: _medicineNames,
      builder: (context, snapshot) {
        final fromFirebase = snapshot.data ?? const <String>[];
        final names = fromFirebase.isNotEmpty ? fromFirebase : medicineCatalog;

        // A previously-saved prescription can reference a medicine that has
        // since been deleted from the clinic list. DropdownButtonFormField
        // asserts its value appears exactly once in `items`, so re-add the
        // current selection rather than throwing while the doctor edits.
        final options = <String>[
          ...names,
          if (draft.medicine != null && !names.contains(draft.medicine))
            draft.medicine!,
        ];

        return DropdownButtonFormField<String>(
          initialValue: draft.medicine,
          decoration: InputDecoration(
            labelText: 'Medicine',
            helperText: snapshot.hasError
                ? 'Offline — showing the default list'
                : null,
          ),
          isExpanded: true,
          items: options
              .map((m) => DropdownMenuItem(value: m, child: Text(m)))
              .toList(),
          onChanged: (v) {
            draft.medicine = v;
            onChanged();
          },
        );
      },
    );
  }

  Widget _dosageDropdown() {
    return DropdownButtonFormField<String>(
      initialValue: draft.dosage,
      decoration: const InputDecoration(labelText: 'Dosage'),
      isExpanded: true,
      items: dosagePresets
          .map((d) => DropdownMenuItem(value: d, child: Text(d)))
          .toList(),
      onChanged: (v) {
        draft.dosage = v;
        onChanged();
      },
    );
  }
}

const List<String> dosagePresets = [
  '1-1-1 (Morning-Afternoon-Night)',
  'Morning & Night',
  'Only Night',
  'Once a day',
];

/// Fallback medicine list, used only when a clinic has not yet added any
/// medicines of its own through the Medicine Manager screen. The live list
/// comes from `clinics/{clinicCode}/medicines` — see `MedicineRow`.
const List<String> medicineCatalog = [
  'Paracetamol 500mg',
  'Amoxicillin 500mg',
  'Azithromycin 250mg',
  'Cetirizine 10mg',
  'Pantoprazole 40mg',
  'Metformin 500mg',
  'Amlodipine 5mg',
  'ORS Sachet',
  'Cough Syrup',
  'Vitamin D3',
];
