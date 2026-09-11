// lib/data/repositories/staff_repository.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Named staff accounts and their PINs.
//
//  WHAT IT REPLACES:
//    Two shared PINs per clinic — `pins/doctor` and `pins/receptionist`. Every
//    receptionist typed the same six digits, so no audit entry could name a
//    person and a leaver could only be locked out by changing the PIN for the
//    entire front desk.
//
//  THE LOGIN METHODS ARE DELIBERATELY NOT PERMISSION-GUARDED:
//    [verifyPin] and [listSignInCandidates] run BEFORE the caller has an
//    identity, so there is no `AuthContext` to check. They take a raw clinicId
//    and are the only methods here that do. Everything they return is
//    constrained instead:
//      · [listSignInCandidates] returns names and roles only — never a hash,
//        never contact details.
//      · [verifyPin] returns null for a wrong PIN, a missing user and a
//        deactivated user alike, so it cannot be used to enumerate accounts.
//
//  CREDENTIAL WRITES HAVE EXACTLY ONE ENTRY POINT:
//    [setPin]. `ClinicUser.toJson` omits every credential field, so the normal
//    profile-save path physically cannot overwrite or clear a PIN.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

import '../../core/auth/pin_hasher.dart';
import '../../core/errors/app_failure.dart';
import '../../core/rbac/permission.dart';
import '../../core/rbac/permission_matrix.dart';
import '../../core/rbac/staff_role.dart';
import '../../core/utils/id_gen.dart';
import '../firebase_paths.dart';
import '../models/clinic_user.dart';

/// The minimum a clinic may see about an account before anyone has signed in.
class SignInCandidate {
  const SignInCandidate({
    required this.userId,
    required this.name,
    required this.role,
  });
  final String userId;
  final String name;
  final StaffRole role;
}

class StaffRepository {
  const StaffRepository();

  static const int pinLength = 6;

  // ── Reads (authenticated) ─────────────────────────────────────────────────

  Stream<List<ClinicUser>> watchAll(AuthContext context) {
    PermissionGuard.require(context, Permission.staffView);
    return FirebasePaths.users(context.clinicId).onValue.map(
      (event) => _parseList(event.snapshot.value, context.clinicId),
    );
  }

  Future<List<ClinicUser>> readAll(AuthContext context) async {
    PermissionGuard.require(context, Permission.staffView);
    try {
      final snap = await FirebasePaths.users(context.clinicId).get();
      return _parseList(snap.value, context.clinicId);
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'load the staff list');
    }
  }

  // ── Writes ────────────────────────────────────────────────────────────────

  /// Creates an account. The PIN is hashed here and never stored in plaintext.
  Future<ClinicUser> create(
    AuthContext context,
    ClinicUser draft, {
    required String pin,
  }) async {
    PermissionGuard.require(context, Permission.staffManage);
    _validateProfile(draft);
    validatePin(pin);

    // A clinic admin must not be able to mint a super admin: that role owns the
    // platform, not this tenant. Only an existing super admin can create one.
    if (draft.role == StaffRole.superAdmin &&
        context.role != StaffRole.superAdmin) {
      throw const AppFailure.permission(
        'Only a platform administrator can create a super admin account.',
      );
    }

    final user = ClinicUser(
      id: newId(),
      clinicId: context.clinicId,
      name: draft.name.trim(),
      role: draft.role,
      doctorId: draft.doctorId,
      phone: draft.phone.trim(),
      email: draft.email.trim(),
      active: draft.active,
      createdAt: DateTime.now(),
    );

    final record = await PinHasher.hash(pin);

    try {
      await FirebasePaths.user(context.clinicId, user.id).set({
        ...user.toJson(),
        ...record.toJson(),
      });
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'create that account');
    }
    return user.copyWith(pinRecord: record);
  }

  /// Saves profile fields. Cannot touch credentials — see [setPin].
  Future<void> updateProfile(AuthContext context, ClinicUser user) async {
    PermissionGuard.requireSameClinic(context, user.clinicId);
    PermissionGuard.require(context, Permission.staffManage);
    _validateProfile(user);
    try {
      await FirebasePaths.user(user.clinicId, user.id).update(user.toJson());
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'save that account');
    }
  }

  /// Sets or resets a PIN.
  ///
  /// Permitted when the caller is changing their own PIN, or when they may
  /// manage staff. Everyone should be able to rotate their own credential
  /// without asking an administrator — that is what makes rotation actually
  /// happen.
  Future<void> setPin(
    AuthContext context,
    String userId, {
    required String pin,
  }) async {
    final isSelf = context.userId == userId;
    if (!isSelf) {
      PermissionGuard.require(context, Permission.staffManage);
    }
    validatePin(pin);

    final record = await PinHasher.hash(pin);
    try {
      await FirebasePaths.user(context.clinicId, userId).update({
        ...record.toJson(),
        // Clear the old shared-salt digest in the same write, so a successful
        // upgrade cannot leave a weaker credential behind that still verifies.
        'legacyPinHash': null,
      });
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'change that PIN');
    }
  }

  /// Deactivates rather than deletes, so the name stays attached to the audit
  /// entries and prescriptions this person created.
  Future<void> setActive(
    AuthContext context,
    String userId,
    bool active,
  ) async {
    PermissionGuard.require(context, Permission.staffManage);
    if (context.userId == userId && !active) {
      throw const AppFailure.validation(
        'You cannot deactivate your own account.',
      );
    }
    try {
      await FirebasePaths.user(
        context.clinicId,
        userId,
      ).update({'active': active});
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'change that account\'s status');
    }
  }

  // ── Sign-in (pre-authentication) ──────────────────────────────────────────

  /// Names and roles for the sign-in picker. No credentials, no contact
  /// details, and deactivated accounts are omitted entirely.
  Future<List<SignInCandidate>> listSignInCandidates(String clinicId) async {
    try {
      final snap = await FirebasePaths.users(clinicId).get();
      return _parseList(snap.value, clinicId)
          .where((u) => u.active && u.hasPin)
          .map(
            (u) => SignInCandidate(userId: u.id, name: u.name, role: u.role),
          )
          .toList();
    } on FirebaseException {
      // A clinic still on the legacy shared PINs has no `users` node, and a
      // reader may legitimately be denied here. Neither is an error worth
      // showing: the caller falls back to the role-PIN flow.
      return const [];
    }
  }

  /// Verifies [pin] for [userId]. Returns the user on success, null otherwise.
  ///
  /// Returns null identically for a wrong PIN, an unknown user and a
  /// deactivated one, so the result cannot be used to discover which accounts
  /// exist.
  ///
  /// Transparently upgrades a legacy shared-salt hash to a per-user salted one
  /// on the first successful sign-in.
  Future<ClinicUser?> verifyPin({
    required String clinicId,
    required String userId,
    required String pin,
  }) async {
    if (userId.trim().isEmpty || pin.isEmpty) return null;

    final DataSnapshot snap;
    try {
      snap = await FirebasePaths.user(clinicId, userId).get();
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'check that PIN');
    }

    final value = snap.value;
    if (value is! Map) return null;

    final user = ClinicUser.fromJson(
      Map<String, dynamic>.from(value),
      id: userId,
      clinicId: clinicId,
    );
    if (!user.active) return null;

    final record = user.pinRecord;
    if (record != null) {
      if (!await PinHasher.verify(pin, record)) return null;
      await _touchLastLogin(clinicId, userId);
      return user;
    }

    if (user.legacyPinHash.isNotEmpty &&
        PinHasher.verifyLegacy(pin, user.legacyPinHash)) {
      await _upgradeLegacyPin(clinicId, userId, pin);
      await _touchLastLogin(clinicId, userId);
      return user;
    }

    return null;
  }

  /// Re-hashes a verified legacy PIN under a per-user salt.
  ///
  /// Failures here are swallowed on purpose: the user typed the right PIN, and
  /// refusing the sign-in because a background upgrade write failed would lock
  /// someone out of their own clinic over a transient network error. The next
  /// successful sign-in retries it.
  Future<void> _upgradeLegacyPin(
    String clinicId,
    String userId,
    String pin,
  ) async {
    try {
      final record = await PinHasher.hash(pin);
      await FirebasePaths.user(clinicId, userId).update({
        ...record.toJson(),
        'legacyPinHash': null,
      });
    } on FirebaseException {
      // Intentionally ignored — see above.
    }
  }

  Future<void> _touchLastLogin(String clinicId, String userId) async {
    try {
      await FirebasePaths.user(clinicId, userId).update({
        'lastLoginAt': DateTime.now().millisecondsSinceEpoch,
      });
    } on FirebaseException {
      // A sign-in must not fail because a bookkeeping write did.
    }
  }

  // ── Validation ────────────────────────────────────────────────────────────

  /// Rejects PINs that are not [pinLength] digits, and the handful of patterns
  /// that an attacker guessing by hand tries first.
  ///
  /// The blocklist is deliberately tiny. A 6-digit PIN has 10^6 possibilities;
  /// removing a few hundred does not meaningfully change an offline attack, and
  /// a long list of rules mostly teaches staff to write the PIN on a sticky
  /// note. What it does stop is `000000` and `123456`, which are what people
  /// actually choose.
  static void validatePin(String pin) {
    if (pin.length != pinLength || !RegExp(r'^\d+$').hasMatch(pin)) {
      throw const AppFailure.validation('The PIN must be 6 digits.');
    }
    if (RegExp(r'^(\d)\1+$').hasMatch(pin)) {
      throw const AppFailure.validation(
        'Choose a PIN that is not the same digit repeated.',
      );
    }
    if (_isSequential(pin)) {
      throw const AppFailure.validation(
        'Choose a PIN that is not a run of consecutive digits.',
      );
    }
  }

  static bool _isSequential(String pin) {
    var ascending = true;
    var descending = true;
    for (var i = 1; i < pin.length; i++) {
      final delta = pin.codeUnitAt(i) - pin.codeUnitAt(i - 1);
      if (delta != 1) ascending = false;
      if (delta != -1) descending = false;
    }
    return ascending || descending;
  }

  static void _validateProfile(ClinicUser user) {
    if (user.name.trim().isEmpty) {
      throw const AppFailure.validation('The account needs a name.');
    }
  }

  static List<ClinicUser> _parseList(Object? value, String clinicId) {
    if (value is! Map) return const [];
    final users = <ClinicUser>[];
    value.forEach((key, child) {
      if (child is! Map) return;
      users.add(
        ClinicUser.fromJson(
          Map<String, dynamic>.from(child),
          id: key.toString(),
          clinicId: clinicId,
        ),
      );
    });
    users.sort((a, b) {
      if (a.active != b.active) return a.active ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return users;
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
