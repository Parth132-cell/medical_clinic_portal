// lib/features/clinic/staff_editor_sheet.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Add or edit one staff account.
//
//  A PIN IS SET, NEVER SHOWN:
//    There is no way to read an existing PIN back — `ClinicUser.toJson` omits
//    every credential field and the repository only ever writes a hash. So the
//    editor offers "set a new PIN", not "here is the current one". For an
//    existing account that section stays closed unless the admin opens it,
//    which is what stops a routine name correction from silently rotating
//    someone's credential.
//
//  THE PIN IS TYPED TWICE:
//    There is no email reset loop in this product. A mistyped PIN on a new
//    account means a person who cannot sign in and an admin who does not know
//    what they typed, so the confirmation field is not optional politeness.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/auth/session.dart';
import '../../core/errors/app_failure.dart';
import '../../core/rbac/staff_role.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/models/clinic_user.dart';
import '../../data/models/doctor.dart';
import '../../data/repositories/doctor_repository.dart';
import '../../data/repositories/staff_repository.dart';
import '../../shared/widgets/failure_view.dart';
import '../../shared/widgets/form_section.dart';
import '../../shared/widgets/sheet_chrome.dart';

/// Returns true when an account was created or updated.
Future<bool?> showStaffEditor(
  BuildContext context, {
  required Session session,
  ClinicUser? existing,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => StaffEditorSheet(session: session, existing: existing),
  );
}

class StaffEditorSheet extends StatefulWidget {
  const StaffEditorSheet({super.key, required this.session, this.existing});

  final Session session;
  final ClinicUser? existing;

  @override
  State<StaffEditorSheet> createState() => _StaffEditorSheetState();
}

class _StaffEditorSheetState extends State<StaffEditorSheet> {
  static const StaffRepository _repo = StaffRepository();
  static const DoctorRepository _doctors = DoctorRepository();

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  final _pin = TextEditingController();
  final _pinConfirm = TextEditingController();

  late StaffRole _role;
  String? _doctorId;

  List<Doctor> _doctorOptions = const [];
  bool _isLoadingDoctors = true;

  /// Always true for a new account — it cannot exist without a credential.
  late bool _changePin;
  bool _isSaving = false;

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    final u = widget.existing;
    _name = TextEditingController(text: u?.name ?? '');
    _phone = TextEditingController(text: u?.phone ?? '');
    _email = TextEditingController(text: u?.email ?? '');
    _role = u?.role ?? StaffRole.receptionist;
    _doctorId = u?.doctorId;
    _changePin = _isNew;
    _loadDoctors();
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _pin, _pinConfirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadDoctors() async {
    try {
      final all = await _doctors.readAll(widget.session.requireContext());
      if (!mounted) return;
      setState(() {
        _doctorOptions = all.where((d) => d.active).toList();
        // A doctor who was deactivated since this account was linked would
        // otherwise leave the dropdown with a value that is not in its items,
        // which Flutter asserts on.
        if (_doctorId != null &&
            !_doctorOptions.any((d) => d.id == _doctorId)) {
          _doctorId = null;
        }
        _isLoadingDoctors = false;
      });
    } catch (_) {
      // Not being able to list doctors must not block creating a receptionist.
      // The link field degrades to "unavailable" and the account saves without
      // one, which is the same state it would have had anyway.
      if (!mounted) return;
      setState(() => _isLoadingDoctors = false);
    }
  }

  /// The roles this session is allowed to hand out.
  ///
  /// `superAdmin` owns the platform, not this tenant, so a clinic admin must
  /// not be able to mint one. The repository enforces the same rule — this
  /// only keeps the UI from offering something that would be refused.
  List<StaffRole> get _assignableRoles {
    final callerRole = widget.session.context?.role;
    return StaffRole.values
        .where(
          (r) =>
              r != StaffRole.superAdmin || callerRole == StaffRole.superAdmin,
        )
        .toList();
  }

  bool get _isEditingSelf =>
      widget.existing != null &&
      widget.session.context?.userId == widget.existing!.id;

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSaving = true);

    final context_ = widget.session.requireContext();
    final draft = ClinicUser(
      id: widget.existing?.id ?? '',
      clinicId: widget.session.clinicId,
      name: _name.text.trim(),
      role: _role,
      doctorId: _role == StaffRole.doctor ? _doctorId : null,
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      active: widget.existing?.active ?? true,
      createdAt: widget.existing?.createdAt,
      lastLoginAt: widget.existing?.lastLoginAt,
    );

    try {
      if (_isNew) {
        await _repo.create(context_, draft, pin: _pin.text);
      } else {
        await _repo.updateProfile(context_, draft);
        // Profile first, credential second. If the PIN write fails the admin is
        // told, and the name change they also made is already saved rather than
        // being lost along with it.
        if (_changePin) {
          await _repo.setPin(context_, draft.id, pin: _pin.text);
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
              title: _isNew ? 'Add staff account' : 'Edit account',
              onClose: () => Navigator.pop(context, false),
            ),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  AppFormSection(
                    title: 'Person',
                    subtitle:
                        'The name shown on the sign-in screen and recorded '
                        'against everything this account does.',
                    children: [
                      AppTextField(
                        controller: _name,
                        label: 'Full name',
                        hint: 'Priya Menon',
                        prefixIcon: Icons.badge_outlined,
                        textCapitalization: TextCapitalization.words,
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'The account needs a name.'
                            : null,
                      ),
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
                  _RoleSection(
                    role: _role,
                    options: _assignableRoles,
                    isEditingSelf: _isEditingSelf,
                    onChanged: (r) => setState(() => _role = r),
                  ),
                  if (_role == StaffRole.doctor)
                    _DoctorLinkSection(
                      doctorId: _doctorId,
                      doctors: _doctorOptions,
                      isLoading: _isLoadingDoctors,
                      onChanged: (id) => setState(() => _doctorId = id),
                    ),
                  _PinSection(
                    isNew: _isNew,
                    changePin: _changePin,
                    pin: _pin,
                    pinConfirm: _pinConfirm,
                    onToggle: (v) => setState(() {
                      _changePin = v;
                      if (!v) {
                        _pin.clear();
                        _pinConfirm.clear();
                      }
                    }),
                  ),
                  const SizedBox(height: 80),
                ],
              ),
            ),
            SheetFooter(
              isSaving: _isSaving,
              label: _isNew ? 'Create account' : 'Save changes',
              onSave: _save,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Role ─────────────────────────────────────────────────────────────────────

class _RoleSection extends StatelessWidget {
  const _RoleSection({
    required this.role,
    required this.options,
    required this.isEditingSelf,
    required this.onChanged,
  });

  final StaffRole role;
  final List<StaffRole> options;
  final bool isEditingSelf;
  final ValueChanged<StaffRole> onChanged;

  @override
  Widget build(BuildContext context) {
    return AppFormSection(
      title: 'Role',
      subtitle: 'Decides what this person can see and do.',
      children: [
        RadioGroup<StaffRole>(
          groupValue: role,
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
          child: Column(
            children: [
              for (final option in options)
                RadioListTile<StaffRole>(
                  value: option,
                  contentPadding: EdgeInsets.zero,
                  title: Row(
                    children: [
                      Icon(option.icon, size: 16, color: option.color),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        option.label,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    option.description,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        // Changing your own role can only ever take access away, and it takes
        // effect immediately. Worth saying before it happens.
        if (isEditingSelf)
          const _Notice(
            icon: Icons.info_outline,
            color: AppColors.warning,
            background: AppColors.warningLight,
            text:
                'This is your own account. Changing its role changes what you '
                'can do, as soon as you save.',
          ),
      ],
    );
  }
}

// ── Doctor link ──────────────────────────────────────────────────────────────

class _DoctorLinkSection extends StatelessWidget {
  const _DoctorLinkSection({
    required this.doctorId,
    required this.doctors,
    required this.isLoading,
    required this.onChanged,
  });

  final String? doctorId;
  final List<Doctor> doctors;
  final bool isLoading;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return AppFormSection(
      title: 'Doctor profile',
      subtitle:
          'Links this login to a doctor in the registry, so their queue and '
          'their prescriptions are theirs.',
      children: [
        if (isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: LinearProgressIndicator(minHeight: 2),
          )
        else if (doctors.isEmpty)
          const _Notice(
            icon: Icons.local_hospital_outlined,
            color: AppColors.warning,
            background: AppColors.warningLight,
            text:
                'No active doctors in the registry yet. Add one on the Doctors '
                'tab, then come back and link this account to it.',
          )
        else
          DropdownButtonFormField<String?>(
            initialValue: doctorId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Linked doctor',
              helperText:
                  'Optional. Without a link the account still works, but the '
                  '"my patients" views have nothing to filter on.',
              helperMaxLines: 3,
              prefixIcon: Icon(
                Icons.link,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Not linked'),
              ),
              for (final d in doctors)
                DropdownMenuItem<String?>(
                  value: d.id,
                  child: Text(d.displayName, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: onChanged,
          ),
      ],
    );
  }
}

// ── PIN ──────────────────────────────────────────────────────────────────────

class _PinSection extends StatelessWidget {
  const _PinSection({
    required this.isNew,
    required this.changePin,
    required this.pin,
    required this.pinConfirm,
    required this.onToggle,
  });

  final bool isNew;
  final bool changePin;
  final TextEditingController pin;
  final TextEditingController pinConfirm;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    return AppFormSection(
      title: isNew ? 'Sign-in PIN' : 'PIN',
      subtitle: isNew
          ? 'Six digits, used to sign in on any device at this clinic.'
          : 'An existing PIN can be replaced but never read back.',
      children: [
        if (!isNew)
          SwitchListTile(
            value: changePin,
            onChanged: onToggle,
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Set a new PIN',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Leave off to keep the current one.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
        if (changePin) ...[
          if (!isNew) const SizedBox(height: AppSpacing.sm),
          _PinField(
            controller: pin,
            label: 'New PIN',
            validator: (value) {
              try {
                StaffRepository.validatePin(value ?? '');
                return null;
              } on AppFailure catch (e) {
                return e.message;
              }
            },
          ),
          _PinField(
            controller: pinConfirm,
            label: 'Repeat the PIN',
            validator: (value) =>
                value == pin.text ? null : 'The two PINs do not match.',
          ),
          const _Notice(
            icon: Icons.lock_outline,
            color: AppColors.primary,
            background: AppColors.primaryLight,
            text:
                'Give the PIN to this person directly. Nobody — including you '
                '— can look it up afterwards; it can only be replaced.',
          ),
        ],
      ],
    );
  }
}

class _PinField extends StatelessWidget {
  const _PinField({
    required this.controller,
    required this.label,
    required this.validator,
  });

  final TextEditingController controller;
  final String label;
  final String? Function(String?) validator;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: TextFormField(
        controller: controller,
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: StaffRepository.pinLength,
        // Digits only at the keyboard, so `validatePin` never has to reject
        // something the field should not have accepted in the first place.
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        validator: validator,
        decoration: InputDecoration(
          labelText: label,
          counterText: '',
          prefixIcon: const Icon(
            Icons.pin_outlined,
            size: 20,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

// ── Shared inline notice ─────────────────────────────────────────────────────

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
