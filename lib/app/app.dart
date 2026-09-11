// lib/app/app.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The root widget: screen state machine, inactivity auto-lock, role switching.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/app_theme.dart';
import '../core/auth/app_prefs.dart';
import '../core/auth/session.dart';
import '../core/rbac/staff_role.dart';
import '../data/models/clinic_user.dart';
import '../services/clinic_controller.dart';
import '../shared/widgets/loading_screen.dart';
import '../shared/widgets/connection_error_screen.dart';
import '../features/auth/clinic_code_screen.dart';
import '../features/auth/setup_screen.dart';
import '../features/auth/pin_screen.dart';
import '../features/auth/switch_role_sheet.dart';
import '../features/reception/receptionist_portal.dart';
import '../features/doctor/doctor_portal.dart';

// ─────────────────────────────────────────────────────────────────────────────
// APP — root widget
// ─────────────────────────────────────────────────────────────────────────────
class MyApp extends StatefulWidget {
  const MyApp({super.key, required this.controller, required this.prefs});
  final ClinicController? controller;
  final SharedPreferences prefs;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  AppScreen _screen = AppScreen.loading;
  AppRole _activeRole = AppRole.doctor;
  ClinicController? _controller;

  /// Who is using the app, for the repositories added by the SaaS work.
  ///
  /// Scoped to one clinic for its whole life — switching clinic throws this
  /// away and builds a new one, which is what makes it impossible to carry an
  /// identity across the tenant boundary.
  Session? _session;

  Timer? _inactivityTimer;
  static const Duration _inactivityDuration = Duration(minutes: 10);

  @override
  void initState() {
    super.initState();
    _controller = widget.controller;
    _determineInitialScreen();
  }

  void _determineInitialScreen() {
    final isSetup = widget.prefs.getBool(AppPrefs.isSetupDone) ?? false;
    final roleStr = widget.prefs.getString(AppPrefs.deviceRole);
    final clinicCode = widget.prefs.getString(AppPrefs.clinicCode);

    // ── FIX: If no clinic code saved → show clinic code entry first ──────
    if (clinicCode == null || clinicCode.isEmpty) {
      setState(() => _screen = AppScreen.clinicCode);
      return;
    }

    _session = Session(clinicId: clinicCode);

    if (!isSetup || roleStr == null) {
      setState(() => _screen = AppScreen.setup);
    } else {
      _activeRole = roleStr == 'doctor' ? AppRole.doctor : AppRole.receptionist;
      setState(() => _screen = AppScreen.pin);
    }
  }

  void _resetInactivityTimer() {
    _inactivityTimer?.cancel();
    _inactivityTimer = Timer(_inactivityDuration, _lockApp);
  }

  void _lockApp() {
    if (_screen == AppScreen.portal) {
      setState(() => _screen = AppScreen.pin);
    }
  }

  void _onUserActivity() {
    if (_screen == AppScreen.portal) _resetInactivityTimer();
  }

  // ── FIX: Called after user enters clinic code ─────────────────────────────
  void _onClinicCodeEntered(String code) {
    final isSetup = widget.prefs.getBool(AppPrefs.isSetupDone) ?? false;
    final roleStr = widget.prefs.getString(AppPrefs.deviceRole);

    // Initialize the controller with the clinic-specific ID
    _controller = ClinicController(clinicId: code)..initialize();
    _session?.dispose();
    _session = Session(clinicId: code);

    if (!isSetup || roleStr == null) {
      setState(() => _screen = AppScreen.setup);
    } else {
      _activeRole = roleStr == 'doctor' ? AppRole.doctor : AppRole.receptionist;
      setState(() => _screen = AppScreen.pin);
    }
  }

  void _onSetupComplete(AppRole role) {
    setState(() {
      _activeRole = role;
      _screen = AppScreen.pin;
    });
  }

  void _onPinVerified(AppRole role) {
    _activeRole = role;
    // The shared device PIN is the only credential this screen has, so the
    // session records exactly that — see `Session.signInWithDeviceRole`.
    _session?.signInWithDeviceRole(role);
    _resetInactivityTimer();
    setState(() => _screen = AppScreen.portal);
  }

  /// A named staff account signed in.
  ///
  /// Which portal they land in follows from their role, not from the device's.
  /// A receptionist gets the front-desk shell; a doctor, clinic admin or super
  /// admin gets the clinical one, which is the shell that has the prescribing
  /// and reporting tools their role includes.
  void _onUserVerified(ClinicUser user) {
    _activeRole = user.role == StaffRole.receptionist
        ? AppRole.receptionist
        : AppRole.doctor;
    _session?.signInWithNamedAccount(user);
    _resetInactivityTimer();
    setState(() => _screen = AppScreen.portal);
  }

  void _onLockRequested() {
    _inactivityTimer?.cancel();
    // Locking clears the identity too. A context surviving the lock would
    // defeat the point of locking.
    _session?.signOut();
    setState(() => _screen = AppScreen.pin);
  }

  void _onResetRequested() {
    widget.prefs.clear();
    _inactivityTimer?.cancel();
    _controller = null;
    _session?.dispose();
    _session = null;
    setState(() => _screen = AppScreen.clinicCode);
  }

  @override
  void dispose() {
    _inactivityTimer?.cancel();
    _session?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Medical Clinic Portal',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: _buildCurrentScreen(),
    );
  }

  Widget _buildCurrentScreen() {
    if (_screen == AppScreen.loading) return const LoadingScreen();

    // ── FIX: New first screen — enter clinic code ─────────────────────────
    if (_screen == AppScreen.clinicCode) {
      return ClinicCodeScreen(
        prefs: widget.prefs,
        onComplete: _onClinicCodeEntered,
      );
    }

    if (_screen == AppScreen.setup) {
      final clinicCode = widget.prefs.getString(AppPrefs.clinicCode)!;
      return SetupScreen(
        prefs: widget.prefs,
        clinicCode: clinicCode,
        onComplete: _onSetupComplete,
      );
    }

    if (_screen == AppScreen.pin) {
      final clinicCode = widget.prefs.getString(AppPrefs.clinicCode)!;
      return PinScreen(
        prefs: widget.prefs,
        clinicCode: clinicCode,
        deviceRole: _activeRole,
        onVerified: _onPinVerified,
        onVerifiedUser: _onUserVerified,
        onReset: _onResetRequested,
      );
    }

    // Portal
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _onUserActivity(),
      onPointerMove: (_) => _onUserActivity(),
      child: AnimatedBuilder(
        // Merged so a change of identity — a role edit applied to the
        // signed-in account — redraws the app bar's admin entry point without
        // waiting for the next sign-in.
        animation: Listenable.merge([_controller!, _session!]),
        builder: (context, _) {
          if (_controller!.isLoading) return const LoadingScreen();
          // The controller's 10-second timeout guard sets `error` and stops
          // loading. Nothing rendered it, so a clinic with no connectivity saw
          // an empty portal with no explanation and no way to retry.
          final error = _controller!.error;
          if (error != null && _controller!.records.isEmpty) {
            return ConnectionErrorScreen(
              message: error,
              onRetry: _controller!.initialize,
            );
          }
          return _activeRole == AppRole.doctor
              ? DoctorPortal(
                  controller: _controller!,
                  session: _session!,
                  onLock: _onLockRequested,
                  onSwitchRole: () => _showSwitchRoleSheet(context),
                )
              : ReceptionistPortal(
                  controller: _controller!,
                  session: _session!,
                  onLock: _onLockRequested,
                  onSwitchRole: () => _showSwitchRoleSheet(context),
                );
        },
      ),
    );
  }

  void _showSwitchRoleSheet(BuildContext context) {
    final otherRole = _activeRole == AppRole.doctor
        ? AppRole.receptionist
        : AppRole.doctor;
    final clinicCode = widget.prefs.getString(AppPrefs.clinicCode)!;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SwitchRoleSheet(
        clinicCode: clinicCode,
        targetRole: otherRole,
        onVerified: (role) {
          Navigator.pop(context);
          _onPinVerified(role);
        },
      ),
    );
  }
}

enum AppScreen { loading, clinicCode, setup, pin, portal }
