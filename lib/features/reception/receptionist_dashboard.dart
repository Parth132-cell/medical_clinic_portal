// lib/features/reception/receptionist_dashboard.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Receptionist landing tab.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────


import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../services/clinic_controller.dart';
import '../../shared/widgets/stat_card.dart';
import '../../features/reception/follow_ups_tab.dart';

// ─────────────────────────────────────────────────────────────────────────────
// RECEPTIONIST DASHBOARD
// ─────────────────────────────────────────────────────────────────────────────
class ReceptionistDashboard extends StatelessWidget {
  const ReceptionistDashboard({super.key, required this.controller});
  final ClinicController controller;

  @override
  Widget build(BuildContext context) {
    final stats = controller.getDashboardStats();
    final followUps = controller.getTodayFollowUps();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Today\'s Overview',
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
                title: 'Total Patients Today',
                value: '${stats.totalToday}',
                icon: Icons.people_outline,
                color: AppColors.primary,
                bgColor: AppColors.primaryLight,
              ),
              StatCard(
                title: 'Follow-ups Today',
                value: '${stats.followUpsToday}',
                icon: Icons.event_repeat,
                color: AppColors.warning,
                bgColor: AppColors.warningLight,
              ),
              StatCard(
                title: 'Pending Cases',
                value: '${stats.pendingCases}',
                icon: Icons.pending_actions_outlined,
                color: AppColors.error,
                bgColor: AppColors.errorLight,
              ),
              StatCard(
                title: 'Completed Cases',
                value: '${stats.completedCases}',
                icon: Icons.check_circle_outline,
                color: AppColors.success,
                bgColor: AppColors.successLight,
              ),
            ],
          ),
          if (followUps.isNotEmpty) ...[
            const SizedBox(height: 28),
            Text(
              'Pending Follow-ups',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            ...followUps
                .take(3)
                .map(
                  (r) => FollowUpCard(
                    record: r,
                    controller: controller,
                    compact: true,
                  ),
                ),
          ],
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
