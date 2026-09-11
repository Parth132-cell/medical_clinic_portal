// lib/services/clinic_pin_service.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Reads and writes a clinic's role PINs in Firebase.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';

import 'package:firebase_database/firebase_database.dart';

import '../core/auth/app_prefs.dart';
import '../data/firebase_paths.dart';

// ─────────────────────────────────────────────────────────────────────────────
// FIREBASE PIN SERVICE
// ── FIX: Saves/reads PINs per clinic in Firebase so role-switching works
//    across devices without sharing setup codes between staff.
//
// Paths come from FirebasePaths rather than being built here. This file used to
// interpolate 'clinics/$clinicCode/pins' itself, which is exactly the pattern
// that makes a cross-tenant leak one typo away — and it silently accepted an
// empty clinic code, producing the unscoped path 'clinics//pins'.
// ─────────────────────────────────────────────────────────────────────────────
class ClinicPinService {
  ClinicPinService(this.clinicCode);
  final String clinicCode;

  DatabaseReference get _ref => FirebasePaths.pins(clinicCode);

  /// Save a role's PIN hash to Firebase (called during setup)
  Future<void> savePinHash(AppRole role, String pinHash) async {
    await _ref.update({role.firebasePinKey: pinHash});
  }

  /// Fetch a role's PIN hash from Firebase (used when switching roles)
  Future<String?> fetchPinHash(AppRole role) async {
    final snap = await _ref.child(role.firebasePinKey).get();
    return snap.value as String?;
  }

  /// Check if a clinic code exists (has at least one PIN registered)
  static Future<bool> clinicExists(String code) async {
    if (code.trim().isEmpty) return false;
    final snap = await FirebasePaths.pins(code).get();
    return snap.exists;
  }
}
