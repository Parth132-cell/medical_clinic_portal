// lib/shared/widgets/patient_card.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Patient list tile and the prescription preview.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../services/clinic_controller.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PATIENT CARD (Receptionist queue)
// ─────────────────────────────────────────────────────────────────────────────
class PatientCard extends StatelessWidget {
  const PatientCard({super.key, required this.record, required this.controller});
  final PatientRecord record;
  final ClinicController controller;

  @override
  Widget build(BuildContext context) {
    final isConfirmed = record.status == RecordStatus.confirmed;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        record.patientName,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'ID: ${record.patientId} • Appt: ${record.appointmentNumber}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: isConfirmed
                        ? AppColors.successLight
                        : AppColors.warningLight,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    record.statusLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isConfirmed
                          ? AppColors.success
                          : AppColors.warning,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              record.caseDescription,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (record.followUpDate != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.event_repeat,
                    size: 14,
                    color: _followUpColor(record.followUpStatus),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Follow-up: ${record.formattedFollowUpDate}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: _followUpColor(record.followUpStatus),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
            if (isConfirmed && record.prescription != null) ...[
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              PrescriptionPreview(prescription: record.prescription!),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                if (isConfirmed && record.prescription != null) ...[
                  OutlinedButton.icon(
                    onPressed: () => _openPdf(context),
                    icon: const Icon(Icons.picture_as_pdf),
                    label: const Text('View PDF'),
                  ),
                  const SizedBox(width: 8),
                ],
                OutlinedButton.icon(
                  onPressed: () => _sendReminder(context),
                  icon: const Icon(Icons.phone),
                  label: const Text('Send Reminder'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Color _followUpColor(FollowUpStatus s) {
    switch (s) {
      case FollowUpStatus.overdue:
        return AppColors.overdue;
      case FollowUpStatus.today:
        return AppColors.today;
      case FollowUpStatus.upcoming:
        return AppColors.upcoming;
      case FollowUpStatus.none:
        return AppColors.textSecondary;
    }
  }

  /// Opening the PDF can fail (no viewer installed, blocked popup on web,
  /// storage/IO error). This used to be swallowed inside FirebaseBridge, so
  /// the button simply did nothing and the doctor had no idea why.
  Future<void> _openPdf(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await controller.openPrescription(record);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not open the prescription PDF. $e'),
          backgroundColor: AppColors.warning,
        ),
      );
    }
  }

  void _sendReminder(BuildContext context) {
    final launched = controller.sendWhatsAppReminder(record);
    if (!launched) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add a valid patient phone number first.'),
          backgroundColor: AppColors.warning,
        ),
      );
    }
  }
}

class PrescriptionPreview extends StatelessWidget {
  const PrescriptionPreview({super.key, required this.prescription});
  final Prescription prescription;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Prescription Summary',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          ...prescription.medicines
              .take(2)
              .map(
                (m) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '• ${m.name} - ${m.dosage}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
          if (prescription.medicines.length > 2)
            Text(
              '• +${prescription.medicines.length - 2} more medicine(s)',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic),
            ),
          const SizedBox(height: 8),
          Text(
            'Fee: Rs ${prescription.consultationFee.toStringAsFixed(0)}',
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
