// lib/features/appointments/widgets/appointment_card.dart
// ─────────────────────────────────────────────────────────────────────────────
//  One booking, as a row in the day book.
//
//  WHAT IS ON THE CARD IS DECIDED BY WHAT THE DESK IS ASKED:
//    "Who is next", "has Mrs Shah arrived", "which doctor". So the time and the
//    status are the two loudest things, the token appears only once it exists,
//    and the case description — which is long and rarely the question — is a
//    single clipped line.
//
//  ONE PRIMARY ACTION, NOT A MENU OF EIGHT:
//    A booking almost always has exactly one sensible next move: confirm it,
//    check them in, start the consultation, finish it. That one is a button;
//    everything else lives behind the overflow so the common path stays a
//    single tap and the destructive paths take deliberate effort.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';

import '../../../core/rbac/permission.dart';
import '../../../core/rbac/permission_matrix.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../data/models/appointment.dart';
import '../../../shared/widgets/status_badge.dart';

/// The things a card can ask the screen to do.
enum AppointmentAction {
  edit,

  /// Give a requested or waitlisted booking its slot (→ scheduled).
  accept,

  /// Record that the patient acknowledged the reminder (→ confirmed).
  confirm,
  checkIn,
  startConsultation,
  completeConsultation,
  noShow,
  cancel,
  history,
  call,
}

class AppointmentCard extends StatelessWidget {
  const AppointmentCard({
    super.key,
    required this.appointment,
    required this.context_,
    required this.onAction,
    this.showDate = false,
  });

  final Appointment appointment;

  /// Named with a trailing underscore because `context` is the BuildContext in
  /// every `build` below, and shadowing it here would be a trap.
  final AuthContext context_;

  final void Function(AppointmentAction action) onAction;

  /// The upcoming and history lists span days, so they need the date; the day
  /// book does not, and repeating it on every row is noise.
  final bool showDate;

  /// The single action the card leads with, or null when the booking is closed.
  _Primary? get _primary {
    switch (appointment.status) {
      case AppointmentStatus.requested:
      case AppointmentStatus.waitlisted:
        // Accept, not confirm: from here the booking has no slot yet, and
        // `requested → confirmed` is not a legal move in the status machine.
        return context_.can(Permission.appointmentCreate)
            ? const _Primary(
                AppointmentAction.accept,
                'Accept',
                Icons.check_circle_outline,
              )
            : null;
      case AppointmentStatus.scheduled:
      case AppointmentStatus.confirmed:
        return context_.can(Permission.queueManage)
            ? const _Primary(
                AppointmentAction.checkIn,
                'Check in',
                Icons.how_to_reg_outlined,
              )
            : null;
      case AppointmentStatus.checkedIn:
        return context_.can(Permission.queueConsult)
            ? const _Primary(
                AppointmentAction.startConsultation,
                'Start',
                Icons.play_arrow_rounded,
              )
            : null;
      case AppointmentStatus.inConsultation:
        return context_.can(Permission.queueConsult)
            ? const _Primary(
                AppointmentAction.completeConsultation,
                'Finish',
                Icons.task_alt,
              )
            : null;
      case AppointmentStatus.completed:
      case AppointmentStatus.cancelled:
      case AppointmentStatus.noShow:
      case AppointmentStatus.rescheduled:
        return null;
    }
  }

  List<_MenuItem> get _menu {
    final items = <_MenuItem>[
      const _MenuItem(
        AppointmentAction.history,
        'Patient history',
        Icons.history,
      ),
    ];
    if (appointment.patientPhone.trim().isNotEmpty) {
      items.add(
        const _MenuItem(AppointmentAction.call, 'Call patient', Icons.call),
      );
    }
    if (!appointment.status.isTerminal &&
        context_.can(Permission.appointmentCreate)) {
      items.insert(
        0,
        const _MenuItem(AppointmentAction.edit, 'Edit', Icons.edit_outlined),
      );
    }
    // Confirming is the reminder being acknowledged, which is a different thing
    // from checking in and is only meaningful before the patient arrives. It
    // lives in the menu because the desk does it far less often than it checks
    // people in.
    if (appointment.status == AppointmentStatus.scheduled &&
        context_.can(Permission.appointmentCreate)) {
      items.add(
        const _MenuItem(
          AppointmentAction.confirm,
          'Mark confirmed',
          Icons.verified_outlined,
        ),
      );
    }
    // A no-show is only meaningful while the booking is still expected, and
    // only for someone who runs the queue.
    if (appointment.status.canTransitionTo(AppointmentStatus.noShow) &&
        context_.can(Permission.queueManage)) {
      items.add(
        const _MenuItem(
          AppointmentAction.noShow,
          'Mark no-show',
          Icons.person_off_outlined,
        ),
      );
    }
    if (appointment.status.canTransitionTo(AppointmentStatus.cancelled) &&
        context_.can(Permission.appointmentCancel)) {
      items.add(
        const _MenuItem(
          AppointmentAction.cancel,
          'Cancel',
          Icons.cancel_outlined,
          isDestructive: true,
        ),
      );
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final primary = _primary;
    final menu = _menu;
    final isDimmed =
        appointment.status.isTerminal &&
        appointment.status != AppointmentStatus.completed;

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        onTap: () => onAction(AppointmentAction.history),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Opacity(
            opacity: isDimmed ? 0.6 : 1,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _TimeBlock(
                      appointment: appointment,
                      showDate: showDate,
                    ),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            appointment.patientName.isEmpty
                                ? 'Unnamed patient'
                                : appointment.patientName,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          _SubtitleLine(appointment: appointment),
                          if (appointment.caseDescription.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              appointment.caseDescription,
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.3,
                                color: AppColors.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        StatusBadge.appointment(appointment.status),
                        if (appointment.isOverdue) ...[
                          const SizedBox(height: AppSpacing.xs),
                          const Text(
                            'Slot passed',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.overdue,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                if (primary != null || menu.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (appointment.cancelledReason.isNotEmpty)
                        Expanded(
                          child: Text(
                            appointment.cancelledReason,
                            style: const TextStyle(
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                              color: AppColors.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      if (primary != null)
                        FilledButton.icon(
                          onPressed: () => onAction(primary.action),
                          icon: Icon(primary.icon, size: 16),
                          label: Text(primary.label),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      if (menu.isNotEmpty)
                        PopupMenuButton<AppointmentAction>(
                          tooltip: 'More',
                          onSelected: onAction,
                          itemBuilder: (_) => [
                            for (final item in menu)
                              PopupMenuItem<AppointmentAction>(
                                value: item.action,
                                child: Row(
                                  children: [
                                    Icon(
                                      item.icon,
                                      size: 17,
                                      color: item.isDestructive
                                          ? AppColors.error
                                          : AppColors.textSecondary,
                                    ),
                                    const SizedBox(width: AppSpacing.md),
                                    Text(
                                      item.label,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        color: item.isDestructive
                                            ? AppColors.error
                                            : AppColors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeBlock extends StatelessWidget {
  const _TimeBlock({required this.appointment, required this.showDate});

  final Appointment appointment;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final palette = paletteForAppointment(appointment.status);
    return Container(
      width: 74,
      padding: const EdgeInsets.symmetric(
        vertical: AppSpacing.sm,
        horizontal: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        children: [
          Text(
            appointment.timeLabel,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: palette.foreground,
            ),
          ),
          if (showDate)
            Text(
              appointment.dateLabel,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 10.5,
                color: AppColors.textSecondary,
              ),
            ),
          // The token only exists after check-in, so its absence is information
          // too: this patient is not in the building yet.
          if (appointment.appointmentNumber.isNotEmpty)
            Text(
              appointment.appointmentNumber.split('-').last,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

class _SubtitleLine extends StatelessWidget {
  const _SubtitleLine({required this.appointment});

  final Appointment appointment;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[
      if (appointment.doctorName.isNotEmpty) appointment.doctorName,
      if (appointment.patientAge != null) '${appointment.patientAge}y',
      if (appointment.caseType.isNotEmpty) appointment.caseType,
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Text(
      parts.join(' · '),
      style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _Primary {
  const _Primary(this.action, this.label, this.icon);
  final AppointmentAction action;
  final String label;
  final IconData icon;
}

class _MenuItem {
  const _MenuItem(
    this.action,
    this.label,
    this.icon, {
    this.isDestructive = false,
  });
  final AppointmentAction action;
  final String label;
  final IconData icon;
  final bool isDestructive;
}
