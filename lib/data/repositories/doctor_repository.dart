// lib/data/repositories/doctor_repository.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The clinic's doctor registry.
//
//  SINGLE-DOCTOR CLINICS KEEP WORKING:
//    [resolveDefaultDoctorId] returns the only active doctor when a clinic has
//    exactly one, and `TokenRepository.generalDoctorId` when it has none. That
//    is what lets steps 5–9 be written against a real `doctorId` without
//    forcing every existing clinic to configure a registry first.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:firebase_core/firebase_core.dart';

import '../../core/errors/app_failure.dart';
import '../../core/rbac/permission.dart';
import '../../core/rbac/permission_matrix.dart';
import '../../core/utils/id_gen.dart';
import '../firebase_paths.dart';
import '../models/doctor.dart';
import 'token_repository.dart';

class DoctorRepository {
  const DoctorRepository();

  /// Live list for [context]'s clinic, active doctors first then by name.
  ///
  /// `queueView` rather than `staffView`: a receptionist has to pick a doctor
  /// when registering a patient, and they are not clinic administrators.
  Stream<List<Doctor>> watchAll(AuthContext context) {
    PermissionGuard.require(context, Permission.queueView);
    return FirebasePaths.doctors(context.clinicId).onValue.map(
      (event) => _parseList(event.snapshot.value, context.clinicId),
    );
  }

  Future<List<Doctor>> readAll(AuthContext context) async {
    PermissionGuard.require(context, Permission.queueView);
    try {
      final snap = await FirebasePaths.doctors(context.clinicId).get();
      return _parseList(snap.value, context.clinicId);
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'load the doctor list');
    }
  }

  Future<Doctor?> read(AuthContext context, String doctorId) async {
    PermissionGuard.require(context, Permission.queueView);
    if (doctorId.trim().isEmpty) return null;
    try {
      final snap = await FirebasePaths.doctor(context.clinicId, doctorId).get();
      final value = snap.value;
      if (value is! Map) return null;
      return Doctor.fromJson(
        Map<String, dynamic>.from(value),
        id: doctorId,
        clinicId: context.clinicId,
      );
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'load that doctor');
    }
  }

  /// Creates a doctor and returns the stored record, which carries the
  /// generated id.
  Future<Doctor> create(AuthContext context, Doctor draft) async {
    PermissionGuard.require(context, Permission.staffManage);
    _validate(draft);

    // The id is generated here rather than taken from the draft so a caller
    // cannot overwrite an existing doctor by passing an id that already exists.
    final doctor = Doctor(
      id: newId(),
      clinicId: context.clinicId,
      name: draft.name.trim(),
      userId: draft.userId,
      qualification: draft.qualification.trim(),
      registrationNumber: draft.registrationNumber.trim(),
      specialization: draft.specialization.trim(),
      phone: draft.phone.trim(),
      email: draft.email.trim(),
      roomNumber: draft.roomNumber.trim(),
      signatureUrl: draft.signatureUrl,
      photoUrl: draft.photoUrl,
      consultationMinutes: draft.consultationMinutes,
      workingHours: draft.workingHours,
      active: draft.active,
      createdAt: DateTime.now(),
    );

    try {
      await FirebasePaths.doctor(
        context.clinicId,
        doctor.id,
      ).set(doctor.toJson());
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'add that doctor');
    }
    return doctor;
  }

  Future<void> update(AuthContext context, Doctor doctor) async {
    PermissionGuard.requireSameClinic(context, doctor.clinicId);
    PermissionGuard.require(context, Permission.staffManage);
    _validate(doctor);
    try {
      await FirebasePaths.doctor(
        doctor.clinicId,
        doctor.id,
      ).update(doctor.toJson());
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'save that doctor');
    }
  }

  /// Deactivates rather than deletes.
  ///
  /// Prescriptions, queue history and analytics all reference a doctorId. A
  /// hard delete would leave those dangling, so a doctor who leaves is marked
  /// inactive and simply stops appearing in new bookings.
  Future<void> setActive(
    AuthContext context,
    String doctorId,
    bool active,
  ) async {
    PermissionGuard.require(context, Permission.staffManage);
    try {
      await FirebasePaths.doctor(
        context.clinicId,
        doctorId,
      ).update({'active': active});
    } on FirebaseException catch (e, s) {
      throw _wrap(e, s, 'change that doctor\'s status');
    }
  }

  /// The doctorId to use when the caller has not chosen one.
  ///
  /// Resolution order, and why:
  ///   1. The signed-in user's own doctorId — a doctor working their own queue.
  ///   2. The single active doctor — the overwhelmingly common clinic shape,
  ///      where asking "which doctor?" would be a pointless extra tap.
  ///   3. `generalDoctorId` — the shared bucket the legacy numbering used, so a
  ///      clinic with no registry configured behaves exactly as it does today.
  ///
  /// Returns null when the clinic has several active doctors: that is a real
  /// choice and the caller must present it rather than guess.
  Future<String?> resolveDefaultDoctorId(AuthContext context) async {
    if (context.doctorId != null && context.doctorId!.isNotEmpty) {
      return context.doctorId;
    }
    final all = await readAll(context);
    final active = all.where((d) => d.active).toList();
    if (active.length == 1) return active.first.id;
    if (active.isEmpty) return TokenRepository.generalDoctorId;
    return null;
  }

  static void _validate(Doctor doctor) {
    if (doctor.name.trim().isEmpty) {
      throw const AppFailure.validation('The doctor needs a name.');
    }
    if (doctor.consultationMinutes <= 0 ||
        doctor.consultationMinutes > 8 * 60) {
      throw const AppFailure.validation(
        'Consultation length must be between 1 minute and 8 hours.',
      );
    }
  }

  static List<Doctor> _parseList(Object? value, String clinicId) {
    if (value is! Map) return const [];
    final doctors = <Doctor>[];
    value.forEach((key, child) {
      if (child is! Map) return;
      doctors.add(
        Doctor.fromJson(
          Map<String, dynamic>.from(child),
          id: key.toString(),
          clinicId: clinicId,
        ),
      );
    });
    doctors.sort((a, b) {
      if (a.active != b.active) return a.active ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return doctors;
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
