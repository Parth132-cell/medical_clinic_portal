// lib/core/rbac/staff_role.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Role definitions for the multi-tenant SaaS hierarchy:
//
//      SUPER_ADMIN  →  owns the platform, sees the clinic registry
//      CLINIC_ADMIN →  owns one clinic, manages staff + settings + billing
//      DOCTOR       →  consults, prescribes, controls their own queue
//      RECEPTIONIST →  registers patients, books appointments, runs the queue
//
//  RELATIONSHIP TO THE EXISTING `AppRole`:
//    The shipped app has a two-value device role, `AppRole { doctor,
//    receptionist }`, persisted in SharedPreferences as 'doctor' /
//    'receptionist' and used as the Firebase PIN key. That enum is NOT removed
//    — it still drives the PIN screens. `StaffRole` is the richer model that
//    permissions are checked against, and the two are bridged by
//    `StaffRoleX.fromLegacyAppRole` / `toLegacyPrefKey` so existing devices
//    keep working with no migration.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

enum StaffRole { superAdmin, clinicAdmin, doctor, receptionist }

extension StaffRoleX on StaffRole {
  /// Stable wire value. Persisted in Firebase and in SharedPreferences, so
  /// these strings must never change once shipped.
  String get wireValue {
    switch (this) {
      case StaffRole.superAdmin:
        return 'SUPER_ADMIN';
      case StaffRole.clinicAdmin:
        return 'CLINIC_ADMIN';
      case StaffRole.doctor:
        return 'DOCTOR';
      case StaffRole.receptionist:
        return 'RECEPTIONIST';
    }
  }

  String get label {
    switch (this) {
      case StaffRole.superAdmin:
        return 'Super Admin';
      case StaffRole.clinicAdmin:
        return 'Clinic Admin';
      case StaffRole.doctor:
        return 'Doctor';
      case StaffRole.receptionist:
        return 'Receptionist';
    }
  }

  String get description {
    switch (this) {
      case StaffRole.superAdmin:
        return 'Manages every clinic on the platform';
      case StaffRole.clinicAdmin:
        return 'Manages this clinic, its staff and its subscription';
      case StaffRole.doctor:
        return 'Consults patients and issues prescriptions';
      case StaffRole.receptionist:
        return 'Registers patients and runs the front desk';
    }
  }

  Color get color {
    switch (this) {
      case StaffRole.superAdmin:
        return AppColors.error;
      case StaffRole.clinicAdmin:
        return AppColors.ready;
      case StaffRole.doctor:
        return AppColors.primary;
      case StaffRole.receptionist:
        return AppColors.secondary;
    }
  }

  IconData get icon {
    switch (this) {
      case StaffRole.superAdmin:
        return Icons.admin_panel_settings_outlined;
      case StaffRole.clinicAdmin:
        return Icons.business_center_outlined;
      case StaffRole.doctor:
        return Icons.local_hospital_outlined;
      case StaffRole.receptionist:
        return Icons.person_outline;
    }
  }

  /// True when the role operates inside a single clinic. Super admins are the
  /// only role that legitimately crosses the clinic boundary, and even then
  /// only against the registry — never against patient data.
  bool get isClinicScoped => this != StaffRole.superAdmin;

  /// The legacy SharedPreferences / Firebase PIN key, for the two roles that
  /// existed before the SaaS hierarchy. Admin roles have no legacy equivalent.
  String? get legacyPrefKey {
    switch (this) {
      case StaffRole.doctor:
        return 'doctor';
      case StaffRole.receptionist:
        return 'receptionist';
      case StaffRole.superAdmin:
      case StaffRole.clinicAdmin:
        return null;
    }
  }

  static StaffRole fromWireValue(String? value, {StaffRole? fallback}) {
    for (final role in StaffRole.values) {
      if (role.wireValue == value) return role;
    }
    // Tolerate the legacy lowercase device-role strings.
    switch (value) {
      case 'doctor':
        return StaffRole.doctor;
      case 'receptionist':
        return StaffRole.receptionist;
    }
    return fallback ?? StaffRole.receptionist;
  }
}
