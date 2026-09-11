// lib/data/models/queue_state.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Queue states for the Smart Patient Flow.
//
//  The queue is a separate document from the appointment so that a patient can
//  be bumped / skipped / marked no-show without mutating the canonical booking
//  record, and so that the same appointment can be restored to "waiting" if it
//  is skipped by accident.
// ─────────────────────────────────────────────────────────────────────────────

enum QueueState {
  waiting, // registered, in the waiting area
  notified, // SMS/WhatsApp notification sent — patient should head to the room
  ready, // patient has arrived at the doctor's door
  inConsultation, // doctor has called the patient in
  completed, // consultation finished
  skipped, // doctor moved on; patient still in the building
  noShow, // patient did not arrive within the allotted window
}
