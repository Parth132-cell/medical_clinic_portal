// test/core/session_test.dart
// ─────────────────────────────────────────────────────────────────────────────
//  `Session` is the single adapter between the shipped app's device role and
//  the `AuthContext` every new repository requires. Two of its properties are
//  load-bearing for the multi-tenancy guarantee, so they are asserted here:
//
//    · An identity from another clinic is refused outright, not coerced.
//    · Signing out leaves nothing behind that a repository would accept.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:doctor_portal/core/auth/app_prefs.dart';
import 'package:doctor_portal/core/auth/pin_hasher.dart';
import 'package:doctor_portal/core/auth/session.dart';
import 'package:doctor_portal/core/rbac/permission.dart';
import 'package:doctor_portal/core/rbac/staff_role.dart';
import 'package:doctor_portal/data/models/clinic_user.dart';
import 'package:flutter_test/flutter_test.dart';

ClinicUser _user({
  String id = 'u1',
  String clinicId = 'CLINIC-A',
  String name = 'Priya Menon',
  StaffRole role = StaffRole.receptionist,
  String? doctorId,
  bool active = true,
}) {
  return ClinicUser(
    id: id,
    clinicId: clinicId,
    name: name,
    role: role,
    doctorId: doctorId,
    active: active,
  );
}

void main() {
  group('a fresh session', () {
    test('is signed out and grants nothing', () {
      final session = Session(clinicId: 'CLINIC-A');
      expect(session.isSignedIn, isFalse);
      expect(session.context, isNull);
      expect(session.user, isNull);
      expect(session.isLegacyDeviceSession, isFalse);
      // Every permission, not a sample — a signed-out session must be an
      // unconditional no.
      for (final p in Permission.values) {
        expect(session.can(p), isFalse, reason: '$p was granted when signed out');
      }
    });

    test('requireContext throws rather than returning null', () {
      final session = Session(clinicId: 'CLINIC-A');
      expect(session.requireContext, throwsStateError);
    });
  });

  group('named account sign-in', () {
    test('adopts the account\'s own role, id and doctor link', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithNamedAccount(
        _user(id: 'u9', role: StaffRole.doctor, doctorId: 'doc-3'),
      );

      final context = session.requireContext();
      expect(context.clinicId, 'CLINIC-A');
      expect(context.role, StaffRole.doctor);
      expect(context.userId, 'u9');
      expect(context.doctorId, 'doc-3');
      expect(context.displayName, 'Priya Menon');
      expect(session.isLegacyDeviceSession, isFalse);
      expect(session.user, isNotNull);
    });

    test('permissions come from the role, not from the session', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithNamedAccount(_user(role: StaffRole.receptionist));
      expect(session.can(Permission.patientCreate), isTrue);
      expect(session.can(Permission.staffManage), isFalse);
      expect(session.can(Permission.prescriptionCreate), isFalse);
    });

    test('refuses an account belonging to another clinic', () {
      final session = Session(clinicId: 'CLINIC-A');
      expect(
        () => session.signInWithNamedAccount(_user(clinicId: 'CLINIC-B')),
        throwsA(isA<CrossTenantIdentityError>()),
      );
      // And leaves the session untouched, so a refused attempt cannot half-sign
      // someone in.
      expect(session.isSignedIn, isFalse);
    });

    test('notifies listeners so the shell can redraw', () {
      final session = Session(clinicId: 'CLINIC-A');
      var notifications = 0;
      session.addListener(() => notifications++);
      session.signInWithNamedAccount(_user());
      expect(notifications, 1);
    });
  });

  group('legacy device sign-in', () {
    test('a doctor device becomes a clinic admin', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithDeviceRole(AppRole.doctor);

      final context = session.requireContext();
      expect(context.role, StaffRole.clinicAdmin);
      expect(context.clinicId, 'CLINIC-A');
      expect(session.isLegacyDeviceSession, isTrue);
      expect(session.user, isNull);
      // The reason for the mapping: this is the identity that must be able to
      // reach the new admin screens on an existing single-doctor clinic.
      expect(session.can(Permission.clinicEditSettings), isTrue);
      expect(session.can(Permission.staffManage), isTrue);
    });

    test('a receptionist device stays a receptionist', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithDeviceRole(AppRole.receptionist);
      expect(session.requireContext().role, StaffRole.receptionist);
      expect(session.can(Permission.staffManage), isFalse);
      expect(session.can(Permission.clinicEditSettings), isFalse);
    });

    test('the user id records that a shared credential was used', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithDeviceRole(AppRole.doctor);
      expect(session.requireContext().userId, 'legacy:doctor');

      session.signInWithDeviceRole(AppRole.receptionist);
      expect(session.requireContext().userId, 'legacy:receptionist');
    });

    test('a device sign-in never crosses the clinic boundary', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithDeviceRole(AppRole.doctor);
      expect(session.requireContext().clinicId, 'CLINIC-A');
    });

    test('signing in by device after a named account clears the account', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithNamedAccount(_user(role: StaffRole.doctor));
      session.signInWithDeviceRole(AppRole.receptionist);
      expect(session.user, isNull);
      expect(session.isLegacyDeviceSession, isTrue);
      expect(session.requireContext().role, StaffRole.receptionist);
    });
  });

  group('signOut', () {
    test('leaves nothing a repository would accept', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithNamedAccount(_user(role: StaffRole.clinicAdmin));
      expect(session.can(Permission.staffManage), isTrue);

      session.signOut();

      expect(session.isSignedIn, isFalse);
      expect(session.context, isNull);
      expect(session.user, isNull);
      expect(session.requireContext, throwsStateError);
      for (final p in Permission.values) {
        expect(session.can(p), isFalse, reason: '$p survived sign-out');
      }
    });
  });

  group('refreshUser', () {
    test('applies a role change without a new sign-in', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithNamedAccount(
        _user(id: 'u1', role: StaffRole.receptionist),
      );
      expect(session.can(Permission.staffManage), isFalse);

      session.refreshUser(_user(id: 'u1', role: StaffRole.clinicAdmin));

      expect(session.requireContext().role, StaffRole.clinicAdmin);
      expect(session.can(Permission.staffManage), isTrue);
    });

    test('signs out an account that was just deactivated', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithNamedAccount(_user(id: 'u1'));

      session.refreshUser(_user(id: 'u1', active: false));

      expect(session.isSignedIn, isFalse);
      expect(session.user, isNull);
    });

    test('ignores a different account', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithNamedAccount(
        _user(id: 'u1', role: StaffRole.receptionist),
      );

      session.refreshUser(_user(id: 'u2', role: StaffRole.clinicAdmin));

      expect(session.requireContext().userId, 'u1');
      expect(session.requireContext().role, StaffRole.receptionist);
    });

    test('ignores an account from another clinic', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithNamedAccount(
        _user(id: 'u1', role: StaffRole.receptionist),
      );

      session.refreshUser(
        _user(id: 'u1', clinicId: 'CLINIC-B', role: StaffRole.clinicAdmin),
      );

      expect(session.requireContext().clinicId, 'CLINIC-A');
      expect(session.requireContext().role, StaffRole.receptionist);
    });

    test('does nothing on a legacy device session', () {
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithDeviceRole(AppRole.receptionist);

      session.refreshUser(_user(id: 'u1', role: StaffRole.clinicAdmin));

      expect(session.isLegacyDeviceSession, isTrue);
      expect(session.requireContext().role, StaffRole.receptionist);
    });
  });

  group('credentials never reach the session surface', () {
    test('the AuthContext carries no hash, salt or PIN material', () async {
      final record = await PinHasher.hash('482915', iterations: 1000);
      final session = Session(clinicId: 'CLINIC-A');
      session.signInWithNamedAccount(
        ClinicUser(
          id: 'u1',
          clinicId: 'CLINIC-A',
          name: 'Priya Menon',
          role: StaffRole.doctor,
          pinRecord: record,
          legacyPinHash: PinHasher.legacyHashOf('482915'),
        ),
      );

      final context = session.requireContext();
      final rendered = [
        context.clinicId,
        context.userId,
        context.displayName,
        context.doctorId ?? '',
        context.role.wireValue,
      ].join('|');

      expect(rendered, isNot(contains(record.hash)));
      expect(rendered, isNot(contains(record.salt)));
      expect(rendered, isNot(contains('482915')));
    });
  });
}
