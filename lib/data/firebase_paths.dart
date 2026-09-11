// lib/data/firebase_paths.dart
// ─────────────────────────────────────────────────────────────────────────────
//  THE single source of truth for every Realtime Database path.
//
//  WHY THIS FILE EXISTS:
//    Multi-tenancy in this product is enforced by path prefixing — every piece
//    of clinic data lives under `clinics/{clinicId}/`. Previously each service
//    built that string itself (`FirebaseDatabase.instance.ref('clinics/$id/…')`
//    appeared in three separate files). One typo or one forgotten prefix is a
//    cross-clinic data leak, so paths are now constructed here and nowhere
//    else.
//
//  RULES:
//    1. Every clinic-scoped helper takes `clinicId` as its FIRST argument and
//       asserts it is non-empty. There is no default and no fallback.
//    2. Nothing outside this file may write the literal string 'clinics/'.
//    3. Existing nodes (`records`, `medicines`, `pins`) keep their exact paths
//       so no migration is needed. New nodes are added alongside them.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:firebase_database/firebase_database.dart';

class FirebasePaths {
  const FirebasePaths._();

  static FirebaseDatabase get _db => FirebaseDatabase.instance;

  // ── Guard ─────────────────────────────────────────────────────────────────
  static String _requireClinicId(String clinicId) {
    final trimmed = clinicId.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError(
        'clinicId must not be empty — refusing to build an unscoped database '
        'path. This guard prevents accidental cross-clinic access.',
      );
    }
    return trimmed;
  }

  // ── Platform-level (NOT clinic scoped) ────────────────────────────────────

  /// Registry of every clinic on the platform. Holds the clinic code, display
  /// name and subscription pointer — never any patient data.
  static DatabaseReference get clinicRegistry => _db.ref('clinicRegistry');

  static DatabaseReference clinicRegistryEntry(String clinicId) =>
      clinicRegistry.child(_requireClinicId(clinicId));

  /// Public, unauthenticated read surface for queue tracking links. Contains
  /// ONLY token → {clinicId, queueEntryId, expiry}. No names, no phone
  /// numbers, no diagnoses. See security finding S8.
  static DatabaseReference get publicTrackingTokens =>
      _db.ref('publicTracking/tokens');

  static DatabaseReference publicTrackingToken(String token) =>
      publicTrackingTokens.child(token);

  /// Public prescription verification index: RX id → {clinicId, status}.
  static DatabaseReference get publicPrescriptionIndex =>
      _db.ref('publicVerification/prescriptions');

  // ── Clinic root ───────────────────────────────────────────────────────────

  /// The path string for a clinic's subtree, e.g. `clinics/DRSHAH01`.
  ///
  /// Separated from [clinicRoot] so the tenant guard can be exercised without
  /// an initialised Firebase app — and, more importantly, so the guard runs
  /// BEFORE `FirebaseDatabase.instance` is touched. If validation happened
  /// after, an empty clinic id would surface as a confusing Firebase error
  /// instead of the explicit isolation failure it actually is.
  static String clinicPath(String clinicId) =>
      'clinics/${_requireClinicId(clinicId)}';

  static DatabaseReference clinicRoot(String clinicId) {
    final path = clinicPath(clinicId);
    return _db.ref(path);
  }

  // ── Existing nodes (paths unchanged — do not rename) ──────────────────────

  /// Legacy combined patient-visit records. Still the live store for the
  /// register → prescribe → confirm flow.
  static DatabaseReference records(String clinicId) =>
      clinicRoot(clinicId).child('records');

  static DatabaseReference record(String clinicId, String recordId) =>
      records(clinicId).child(recordId);

  static DatabaseReference medicines(String clinicId) =>
      clinicRoot(clinicId).child('medicines');

  static DatabaseReference medicine(String clinicId, String medicineKey) =>
      medicines(clinicId).child(medicineKey);

  static DatabaseReference pins(String clinicId) =>
      clinicRoot(clinicId).child('pins');

  // ── New nodes ─────────────────────────────────────────────────────────────

  /// Clinic profile: display name, address, branding, contact details.
  static DatabaseReference profile(String clinicId) =>
      clinicRoot(clinicId).child('profile');

  /// Staff accounts: `users/{userId}` → {role, name, active, pinHash, salt}.
  static DatabaseReference users(String clinicId) =>
      clinicRoot(clinicId).child('users');

  static DatabaseReference user(String clinicId, String userId) =>
      users(clinicId).child(userId);

  /// Doctor registry: qualification, registration number, consultation
  /// duration, working hours.
  static DatabaseReference doctors(String clinicId) =>
      clinicRoot(clinicId).child('doctors');

  static DatabaseReference doctor(String clinicId, String doctorId) =>
      doctors(clinicId).child(doctorId);

  /// Deduplicated patient master records, keyed by a phone-derived id.
  static DatabaseReference patients(String clinicId) =>
      clinicRoot(clinicId).child('patients');

  static DatabaseReference patient(String clinicId, String patientId) =>
      patients(clinicId).child(patientId);

  static DatabaseReference appointments(String clinicId) =>
      clinicRoot(clinicId).child('appointments');

  static DatabaseReference appointment(String clinicId, String appointmentId) =>
      appointments(clinicId).child(appointmentId);

  /// Live queue for one doctor on one day:
  /// `queue/{dateKey}/{doctorId}/{queueEntryId}`.
  static DatabaseReference queueRoot(String clinicId) =>
      clinicRoot(clinicId).child('queue');

  static DatabaseReference queueForDay(
    String clinicId,
    String dateKey,
    String doctorId,
  ) => queueRoot(clinicId).child(dateKey).child(doctorId);

  static DatabaseReference queueEntry(
    String clinicId,
    String dateKey,
    String doctorId,
    String entryId,
  ) => queueForDay(clinicId, dateKey, doctorId).child(entryId);

  /// Transactional token counters: `tokenCounters/{dateKey}/{doctorId}`.
  /// Incremented with `runTransaction` so two receptionists registering at the
  /// same instant can never receive the same token.
  static DatabaseReference tokenCounter(
    String clinicId,
    String dateKey,
    String doctorId,
  ) => clinicRoot(clinicId).child('tokenCounters').child(dateKey).child(doctorId);

  /// Rolling consultation-duration samples used by the waiting-time estimator.
  static DatabaseReference consultationSamples(
    String clinicId,
    String doctorId,
  ) => clinicRoot(clinicId).child('consultationSamples').child(doctorId);

  /// Structured prescriptions (Phase 2), separate from the legacy embedded
  /// `records/{id}/prescription` blob.
  static DatabaseReference prescriptions(String clinicId) =>
      clinicRoot(clinicId).child('prescriptions');

  static DatabaseReference prescription(String clinicId, String id) =>
      prescriptions(clinicId).child(id);

  /// Per-year running counter for human-readable `RX-YYYY-NNNNN` ids.
  static DatabaseReference prescriptionCounter(String clinicId, String year) =>
      clinicRoot(clinicId).child('prescriptionCounters').child(year);

  /// Delivery log for every notification attempt.
  static DatabaseReference notificationLogs(String clinicId) =>
      clinicRoot(clinicId).child('notificationLogs');

  /// Per-clinic notification settings (which channels are on, templates,
  /// escalation timings). Never contains provider credentials.
  static DatabaseReference notificationSettings(String clinicId) =>
      clinicRoot(clinicId).child('notificationSettings');

  /// Scheduled follow-up reminders, bucketed by due date for cheap lookup.
  static DatabaseReference followUpReminders(String clinicId) =>
      clinicRoot(clinicId).child('followUpReminders');

  /// Append-only audit trail.
  static DatabaseReference auditLogs(String clinicId) =>
      clinicRoot(clinicId).child('auditLogs');

  /// Clinic-side copy of the tracking tokens it has issued, so staff can
  /// revoke them.
  static DatabaseReference trackingTokens(String clinicId) =>
      clinicRoot(clinicId).child('trackingTokens');

  static DatabaseReference subscription(String clinicId) =>
      clinicRoot(clinicId).child('subscription');

  /// Monthly usage counters for plan-limit enforcement.
  static DatabaseReference usage(String clinicId, String monthKey) =>
      clinicRoot(clinicId).child('usage').child(monthKey);

  /// Stored AI conversations (Phase 3).
  static DatabaseReference aiConversations(String clinicId) =>
      clinicRoot(clinicId).child('aiConversations');

  // ── Cloud Storage ─────────────────────────────────────────────────────────
  //
  // Storage is a separate product with its own path namespace, but the tenant
  // rule is identical, so its paths are built here too. `firebase_bridge.dart`
  // used to interpolate this prefix itself.

  /// Where a prescription PDF is stored. Storage rules must scope reads of
  /// `clinics/{clinicId}/**` to that clinic — a PDF is patient data.
  static String prescriptionPdfPath(String clinicId, String recordId) {
    if (recordId.trim().isEmpty) {
      throw ArgumentError('recordId must not be empty.');
    }
    return '${clinicPath(clinicId)}/prescriptions/${recordId.trim()}.pdf';
  }

  /// Clinic branding assets (letterhead logo, doctor signatures).
  static String clinicAssetPath(String clinicId, String filename) {
    if (filename.trim().isEmpty) {
      throw ArgumentError('filename must not be empty.');
    }
    return '${clinicPath(clinicId)}/assets/${filename.trim()}';
  }
}
