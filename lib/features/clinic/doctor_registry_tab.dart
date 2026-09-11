// lib/features/clinic/doctor_registry_tab.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The clinic's doctors.
//
//  Everything in Phase 1 hangs off a real doctorId — tokens reset per doctor,
//  the queue is per doctor, the waiting estimate averages one doctor's
//  consultations. This is the screen that creates them.
//
//  DEACTIVATE, NEVER DELETE:
//    A doctor's id is referenced by prescriptions, queue history and analytics.
//    The list therefore offers "deactivate", which hides them from new bookings
//    and leaves every past record intact and attributable.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';

import '../../core/auth/session.dart';
import '../../core/rbac/permission.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/models/doctor.dart';
import '../../data/repositories/doctor_repository.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/failure_view.dart';
import 'doctor_editor_sheet.dart';

class DoctorRegistryTab extends StatefulWidget {
  const DoctorRegistryTab({super.key, required this.session});

  final Session session;

  @override
  State<DoctorRegistryTab> createState() => _DoctorRegistryTabState();
}

class _DoctorRegistryTabState extends State<DoctorRegistryTab> {
  static const DoctorRepository _repo = DoctorRepository();

  List<Doctor> _doctors = const [];
  Object? _error;
  bool _isLoading = true;

  bool get _canManage => widget.session.can(Permission.staffManage);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final doctors = await _repo.readAll(widget.session.requireContext());
      if (!mounted) return;
      setState(() {
        _doctors = doctors;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _isLoading = false;
      });
    }
  }

  Future<void> _openEditor({Doctor? existing}) async {
    final saved = await showDoctorEditor(
      context,
      session: widget.session,
      existing: existing,
    );
    if (saved == true) await _load();
  }

  Future<void> _toggleActive(Doctor doctor) async {
    final reactivating = !doctor.active;
    if (!reactivating) {
      final confirmed = await _confirmDeactivate(doctor);
      if (confirmed != true) return;
    }
    try {
      await _repo.setActive(
        widget.session.requireContext(),
        doctor.id,
        reactivating,
      );
      if (!mounted) return;
      showSuccess(
        context,
        reactivating
            ? '${doctor.displayName} is taking patients again.'
            : '${doctor.displayName} will not appear in new bookings.',
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      showFailure(context, e);
    }
  }

  Future<bool?> _confirmDeactivate(Doctor doctor) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Deactivate this doctor?'),
        content: Text(
          '${doctor.displayName} will stop appearing when booking new '
          'appointments.\n\n'
          'Nothing is deleted — their past prescriptions, queue history and '
          'reports stay exactly as they are, and you can reactivate them at '
          'any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.warning),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return FailureView(error: _error!, onRetry: _load);

    final body = _doctors.isEmpty
        ? EmptyState(
            icon: Icons.local_hospital_outlined,
            title: 'No doctors yet',
            message:
                'Add the doctors who practise here. Appointments, queues and '
                'prescriptions are all organised per doctor.\n\n'
                'Until you add one, the clinic keeps working exactly as it does '
                'now, with a single shared queue.',
            actionLabel: _canManage ? 'Add the first doctor' : null,
            onAction: _canManage ? () => _openEditor() : null,
          )
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                96,
              ),
              itemCount: _doctors.length,
              itemBuilder: (_, i) => _DoctorCard(
                doctor: _doctors[i],
                canManage: _canManage,
                onEdit: () => _openEditor(existing: _doctors[i]),
                onToggleActive: () => _toggleActive(_doctors[i]),
              ),
            ),
          );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: body,
      floatingActionButton: _canManage && _doctors.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add),
              label: const Text('Add doctor'),
            )
          : null,
    );
  }
}

class _DoctorCard extends StatelessWidget {
  const _DoctorCard({
    required this.doctor,
    required this.canManage,
    required this.onEdit,
    required this.onToggleActive,
  });

  final Doctor doctor;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: doctor.active
                      ? AppColors.primaryLight
                      : AppColors.upcomingLight,
                  child: Icon(
                    Icons.local_hospital_outlined,
                    size: 22,
                    color: doctor.active
                        ? AppColors.primary
                        : AppColors.upcoming,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        doctor.nameWithQualification,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: doctor.active
                              ? AppColors.textPrimary
                              : AppColors.textSecondary,
                        ),
                      ),
                      if (doctor.specialization.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          doctor.specialization,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (canManage)
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, size: 20),
                    onSelected: (value) {
                      if (value == 'edit') onEdit();
                      if (value == 'toggle') onToggleActive();
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(
                        value: 'toggle',
                        child: Text(
                          doctor.active ? 'Deactivate' : 'Reactivate',
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (!doctor.active)
                  const _Chip(
                    icon: Icons.pause_circle_outline,
                    label: 'Inactive',
                    color: AppColors.upcoming,
                    background: AppColors.upcomingLight,
                  ),
                _Chip(
                  icon: Icons.schedule,
                  label: '${doctor.consultationMinutes} min slot',
                  color: AppColors.textSecondary,
                  background: AppColors.background,
                ),
                if (doctor.roomNumber.isNotEmpty)
                  _Chip(
                    icon: Icons.meeting_room_outlined,
                    label: 'Room ${doctor.roomNumber}',
                    color: AppColors.textSecondary,
                    background: AppColors.background,
                  ),
                _Chip(
                  icon: doctor.workingHours.byWeekday.isEmpty
                      ? Icons.event_busy_outlined
                      : Icons.event_available_outlined,
                  label: doctor.workingHours.byWeekday.isEmpty
                      ? 'No hours set'
                      : '${doctor.workingHours.byWeekday.length} days a week',
                  color: AppColors.textSecondary,
                  background: AppColors.background,
                ),
              ],
            ),
            // The registration number is a legal requirement on a prescription,
            // so a missing one is surfaced here rather than discovered at the
            // moment a doctor tries to print.
            if (!doctor.canPrescribeCleanly) ...[
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.warningLight,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: AppColors.warning,
                    ),
                    SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'No medical registration number. Prescriptions will '
                        'print without it.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.icon,
    required this.label,
    required this.color,
    required this.background,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: AppSpacing.xs),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
