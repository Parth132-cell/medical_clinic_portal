// lib/features/clinic/doctor_editor_sheet.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Add or edit one doctor, including their weekly schedule.
//
//  THE SCHEDULE EDITOR IS THE REASON THIS IS A FULL SHEET:
//    A doctor's working hours drive appointment slots and the waiting-time
//    estimate, and clinics in this product's market almost all run a split
//    shift (morning and evening, with a long break). A single open/close pair
//    cannot express that, so each day holds a list of windows.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';

import '../../core/auth/session.dart';
import '../../core/errors/app_failure.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/models/doctor.dart';
import '../../data/models/working_hours.dart';
import '../../data/repositories/doctor_repository.dart';
import '../../shared/widgets/failure_view.dart';
import '../../shared/widgets/form_section.dart';
import '../../shared/widgets/sheet_chrome.dart';

/// Returns true when a doctor was created or updated.
Future<bool?> showDoctorEditor(
  BuildContext context, {
  required Session session,
  Doctor? existing,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => DoctorEditorSheet(session: session, existing: existing),
  );
}

class DoctorEditorSheet extends StatefulWidget {
  const DoctorEditorSheet({super.key, required this.session, this.existing});

  final Session session;
  final Doctor? existing;

  @override
  State<DoctorEditorSheet> createState() => _DoctorEditorSheetState();
}

class _DoctorEditorSheetState extends State<DoctorEditorSheet> {
  static const DoctorRepository _repo = DoctorRepository();

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _qualification;
  late final TextEditingController _registrationNumber;
  late final TextEditingController _specialization;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _room;
  late final TextEditingController _consultationMinutes;

  late Map<int, List<WorkingWindow>> _schedule;
  bool _isSaving = false;

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    final d = widget.existing;
    _name = TextEditingController(text: d?.name ?? '');
    _qualification = TextEditingController(text: d?.qualification ?? '');
    _registrationNumber = TextEditingController(
      text: d?.registrationNumber ?? '',
    );
    _specialization = TextEditingController(text: d?.specialization ?? '');
    _phone = TextEditingController(text: d?.phone ?? '');
    _email = TextEditingController(text: d?.email ?? '');
    _room = TextEditingController(text: d?.roomNumber ?? '');
    _consultationMinutes = TextEditingController(
      text: (d?.consultationMinutes ?? Doctor.defaultConsultationMinutes)
          .toString(),
    );

    // A new doctor starts on the clinic's default split shift rather than a
    // blank week — an empty schedule means no bookable slots at all, which is
    // never what someone adding a doctor intends.
    final source = _isNew
        ? WorkingHours.defaultSchedule
        : (d!.workingHours.byWeekday.isEmpty
              ? WorkingHours.defaultSchedule
              : d.workingHours);
    _schedule = {
      for (final entry in source.byWeekday.entries)
        entry.key: List<WorkingWindow>.of(entry.value),
    };
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _qualification,
      _registrationNumber,
      _specialization,
      _phone,
      _email,
      _room,
      _consultationMinutes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSaving = true);

    final cleaned = <int, List<WorkingWindow>>{};
    _schedule.forEach((day, windows) {
      final valid = windows.where((w) => w.isValid).toList()
        ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
      if (valid.isNotEmpty) cleaned[day] = valid;
    });

    final draft = Doctor(
      id: widget.existing?.id ?? '',
      clinicId: widget.session.clinicId,
      name: _name.text.trim(),
      userId: widget.existing?.userId,
      qualification: _qualification.text.trim(),
      registrationNumber: _registrationNumber.text.trim(),
      specialization: _specialization.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      roomNumber: _room.text.trim(),
      signatureUrl: widget.existing?.signatureUrl ?? '',
      photoUrl: widget.existing?.photoUrl ?? '',
      consultationMinutes:
          int.tryParse(_consultationMinutes.text.trim()) ??
          Doctor.defaultConsultationMinutes,
      workingHours: WorkingHours(cleaned),
      active: widget.existing?.active ?? true,
      createdAt: widget.existing?.createdAt,
    );

    try {
      final context_ = widget.session.requireContext();
      if (_isNew) {
        await _repo.create(context_, draft);
      } else {
        await _repo.update(context_, draft);
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      showFailure(context, e);
    }
  }

  Future<void> _addWindow(int weekday) async {
    final window = await _pickWindow(context);
    if (window == null) return;
    setState(() {
      final list = _schedule.putIfAbsent(weekday, () => []);
      list
        ..add(window)
        ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    });
  }

  void _removeWindow(int weekday, int index) {
    setState(() {
      final list = _schedule[weekday];
      if (list == null) return;
      list.removeAt(index);
      if (list.isEmpty) _schedule.remove(weekday);
    });
  }

  /// Copies Monday's windows to every other day that already has some, which is
  /// how nearly every clinic's week is actually shaped.
  void _applyMondayToAll() {
    final monday = _schedule[DateTime.monday];
    if (monday == null || monday.isEmpty) return;
    setState(() {
      for (var day = DateTime.tuesday; day <= DateTime.saturday; day++) {
        _schedule[day] = List<WorkingWindow>.of(monday);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.5,
      builder: (_, scrollController) => Form(
        key: _formKey,
        child: Column(
          children: [
            SheetHeader(
              title: _isNew ? 'Add doctor' : 'Edit doctor',
              onClose: () => Navigator.pop(context, false),
            ),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  AppFormSection(
                    title: 'Professional details',
                    subtitle: 'Printed on every prescription this doctor '
                        'issues.',
                    children: [
                      AppTextField(
                        controller: _name,
                        label: 'Full name',
                        hint: 'Anita Shah',
                        prefixIcon: Icons.person_outline,
                        textCapitalization: TextCapitalization.words,
                        helper: '"Dr." is added automatically.',
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'The doctor needs a name.'
                            : null,
                      ),
                      AppFormRow(
                        left: AppTextField(
                          controller: _qualification,
                          label: 'Qualification',
                          hint: 'MBBS, MD',
                        ),
                        right: AppTextField(
                          controller: _specialization,
                          label: 'Specialization',
                          hint: 'General Medicine',
                          textCapitalization: TextCapitalization.words,
                        ),
                      ),
                      AppTextField(
                        controller: _registrationNumber,
                        label: 'Medical registration number',
                        hint: 'MH-2011-55231',
                        prefixIcon: Icons.verified_outlined,
                        helper:
                            'Legally required on a prescription in most '
                            'places. Prescribing still works without it, with a '
                            'warning.',
                      ),
                    ],
                  ),
                  AppFormSection(
                    title: 'Consultation',
                    children: [
                      AppFormRow(
                        left: AppTextField(
                          controller: _consultationMinutes,
                          label: 'Typical length (minutes)',
                          keyboardType: TextInputType.number,
                          prefixIcon: Icons.timer_outlined,
                          helper:
                              'Used for booking slots until enough real '
                              'consultations are recorded to measure it.',
                          validator: (v) {
                            final n = int.tryParse((v ?? '').trim());
                            if (n == null) return 'Enter a number of minutes.';
                            if (n <= 0 || n > 8 * 60) {
                              return 'Between 1 minute and 8 hours.';
                            }
                            return null;
                          },
                        ),
                        right: AppTextField(
                          controller: _room,
                          label: 'Room number (optional)',
                          prefixIcon: Icons.meeting_room_outlined,
                          helper: 'Shown to waiting patients.',
                        ),
                      ),
                    ],
                  ),
                  AppFormSection(
                    title: 'Contact',
                    subtitle:
                        'Internal only. Never shown on a public tracking page.',
                    children: [
                      AppFormRow(
                        left: AppTextField(
                          controller: _phone,
                          label: 'Phone (optional)',
                          keyboardType: TextInputType.phone,
                          prefixIcon: Icons.phone_outlined,
                        ),
                        right: AppTextField(
                          controller: _email,
                          label: 'Email (optional)',
                          keyboardType: TextInputType.emailAddress,
                          prefixIcon: Icons.mail_outline,
                        ),
                      ),
                    ],
                  ),
                  _ScheduleSection(
                    schedule: _schedule,
                    onAdd: _addWindow,
                    onRemove: _removeWindow,
                    onApplyMondayToAll: _applyMondayToAll,
                  ),
                  const SizedBox(height: 80),
                ],
              ),
            ),
            SheetFooter(
              isSaving: _isSaving,
              label: _isNew ? 'Add doctor' : 'Save changes',
              onSave: _save,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Schedule editor ──────────────────────────────────────────────────────────

const List<String> _weekdayNames = [
  '',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

class _ScheduleSection extends StatelessWidget {
  const _ScheduleSection({
    required this.schedule,
    required this.onAdd,
    required this.onRemove,
    required this.onApplyMondayToAll,
  });

  final Map<int, List<WorkingWindow>> schedule;
  final void Function(int weekday) onAdd;
  final void Function(int weekday, int index) onRemove;
  final VoidCallback onApplyMondayToAll;

  @override
  Widget build(BuildContext context) {
    final totalWindows = schedule.values.fold<int>(0, (a, b) => a + b.length);
    return AppFormSection(
      title: 'Working hours',
      subtitle:
          'Add one period per shift. A clinic that closes for lunch has two '
          'periods on the same day.',
      children: [
        if (totalWindows == 0)
          Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.md),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.warningLight,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: const Text(
              'With no hours set, this doctor has no bookable appointment '
              'slots. The live queue still works.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
            ),
          ),
        for (var day = DateTime.monday; day <= DateTime.sunday; day++)
          _DayRow(
            weekday: day,
            windows: schedule[day] ?? const [],
            onAdd: () => onAdd(day),
            onRemove: (i) => onRemove(day, i),
          ),
        if ((schedule[DateTime.monday] ?? const []).isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: onApplyMondayToAll,
            icon: const Icon(Icons.copy_all_outlined, size: 16),
            label: const Text('Copy Monday to Tuesday–Saturday'),
          ),
        ],
      ],
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.weekday,
    required this.windows,
    required this.onAdd,
    required this.onRemove,
  });

  final int weekday;
  final List<WorkingWindow> windows;
  final VoidCallback onAdd;
  final void Function(int index) onRemove;

  @override
  Widget build(BuildContext context) {
    final isClosed = windows.isEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _weekdayNames[weekday],
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isClosed
                      ? AppColors.textSecondary
                      : AppColors.textPrimary,
                ),
              ),
            ),
          ),
          Expanded(
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (isClosed)
                  const Padding(
                    padding: EdgeInsets.only(top: 8, bottom: 8),
                    child: Text(
                      'Closed',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                for (var i = 0; i < windows.length; i++)
                  InputChip(
                    label: Text(
                      windows[i].label,
                      style: const TextStyle(fontSize: 12),
                    ),
                    backgroundColor: AppColors.primaryLight,
                    side: BorderSide.none,
                    onDeleted: () => onRemove(i),
                    deleteIconColor: AppColors.textSecondary,
                  ),
                IconButton(
                  onPressed: onAdd,
                  icon: const Icon(Icons.add_circle_outline, size: 20),
                  color: AppColors.primary,
                  tooltip: 'Add a period on ${_weekdayNames[weekday]}',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for a start and an end time, and refuses a window that ends before it
/// begins rather than silently storing one the parser will later discard.
Future<WorkingWindow?> _pickWindow(BuildContext context) async {
  final start = await showTimePicker(
    context: context,
    initialTime: const TimeOfDay(hour: 9, minute: 0),
    helpText: 'Start of the period',
  );
  if (start == null || !context.mounted) return null;

  final end = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: (start.hour + 4).clamp(0, 23), minute: start.minute),
    helpText: 'End of the period',
  );
  if (end == null) return null;

  final startMinutes = start.hour * 60 + start.minute;
  final endMinutes = end.hour * 60 + end.minute;
  if (endMinutes <= startMinutes) {
    if (context.mounted) {
      showFailure(
        context,
        const AppFailure.validation(
          'The end of a period must be after its start.',
        ),
      );
    }
    return null;
  }
  return WorkingWindow(startMinutes: startMinutes, endMinutes: endMinutes);
}
