// lib/features/prescriptions/doctor_review_form.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Write and confirm a prescription.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../services/clinic_controller.dart';
import '../../features/prescriptions/medicine_row.dart';

// ─────────────────────────────────────────────────────────────────────────────
// DOCTOR REVIEW FORM
// ─────────────────────────────────────────────────────────────────────────────
class DoctorReviewForm extends StatefulWidget {
  const DoctorReviewForm({
    super.key,
    required this.record,
    required this.controller,
    required this.medicineDraft,
    required this.notesController,
    required this.selectedFeeMode,
    required this.customFeeController,
    required this.onFeeChanged,
    required this.onMedicineChanged,
  });

  final PatientRecord record;
  final ClinicController controller;
  final List<MedicineEntryDraft> medicineDraft;
  final TextEditingController notesController;
  final String selectedFeeMode;
  final TextEditingController customFeeController;
  final ValueChanged<String> onFeeChanged;
  final VoidCallback onMedicineChanged;

  @override
  State<DoctorReviewForm> createState() => _DoctorReviewFormState();
}

class _DoctorReviewFormState extends State<DoctorReviewForm> {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildPatientInfo(),
        const SizedBox(height: 24),
        _buildCaseSection(),
        const SizedBox(height: 24),
        _buildNotesSection(),
        const SizedBox(height: 24),
        _buildMedicinesSection(),
        const SizedBox(height: 24),
        _buildFeeSection(),
        const SizedBox(height: 24),
        _buildFollowUpSection(),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _confirm,
            icon: const Icon(Icons.check_circle),
            label: const Text('Confirm Prescription'),
          ),
        ),
      ],
    );
  }

  Widget _buildPatientInfo() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Patient Information',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _infoRow('Name:', widget.record.patientName),
              _infoRow('Patient ID:', widget.record.patientId),
              _infoRow('Age:', '${widget.record.age} years'),
              _infoRow('Phone:', widget.record.phoneNumber),
              _infoRow('Appointment:', widget.record.appointmentNumber),
              _infoRow('Received:', widget.record.formattedCreatedAt),
              if (widget.record.followUpDate != null)
                _infoRow('Follow-up:', widget.record.formattedFollowUpDate!),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCaseSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Case Description',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surfaceLight,
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(widget.record.caseDescription),
        ),
      ],
    );
  }

  Widget _buildNotesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Doctor Notes',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: widget.notesController,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'Add diagnosis, observations, and notes',
          ),
        ),
      ],
    );
  }

  Widget _buildMedicinesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Medicines',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const Spacer(),
            OutlinedButton.icon(
              onPressed: _addMedicine,
              icon: const Icon(Icons.add),
              label: const Text('Add Medicine'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (widget.medicineDraft.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.warningLight,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppColors.warning.withValues(alpha: 0.3),
              ),
            ),
            child: const Text(
              'No medicines added yet',
              style: TextStyle(color: AppColors.warning),
            ),
          )
        else
          Column(
            children: widget.medicineDraft.asMap().entries.map((entry) {
              return MedicineRow(
                draft: entry.value,
                onChanged: widget.onMedicineChanged,
                onDelete: () =>
                    setState(() => widget.medicineDraft.removeAt(entry.key)),
                clinicCode: widget.controller.clinicId,
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _buildFeeSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Consultation Fee',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: widget.selectedFeeMode,
                decoration: const InputDecoration(labelText: 'Select Fee'),
                items: const [
                  DropdownMenuItem(value: '500', child: Text('Rs 500')),
                  DropdownMenuItem(value: '1000', child: Text('Rs 1000')),
                  DropdownMenuItem(
                    value: 'custom',
                    child: Text('Custom Amount'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) widget.onFeeChanged(v);
                },
              ),
            ),
            if (widget.selectedFeeMode == 'custom') ...[
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: widget.customFeeController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Custom Amount',
                    hintText: 'Enter amount in Rs',
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildFollowUpSection() {
    final hasFollowUp = widget.record.followUpDate != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: hasFollowUp ? AppColors.warningLight : AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: hasFollowUp
              ? AppColors.warning.withValues(alpha: 0.4)
              : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.event_repeat,
                color: AppColors.warning,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                'Follow-up Appointment',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const Spacer(),
              if (hasFollowUp)
                TextButton.icon(
                  onPressed: () =>
                      widget.controller.clearFollowUp(widget.record.id),
                  icon: const Icon(Icons.clear, size: 16),
                  label: const Text('Clear'),
                  style: TextButton.styleFrom(foregroundColor: AppColors.error),
                ),
            ],
          ),
          if (hasFollowUp) ...[
            const SizedBox(height: 8),
            Text(
              'Scheduled: ${widget.record.formattedFollowUpDate}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'Set follow-up in:',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FollowUpChip(label: '1 Day', onTap: () => _setFollowUp(1)),
              FollowUpChip(label: '3 Days', onTap: () => _setFollowUp(3)),
              FollowUpChip(label: '7 Days', onTap: () => _setFollowUp(7)),
              FollowUpChip(label: '📅 Custom', onTap: _pickCustomDate),
            ],
          ),
        ],
      ),
    );
  }

  void _setFollowUp(int days) {
    widget.controller.setFollowUp(
      recordId: widget.record.id,
      followUpDate: DateTime.now().add(Duration(days: days)),
    );
    setState(() {});
  }

  Future<void> _pickCustomDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 7)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Select Follow-up Date',
    );
    if (picked != null) {
      widget.controller.setFollowUp(
        recordId: widget.record.id,
        followUpDate: picked,
      );
      setState(() {});
    }
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _addMedicine() {
    setState(() => widget.medicineDraft.add(MedicineEntryDraft()));
  }

  Future<void> _confirm() async {
    final medicines = widget.medicineDraft
        .where((d) => d.medicine != null && d.dosage != null)
        .map((d) => PrescriptionMedicine(name: d.medicine!, dosage: d.dosage!))
        .toList();

    if (medicines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('✗ Please add at least one medicine with dosage'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    final fee = widget.selectedFeeMode == 'custom'
        ? (double.tryParse(widget.customFeeController.text.trim()) ?? 0)
        : (double.tryParse(widget.selectedFeeMode) ?? 0);

    if (fee <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('✗ Please provide a valid consultation fee'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    await widget.controller.confirmPrescription(
      recordId: widget.record.id,
      doctorNotes: widget.notesController.text.trim(),
      medicines: medicines,
      consultationFee: fee,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('✓ Prescription confirmed and sent to receptionist'),
          backgroundColor: AppColors.success,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// FOLLOW-UP CHIP
// ─────────────────────────────────────────────────────────────────────────────
class FollowUpChip extends StatelessWidget {
  const FollowUpChip({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.warning.withValues(alpha: 0.5)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 4,
            ),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AppColors.warning,
          ),
        ),
      ),
    );
  }
}
