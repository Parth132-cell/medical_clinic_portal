// lib/features/reception/follow_ups_tab.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Follow-ups due, overdue and upcoming.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────


import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../services/clinic_controller.dart';

// ─────────────────────────────────────────────────────────────────────────────
// FOLLOW-UPS TAB
// ─────────────────────────────────────────────────────────────────────────────
class FollowUpsTab extends StatelessWidget {
  const FollowUpsTab({super.key, required this.controller});
  final ClinicController controller;

  @override
  Widget build(BuildContext context) {
    final all = controller.records.where((r) => r.followUpDate != null).toList()
      ..sort((a, b) {
        final sa = _sortKey(a.followUpStatus);
        final sb = _sortKey(b.followUpStatus);
        if (sa != sb) return sa.compareTo(sb);
        return a.followUpDate!.compareTo(b.followUpDate!);
      });

    if (all.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.event_available_outlined,
              size: 56,
              color: AppColors.textSecondary.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 16),
            Text(
              'No follow-ups scheduled',
              style: Theme.of(
                context,
              ).textTheme.bodyLarge?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Follow-up Tracker',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        FollowUpLegend(),
        const SizedBox(height: 20),
        ...all.map((r) => FollowUpCard(record: r, controller: controller)),
      ],
    );
  }

  int _sortKey(FollowUpStatus s) {
    switch (s) {
      case FollowUpStatus.overdue:
        return 0;
      case FollowUpStatus.today:
        return 1;
      case FollowUpStatus.upcoming:
        return 2;
      case FollowUpStatus.none:
        return 3;
    }
  }
}

class FollowUpLegend extends StatelessWidget {
  const FollowUpLegend({super.key});

  @override
  Widget build(BuildContext context) {
    return const Wrap(
      spacing: 16,
      children: [
        LegendChip(color: AppColors.overdue, label: 'Overdue'),
        LegendChip(color: AppColors.today, label: 'Today'),
        LegendChip(color: AppColors.upcoming, label: 'Upcoming'),
      ],
    );
  }
}

class LegendChip extends StatelessWidget {
  const LegendChip({super.key, required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

class FollowUpCard extends StatelessWidget {
  const FollowUpCard({
    super.key,
    required this.record,
    required this.controller,
    this.compact = false,
  });
  final PatientRecord record;
  final ClinicController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final status = record.followUpStatus;
    Color borderColor;
    Color bgColor;
    String badge;
    IconData badgeIcon;

    switch (status) {
      case FollowUpStatus.overdue:
        borderColor = AppColors.overdue;
        bgColor = AppColors.overdueLight;
        badge = 'Overdue';
        badgeIcon = Icons.warning_amber_rounded;
        break;
      case FollowUpStatus.today:
        borderColor = AppColors.today;
        bgColor = AppColors.todayLight;
        badge = 'Today';
        badgeIcon = Icons.today;
        break;
      default:
        borderColor = AppColors.upcoming;
        bgColor = AppColors.upcomingLight;
        badge = 'Upcoming';
        badgeIcon = Icons.schedule;
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor.withValues(alpha: 0.5), width: 1.5),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: bgColor.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(12),
        ),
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
                      const SizedBox(height: 2),
                      Text(
                        'Appt: ${record.appointmentNumber} • ${record.phoneNumber}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: borderColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: borderColor.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(badgeIcon, size: 14, color: borderColor),
                      const SizedBox(width: 4),
                      Text(
                        badge,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: borderColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 14,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Follow-up: ${record.formattedFollowUpDate}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (record.reminderSent) ...[
                  const SizedBox(width: 10),
                  const Icon(
                    Icons.check_circle,
                    size: 14,
                    color: AppColors.success,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Reminder Sent',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: AppColors.success),
                  ),
                ],
              ],
            ),
            if (!compact) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => controller.sendFollowUpReminder(record),
                icon: const Icon(Icons.phone, size: 16),
                label: const Text('Send Reminder'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: borderColor,
                  side: BorderSide(color: borderColor.withValues(alpha: 0.5)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
