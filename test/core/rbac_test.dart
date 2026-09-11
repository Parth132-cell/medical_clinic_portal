// test/core/rbac_test.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Tenant isolation and role permissions are the two invariants that, if
//  broken, leak one clinic's patient data to another. They get tests.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:doctor_portal/core/errors/app_failure.dart';
import 'package:doctor_portal/core/rbac/permission.dart';
import 'package:doctor_portal/core/rbac/permission_matrix.dart';
import 'package:doctor_portal/core/rbac/staff_role.dart';
import 'package:doctor_portal/data/firebase_paths.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StaffRole wire values', () {
    test('round-trip through fromWireValue', () {
      for (final role in StaffRole.values) {
        expect(StaffRoleX.fromWireValue(role.wireValue), role);
      }
    });

    test('accepts the legacy lowercase device-role strings', () {
      expect(StaffRoleX.fromWireValue('doctor'), StaffRole.doctor);
      expect(StaffRoleX.fromWireValue('receptionist'), StaffRole.receptionist);
    });

    test('only doctor and receptionist map to a legacy pref key', () {
      expect(StaffRole.doctor.legacyPrefKey, isNotNull);
      expect(StaffRole.receptionist.legacyPrefKey, isNotNull);
      expect(StaffRole.superAdmin.legacyPrefKey, isNull);
    });

    test('the super admin is the only role that is not clinic scoped', () {
      expect(StaffRole.superAdmin.isClinicScoped, isFalse);
      expect(StaffRole.clinicAdmin.isClinicScoped, isTrue);
      expect(StaffRole.doctor.isClinicScoped, isTrue);
      expect(StaffRole.receptionist.isClinicScoped, isTrue);
    });
  });

  group('permission matrix', () {
    test('the super admin cannot read patient data', () {
      // Operating the platform is not a reason to read a clinic's records.
      const platform = AuthContext(
        clinicId: '_platform',
        role: StaffRole.superAdmin,
        userId: 'root',
      );
      expect(platform.can(Permission.patientView), isFalse);
      expect(platform.can(Permission.patientViewFullHistory), isFalse);
      expect(platform.can(Permission.prescriptionView), isFalse);
    });

    test('only a doctor can write a prescription', () {
      // The clinic admin inherits the doctor's set, so it can too — that is
      // intentional. Everyone else must not.
      expect(
        PermissionMatrix.can(StaffRole.doctor, Permission.prescriptionCreate),
        isTrue,
      );
      expect(
        PermissionMatrix.can(
          StaffRole.receptionist,
          Permission.prescriptionCreate,
        ),
        isFalse,
      );
      expect(
        PermissionMatrix.can(
          StaffRole.superAdmin,
          Permission.prescriptionCreate,
        ),
        isFalse,
      );
    });

    test('a receptionist can register a patient but not prescribe', () {
      final receptionist = PermissionMatrix.forRole(StaffRole.receptionist);
      expect(receptionist.contains(Permission.patientCreate), isTrue);
      expect(receptionist.contains(Permission.prescriptionCreate), isFalse);
    });

    test('a receptionist cannot see a full patient history', () {
      expect(
        PermissionMatrix.can(
          StaffRole.receptionist,
          Permission.patientViewFullHistory,
        ),
        isFalse,
      );
    });

    test('a clinic admin inherits both clinical and reception permissions', () {
      final admin = PermissionMatrix.forRole(StaffRole.clinicAdmin);
      expect(admin.containsAll(PermissionMatrix.forRole(StaffRole.doctor)), isTrue);
      expect(
        admin.containsAll(PermissionMatrix.forRole(StaffRole.receptionist)),
        isTrue,
      );
      expect(admin.contains(Permission.staffManage), isTrue);
    });

    test('only a super admin can manage the platform clinic registry', () {
      for (final role in StaffRole.values) {
        expect(
          PermissionMatrix.can(role, Permission.platformManageClinics),
          role == StaffRole.superAdmin,
          reason: '$role',
        );
      }
    });

    test('every role has at least one permission', () {
      for (final role in StaffRole.values) {
        expect(PermissionMatrix.forRole(role), isNotEmpty, reason: '$role');
      }
    });
  });

  group('PermissionGuard.requireSameClinic', () {
    const doctor = AuthContext(
      clinicId: 'DRSHAH01',
      role: StaffRole.doctor,
      userId: 'u1',
    );

    test('permits access to the caller\'s own clinic', () {
      expect(
        () => PermissionGuard.requireSameClinic(doctor, 'DRSHAH01'),
        returnsNormally,
      );
    });

    test('refuses access to another clinic', () {
      expect(
        () => PermissionGuard.requireSameClinic(doctor, 'CITYCLINIC'),
        throwsA(
          isA<AppFailure>().having(
            (f) => f.kind,
            'kind',
            FailureKind.permission,
          ),
        ),
      );
    });

    test('refuses an empty clinic id rather than treating it as a wildcard', () {
      expect(
        () => PermissionGuard.requireSameClinic(doctor, ''),
        throwsA(isA<AppFailure>()),
      );
    });
  });

  group('PermissionGuard.require', () {
    test('throws a permission failure for a missing permission', () {
      const receptionist = AuthContext(
        clinicId: 'DRSHAH01',
        role: StaffRole.receptionist,
        userId: 'u2',
      );
      expect(
        () => PermissionGuard.require(
          receptionist,
          Permission.prescriptionCreate,
        ),
        throwsA(
          isA<AppFailure>().having(
            (f) => f.kind,
            'kind',
            FailureKind.permission,
          ),
        ),
      );
    });
  });

  group('FirebasePaths tenant guard', () {
    // These use clinicPath / the reference builders, which validate before
    // touching FirebaseDatabase.instance — so the guard is provable without an
    // initialised Firebase app.
    test('refuses to build a path with an empty clinic id', () {
      expect(() => FirebasePaths.clinicPath(''), throwsArgumentError);
      expect(() => FirebasePaths.clinicPath('   '), throwsArgumentError);
      expect(() => FirebasePaths.clinicRoot(''), throwsArgumentError);
      expect(() => FirebasePaths.records('   '), throwsArgumentError);
    });

    test('every clinic path is prefixed with its clinic id', () {
      expect(FirebasePaths.clinicPath('DRSHAH01'), 'clinics/DRSHAH01');
    });

    test('trims surrounding whitespace rather than creating a second tenant', () {
      // 'DRSHAH01' and ' DRSHAH01 ' must not become two separate subtrees.
      expect(
        FirebasePaths.clinicPath('  DRSHAH01  '),
        FirebasePaths.clinicPath('DRSHAH01'),
      );
    });

    test('two different clinics never share a path', () {
      expect(
        FirebasePaths.clinicPath('DRSHAH01'),
        isNot(FirebasePaths.clinicPath('CITYCLINIC')),
      );
    });
  });
}
