// lib/features/doctor/doctor_dashboard.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Doctor landing tab.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────


import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../services/clinic_controller.dart';
import '../../shared/widgets/stat_card.dart';

// ─────────────────────────────────────────────────────────────────────────────
// DOCTOR DASHBOARD
// ─────────────────────────────────────────────────────────────────────────────
class DoctorDashboard extends StatelessWidget {
  const DoctorDashboard({super.key, required this.controller});
  final ClinicController controller;

  @override
  Widget build(BuildContext context) {
    final stats = controller.getDashboardStats();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Doctor Dashboard',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _formattedDate(),
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              StatCard(
                title: 'Patients Seen Today',
                value: '${stats.completedCases}',
                icon: Icons.people_outline,
                color: AppColors.primary,
                bgColor: AppColors.primaryLight,
              ),
              StatCard(
                title: 'Total Revenue Today',
                value: 'Rs ${stats.totalRevenue.toStringAsFixed(0)}',
                icon: Icons.currency_rupee,
                color: AppColors.success,
                bgColor: AppColors.successLight,
              ),
              StatCard(
                title: 'Prescriptions Given',
                value: '${stats.totalPrescriptions}',
                icon: Icons.medical_information_outlined,
                color: AppColors.secondary,
                bgColor: AppColors.secondaryLight,
              ),
              StatCard(
                title: 'Pending Cases',
                value: '${stats.pendingCases}',
                icon: Icons.pending_actions_outlined,
                color: AppColors.warning,
                bgColor: AppColors.warningLight,
              ),
            ],
          ),
          const SizedBox(height: 28),
          RecentPatientsSection(controller: controller),
        ],
      ),
    );
  }

  String _formattedDate() {
    final now = DateTime.now();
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
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return '${days[now.weekday - 1]}, ${now.day} ${months[now.month - 1]} ${now.year}';
  }
}

class RecentPatientsSection extends StatelessWidget {
  const RecentPatientsSection({super.key, required this.controller});
  final ClinicController controller;

  @override
  Widget build(BuildContext context) {
    final histories = controller.getAllPatientHistories();
    final returning = histories.values.where((h) => h.isReturning).toList()
      ..sort(
        (a, b) => b.visits.first.createdAt.compareTo(a.visits.first.createdAt),
      );

    if (returning.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Returning Patients',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        ...returning
            .take(5)
            .map(
              (h) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primaryLight,
                    child: Text(
                      h.patientName.isNotEmpty
                          ? h.patientName[0].toUpperCase()
                          : '?',
                      style: const TextStyle(
                        color: AppColors.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  title: Text(
                    h.patientName,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${h.visitCount} visits • Total paid: Rs ${h.totalFeePaid.toStringAsFixed(0)}',
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.secondaryLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${h.visitCount} visits',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.secondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
