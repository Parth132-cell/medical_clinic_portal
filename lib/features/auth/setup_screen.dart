// lib/features/auth/setup_screen.dart
// ─────────────────────────────────────────────────────────────────────────────
//  One-time device setup: pick a role, choose a PIN.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_colors.dart';
import '../../core/auth/app_prefs.dart';
import '../../services/clinic_pin_service.dart';
import '../../features/auth/widgets/pin_pad.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SETUP SCREEN — FIX #2: Only set PIN for THIS device's role
// ─────────────────────────────────────────────────────────────────────────────
// Old: Step 1 = choose role, Step 2 = set doctor PIN, Step 3 = set receptionist PIN
// New: Step 1 = choose role, Step 2 = set PIN for chosen role only
// ─────────────────────────────────────────────────────────────────────────────
class SetupScreen extends StatefulWidget {
  const SetupScreen({
    super.key,
    required this.prefs,
    required this.clinicCode,
    required this.onComplete,
  });
  final SharedPreferences prefs;
  final String clinicCode;
  final ValueChanged<AppRole> onComplete;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  // FIX: Only 2 steps now — choose role, set PIN (confirm)
  int _step = 0; // 0=role, 1=enter PIN, 2=confirm PIN
  AppRole? _selectedRole;
  String _pin = '';
  String _pinConfirm = '';
  bool _isConfirming = false;
  String? _error;
  bool _isSaving = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: const BoxDecoration(
                      color: AppColors.primaryLight,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.local_hospital,
                      color: AppColors.primary,
                      size: 36,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Device Setup',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.secondaryLight,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Clinic: ${widget.clinicCode}',
                      style: const TextStyle(
                        color: AppColors.secondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'One-time setup for this device.\nYou only set a PIN for your own role.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 40),
                  // Step indicator: 2 steps (role + PIN)
                  StepIndicator(
                    currentStep: _step == 0 ? 0 : 1,
                    totalSteps: 2,
                  ),
                  const SizedBox(height: 32),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: _step == 0 ? _buildRoleStep() : _buildPinStep(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRoleStep() {
    return Column(
      key: const ValueKey('role_step'),
      children: [
        Text(
          'This device will be used by:',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: RoleSelectCard(
                role: AppRole.doctor,
                isSelected: _selectedRole == AppRole.doctor,
                onTap: () => setState(() => _selectedRole = AppRole.doctor),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: RoleSelectCard(
                role: AppRole.receptionist,
                isSelected: _selectedRole == AppRole.receptionist,
                onTap: () =>
                    setState(() => _selectedRole = AppRole.receptionist),
              ),
            ),
          ],
        ),
        const SizedBox(height: 32),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _selectedRole == null
                ? null
                : () => setState(() {
                    _step = 1;
                    _isConfirming = false;
                  }),
            child: const Text('Continue'),
          ),
        ),
      ],
    );
  }

  Widget _buildPinStep() {
    final role = _selectedRole!;
    final currentPin = _isConfirming ? _pinConfirm : _pin;
    final title = _isConfirming ? 'Confirm Your PIN' : 'Set Your PIN';
    final subtitle = _isConfirming
        ? 'Re-enter the PIN to confirm'
        : 'Choose a 6-digit PIN for ${role.label}';

    return Column(
      key: ValueKey('pin_step_$_isConfirming'),
      children: [
        Icon(role.icon, color: role.color, size: 40),
        const SizedBox(height: 16),
        Text(
          title,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 32),
        PinDots(pin: currentPin, color: role.color),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: const TextStyle(color: AppColors.error, fontSize: 13),
          ),
        ],
        const SizedBox(height: 32),
        Keypad(
          onDigit: _onDigit,
          onDelete: _onDelete,
          onConfirm: currentPin.length == 6 ? _onNext : null,
          confirmColor: role.color,
        ),
        if (_isSaving) ...[
          const SizedBox(height: 16),
          const CircularProgressIndicator(color: AppColors.primary),
        ],
      ],
    );
  }

  void _onDigit(String digit) {
    // Build updated pin first, THEN setState
    final currentLen = _isConfirming ? _pinConfirm.length : _pin.length;
    if (currentLen >= 6) return;

    final newDigit = digit;
    bool shouldAutoConfirm = false;

    setState(() {
      _error = null;
      if (!_isConfirming) {
        _pin += newDigit;
        if (_pin.length == 6) shouldAutoConfirm = true;
      } else {
        _pinConfirm += newDigit;
        if (_pinConfirm.length == 6) shouldAutoConfirm = true;
      }
    });

    if (shouldAutoConfirm) {
      // Defer until after the frame so setState has flushed
      WidgetsBinding.instance.addPostFrameCallback((_) => _onNext());
    }
  }

  void _onDelete() {
    setState(() {
      _error = null;
      if (!_isConfirming) {
        if (_pin.isNotEmpty) _pin = _pin.substring(0, _pin.length - 1);
      } else {
        if (_pinConfirm.isNotEmpty) {
          _pinConfirm = _pinConfirm.substring(0, _pinConfirm.length - 1);
        }
      }
    });
  }

  void _onNext() {
    if (!mounted) return;
    if (!_isConfirming) {
      if (_pin.length < 6) return;
      setState(() => _isConfirming = true);
    } else {
      if (_pinConfirm.length < 6) return;
      if (_pin != _pinConfirm) {
        setState(() {
          _error = 'PINs do not match. Try again.';
          _pinConfirm = '';
        });
        return;
      }
      _saveAndComplete();
    }
  }

  Future<void> _saveAndComplete() async {
    if (!mounted) return;
    setState(() => _isSaving = true);
    final role = _selectedRole!;
    final pinHash = hashPin(_pin);

    try {
      // Save role and PIN locally
      await widget.prefs.setBool(AppPrefs.isSetupDone, true);
      await widget.prefs.setString(AppPrefs.deviceRole, role.prefKey);
      await widget.prefs.setString(AppPrefs.localPinHash, pinHash);

      // Save to Firebase with a timeout so it never hangs forever
      final pinService = ClinicPinService(widget.clinicCode);
      await pinService
          .savePinHash(role, pinHash)
          .timeout(
            const Duration(seconds: 10),
            onTimeout: () {
              // Firebase write timed out — local save is done, proceed anyway
              debugPrint(
                'Firebase PIN save timed out — proceeding with local save',
              );
            },
          );
    } catch (e) {
      debugPrint('Error saving PIN: $e');
      // Still proceed — local prefs are saved, Firebase can sync later
    }

    if (!mounted) return;
    setState(() => _isSaving = false);
    widget.onComplete(role);
  }
}

class RoleSelectCard extends StatelessWidget {
  const RoleSelectCard({
    super.key,
    required this.role,
    required this.isSelected,
    required this.onTap,
  });
  final AppRole role;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? role.color.withValues(alpha: 0.08)
              : AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? role.color : AppColors.border,
            width: isSelected ? 2 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: role.color.withValues(alpha: 0.15),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : [],
        ),
        child: Column(
          children: [
            Icon(
              role.icon,
              color: isSelected ? role.color : AppColors.textSecondary,
              size: 36,
            ),
            const SizedBox(height: 12),
            Text(
              role.label,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14,
                color: isSelected ? role.color : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
