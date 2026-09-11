// lib/features/auth/pin_screen.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Unlock screen.
//
//  TWO WAYS IN, AND THE OLD ONE NEVER STOPS WORKING:
//    · The shared device PIN this app shipped with, verified against the hash
//      in SharedPreferences exactly as before.
//    · A named staff account, verified against its own per-user salted hash.
//
//    The account picker only appears once a clinic has created accounts. A
//    clinic that has not — which is every clinic on the day this ships — sees
//    the identical screen it saw yesterday, because `listSignInCandidates`
//    returns an empty list for a clinic with no `users` node and for a reader
//    that is denied.
//
//  THE SHARED PIN STAYS ON THE LIST AFTER ACCOUNTS EXIST:
//    Removing it the moment the first account is created would lock out
//    everyone who has not been given one yet. It is labelled as shared instead,
//    which is the honest description and the nudge.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/auth/app_prefs.dart';
import '../../core/rbac/staff_role.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/models/clinic_user.dart';
import '../../data/repositories/staff_repository.dart';
import '../../features/auth/widgets/pin_pad.dart';
import '../../shared/widgets/failure_view.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PIN SCREEN — FIX: reads local pin hash (only own role's PIN stored locally)
// ─────────────────────────────────────────────────────────────────────────────
class PinScreen extends StatefulWidget {
  const PinScreen({
    super.key,
    required this.prefs,
    required this.clinicCode,
    required this.deviceRole,
    required this.onVerified,
    required this.onVerifiedUser,
    required this.onReset,
  });
  final SharedPreferences prefs;
  final String clinicCode;
  final AppRole deviceRole;

  /// The shared device PIN was accepted. Unchanged from the original screen.
  final ValueChanged<AppRole> onVerified;

  /// A named account's PIN was accepted.
  final ValueChanged<ClinicUser> onVerifiedUser;

  final VoidCallback onReset;

  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen>
    with SingleTickerProviderStateMixin {
  static const StaffRepository _repo = StaffRepository();

  String _pin = '';
  String? _error;
  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;

  List<SignInCandidate> _candidates = const [];

  /// Null means "the shared device PIN", which is the default and the only
  /// option on a clinic that has not created accounts.
  SignInCandidate? _selected;

  bool _isVerifying = false;

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _shakeAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _shakeController, curve: Curves.elasticIn),
    );
    _loadCandidates();
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  /// Names and roles only — never a hash, never contact details, and never a
  /// deactivated account. Any failure leaves the list empty, which degrades to
  /// exactly the screen that shipped.
  Future<void> _loadCandidates() async {
    try {
      final candidates = await _repo.listSignInCandidates(widget.clinicCode);
      if (!mounted || candidates.isEmpty) return;
      setState(() => _candidates = candidates);
    } catch (_) {
      // Deliberately silent: not being able to list accounts must never stop
      // someone unlocking the device with the PIN they already have.
    }
  }

  void _onDigit(String digit) {
    if (_isVerifying) return;
    if (_pin.length < 6) {
      setState(() {
        _pin += digit;
        _error = null;
      });
      if (_pin.length == 6) unawaited(_verify());
    }
  }

  void _onDelete() {
    if (_isVerifying) return;
    if (_pin.isNotEmpty) {
      setState(() => _pin = _pin.substring(0, _pin.length - 1));
    }
  }

  Future<void> _verify() async {
    if (_isVerifying) return;
    final entered = _pin;
    final candidate = _selected;

    // ── The shared device PIN, verified locally exactly as before ──────────
    if (candidate == null) {
      // ── FIX: Use local_pin_hash (only own role's PIN is stored locally) ──
      final storedHash = widget.prefs.getString(AppPrefs.localPinHash) ?? '';
      if (verifyPin(entered, storedHash)) {
        HapticFeedback.mediumImpact();
        widget.onVerified(widget.deviceRole);
      } else {
        _fail('Incorrect PIN. Please try again.');
      }
      return;
    }

    // ── A named account. Hashing is deliberately slow, so this shows work ──
    setState(() => _isVerifying = true);
    try {
      final user = await _repo.verifyPin(
        clinicId: widget.clinicCode,
        userId: candidate.userId,
        pin: entered,
      );
      if (!mounted) return;
      if (user != null) {
        HapticFeedback.mediumImpact();
        widget.onVerifiedUser(user);
        return;
      }
      // `verifyPin` returns null identically for a wrong PIN, an unknown user
      // and a deactivated one, so this message must not distinguish them.
      _fail('Incorrect PIN. Please try again.');
    } catch (e) {
      if (!mounted) return;
      _fail(failureMessage(e));
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  void _fail(String message) {
    HapticFeedback.heavyImpact();
    _shakeController.forward(from: 0);
    setState(() {
      _error = message;
      _pin = '';
    });
  }

  Future<void> _pickIdentity() async {
    final result = await showModalBottomSheet<_IdentityChoice>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => _IdentitySheet(
        candidates: _candidates,
        deviceRole: widget.deviceRole,
        selectedUserId: _selected?.userId,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _selected = result.candidate;
      _pin = '';
      _error = null;
    });
  }

  // Display identity — the person if one is chosen, the device role otherwise.
  Color get _accentColor =>
      _selected?.role.color ?? widget.deviceRole.color;
  IconData get _accentIcon => _selected?.role.icon ?? widget.deviceRole.icon;
  String get _title => _selected?.name ?? widget.deviceRole.label;
  String get _subtitle =>
      _selected?.role.label ?? 'Shared ${widget.deviceRole.label} PIN';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Clinic badge
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.secondaryLight,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      widget.clinicCode,
                      style: const TextStyle(
                        color: AppColors.secondary,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: _accentColor.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(_accentIcon, color: _accentColor, size: 40),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Welcome back,',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Enter your 6-digit PIN',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  // Only rendered once the clinic has named accounts. Before
                  // then this screen is byte-for-byte the one that shipped.
                  if (_candidates.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.lg),
                    _IdentityButton(
                      label: _subtitle,
                      color: _accentColor,
                      onPressed: _isVerifying ? null : _pickIdentity,
                    ),
                  ],
                  const SizedBox(height: 40),
                  AnimatedBuilder(
                    animation: _shakeAnimation,
                    builder: (context, child) {
                      final dx = sin(_shakeAnimation.value * pi * 6) * 12;
                      return Transform.translate(
                        offset: Offset(dx, 0),
                        child: child,
                      );
                    },
                    child: PinDots(pin: _pin, color: _accentColor),
                  ),
                  if (_isVerifying) ...[
                    const SizedBox(height: 12),
                    const SizedBox(
                      width: 120,
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.errorLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.error_outline,
                            color: AppColors.error,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              _error!,
                              style: const TextStyle(
                                color: AppColors.error,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 40),
                  Keypad(
                    onDigit: _onDigit,
                    onDelete: _onDelete,
                    onConfirm: null,
                    confirmColor: _accentColor,
                  ),
                  const SizedBox(height: 32),
                  TextButton(
                    onPressed: _showResetConfirm,
                    child: const Text(
                      'Reset Device Setup',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showResetConfirm() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset Device Setup?'),
        content: const Text(
          'This will clear all device settings including PINs.\n'
          'You will need to go through setup again.\n\n'
          'Patient data in Firebase is NOT affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed == true) widget.onReset();
  }
}

// ── Identity picker ──────────────────────────────────────────────────────────

/// Wraps the chosen identity so "the shared PIN" and "no choice made" are
/// distinguishable through a nullable sheet result.
class _IdentityChoice {
  const _IdentityChoice(this.candidate);
  final SignInCandidate? candidate;
}

class _IdentityButton extends StatelessWidget {
  const _IdentityButton({
    required this.label,
    required this.color,
    required this.onPressed,
  });

  final String label;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.switch_account_outlined, size: 16),
      label: Text(label, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.4)),
      ),
    );
  }
}

class _IdentitySheet extends StatelessWidget {
  const _IdentitySheet({
    required this.candidates,
    required this.deviceRole,
    required this.selectedUserId,
  });

  final List<SignInCandidate> candidates;
  final AppRole deviceRole;
  final String? selectedUserId;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.xl,
              AppSpacing.xl,
              AppSpacing.sm,
            ),
            child: Text(
              'Who is signing in?',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              children: [
                for (final c in candidates)
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: c.role.color.withValues(alpha: 0.14),
                      child: Icon(c.role.icon, size: 20, color: c.role.color),
                    ),
                    title: Text(c.name),
                    subtitle: Text(c.role.label),
                    trailing: c.userId == selectedUserId
                        ? const Icon(Icons.check, color: AppColors.primary)
                        : null,
                    onTap: () =>
                        Navigator.pop(context, _IdentityChoice(c)),
                  ),
                const Divider(height: 1),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.upcomingLight,
                    child: const Icon(
                      Icons.groups_outlined,
                      size: 20,
                      color: AppColors.upcoming,
                    ),
                  ),
                  title: Text('Shared ${deviceRole.label} PIN'),
                  subtitle: const Text(
                    'Recorded against the role, not a person',
                  ),
                  trailing: selectedUserId == null
                      ? const Icon(Icons.check, color: AppColors.primary)
                      : null,
                  onTap: () =>
                      Navigator.pop(context, const _IdentityChoice(null)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
