// lib/core/auth/session.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Who is using the app right now.
//
//  WHY THIS IS NEEDED:
//    Every repository added from Step 3 onwards takes an `AuthContext`. The
//    shipped app has no such concept — it has a device role in
//    SharedPreferences and two shared PINs. This class is the single adapter
//    between the two, so the new data layer can be used today without first
//    migrating every clinic onto named accounts.
//
//  TWO WAYS TO SIGN IN, ONE WAY TO BE IDENTIFIED:
//    · [signInWithNamedAccount] — a real `ClinicUser`. Its own role, its own
//      id, so the audit trail can name a person.
//    · [signInWithDeviceRole]   — the legacy shared PIN. Synthesises a context
//      whose userId is `legacy:doctor` / `legacy:receptionist`, which is an
//      honest record of what actually happened: a shared credential was used
//      and we do not know who typed it.
//
//  WHY A LEGACY DOCTOR DEVICE BECOMES A CLINIC ADMIN:
//    In the shipped app the doctor PIN already unlocks everything the clinic
//    has — all records, all medicines, all reports. There is no other
//    administrative identity on such a device, so mapping it to `doctor`
//    instead would lock every existing single-doctor clinic out of the settings
//    and staff screens this step adds, with no way back in. Mapping it to
//    `clinicAdmin` grants no access to clinical data that the device did not
//    already have. Once a clinic creates named accounts, the role on the
//    account takes over and this mapping stops applying to them.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/foundation.dart';

import '../rbac/permission.dart';
import '../rbac/permission_matrix.dart';
import '../rbac/staff_role.dart';
import '../../data/models/clinic_user.dart';
import 'app_prefs.dart';

class Session extends ChangeNotifier {
  Session({required this.clinicId});

  /// The tenant this session can ever touch. Fixed for the life of the object:
  /// changing clinic means signing out and building a new Session, which is
  /// what makes it impossible to carry an identity across the tenant boundary.
  final String clinicId;

  ClinicUser? _user;
  AuthContext? _context;

  /// The signed-in account, when the sign-in was through a named account.
  /// Null for a legacy device-PIN session — there is no account to return.
  ClinicUser? get user => _user;

  /// Null until someone signs in. Callers that need it should use
  /// [requireContext] so the failure is a clear error rather than a null
  /// dereference.
  AuthContext? get context => _context;

  bool get isSignedIn => _context != null;

  /// True when this session came from a shared device PIN rather than a named
  /// account. The staff screens surface this, because it is the thing a clinic
  /// should fix.
  bool get isLegacyDeviceSession => _context != null && _user == null;

  AuthContext requireContext() {
    final context = _context;
    if (context == null) {
      throw StateError(
        'No one is signed in. A repository call was made outside a session.',
      );
    }
    return context;
  }

  bool can(Permission permission) => _context?.can(permission) ?? false;

  void signInWithNamedAccount(ClinicUser user) {
    // Refuse an account from another clinic outright rather than trusting that
    // the caller looked it up under the right path.
    if (user.clinicId != clinicId) {
      throw CrossTenantIdentityError(clinicId, user.clinicId);
    }
    _user = user;
    _context = user.toAuthContext();
    notifyListeners();
  }

  void signInWithDeviceRole(AppRole role) {
    _user = null;
    _context = AuthContext(
      clinicId: clinicId,
      role: role == AppRole.doctor ? StaffRole.clinicAdmin : StaffRole.receptionist,
      userId: 'legacy:${role.name}',
      displayName: role == AppRole.doctor ? 'Doctor' : 'Receptionist',
    );
    notifyListeners();
  }

  /// Called on lock and on sign-out. Locking clears the identity too — an
  /// unlocked context surviving a lock would defeat the point of locking.
  void signOut() {
    _user = null;
    _context = null;
    notifyListeners();
  }

  /// Re-reads the signed-in account after it was edited, so a role change or a
  /// deactivation takes effect without a restart.
  void refreshUser(ClinicUser updated) {
    if (_user == null || updated.id != _user!.id) return;
    if (updated.clinicId != clinicId) return;
    if (!updated.active) {
      signOut();
      return;
    }
    _user = updated;
    _context = updated.toAuthContext();
    notifyListeners();
  }
}

/// Thrown when a caller tries to install an identity from another clinic.
///
/// Deliberately not an `AppFailure`: no user can cause this and no error
/// message helps. It means a lookup was done under the wrong path, which is a
/// bug that should stop the app rather than degrade quietly.
class CrossTenantIdentityError extends Error {
  CrossTenantIdentityError(this.sessionClinicId, this.userClinicId);

  final String sessionClinicId;
  final String userClinicId;

  @override
  String toString() =>
      'Refused to sign in a user from clinic "$userClinicId" into a session '
      'scoped to clinic "$sessionClinicId".';
}
