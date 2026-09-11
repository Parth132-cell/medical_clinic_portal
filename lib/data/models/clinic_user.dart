// lib/data/models/clinic_user.dart
// ─────────────────────────────────────────────────────────────────────────────
//  A staff login.
//
//  WHAT THE SHIPPED APP HAS:
//    Two PINs per clinic — one for "doctor", one for "receptionist" — stored at
//    `clinics/{code}/pins/{role}`. Everyone sharing a role shares a PIN, so the
//    audit trail can never say WHO did something, only which role did.
//
//  WHAT THIS ADDS:
//    Named accounts with their own PIN and their own `StaffRole`. That is the
//    prerequisite for the audit log (step 13), for "my patients" analytics
//    (step 17), and for a clinic admin being able to revoke one leaver's access
//    without resetting the PIN for the whole front desk.
//
//  MIGRATION:
//    The old per-role PINs keep working. `StaffRepository` reads a named user
//    first and falls back to the legacy role PIN, so a clinic that has not
//    created accounts yet is unaffected.
//
//  THE HASH NEVER LEAVES THE REPOSITORY LAYER:
//    [fromJson] reads it because the repository must verify against it, but
//    [toJson] does NOT write it — credentials are persisted only through
//    `StaffRepository.setPin`, which is the one code path that may touch them.
//    That asymmetry is deliberate: it makes it impossible to round-trip a user
//    through the UI and accidentally overwrite or echo their credential.
// ─────────────────────────────────────────────────────────────────────────────

import '../../core/auth/pin_hasher.dart';
import '../../core/rbac/permission.dart';
import '../../core/rbac/permission_matrix.dart';
import '../../core/rbac/staff_role.dart';

class ClinicUser {
  const ClinicUser({
    required this.id,
    required this.clinicId,
    required this.name,
    required this.role,
    this.doctorId,
    this.phone = '',
    this.email = '',
    this.active = true,
    this.createdAt,
    this.lastLoginAt,
    this.pinRecord,
    this.legacyPinHash = '',
  });

  final String id;
  final String clinicId;
  final String name;
  final StaffRole role;

  /// Set when this login belongs to someone with a `Doctor` profile, so the
  /// queue can scope to "my patients" without a name lookup.
  final String? doctorId;

  final String phone;
  final String email;

  /// A deactivated user cannot sign in, but their name stays attached to every
  /// audit entry and prescription they created. Never delete a user who has
  /// touched clinical data.
  final bool active;

  final DateTime? createdAt;
  final DateTime? lastLoginAt;

  /// The modern per-user salted hash. Null for an account that has not set a
  /// PIN yet, or one still on the legacy scheme.
  final PinHashRecord? pinRecord;

  /// The original `sha256(pin + constant)` digest, kept only so existing
  /// devices are not locked out. Upgraded to [pinRecord] on next successful
  /// sign-in.
  final String legacyPinHash;

  bool get hasPin => pinRecord != null || legacyPinHash.isNotEmpty;

  /// True when this account still needs migrating off the shared-salt scheme.
  bool get needsPinUpgrade => pinRecord == null && legacyPinHash.isNotEmpty;

  bool can(Permission permission) => PermissionMatrix.can(role, permission);

  /// The identity to pass into repository calls.
  AuthContext toAuthContext() => AuthContext(
    clinicId: clinicId,
    role: role,
    userId: id,
    doctorId: doctorId,
    displayName: name,
  );

  ClinicUser copyWith({
    String? name,
    StaffRole? role,
    String? doctorId,
    String? phone,
    String? email,
    bool? active,
    DateTime? lastLoginAt,
    PinHashRecord? pinRecord,
    String? legacyPinHash,
  }) {
    return ClinicUser(
      id: id,
      clinicId: clinicId,
      name: name ?? this.name,
      role: role ?? this.role,
      doctorId: doctorId ?? this.doctorId,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      active: active ?? this.active,
      createdAt: createdAt,
      lastLoginAt: lastLoginAt ?? this.lastLoginAt,
      pinRecord: pinRecord ?? this.pinRecord,
      legacyPinHash: legacyPinHash ?? this.legacyPinHash,
    );
  }

  /// Profile fields only. Deliberately excludes every credential field — see
  /// the note at the top of this file.
  Map<String, dynamic> toJson() => {
    'name': name,
    'role': role.wireValue,
    'doctorId': doctorId,
    'phone': phone,
    'email': email,
    'active': active,
    'createdAt': (createdAt ?? DateTime.now()).millisecondsSinceEpoch,
    if (lastLoginAt != null)
      'lastLoginAt': lastLoginAt!.millisecondsSinceEpoch,
  };

  factory ClinicUser.fromJson(
    Map<String, dynamic> json, {
    required String id,
    required String clinicId,
  }) {
    return ClinicUser(
      id: id,
      clinicId: clinicId,
      name: json['name'] as String? ?? '',
      role: StaffRoleX.fromWireValue(json['role'] as String?),
      doctorId: (json['doctorId'] as String?)?.isEmpty ?? true
          ? null
          : json['doctorId'] as String?,
      phone: json['phone'] as String? ?? '',
      email: json['email'] as String? ?? '',
      active: json['active'] as bool? ?? true,
      createdAt: _epoch(json['createdAt']),
      lastLoginAt: _epoch(json['lastLoginAt']),
      pinRecord: PinHashRecord.fromJson(json),
      legacyPinHash: json['legacyPinHash'] as String? ?? '',
    );
  }

  static DateTime? _epoch(dynamic v) {
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    if (v is String) return DateTime.tryParse(v);
    return null;
  }
}
