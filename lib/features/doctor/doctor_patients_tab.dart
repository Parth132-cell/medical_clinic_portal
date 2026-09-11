// lib/features/doctor/doctor_patients_tab.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Doctor patient list and the review pane.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────


import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../services/clinic_controller.dart';
import '../../features/doctor/patient_history_panel.dart';
import '../../features/prescriptions/doctor_review_form.dart';
import '../../features/prescriptions/medicine_row.dart';

// ─────────────────────────────────────────────────────────────────────────────
// DOCTOR PATIENTS TAB
// ─────────────────────────────────────────────────────────────────────────────
class DoctorPatientsTab extends StatelessWidget {
  const DoctorPatientsTab({
    super.key,
    required this.controller,
    required this.selectedRecordId,
    required this.medicineDraft,
    required this.notesController,
    required this.selectedFeeMode,
    required this.customFeeController,
    required this.onFeeChanged,
    required this.onRecordSelected,
    required this.onMedicineChanged,
  });

  final ClinicController controller;
  final String? selectedRecordId;
  final List<MedicineEntryDraft> medicineDraft;
  final TextEditingController notesController;
  final String selectedFeeMode;
  final TextEditingController customFeeController;
  final ValueChanged<String> onFeeChanged;
  final ValueChanged<PatientRecord> onRecordSelected;
  final VoidCallback onMedicineChanged;

  @override
  Widget build(BuildContext context) {
    final records = controller.records;
    final selected = records.cast<PatientRecord?>().firstWhere(
      (r) => r?.id == selectedRecordId,
      orElse: () => null,
    );
    final isNarrow = MediaQuery.of(context).size.width < 700;

    // On narrow screens, show list OR detail (not side by side)
    if (isNarrow) {
      if (selected != null) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => onRecordSelected(
                    records.firstWhere((r) => r.id == selectedRecordId),
                  ),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Back to list'),
                ),
              ),
              PatientHistoryPanel(controller: controller, record: selected),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: DoctorReviewForm(
                    record: selected,
                    controller: controller,
                    medicineDraft: medicineDraft,
                    notesController: notesController,
                    selectedFeeMode: selectedFeeMode,
                    customFeeController: customFeeController,
                    onFeeChanged: onFeeChanged,
                    onMedicineChanged: onMedicineChanged,
                  ),
                ),
              ),
            ],
          ),
        );
      }
      return _buildPatientList(context, records, isNarrow: true);
    }

    return Row(
      children: [
        Expanded(
          flex: 5,
          child: _buildPatientList(context, records, isNarrow: false),
        ),
        Expanded(
          flex: 7,
          child: selected == null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.arrow_back,
                        size: 48,
                        color: AppColors.textSecondary.withValues(alpha: 0.5),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Select a patient to review',
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: Column(
                      children: [
                        PatientHistoryPanel(
                          controller: controller,
                          record: selected,
                        ),
                        const SizedBox(height: 16),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: DoctorReviewForm(
                              record: selected,
                              controller: controller,
                              medicineDraft: medicineDraft,
                              notesController: notesController,
                              selectedFeeMode: selectedFeeMode,
                              customFeeController: customFeeController,
                              onFeeChanged: onFeeChanged,
                              onMedicineChanged: onMedicineChanged,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildPatientList(
    BuildContext context,
    List<PatientRecord> records, {
    required bool isNarrow,
  }) {
    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'Incoming Cases (${records.length})',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          Expanded(
            child: records.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.inbox_outlined,
                          size: 48,
                          color: AppColors.textSecondary.withValues(alpha: 0.5),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No incoming cases',
                          style: Theme.of(context).textTheme.bodyLarge
                              ?.copyWith(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: records.length,
                    itemBuilder: (context, i) {
                      final r = records[i];
                      final isSelected = r.id == selectedRecordId;
                      return Card(
                        color: isSelected ? AppColors.primaryLight : null,
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        child: ListTile(
                          onTap: () => onRecordSelected(r),
                          contentPadding: const EdgeInsets.all(12),
                          title: Text(
                            r.patientName,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.caseDescription,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (r.followUpDate != null)
                                Text(
                                  '🔁 Follow-up: ${r.formattedFollowUpDate}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.warning,
                                  ),
                                ),
                            ],
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              r.caseType,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
