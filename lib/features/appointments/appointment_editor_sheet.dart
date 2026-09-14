// lib/features/appointments/appointment_editor_sheet.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Book an appointment, or edit one that exists.
//
//  SLOTS ARE OFFERED, NOT TYPED:
//    The doctor's working hours already know when they are in, and the book
//    already knows what is taken. Presenting the free slots as chips means the
//    common booking is three taps and cannot produce a double-booking; the
//    manual time picker stays for the cases a clinic actually has — squeezing
//    someone in, or a doctor whose hours are not configured yet.
//
//  THE SLOT LIST IS LOADED, NOT DERIVED:
//    Someone can pick a date other than the one the book is showing, and the
//    controller only holds one day at a time. Asking it for slots on another
//    date issues a read — so this sheet has a loading state for the chips.
//
//  EDITING DOES NOT MOVE THE BOOKING:
//    Details and slot are separate operations in the repository, with separate
//    permissions and separate rules about terminal bookings. The sheet keeps
//    them separate too, so an edit that only fixes a misspelled name does not
//    need reschedule rights.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/errors/app_failure.dart';
import '../../core/rbac/permission.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_x.dart';
import '../../core/utils/phone_x.dart';
import '../../data/models/appointment.dart';
import '../../data/models/doctor.dart';
import '../../data/repositories/appointment_repository.dart';
import '../../shared/widgets/failure_view.dart';
import '../../shared/widgets/form_section.dart';
import '../../shared/widgets/sheet_chrome.dart';
import 'appointment_controller.dart';

/// Returns true when a booking was created or changed.
Future<bool?> showAppointmentEditor(
  BuildContext context, {
  required AppointmentController controller,
  Appointment? existing,
  DateTime? initialDay,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => AppointmentEditorSheet(
      controller: controller,
      existing: existing,
      initialDay: initialDay,
    ),
  );
}

class AppointmentEditorSheet extends StatefulWidget {
  const AppointmentEditorSheet({
    super.key,
    required this.controller,
    this.existing,
    this.initialDay,
  });

  final AppointmentController controller;
  final Appointment? existing;
  final DateTime? initialDay;

  @override
  State<AppointmentEditorSheet> createState() => _AppointmentEditorSheetState();
}

class _AppointmentEditorSheetState extends State<AppointmentEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _age;
  late final TextEditingController _caseDescription;
  late final TextEditingController _notes;

  late String? _doctorId;
  late DateTime _day;
  DateTime? _slot;
  late String _caseType;

  List<DateTime> _slots = const [];
  bool _isLoadingSlots = false;
  bool _isSaving = false;

  /// Incremented on every slot request; a response whose tag is stale is
  /// dropped. Two quick taps on the date arrows otherwise race, and the slower
  /// read can land last and paint the wrong day's availability.
  int _slotRequest = 0;

  bool get _isNew => widget.existing == null;

  AppointmentController get _c => widget.controller;

  /// The clinic's usual reasons, offered as chips so the field is consistent
  /// enough to report on later without forcing a taxonomy on anyone.
  static const List<String> _caseTypes = [
    'Consultation',
    'Follow-up',
    'Procedure',
    'Report review',
    'Vaccination',
    'Emergency',
  ];

  @override
  void initState() {
    super.initState();
    final a = widget.existing;
    _name = TextEditingController(text: a?.patientName ?? '');
    _phone = TextEditingController(text: a?.patientPhone ?? '');
    _age = TextEditingController(text: a?.patientAge?.toString() ?? '');
    _caseDescription = TextEditingController(text: a?.caseDescription ?? '');
    _notes = TextEditingController(text: a?.notes ?? '');
    _caseType = a?.caseType ?? '';

    _doctorId = a?.doctorId ?? _c.defaultDoctorId;
    // A doctor who has since been deactivated is still the one on the booking,
    // so an edit keeps them — but a new booking never starts on one.
    if (_isNew &&
        _doctorId != null &&
        !_c.activeDoctors.any((d) => d.id == _doctorId)) {
      _doctorId = null;
    }

    _day = startOfDay(a?.scheduledAt ?? widget.initialDay ?? DateTime.now());
    _slot = a?.scheduledAt;
    _loadSlots();
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _age, _caseDescription, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Doctor? get _doctor => _c.doctorById(_doctorId);

  /// True when the slot has been moved away from where the booking already is.
  bool get _slotMoved {
    final original = widget.existing?.scheduledAt;
    final chosen = _slot;
    if (original == null || chosen == null) return false;
    return !chosen.isAtSameMomentAs(original);
  }

  bool get _canReschedule =>
      _c.context.can(Permission.appointmentReschedule);

  Future<void> _loadSlots() async {
    final doctor = _doctor;
    if (doctor == null) {
      setState(() {
        _slots = const [];
        _isLoadingSlots = false;
      });
      return;
    }

    final tag = ++_slotRequest;
    setState(() => _isLoadingSlots = true);
    try {
      final slots = await _c.availableSlots(
        doctor,
        _day,
        excludeId: widget.existing?.id,
      );
      if (!mounted || tag != _slotRequest) return;
      setState(() {
        _slots = slots;
        _isLoadingSlots = false;
      });
    } catch (_) {
      // The chips are a convenience over the manual picker. Failing to load
      // them must not stop someone booking a patient who is standing there.
      if (!mounted || tag != _slotRequest) return;
      setState(() {
        _slots = const [];
        _isLoadingSlots = false;
      });
    }
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      // A year back, because a clinic entering a visit it forgot to record is
      // a real thing; two years forward for annual follow-ups.
      firstDate: startOfDay(now).subtract(const Duration(days: 365)),
      lastDate: startOfDay(now).add(const Duration(days: 730)),
    );
    if (picked == null) return;
    setState(() {
      _day = startOfDay(picked);
      // The old slot was a time on the old day. Keeping it would silently book
      // the patient on a date nobody chose.
      _slot = _sameTimeOn(_day, _slot);
    });
    await _loadSlots();
  }

  Future<void> _pickTime() async {
    final base = _slot ?? DateTime(_day.year, _day.month, _day.day, 10);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: base.hour, minute: base.minute),
      helpText: 'Appointment time',
    );
    if (picked == null) return;
    setState(() {
      _slot = DateTime(
        _day.year,
        _day.month,
        _day.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  /// Carries a chosen time onto a new date, so changing the day does not throw
  /// the time away.
  static DateTime? _sameTimeOn(DateTime day, DateTime? previous) {
    if (previous == null) return null;
    return DateTime(
      day.year,
      day.month,
      day.day,
      previous.hour,
      previous.minute,
    );
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final slot = _slot;
    if (slot == null) {
      showFailure(
        context,
        const AppFailure.validation(
          'Pick a time for the appointment — a free slot, or "Other time".',
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    final age = int.tryParse(_age.text.trim());

    try {
      if (_isNew) {
        await _c.book(
          AppointmentDraft(
            patientName: _name.text.trim(),
            patientPhone: _phone.text.trim(),
            patientAge: age,
            doctorId: _doctorId ?? '',
            doctorName: _doctor?.displayName ?? '',
            scheduledAt: slot,
            durationMinutes: _doctor?.consultationMinutes,
            caseDescription: _caseDescription.text.trim(),
            caseType: _caseType,
            notes: _notes.text.trim(),
            source: _c.context.doctorId == null
                ? AppointmentSource.reception
                : AppointmentSource.doctor,
          ),
        );
      } else {
        final existing = widget.existing!;
        // Details first, slot second. If the move fails, the corrected spelling
        // is already saved rather than being lost along with it.
        await _c.updateDetails(
          existing,
          patientName: _name.text.trim(),
          patientPhone: _phone.text.trim(),
          patientAge: age,
          caseDescription: _caseDescription.text.trim(),
          caseType: _caseType,
          notes: _notes.text.trim(),
        );
        if (_slotMoved || _doctorId != existing.doctorId) {
          await _c.reschedule(
            existing,
            scheduledAt: slot,
            doctorId: _doctorId,
          );
        }
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      showFailure(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = !_isNew && !_canReschedule;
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
              title: _isNew ? 'Book an appointment' : 'Edit appointment',
              onClose: () => Navigator.pop(context, false),
            ),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  AppFormSection(
                    title: 'Patient',
                    subtitle:
                        'The phone number is how the reminder reaches them, and '
                        'how this booking is matched to their history.',
                    children: [
                      AppTextField(
                        controller: _name,
                        label: 'Patient name',
                        hint: 'Meera Shah',
                        prefixIcon: Icons.person_outline,
                        textCapitalization: TextCapitalization.words,
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'The appointment needs a patient name.'
                            : null,
                      ),
                      AppFormRow(
                        left: AppTextField(
                          controller: _phone,
                          label: 'Phone',
                          hint: '98765 43210',
                          keyboardType: TextInputType.phone,
                          prefixIcon: Icons.phone_outlined,
                          validator: (v) => isDialablePhone(v ?? '')
                              ? null
                              : 'At least 10 digits.',
                        ),
                        right: AppTextField(
                          controller: _age,
                          label: 'Age (optional)',
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          maxLength: 3,
                          prefixIcon: Icons.cake_outlined,
                        ),
                      ),
                    ],
                  ),
                  _DoctorPicker(
                    doctors: _c.activeDoctors,
                    selectedId: _doctorId,
                    enabled: !locked,
                    onChanged: (id) {
                      setState(() {
                        _doctorId = id;
                        // Slots belong to a doctor. Keeping the old pick would
                        // offer a time the new doctor may not work.
                        _slot = null;
                      });
                      _loadSlots();
                    },
                  ),
                  _SlotSection(
                    day: _day,
                    slots: _slots,
                    selected: _slot,
                    isLoading: _isLoadingSlots,
                    hasDoctor: _doctor != null,
                    doctorWorksToday:
                        _doctor?.workingHours.isWorkingDay(_day) ?? false,
                    enabled: !locked,
                    onPickDay: _pickDay,
                    onPickTime: _pickTime,
                    onShiftDay: (days) {
                      setState(() {
                        _day = _day.add(Duration(days: days));
                        _slot = _sameTimeOn(_day, _slot);
                      });
                      _loadSlots();
                    },
                    onSelect: (slot) => setState(() => _slot = slot),
                  ),
                  _ReasonSection(
                    caseType: _caseType,
                    caseTypes: _caseTypes,
                    description: _caseDescription,
                    notes: _notes,
                    onCaseType: (t) => setState(() => _caseType = t),
                  ),
                  if (locked)
                    const _Notice(
                      icon: Icons.lock_outline,
                      color: AppColors.textSecondary,
                      background: AppColors.waitingLight,
                      text:
                          'You can correct the patient details here, but moving '
                          'an appointment to another slot needs reschedule '
                          'rights.',
                    ),
                  const SizedBox(height: 80),
                ],
              ),
            ),
            SheetFooter(
              isSaving: _isSaving,
              label: _isNew ? 'Book appointment' : 'Save changes',
              onSave: _save,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Doctor ───────────────────────────────────────────────────────────────────

class _DoctorPicker extends StatelessWidget {
  const _DoctorPicker({
    required this.doctors,
    required this.selectedId,
    required this.enabled,
    required this.onChanged,
  });

  final List<Doctor> doctors;
  final String? selectedId;
  final bool enabled;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return AppFormSection(
      title: 'Doctor',
      subtitle: doctors.isEmpty
          ? null
          : 'Their working hours decide which slots are offered below.',
      children: [
        if (doctors.isEmpty)
          const _Notice(
            icon: Icons.local_hospital_outlined,
            color: AppColors.warning,
            background: AppColors.warningLight,
            text:
                'No doctors in the registry yet. The booking is still made, '
                'against the clinic in general — add doctors on the Doctors tab '
                'to get per-doctor slots and queues.',
          )
        else
          DropdownButtonFormField<String?>(
            initialValue: selectedId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Seeing',
              prefixIcon: Icon(
                Icons.medical_services_outlined,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Any available doctor'),
              ),
              for (final d in doctors)
                DropdownMenuItem<String?>(
                  value: d.id,
                  child: Text(
                    d.specialization.trim().isEmpty
                        ? d.displayName
                        : '${d.displayName} · ${d.specialization}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: enabled ? onChanged : null,
          ),
      ],
    );
  }
}

// ── Day + slot ───────────────────────────────────────────────────────────────

class _SlotSection extends StatelessWidget {
  const _SlotSection({
    required this.day,
    required this.slots,
    required this.selected,
    required this.isLoading,
    required this.hasDoctor,
    required this.doctorWorksToday,
    required this.enabled,
    required this.onPickDay,
    required this.onPickTime,
    required this.onShiftDay,
    required this.onSelect,
  });

  final DateTime day;
  final List<DateTime> slots;
  final DateTime? selected;
  final bool isLoading;
  final bool hasDoctor;
  final bool doctorWorksToday;
  final bool enabled;
  final VoidCallback onPickDay;
  final VoidCallback onPickTime;
  final ValueChanged<int> onShiftDay;
  final ValueChanged<DateTime> onSelect;

  /// True when the chosen time is not one of the offered slots — i.e. it came
  /// from the manual picker, and so needs its own chip to remain visible.
  bool get _isCustomTime =>
      selected != null && !slots.any((s) => s.isAtSameMomentAs(selected!));

  @override
  Widget build(BuildContext context) {
    return AppFormSection(
      title: 'When',
      children: [
        Row(
          children: [
            IconButton(
              onPressed: enabled ? () => onShiftDay(-1) : null,
              icon: const Icon(Icons.chevron_left),
              tooltip: 'Previous day',
            ),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: enabled ? onPickDay : null,
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(
                  formatLongDate(day),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            IconButton(
              onPressed: enabled ? () => onShiftDay(1) : null,
              icon: const Icon(Icons.chevron_right),
              tooltip: 'Next day',
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        if (isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: LinearProgressIndicator(minHeight: 2),
          )
        else if (!hasDoctor)
          const _Notice(
            icon: Icons.schedule,
            color: AppColors.textSecondary,
            background: AppColors.waitingLight,
            text:
                'Pick a doctor to see their free slots, or set a time directly '
                'below.',
          )
        else if (!doctorWorksToday)
          const _Notice(
            icon: Icons.event_busy_outlined,
            color: AppColors.warning,
            background: AppColors.warningLight,
            text:
                'This doctor has no working hours on this day. You can still '
                'set a time directly.',
          )
        else if (slots.isEmpty)
          const _Notice(
            icon: Icons.event_busy_outlined,
            color: AppColors.warning,
            background: AppColors.warningLight,
            text:
                'Every slot on this day is taken. Try another day, or set a '
                'time directly to squeeze the patient in.',
          )
        else
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final slot in slots)
                _SlotChip(
                  label: formatTimeOfDay(slot),
                  isSelected: selected?.isAtSameMomentAs(slot) ?? false,
                  onTap: enabled ? () => onSelect(slot) : null,
                ),
            ],
          ),

        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            if (_isCustomTime) ...[
              _SlotChip(
                label: formatTimeOfDay(selected!),
                isSelected: true,
                onTap: enabled ? onPickTime : null,
              ),
              const SizedBox(width: AppSpacing.sm),
            ],
            TextButton.icon(
              onPressed: enabled ? onPickTime : null,
              icon: const Icon(Icons.more_time, size: 16),
              label: Text(_isCustomTime ? 'Change time' : 'Other time…'),
            ),
          ],
        ),
      ],
    );
  }
}

class _SlotChip extends StatelessWidget {
  const _SlotChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12.5)),
      selected: isSelected,
      onSelected: onTap == null ? null : (_) => onTap!(),
      showCheckmark: false,
      selectedColor: AppColors.primary,
      backgroundColor: AppColors.surfaceLight,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : AppColors.textPrimary,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
      ),
      side: BorderSide(
        color: isSelected ? AppColors.primary : AppColors.border,
      ),
    );
  }
}

// ── Reason ───────────────────────────────────────────────────────────────────

class _ReasonSection extends StatelessWidget {
  const _ReasonSection({
    required this.caseType,
    required this.caseTypes,
    required this.description,
    required this.notes,
    required this.onCaseType,
  });

  final String caseType;
  final List<String> caseTypes;
  final TextEditingController description;
  final TextEditingController notes;
  final ValueChanged<String> onCaseType;

  @override
  Widget build(BuildContext context) {
    return AppFormSection(
      title: 'Reason',
      subtitle: 'Optional, but it is what the doctor sees before calling the '
          'patient in.',
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final type in caseTypes)
              ChoiceChip(
                label: Text(type, style: const TextStyle(fontSize: 12.5)),
                selected: caseType == type,
                showCheckmark: false,
                selectedColor: AppColors.primaryLight,
                backgroundColor: AppColors.surfaceLight,
                side: BorderSide(
                  color: caseType == type ? AppColors.primary : AppColors.border,
                ),
                labelStyle: TextStyle(
                  color: caseType == type
                      ? AppColors.primary
                      : AppColors.textPrimary,
                  fontWeight: caseType == type
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
                // Tapping the selected chip clears it, so a type set by mistake
                // does not become permanent.
                onSelected: (isSelected) =>
                    onCaseType(isSelected ? type : ''),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(
          controller: description,
          label: 'What is it about? (optional)',
          hint: 'Fever and sore throat for three days',
          maxLines: 2,
          textCapitalization: TextCapitalization.sentences,
        ),
        AppTextField(
          controller: notes,
          label: 'Internal note (optional)',
          helper: 'Only staff see this. Never shown on a tracking link.',
          maxLines: 2,
          textCapitalization: TextCapitalization.sentences,
        ),
      ],
    );
  }
}

// ── Inline notice ────────────────────────────────────────────────────────────

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.color,
    required this.background,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
