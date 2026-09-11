// lib/data/repositories/clinic_repository.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Reads and writes one clinic's own profile.
//
//  ENFORCEMENT (security finding S5):
//    Every method takes an `AuthContext` and guards BOTH dimensions before it
//    touches the database:
//      · `requireSameClinic` — you are operating on your own tenant
//      · `require(permission)` — your role may do this at all
//    Hiding a settings button is a UX affordance; this is the control. A caller
//    that bypasses the UI still fails here.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:firebase_core/firebase_core.dart';

import '../../core/errors/app_failure.dart';
import '../../core/rbac/permission.dart';
import '../../core/rbac/permission_matrix.dart';
import '../firebase_paths.dart';
import '../models/clinic_profile.dart';

class ClinicRepository {
  const ClinicRepository();

  /// Live profile for [context]'s own clinic.
  ///
  /// Emits `ClinicProfile.empty` rather than null for a clinic that has never
  /// opened the settings screen, so no caller has to null-check a profile.
  Stream<ClinicProfile> watch(AuthContext context) {
    PermissionGuard.require(context, Permission.clinicViewSettings);
    return FirebasePaths.profile(context.clinicId).onValue.map((event) {
      final value = event.snapshot.value;
      if (value is! Map) return ClinicProfile.empty(context.clinicId);
      return ClinicProfile.fromJson(
        Map<String, dynamic>.from(value),
        clinicId: context.clinicId,
      );
    });
  }

  Future<ClinicProfile> read(AuthContext context) async {
    PermissionGuard.require(context, Permission.clinicViewSettings);
    try {
      final snap = await FirebasePaths.profile(context.clinicId).get();
      final value = snap.value;
      if (value is! Map) return ClinicProfile.empty(context.clinicId);
      return ClinicProfile.fromJson(
        Map<String, dynamic>.from(value),
        clinicId: context.clinicId,
      );
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'load this clinic\'s profile');
    }
  }

  Future<void> save(AuthContext context, ClinicProfile profile) async {
    PermissionGuard.requireSameClinic(context, profile.clinicId);
    PermissionGuard.require(context, Permission.clinicEditSettings);

    if (profile.name.trim().isEmpty) {
      throw const AppFailure.validation('The clinic needs a name.');
    }

    try {
      await FirebasePaths.profile(profile.clinicId).update(profile.toJson());
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'save this clinic\'s profile');
    }
  }

  /// Publishes the small, world-readable subset used by the queue tracking page.
  ///
  /// Called on every profile save so the public copy cannot drift from the
  /// private one. Only [ClinicProfile.toPublicJson] is written — adding a field
  /// to that method is the single decision that makes something public.
  Future<void> publishPublicProfile(
    AuthContext context,
    ClinicProfile profile,
  ) async {
    PermissionGuard.requireSameClinic(context, profile.clinicId);
    PermissionGuard.require(context, Permission.clinicEditSettings);
    try {
      await FirebasePaths.clinicRegistryEntry(
        profile.clinicId,
      ).child('public').update(profile.toPublicJson());
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'publish this clinic\'s public details');
    }
  }

  static AppFailure _wrap(FirebaseException e, StackTrace s, String action) {
    final kind = e.code == 'permission-denied'
        ? FailureKind.permission
        : FailureKind.network;
    return AppFailure(
      kind,
      kind == FailureKind.permission
          ? 'You are not allowed to $action.'
          : 'Could not $action. Check your connection and try again.',
      cause: e,
      stackTrace: s,
    );
  }
}
