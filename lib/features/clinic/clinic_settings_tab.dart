// lib/features/clinic/clinic_settings_tab.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The clinic's own profile: what a patient sees on a prescription, in a
//  WhatsApp message and on the public tracking page.
//
//  PUBLIC FIELDS ARE MARKED IN THE UI:
//    Four of these fields — name, logo, phone and city — get copied to an
//    unauthenticated surface on save. The form says so next to them. A clinic
//    admin typing their personal mobile into "Phone" deserves to know it will
//    appear on a page anyone with a tracking link can open.
//
//  SAVE PUBLISHES BOTH COPIES:
//    `save` then `publishPublicProfile`, so the public copy can never drift
//    from the private one. The public write is allowed to fail without losing
//    the save — the profile is the source of truth and republishing is
//    idempotent.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';

import '../../core/auth/session.dart';
import '../../core/rbac/permission.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/models/clinic_profile.dart';
import '../../data/repositories/clinic_repository.dart';
import '../../shared/widgets/failure_view.dart';
import '../../shared/widgets/form_section.dart';

class ClinicSettingsTab extends StatefulWidget {
  const ClinicSettingsTab({super.key, required this.session});

  final Session session;

  @override
  State<ClinicSettingsTab> createState() => _ClinicSettingsTabState();
}

class _ClinicSettingsTabState extends State<ClinicSettingsTab> {
  static const ClinicRepository _repo = ClinicRepository();

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _tagline = TextEditingController();
  final _address1 = TextEditingController();
  final _address2 = TextEditingController();
  final _city = TextEditingController();
  final _state = TextEditingController();
  final _postalCode = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _website = TextEditingController();
  final _logoUrl = TextEditingController();
  final _registrationNumber = TextEditingController();

  ClinicProfile? _loaded;
  Object? _error;
  bool _isLoading = true;
  bool _isSaving = false;

  bool get _canEdit => widget.session.can(Permission.clinicEditSettings);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _tagline,
      _address1,
      _address2,
      _city,
      _state,
      _postalCode,
      _phone,
      _email,
      _website,
      _logoUrl,
      _registrationNumber,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final profile = await _repo.read(widget.session.requireContext());
      if (!mounted) return;
      setState(() {
        _loaded = profile;
        _isLoading = false;
      });
      _fill(profile);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _isLoading = false;
      });
    }
  }

  void _fill(ClinicProfile p) {
    _name.text = p.name;
    _tagline.text = p.tagline;
    _address1.text = p.addressLine1;
    _address2.text = p.addressLine2;
    _city.text = p.city;
    _state.text = p.state;
    _postalCode.text = p.postalCode;
    _phone.text = p.phone;
    _email.text = p.email;
    _website.text = p.website;
    _logoUrl.text = p.logoUrl;
    _registrationNumber.text = p.registrationNumber;
  }

  ClinicProfile _collect() {
    final base = _loaded ?? ClinicProfile.empty(widget.session.clinicId);
    return base.copyWith(
      name: _name.text.trim(),
      tagline: _tagline.text.trim(),
      addressLine1: _address1.text.trim(),
      addressLine2: _address2.text.trim(),
      city: _city.text.trim(),
      state: _state.text.trim(),
      postalCode: _postalCode.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      website: _website.text.trim(),
      logoUrl: _logoUrl.text.trim(),
      registrationNumber: _registrationNumber.text.trim(),
    );
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSaving = true);

    final context_ = widget.session.requireContext();
    final profile = _collect();
    try {
      await _repo.save(context_, profile);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      showFailure(context, e);
      return;
    }

    // The private copy is saved. Republishing the public one is best-effort:
    // failing it here would tell the admin their settings were not saved, which
    // is untrue, and the next save republishes anyway.
    var publishFailed = false;
    try {
      await _repo.publishPublicProfile(context_, profile);
    } catch (_) {
      publishFailed = true;
    }

    if (!mounted) return;
    setState(() {
      _loaded = profile;
      _isSaving = false;
    });
    showSuccess(
      context,
      publishFailed
          ? 'Clinic details saved. The public tracking page will update shortly.'
          : 'Clinic details saved.',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return FailureView(error: _error!, onRetry: _load);
    }

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          if (!_canEdit) const _ReadOnlyNotice(),
          AppFormSection(
            title: 'Identity',
            subtitle:
                'Printed on every prescription and shown on the public queue '
                'tracking page.',
            children: [
              AppTextField(
                controller: _name,
                label: 'Clinic name',
                hint: 'Shah Family Clinic',
                prefixIcon: Icons.local_hospital_outlined,
                enabled: _canEdit,
                textCapitalization: TextCapitalization.words,
                helper: 'Shown publicly',
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'The clinic needs a name.'
                    : null,
              ),
              AppTextField(
                controller: _tagline,
                label: 'Tagline (optional)',
                hint: 'Care that stays with you',
                prefixIcon: Icons.format_quote_outlined,
                enabled: _canEdit,
                maxLength: 80,
              ),
              AppTextField(
                controller: _registrationNumber,
                label: 'Clinic registration number',
                hint: 'CLINIC-MH-4471',
                prefixIcon: Icons.verified_outlined,
                enabled: _canEdit,
                helper:
                    'Printed on prescriptions. Not published — this is the '
                    'clinic\'s licence, not the doctor\'s.',
              ),
              AppTextField(
                controller: _logoUrl,
                label: 'Logo URL (optional)',
                hint: 'https://…/logo.png',
                prefixIcon: Icons.image_outlined,
                enabled: _canEdit,
                keyboardType: TextInputType.url,
                helper: 'Shown publicly. Used as the prescription letterhead.',
                validator: _validateOptionalUrl,
              ),
            ],
          ),
          AppFormSection(
            title: 'Address',
            subtitle: 'Appears on the prescription letterhead.',
            children: [
              AppTextField(
                controller: _address1,
                label: 'Address line 1',
                prefixIcon: Icons.place_outlined,
                enabled: _canEdit,
                textCapitalization: TextCapitalization.words,
              ),
              AppTextField(
                controller: _address2,
                label: 'Address line 2 (optional)',
                enabled: _canEdit,
                textCapitalization: TextCapitalization.words,
              ),
              AppFormRow(
                left: AppTextField(
                  controller: _city,
                  label: 'City',
                  enabled: _canEdit,
                  textCapitalization: TextCapitalization.words,
                  helper: 'Shown publicly',
                ),
                right: AppTextField(
                  controller: _state,
                  label: 'State',
                  enabled: _canEdit,
                  textCapitalization: TextCapitalization.words,
                ),
              ),
              AppTextField(
                controller: _postalCode,
                label: 'Postal code',
                enabled: _canEdit,
                keyboardType: TextInputType.number,
                maxLength: 12,
              ),
            ],
          ),
          AppFormSection(
            title: 'Contact',
            subtitle:
                'The phone number is published so a waiting patient can call. '
                'The email is not.',
            children: [
              AppTextField(
                controller: _phone,
                label: 'Clinic phone',
                hint: '+91 98765 43210',
                prefixIcon: Icons.phone_outlined,
                enabled: _canEdit,
                keyboardType: TextInputType.phone,
                helper: 'Shown publicly — use the clinic line, not a personal '
                    'mobile.',
              ),
              AppTextField(
                controller: _email,
                label: 'Admin email',
                hint: 'admin@clinic.example',
                prefixIcon: Icons.mail_outline,
                enabled: _canEdit,
                keyboardType: TextInputType.emailAddress,
                helper: 'Never published.',
                validator: _validateOptionalEmail,
              ),
              AppTextField(
                controller: _website,
                label: 'Website (optional)',
                prefixIcon: Icons.language_outlined,
                enabled: _canEdit,
                keyboardType: TextInputType.url,
                helper: 'Never published.',
                validator: _validateOptionalUrl,
              ),
            ],
          ),
          const _PublicFieldsNotice(),
          const SizedBox(height: AppSpacing.lg),
          if (_canEdit)
            FilledButton.icon(
              onPressed: _isSaving ? null : _save,
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check, size: 18),
              label: Text(_isSaving ? 'Saving…' : 'Save clinic details'),
            ),
          const SizedBox(height: AppSpacing.xxl),
        ],
      ),
    );
  }

  static String? _validateOptionalEmail(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    // Deliberately loose. A strict RFC pattern rejects valid addresses, and the
    // only real test of an address is sending to it.
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)
        ? null
        : 'That does not look like an email address.';
  }

  static String? _validateOptionalUrl(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    final uri = Uri.tryParse(v);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      return 'Include the full address, starting with https://';
    }
    return null;
  }
}

class _ReadOnlyNotice extends StatelessWidget {
  const _ReadOnlyNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
      ),
      child: const Row(
        children: [
          Icon(Icons.visibility_outlined, size: 18, color: AppColors.warning),
          SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'You can view these details but not change them. Ask a clinic '
              'admin to make edits.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _PublicFieldsNotice extends StatelessWidget {
  const _PublicFieldsNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.public, size: 18, color: AppColors.primary),
          SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Clinic name, logo, phone and city are copied to the public queue '
              'tracking page when you save. Everything else stays inside the '
              'clinic.',
              style: TextStyle(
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
