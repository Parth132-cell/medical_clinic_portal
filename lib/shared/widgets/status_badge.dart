// lib/shared/widgets/status_badge.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The small coloured pill that carries a status.
//
//  WHY IT IS SHARED AND NOT PER-SCREEN:
//    The same appointment status appears on the day book, the queue dashboard,
//    the doctor's control screen and the patient history panel. Four
//    implementations would drift, and a status that is orange in one place and
//    red in another is actively misleading in a clinic.
//
//  WHY THE COLOUR MAPPING LIVES HERE:
//    Colour is the whole point of the badge, so the status → colour decision is
//    the widget's job. The alternative — every caller passing a colour — is how
//    "completed" ends up green on one screen and grey on the next.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/models/appointment.dart';
import '../../data/models/queue_state.dart';

/// A foreground/background pair. Named rather than two loose Colors so a caller
/// cannot accidentally swap them.
class StatusPalette {
  const StatusPalette(this.foreground, this.background);
  final Color foreground;
  final Color background;
}

StatusPalette paletteForAppointment(AppointmentStatus status) {
  switch (status) {
    case AppointmentStatus.requested:
      return const StatusPalette(AppColors.notified, AppColors.notifiedLight);
    case AppointmentStatus.waitlisted:
      return const StatusPalette(AppColors.skipped, AppColors.skippedLight);
    case AppointmentStatus.scheduled:
      return const StatusPalette(AppColors.upcoming, AppColors.upcomingLight);
    case AppointmentStatus.confirmed:
      return const StatusPalette(AppColors.primary, AppColors.primaryLight);
    case AppointmentStatus.checkedIn:
      return const StatusPalette(AppColors.ready, AppColors.readyLight);
    case AppointmentStatus.inConsultation:
      return const StatusPalette(
        AppColors.inConsultation,
        AppColors.inConsultationLight,
      );
    case AppointmentStatus.completed:
      return const StatusPalette(AppColors.success, AppColors.successLight);
    case AppointmentStatus.cancelled:
      return const StatusPalette(AppColors.error, AppColors.errorLight);
    case AppointmentStatus.noShow:
      return const StatusPalette(AppColors.noShow, AppColors.noShowLight);
    case AppointmentStatus.rescheduled:
      return const StatusPalette(AppColors.warning, AppColors.warningLight);
  }
}

StatusPalette paletteForQueue(QueueState state) {
  switch (state) {
    case QueueState.waiting:
      return const StatusPalette(AppColors.waiting, AppColors.waitingLight);
    case QueueState.notified:
      return const StatusPalette(AppColors.notified, AppColors.notifiedLight);
    case QueueState.ready:
      return const StatusPalette(AppColors.ready, AppColors.readyLight);
    case QueueState.inConsultation:
      return const StatusPalette(
        AppColors.inConsultation,
        AppColors.inConsultationLight,
      );
    case QueueState.completed:
      return const StatusPalette(AppColors.success, AppColors.successLight);
    case QueueState.skipped:
      return const StatusPalette(AppColors.skipped, AppColors.skippedLight);
    case QueueState.noShow:
      return const StatusPalette(AppColors.noShow, AppColors.noShowLight);
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.palette,
    this.icon,
    this.dense = false,
  });

  /// Badge for an appointment status, with its label and colour already
  /// resolved — so no caller has to remember either.
  StatusBadge.appointment(AppointmentStatus status, {Key? key, bool dense = false})
    : this(
        key: key,
        label: status.label,
        palette: paletteForAppointment(status),
        dense: dense,
      );

  StatusBadge.queue(QueueState state, {Key? key, bool dense = false})
    : this(
        key: key,
        label: _queueLabel(state),
        palette: paletteForQueue(state),
        dense: dense,
      );

  final String label;
  final StatusPalette palette;
  final IconData? icon;
  final bool dense;

  static String _queueLabel(QueueState state) {
    switch (state) {
      case QueueState.waiting:
        return 'Waiting';
      case QueueState.notified:
        return 'Notified';
      case QueueState.ready:
        return 'Ready';
      case QueueState.inConsultation:
        return 'In consultation';
      case QueueState.completed:
        return 'Completed';
      case QueueState.skipped:
        return 'Skipped';
      case QueueState.noShow:
        return 'No show';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? AppSpacing.sm : AppSpacing.md,
        vertical: dense ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 11 : 13, color: palette.foreground),
            const SizedBox(width: AppSpacing.xs),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: dense ? 10.5 : 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              color: palette.foreground,
            ),
          ),
        ],
      ),
    );
  }
}
