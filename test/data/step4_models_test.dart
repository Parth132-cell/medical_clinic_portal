// test/data/step4_models_test.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Clinic profile, doctor registry and staff account models.
//
//  The tests that matter most here are the `toPublicJson` ones. Those three
//  methods are the entire boundary between "clinic data" and "readable by
//  anyone holding a tracking link". A field added to one of them by accident is
//  a data leak that nothing else in the codebase would catch, so each is
//  asserted field-by-field rather than by a loose `contains`.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:doctor_portal/core/auth/pin_hasher.dart';
import 'package:doctor_portal/core/rbac/permission.dart';
import 'package:doctor_portal/core/rbac/staff_role.dart';
import 'package:doctor_portal/data/models/clinic_profile.dart';
import 'package:doctor_portal/data/models/clinic_user.dart';
import 'package:doctor_portal/data/models/doctor.dart';
import 'package:doctor_portal/data/models/working_hours.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ClinicProfile', () {
    const full = ClinicProfile(
      clinicId: 'DRSHAH01',
      name: 'Shah Family Clinic',
      tagline: 'Care that stays with you',
      addressLine1: '12 Nehru Road',
      addressLine2: 'Opp. City Library',
      city: 'Pune',
      state: 'Maharashtra',
      postalCode: '411001',
      phone: '+919876543210',
      email: 'admin@shahclinic.example',
      website: 'https://shahclinic.example',
      logoUrl: 'https://cdn.example/logo.png',
      registrationNumber: 'CLINIC-MH-4471',
    );

    test('publishes only name, logo, phone and city', () {
      // Exact key set, not a subset check: a new field reaching this map has to
      // be a decision someone made on purpose, and updating this test is that
      // decision.
      expect(full.toPublicJson().keys.toSet(), {
        'name',
        'logoUrl',
        'phone',
        'city',
      });
    });

    test('never publishes the admin email, licence number or address', () {
      final published = full.toPublicJson().values.join('|');
      expect(published, isNot(contains('admin@shahclinic.example')));
      expect(published, isNot(contains('CLINIC-MH-4471')));
      expect(published, isNot(contains('12 Nehru Road')));
      expect(published, isNot(contains('411001')));
      expect(published, isNot(contains('shahclinic.example/')));
    });

    test('formats a letterhead address without stray separators', () {
      expect(
        full.formattedAddress,
        '12 Nehru Road\nOpp. City Library\nPune, Maharashtra\n411001',
      );
    });

    test('omits the blank lines a half-filled address would leave', () {
      const sparse = ClinicProfile(
        clinicId: 'C1',
        name: 'Walk-in Clinic',
        addressLine1: '4 Station Road',
        city: 'Pune',
      );
      // No trailing comma after Pune, no empty line where line 2 would be.
      expect(sparse.formattedAddress, '4 Station Road\nPune');
    });

    test('an empty profile is unconfigured but usable', () {
      final empty = ClinicProfile.empty('DRSHAH01');
      expect(empty.clinicId, 'DRSHAH01');
      expect(empty.isConfigured, isFalse);
      expect(empty.formattedAddress, isEmpty);
      // A whitespace-only name is not a configured clinic either.
      expect(
        const ClinicProfile(clinicId: 'C1', name: '   ').isConfigured,
        isFalse,
      );
      expect(full.isConfigured, isTrue);
    });

    test('round-trips through JSON', () {
      final parsed = ClinicProfile.fromJson(full.toJson(), clinicId: 'DRSHAH01');
      expect(parsed.name, full.name);
      expect(parsed.registrationNumber, full.registrationNumber);
      expect(parsed.formattedAddress, full.formattedAddress);
      expect(parsed.active, isTrue);
    });

    test('a malformed record parses to blanks rather than throwing', () {
      // A clinic whose profile node is half-written must still load the app.
      final parsed = ClinicProfile.fromJson(const {}, clinicId: 'C1');
      expect(parsed.name, isEmpty);
      expect(parsed.isConfigured, isFalse);
      expect(parsed.active, isTrue);
    });
  });

  group('Doctor display names', () {
    Doctor named(String name, {String qualification = ''}) => Doctor(
      id: 'd1',
      clinicId: 'C1',
      name: name,
      qualification: qualification,
    );

    test('adds the honorific exactly once', () {
      expect(named('Anita Shah').displayName, 'Dr. Anita Shah');
      expect(named('Dr. Anita Shah').displayName, 'Dr. Anita Shah');
      expect(named('dr. anita shah').displayName, 'dr. anita shah');
      expect(named('Dr Anita Shah').displayName, 'Dr Anita Shah');
      expect(named('  Anita Shah  ').displayName, 'Dr. Anita Shah');
    });

    test('does not mistake a name beginning with "Dr" for a title', () {
      // "Draksha" starts with 'dr' but is not "Dr. ".
      expect(named('Draksha Patel').displayName, 'Dr. Draksha Patel');
    });

    test('an unnamed doctor renders as empty, not as a bare "Dr."', () {
      expect(named('').displayName, isEmpty);
      expect(named('   ').displayName, isEmpty);
    });

    test('appends the qualification for the prescription header', () {
      expect(
        named('Anita Shah', qualification: 'MBBS, MD').nameWithQualification,
        'Dr. Anita Shah, MBBS, MD',
      );
      expect(
        named('Anita Shah', qualification: '  ').nameWithQualification,
        'Dr. Anita Shah',
      );
    });
  });

  group('Doctor', () {
    const registered = Doctor(
      id: 'd1',
      clinicId: 'C1',
      name: 'Anita Shah',
      qualification: 'MBBS, MD',
      registrationNumber: 'MH-2011-55231',
      specialization: 'General Medicine',
      phone: '+919876500000',
      email: 'anita@shahclinic.example',
      roomNumber: '2',
    );

    test('flags a missing registration number for the prescribe warning', () {
      expect(registered.canPrescribeCleanly, isTrue);
      expect(
        registered.copyWith(registrationNumber: '  ').canPrescribeCleanly,
        isFalse,
      );
    });

    test('publishes only name, specialization and room', () {
      expect(registered.toPublicJson().keys.toSet(), {
        'name',
        'specialization',
        'roomNumber',
      });
    });

    test('never publishes a doctor\'s contact details or registration', () {
      // A tracking link is readable by anyone who has it. Leaking the
      // prescriber's registration number there would also make forging a
      // prescription header easier.
      final published = registered.toPublicJson().values.join('|');
      expect(published, isNot(contains('MH-2011-55231')));
      expect(published, isNot(contains('+919876500000')));
      expect(published, isNot(contains('anita@shahclinic.example')));
    });

    test('publishes the honorific form, matching every other surface', () {
      expect(registered.toPublicJson()['name'], 'Dr. Anita Shah');
    });

    test('defaults a consultation to ten minutes', () {
      expect(
        const Doctor(id: 'd', clinicId: 'c', name: 'X').consultationMinutes,
        Doctor.defaultConsultationMinutes,
      );
      expect(
        registered.copyWith(consultationMinutes: 15).consultationDuration,
        const Duration(minutes: 15),
      );
    });

    test('round-trips through JSON, including the schedule', () {
      final withHours = registered.copyWith(
        workingHours: WorkingHours.defaultSchedule,
      );
      final parsed = Doctor.fromJson(
        withHours.toJson(),
        id: 'd1',
        clinicId: 'C1',
      );
      expect(parsed.name, 'Anita Shah');
      expect(parsed.registrationNumber, 'MH-2011-55231');
      expect(parsed.workingHours.byWeekday.keys.toSet(), {1, 2, 3, 4, 5, 6});
      expect(parsed.active, isTrue);
    });

    test('an absent userId parses to null rather than an empty string', () {
      // `userId` is a nullable foreign key; an empty string would look like a
      // real login id to anything that only null-checks it.
      expect(
        Doctor.fromJson(const {'userId': ''}, id: 'd', clinicId: 'c').userId,
        isNull,
      );
      expect(
        Doctor.fromJson(const {}, id: 'd', clinicId: 'c').userId,
        isNull,
      );
      expect(
        Doctor.fromJson(const {'userId': 'u9'}, id: 'd', clinicId: 'c').userId,
        'u9',
      );
    });

    test('copyWith preserves identity fields', () {
      final renamed = registered.copyWith(name: 'Anita S Shah');
      expect(renamed.id, registered.id);
      expect(renamed.clinicId, registered.clinicId);
      expect(renamed.name, 'Anita S Shah');
    });
  });

  group('ClinicUser credentials', () {
    test('toJson writes no credential field of any kind', () async {
      // The single most important assertion in this file. If a hash ever
      // round-trips through the profile save path, a UI bug can overwrite or
      // clear someone's PIN.
      final record = await PinHasher.hash('314159', iterations: 1000);
      final user = ClinicUser(
        id: 'u1',
        clinicId: 'C1',
        name: 'Meera Joshi',
        role: StaffRole.receptionist,
        pinRecord: record,
        legacyPinHash: PinHasher.legacyHashOf('314159'),
      );

      final json = user.toJson();
      for (final key in const [
        'pinHash',
        'pinSalt',
        'pinIterations',
        'pinAlgorithm',
        'legacyPinHash',
        'pin',
      ]) {
        expect(json.containsKey(key), isFalse, reason: 'leaked $key');
      }
      expect(json.values.join('|'), isNot(contains(record.hash)));
      expect(json.values.join('|'), isNot(contains(record.salt)));
    });

    test('fromJson does read the credential, because verification needs it',
        () async {
      final record = await PinHasher.hash('314159', iterations: 1000);
      final user = ClinicUser.fromJson(
        {'name': 'Meera Joshi', 'role': 'RECEPTIONIST', ...record.toJson()},
        id: 'u1',
        clinicId: 'C1',
      );
      expect(user.pinRecord, isNotNull);
      expect(await PinHasher.verify('314159', user.pinRecord!), isTrue);
      expect(user.hasPin, isTrue);
      expect(user.needsPinUpgrade, isFalse);
    });

    test('an account on the old scheme is flagged for upgrade', () {
      final legacy = ClinicUser.fromJson(
        {'name': 'Old Account', 'legacyPinHash': PinHasher.legacyHashOf('1')},
        id: 'u2',
        clinicId: 'C1',
      );
      expect(legacy.pinRecord, isNull);
      expect(legacy.hasPin, isTrue);
      expect(legacy.needsPinUpgrade, isTrue);
    });

    test('an account with no PIN at all has none and needs no upgrade', () {
      const fresh = ClinicUser(
        id: 'u3',
        clinicId: 'C1',
        name: 'Invited',
        role: StaffRole.receptionist,
      );
      expect(fresh.hasPin, isFalse);
      expect(fresh.needsPinUpgrade, isFalse);
    });
  });

  group('ClinicUser identity', () {
    const doctorUser = ClinicUser(
      id: 'u1',
      clinicId: 'DRSHAH01',
      name: 'Anita Shah',
      role: StaffRole.doctor,
      doctorId: 'd1',
    );

    test('carries clinic, role and doctor id into the AuthContext', () {
      // Everything the repository layer guards on comes from here, so a
      // dropped field would silently widen access.
      final context = doctorUser.toAuthContext();
      expect(context.clinicId, 'DRSHAH01');
      expect(context.role, StaffRole.doctor);
      expect(context.userId, 'u1');
      expect(context.doctorId, 'd1');
      expect(context.displayName, 'Anita Shah');
    });

    test('delegates permissions to the matrix', () {
      expect(doctorUser.can(Permission.prescriptionCreate), isTrue);
      expect(doctorUser.can(Permission.staffManage), isFalse);
      expect(
        doctorUser.copyWith(role: StaffRole.clinicAdmin).can(
          Permission.staffManage,
        ),
        isTrue,
      );
    });

    test('an unknown stored role does not silently become an admin', () {
      // Fail closed: garbage in the role field must land on the least
      // privileged role, never the most.
      final user = ClinicUser.fromJson(
        const {'name': 'X', 'role': 'WIZARD'},
        id: 'u1',
        clinicId: 'C1',
      );
      expect(user.can(Permission.staffManage), isFalse);
      expect(user.can(Permission.platformManageClinics), isFalse);
      expect(user.can(Permission.prescriptionCreate), isFalse);
    });

    test('a missing doctorId parses to null', () {
      expect(
        ClinicUser.fromJson(
          const {'doctorId': ''},
          id: 'u',
          clinicId: 'c',
        ).doctorId,
        isNull,
      );
    });

    test('round-trips the profile fields through JSON', () {
      final parsed = ClinicUser.fromJson(
        doctorUser.toJson(),
        id: 'u1',
        clinicId: 'DRSHAH01',
      );
      expect(parsed.name, 'Anita Shah');
      expect(parsed.role, StaffRole.doctor);
      expect(parsed.doctorId, 'd1');
      expect(parsed.active, isTrue);
      // ...but not the credential, which toJson deliberately omitted.
      expect(parsed.hasPin, isFalse);
    });
  });
}
