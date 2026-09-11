// lib/features/auth/switch_role_sheet.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Switch between doctor and receptionist with the other role's PIN.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/auth/app_prefs.dart';
import '../../services/clinic_pin_service.dart';
import '../../features/auth/widgets/pin_pad.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SWITCH ROLE SHEET — FIX: fetches other role's PIN from Firebase
// ─────────────────────────────────────────────────────────────────────────────
class SwitchRoleSheet extends StatefulWidget {
  const SwitchRoleSheet({
    super.key,
    required this.clinicCode,
    required this.targetRole,
    required this.onVerified,
  });
  final String clinicCode;
  final AppRole targetRole;
  final ValueChanged<AppRole> onVerified;

  @override
  State<SwitchRoleSheet> createState() => _SwitchRoleSheetState();
}

class _SwitchRoleSheetState extends State<SwitchRoleSheet>
    with SingleTickerProviderStateMixin {
  String _pin = '';
  String? _error;
  String? _fetchedHash;
  bool _isLoading = true;
  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;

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
    // ── FIX: Fetch other role's PIN hash from Firebase ───────────────────
    _fetchOtherRolePin();
  }

  Future<void> _fetchOtherRolePin() async {
    final pinService = ClinicPinService(widget.clinicCode);
    final hash = await pinService.fetchPinHash(widget.targetRole);
    if (mounted) {
      setState(() {
        _fetchedHash = hash;
        _isLoading = false;
        if (hash == null) {
          _error =
              '${widget.targetRole.label} PIN not set up yet.\nAsk them to set up their device first.';
        }
      });
    }
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  void _onDigit(String digit) {
    if (_fetchedHash == null) return;
    if (_pin.length < 6) {
      setState(() {
        _pin += digit;
        _error = null;
      });
      if (_pin.length == 6) _verify();
    }
  }

  void _onDelete() {
    if (_pin.isNotEmpty) {
      setState(() => _pin = _pin.substring(0, _pin.length - 1));
    }
  }

  void _verify() {
    if (_fetchedHash == null) return;
    if (verifyPin(_pin, _fetchedHash!)) {
      HapticFeedback.mediumImpact();
      widget.onVerified(widget.targetRole);
    } else {
      HapticFeedback.heavyImpact();
      _shakeController.forward(from: 0);
      setState(() {
        _error = 'Incorrect PIN.';
        _pin = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.targetRole;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
        left: 24,
        right: 24,
        top: 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 24),
          Icon(role.icon, color: role.color, size: 36),
          const SizedBox(height: 12),
          Text(
            'Switch to ${role.label}',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Enter ${role.label} PIN to continue',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 28),
          if (_isLoading) ...[
            const CircularProgressIndicator(color: AppColors.primary),
            const SizedBox(height: 12),
            const Text('Checking...'),
          ] else if (_fetchedHash == null) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.warningLight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _error ?? '${role.label} PIN not set up yet.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.warning),
              ),
            ),
          ] else ...[
            AnimatedBuilder(
              animation: _shakeAnimation,
              builder: (context, child) {
                final dx = sin(_shakeAnimation.value * pi * 6) * 12;
                return Transform.translate(offset: Offset(dx, 0), child: child);
              },
              child: PinDots(pin: _pin, color: role.color),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: AppColors.error, fontSize: 13),
              ),
            ],
            const SizedBox(height: 28),
            Keypad(
              onDigit: _onDigit,
              onDelete: _onDelete,
              onConfirm: null,
              confirmColor: role.color,
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
