// lib/core/auth/app_prefs.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Device-local preference keys, the PIN hash, and the legacy device role.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PREFS KEYS
// ─────────────────────────────────────────────────────────────────────────────
class AppPrefs {
  static const String isSetupDone = 'is_setup_done';
  static const String deviceRole = 'device_role';
  // ── FIX: new key to persist the clinic code on this device ───────────────
  static const String clinicCode = 'clinic_code';
  // PINs are stored locally (hashed). Only the device's own role PIN is stored.
  // The "other role" PIN is fetched from Firebase when switching roles.
  static const String localPinHash = 'local_pin_hash';
}

// ─────────────────────────────────────────────────────────────────────────────
// PIN UTILITIES
// ─────────────────────────────────────────────────────────────────────────────
String hashPin(String pin) {
  final bytes = utf8.encode('${pin}clinic_salt_v1');
  return sha256.convert(bytes).toString();
}

bool verifyPin(String pin, String hash) => hashPin(pin) == hash;

// ─────────────────────────────────────────────────────────────────────────────
// APP ROLE ENUM
// ─────────────────────────────────────────────────────────────────────────────
enum AppRole { doctor, receptionist }

extension AppRoleX on AppRole {
  String get label => this == AppRole.doctor ? 'Doctor' : 'Receptionist';
  String get prefKey => this == AppRole.doctor ? 'doctor' : 'receptionist';
  // ── FIX: Firebase key for storing PIN hash per role per clinic ────────────
  String get firebasePinKey =>
      this == AppRole.doctor ? 'doctor_pin_hash' : 'receptionist_pin_hash';
  Color get color =>
      this == AppRole.doctor ? AppColors.primary : AppColors.secondary;
  IconData get icon => this == AppRole.doctor
      ? Icons.local_hospital_outlined
      : Icons.person_outline;
}
