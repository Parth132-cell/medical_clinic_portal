// lib/main.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Medical Clinic Portal — entry point.
//
//  This file used to be ~4,100 lines holding every screen in the product. It is
//  now only the bootstrap: initialise Firebase, read this device's saved state,
//  hand off to `MyApp`. Everything else moved out verbatim:
//
//    lib/app/app.dart                    root widget, screen state machine,
//                                        inactivity auto-lock, role switching
//    lib/core/auth/app_prefs.dart        pref keys, PIN hashing, AppRole
//    lib/core/theme/                     colours, spacing, ThemeData
//    lib/core/rbac/                      StaffRole, permissions, guards
//    lib/data/firebase_paths.dart        every database path, clinic-scoped
//    lib/features/auth/                  clinic code, setup, PIN, role switch
//    lib/features/reception/             receptionist portal + tabs
//    lib/features/doctor/                doctor portal + tabs
//    lib/features/prescriptions/         prescription review form
//    lib/services/                       controller, models, PDF, medicines
//    lib/shared/widgets/                 widgets used by more than one feature
//
//  CLINIC ISOLATION (unchanged): every device stores a clinic code, and all
//  Firebase data lives under `clinics/{clinicCode}/…`, so two clinics never see
//  each other's records. See lib/data/firebase_paths.dart for the guard.
//
//  FLOW (unchanged):
//    First launch  → ClinicCodeScreen → SetupScreen (role + single PIN)
//    Every launch  → PinScreen → portal
//    10 min idle   → auto-lock → PinScreen
//    Switch role   → enter the other role's PIN (set up on another device)
// ─────────────────────────────────────────────────────────────────────────────

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'core/auth/app_prefs.dart';
import 'firebase_options.dart';
import 'services/clinic_controller.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final prefs = await SharedPreferences.getInstance();

  // The clinic code scopes every database read and write for this device. No
  // code means the device has never been paired with a clinic.
  final clinicCode = prefs.getString(AppPrefs.clinicCode);
  final isSetup = prefs.getBool(AppPrefs.isSetupDone) ?? false;

  ClinicController? controller;
  if (isSetup && clinicCode != null) {
    // Only build a controller once we know which clinic's subtree to read.
    // Constructing it without a clinic code would be an unscoped query.
    controller = ClinicController(clinicId: clinicCode)..initialize();
  }

  runApp(MyApp(controller: controller, prefs: prefs));
}
