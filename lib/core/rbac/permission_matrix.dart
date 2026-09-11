// lib/core/rbac/permission_matrix.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Role → permission mapping, plus the guard used to enforce it.
//
//  ENFORCEMENT RULE (security finding S5):
//    Hiding a button is a UX affordance, not a security control. Every mutating
//    repository method must call `PermissionGuard.require(...)` before it
//    touches the database, so a caller that bypasses the UI still fails.
// ─────────────────────────────────────────────────────────────────────────────

import '../errors/app_failure.dart';
import 'permission.dart';
import 'staff_role.dart';

class PermissionMatrix {
  const PermissionMatrix._();

  static const Set<Permission> _receptionist = {
    Permission.patientCreate,
    Permission.patientView,
    Permission.patientEdit,
    Permission.appointmentCreate,
    Permission.appointmentView,
    Permission.appointmentReschedule,
    Permission.appointmentCancel,
    Permission.queueView,
    Permission.queueManage,
    Permission.prescriptionView,
    Permission.medicineView,
    Permission.notificationSend,
    Permission.reportView,
  };

  static const Set<Permission> _doctor = {
    Permission.patientView,
    Permission.patientViewFullHistory,
    Permission.appointmentView,
    Permission.appointmentReschedule,
    Permission.queueView,
    Permission.queueConsult,
    Permission.prescriptionCreate,
    Permission.prescriptionView,
    Permission.prescriptionRevoke,
    Permission.medicineView,
    Permission.medicineManage,
    Permission.notificationSend,
    Permission.reportView,
    Permission.analyticsViewOwn,
  };

  /// Clinic admins get everything a doctor and a receptionist can do, plus
  /// clinic-level administration.
  static final Set<Permission> _clinicAdmin = {
    ..._doctor,
    ..._receptionist,
    Permission.notificationConfigure,
    Permission.analyticsViewClinic,
    Permission.clinicViewSettings,
    Permission.clinicEditSettings,
    Permission.staffView,
    Permission.staffManage,
    Permission.subscriptionView,
    Permission.subscriptionManage,
    Permission.auditLogView,
  };

  /// Super admins manage the platform and the clinic registry.
  ///
  /// NOTE: this deliberately does NOT include patient-data permissions. Being
  /// a platform operator is not a reason to read a clinic's patient records.
  static const Set<Permission> _superAdmin = {
    Permission.platformManageClinics,
    Permission.clinicViewSettings,
    Permission.subscriptionView,
    Permission.subscriptionManage,
    Permission.staffView,
    Permission.auditLogView,
    Permission.analyticsViewClinic,
  };

  static Set<Permission> forRole(StaffRole role) {
    switch (role) {
      case StaffRole.superAdmin:
        return _superAdmin;
      case StaffRole.clinicAdmin:
        return _clinicAdmin;
      case StaffRole.doctor:
        return _doctor;
      case StaffRole.receptionist:
        return _receptionist;
    }
  }

  static bool can(StaffRole role, Permission permission) =>
      forRole(role).contains(permission);
}

/// Carries the identity a repository call is made on behalf of.
///
/// Repositories take one of these rather than reading global state, which
/// keeps them testable and makes the clinic boundary explicit at every call
/// site.
class AuthContext {
  const AuthContext({
    required this.clinicId,
    required this.role,
    required this.userId,
    this.doctorId,
    this.displayName = '',
  });

  final String clinicId;
  final StaffRole role;
  final String userId;

  /// Set when the signed-in user is themselves a doctor, so queue and
  /// analytics queries can scope to "my patients".
  final String? doctorId;

  final String displayName;

  bool can(Permission permission) => PermissionMatrix.can(role, permission);
}

class PermissionGuard {
  const PermissionGuard._();

  /// Throws [AppFailure] with [FailureKind.permission] when [context] may not
  /// perform [permission]. Call this FIRST in every mutating repository method.
  static void require(AuthContext context, Permission permission) {
    if (!context.can(permission)) {
      throw AppFailure.permission(
        'Your role (${context.role.label}) is not allowed to perform this action.',
      );
    }
  }

  /// Throws when [context] is operating outside its own clinic.
  ///
  /// This is the last line of defence for the hard requirement that a clinic
  /// can never reach another clinic's data. It is intentionally checked even
  /// when the clinic id came from the app's own state, because that state is
  /// device-local and therefore untrusted.
  static void requireSameClinic(AuthContext context, String clinicId) {
    if (clinicId.isEmpty || context.clinicId != clinicId) {
      throw const AppFailure.permission(
        'This data belongs to a different clinic.',
      );
    }
  }
}
