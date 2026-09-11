// lib/core/rbac/permission.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The complete set of capabilities in the product.
//
//  Permissions are deliberately fine-grained and named after the ACTION, not
//  after the screen, so that the same permission can guard a button, a route
//  and a repository call.
// ─────────────────────────────────────────────────────────────────────────────

enum Permission {
  // ── Patients ──────────────────────────────────────────────────────────────
  patientCreate,
  patientView,
  patientEdit,
  patientViewFullHistory,

  // ── Appointments ──────────────────────────────────────────────────────────
  appointmentCreate,
  appointmentView,
  appointmentReschedule,
  appointmentCancel,

  // ── Queue ─────────────────────────────────────────────────────────────────
  queueView,
  queueManage, // receptionist: move / skip / mark arrived
  queueConsult, // doctor: start / complete / call next / no-show

  // ── Prescriptions ─────────────────────────────────────────────────────────
  prescriptionCreate,
  prescriptionView,
  prescriptionRevoke,

  // ── Medicines ─────────────────────────────────────────────────────────────
  medicineView,
  medicineManage,

  // ── Notifications ─────────────────────────────────────────────────────────
  notificationSend,
  notificationConfigure,

  // ── Reports & analytics ───────────────────────────────────────────────────
  reportView,
  analyticsViewClinic,
  analyticsViewOwn,

  // ── Clinic administration ─────────────────────────────────────────────────
  clinicViewSettings,
  clinicEditSettings,
  staffView,
  staffManage,

  // ── Billing ───────────────────────────────────────────────────────────────
  subscriptionView,
  subscriptionManage,

  // ── Platform ──────────────────────────────────────────────────────────────
  platformManageClinics,
  auditLogView,
}
