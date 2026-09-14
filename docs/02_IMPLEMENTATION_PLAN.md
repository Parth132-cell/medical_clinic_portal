# Doctor Portal → Healthcare SaaS — Refactoring Plan & Implementation Roadmap

Companion to [`01_CODEBASE_ANALYSIS.md`](01_CODEBASE_ANALYSIS.md).

---

## 5. Refactoring plan

### 5.1 Guiding rules

1. **Nothing that works today may stop working.** Every existing screen, flow and
   Firebase path is preserved. Class names and behaviour are kept identical
   during extraction — moves and renames are never combined in one step.
2. **Additive database changes only.** `clinics/{id}/records`, `/medicines` and
   `/pins` are untouched. No migration script is required to ship Phase 1.
3. **Extract, don't rewrite.** `main.dart` is cut into files by moving code
   verbatim, then the seams are cleaned up.
4. **Compiles after every step.** `flutter analyze` is run at each checkpoint and
   must not regress past the 19-issue baseline.
5. **New dependencies are justified one at a time**, never speculatively.

### 5.2 Target structure

The existing project has no feature folders, so the standard layout is adopted —
with `lib/services/` kept as a compatibility surface so existing imports do not
all have to change at once.

```
lib/
  main.dart                     ← shrinks to ~80 lines (bootstrap only)
  app/
    app.dart                    ← MyApp, auth state machine, lifecycle/auto-lock
    app_router.dart             ← named routes incl. PUBLIC /track/:token, /verify/:code
    app_scope.dart              ← InheritedNotifier DI (no new package)
  core/
    config/app_config.dart      ← env via --dart-define, zero hardcoded secrets
    theme/                      ← app_colors, app_theme, app_spacing, app_breakpoints
    rbac/                       ← app_role, permission, permission_matrix
    utils/                      ← date_x, id_gen, secure_token, phone_x, validators, result
    errors/app_failure.dart
  data/
    firebase_paths.dart         ← THE single source of truth for every RTDB path
    models/                     ← unified models (see 5.4)
    repositories/               ← one repository per aggregate, all clinicId-scoped
  features/
    auth/  clinic/  patients/  appointments/  queue/  prescriptions/
    medicines/  reports/  notifications/  analytics/  subscription/
    audit/  tracking/  ai_assistant/
      └── each: model/ · service/ · controller/ · screens/ · widgets/
  shared/widgets/               ← AppButton, AppTextField, StatusBadge, PatientCard,
                                   AppointmentCard, QueueCard, AnalyticsCard,
                                   LoadingView, EmptyState, ErrorView, ResponsiveScaffold
```

### 5.3 Files to modify vs. create

**Modify (existing):**

| File | Change |
|---|---|
| `pubspec.yaml` | Declare `crypto` (already imported, undeclared). Add `http` (WhatsApp Cloud API). Remove unused `cloud_firestore`. Add `qr_flutter` at Phase 2 only. |
| `lib/main.dart` | Reduce 3,984 → ~80 lines. All widgets move out verbatim. |
| `lib/services/clinic_controller.dart` | Delete its duplicated model classes; `export 'models.dart';` instead so **every existing import keeps compiling unchanged**. Replace client-side-count `appointmentNumber` with the transactional token service. Add `limitToLast` paging. |
| `lib/services/models.dart` | Becomes the real single source of truth (currently dead code). |
| `lib/services/pdf_builder.dart` | Clinic branding + doctor identity + diagnosis + QR (Phase 2). Existing signature kept. |
| `lib/services/medicine_service.dart` | Move to `features/medicines/`, re-exported from the old path. |
| `lib/screens/*.dart` | Move to `features/reports/` and `features/medicines/`; **re-wire the two lost AppBar entry points**. |
| `lib/platform_bridge/pdf_saver_web.dart` | `dart:html` → `package:web` + `dart:js_interop` (`web` is already a dependency). |
| `FIREBASE_SETUP.md` | Rewritten: it currently documents the wrong database and `allow read, write: if true`. |
| `test/widget_test.dart` | Replaced with real unit tests. |

**Create (new, in dependency order):** `core/*`, `data/firebase_paths.dart`,
`shared/widgets/*`, then per-feature `model + repository + controller + screens`,
then `database.rules.json`, then `docs/*`.

### 5.4 Model unification (fixes analysis finding A2)

`models.dart` and `clinic_controller.dart` define `PatientRecord`,
`Prescription`, `PrescriptionMedicine`, `PatientHistory`, `DashboardStats`,
`RecordStatus` and `FollowUpStatus` **twice**, with incompatible values. The
analyzer proves `models.dart` is unreachable, so unification is low-risk:

| Decision | Reason |
|---|---|
| Keep enum values `RecordStatus { pending, confirmed }` | These strings are already persisted in Firebase. Renaming them would corrupt reads. `'registered'` is accepted as an alias on parse. |
| Keep `Prescription.createdAt` | Same reason; `'confirmedAt'` accepted as an alias on parse. |
| Keep `PatientRecord.fromJson(json, {required String id})` | Matches the live call site in `ClinicController`. |
| Carry over `pdfBase64` and `isFollowUp` from `models.dart` | Optional, defaulted — additive, harmless. |
| `clinic_controller.dart` gains `export 'models.dart';` | `pdf_builder.dart`, `patient_report_builder.dart` and both screens import models *through* `clinic_controller.dart`; the export keeps all of them compiling with **zero edits**. |
| Delete the 8-line `hide` clause in `main.dart` | It only existed to work around the duplication. |

New models are added alongside, never replacing: `Appointment`,
`AppointmentStatus`, `QueueEntry`, `QueueState`, `Doctor`, `ClinicUser`,
`ClinicProfile`, `Subscription`, `NotificationLog`, `TrackingToken`,
`AuditLogEntry`, `ConsultationSample`, `PrescriptionDetail`.

### 5.5 Bugs fixed during the refactor

| Bug | Location | Fix |
|---|---|---|
| Returning-patient auto-fill uses the **oldest** visit | `_RegisterTab._onPhoneChanged` → `history.visits.last` while `visits` is sorted newest-first | `visits.first` |
| Duplicate `appointmentNumber` under concurrent registration | `clinic_controller.dart:358` | RTDB `runTransaction` counter |
| `crypto` imported but undeclared | `pubspec.yaml` | declare it |
| Medicine Manager + Patient Report unreachable | working-tree regression | restore both entry points |
| Firebase-backed medicine dropdown reverted to a hardcoded list | `_MedicineRow` | restore the `StreamBuilder` |
| Silent PDF-upload failure | `firebase_bridge.dart` | surface via `Result` + audit log |
| 4× deprecated `DropdownButtonFormField(value:)` | `main.dart` | `initialValue:` |
| Duplicated `_C` colour class | `patient_report_screen.dart` | use `AppColors` |

### 5.6 Firebase changes

- **Stay on Realtime Database.** Drop `cloud_firestore`. No dual store.
- All new nodes under `clinics/{clinicId}/` (tree in analysis §4.5).
- New timestamps stored as **epoch millis `int`** for indexable range queries;
  existing ISO strings untouched.
- `.indexOn` declared for `appointments` (`dateKey`, `doctorId`, `status`),
  `patients` (`phoneKey`), `auditLogs` (`ts`).
- Token counters via `runTransaction` at
  `clinics/{id}/tokenCounters/{dateKey}/{doctorId}`.
- `database.rules.json` + `storage.rules` committed to the repo and wired into
  `firebase.json` (neither exists today).

### 5.7 Security changes

| # | Change | Phase |
|---|---|---|
| S1 | Introduce an `AuthService` interface with today's `PinAuthService` behind it, so authentication can change without touching feature code | 1 |
| S2 | Per-clinic `users/{userId}` with role, replacing device-level PIN roles (PIN flow preserved as the UX) | 1 |
| S3 | Per-user random salt + iterated hashing for PINs; attempt throttling with lockout | 1 |
| S4 | Server-side clinic-code validation against a `clinicRegistry` node; unknown codes rejected at entry | 1 |
| S5 | `PermissionGuard` checked in **repositories**, not only hidden in the UI | 1 |
| S6 | `database.rules.json` shipped in two profiles: `open-legacy` (today's behaviour, clearly labelled insecure) and `authenticated` (requires `auth.uid` + clinic membership) | 1 |
| S7 | Audit log on patient create, appointment create/cancel, prescription create/change, queue transitions, user changes | 1 |
| S8 | Tracking tokens: 32-byte URL-safe random, expiring, revocable, **never** containing a patient or record ID; tracking page shows token + position + ETA only — no name, no phone, no diagnosis | 1 |
| S9 | All provider config (`WHATSAPP_*`, `AI_BACKEND_URL`, …) read from `--dart-define`; **zero secrets in source**; missing config disables the provider instead of crashing | 1 |
| S10 | Prescription verification page shows only clinic name, doctor name, date, validity — never medicines or notes | 2 |
| S11 | AI provider keys live **only** in a backend; Flutter calls `AI_BACKEND_URL` and never a model vendor directly | 3 |
| S12 | Firebase Auth migration guide (email/password for staff, custom claims for `clinicId` + role) | documented in 1, executed when the user enables Auth |

> **Note for the project owner:** S6/S12 require enabling Firebase Authentication
> in the Firebase console. Until that is done, the strict rule profile cannot be
> deployed and clinic isolation remains client-side. This is called out as the
> single blocking item before selling to a real clinic.

---

## 6. Implementation roadmap

Each step ends with `flutter analyze` and a compiling app.

### Phase 1 — foundation + "Smart Patient Flow"

| Step | Deliverable |
|---|---|
| **3** | Foundation: `core/` (theme, config, RBAC, utils), `data/firebase_paths.dart`, `shared/widgets/`, model unification, `pubspec` fixes, `main.dart` → `app/` extraction, both orphaned screens re-wired, listed bugs fixed |
| **4** | Clinic profile + staff/doctor registry + RBAC enforcement (`ClinicProfile`, `Doctor`, `ClinicUser`, permission matrix, admin screens) |
| **5** | Appointments: model, repository, controller, create/edit/cancel/reschedule, daily/upcoming/completed/cancelled views, search + filter, history |
| **6** | Tokens: transactional per-doctor daily counters, duplicate-safe, daily reset |
| **7** | Live queue: state machine, `QueueRepository`, receptionist queue dashboard (move / skip / cancel / arrived / ready) |
| **8** | Doctor queue control: current + next patient, start/complete/call-next/skip/recall/no-show, consultation timing capture, auto-advance |
| **9** | Smart waiting time: rolling average of the last 20 completed consultations per doctor, live ETA, documented fallback |
| **10** | Notification architecture: `NotificationService` + `WhatsAppCloudProvider` / `WhatsAppDeepLinkProvider` / `SmsProvider` / `PushProvider` / `EmailProvider`, 5 escalation levels, templates, delivery log, settings screen |
| **11** | Public tracking: `/track/{token}`, secure token issue/verify/revoke, live ETA page, responsive, no login, no PII |
| **12** | Follow-up reminder scheduling (7 / 3 / 1 / 0 days) on top of step 10 |
| **13** | Audit logging wired through every mutating repository |
| **14** | Rules + docs: `database.rules.json`, `storage.rules`, security & architecture docs, unit tests for token / queue / ETA logic |

### Phase 2 — product depth

| Step | Deliverable |
|---|---|
| 15 | Advanced prescription: clinic branding, doctor qualification + registration number, diagnosis, structured medicines (dosage / frequency / duration / instructions), follow-up date, signature, drafts, history |
| 16 | QR verification: `RX-YYYY-NNNNN`, verification token, QR in PDF, public verify page, revoke, expiry, verification audit log |
| 17 | Analytics: clinic / doctor / queue dashboards, daily-weekly-monthly-custom, reusing `patient_report_builder` |
| 18 | Patient-portal API surface: stable, documented repositories + DTOs for the future patient app |
| 19 | SaaS layer: clinic registry, super-admin console, onboarding |
| 20 | Subscription: plans, status, dates, usage metering, limit enforcement, `PaymentProvider` interface left unimplemented (no fake billing) |

### Phase 3 — differentiators

| Step | Deliverable |
|---|---|
| 21 | AI assistant: `AIService` → `AIProvider` (HTTP to the user's backend) → prompt manager → conversation store → safety layer, with the mandatory disclaimer rendered on every response |
| 22 | "Smart Patient Flow" packaging: feature docs, demo script, screenshots, pricing-tier mapping |

### Sequencing constraints

- Step 4 precedes 5 — appointments need `doctorId`.
- Step 8 precedes 9 — the ETA needs real consultation durations.
- Step 10 precedes 11 and 12 — both send notifications.
- Step 16 depends on 15.
- Step 20 depends on 19.

---

## 8. Progress log

### Step 3 — foundation — **complete** (2026-09-11)

Verification at close: `flutter analyze` → **no issues**; `flutter test` → **42 passing**;
`flutter build web` → **succeeds**, and the Wasm dry run now succeeds too.

**Structure.** `main.dart` went from 4,100 lines to 59 — bootstrap only. Every
widget moved out *verbatim* into 22 files; a line-by-line diff of the before and
after confirmed **zero lines of logic lost**, the only addition being one
`const FollowUpLegend({super.key})` constructor that becoming public required.

| New file | Lines |
|---|---|
| `app/app.dart` | 233 |
| `core/auth/app_prefs.dart` · `services/clinic_pin_service.dart` | 41 · 31 |
| `features/auth/` — clinic_code, setup, pin, switch_role, widgets/pin_pad | 183 · 382 · 257 · 199 · 160 |
| `features/reception/` — portal, dashboard, register_tab, follow_ups_tab | 93 · 134 · 408 · 287 |
| `features/doctor/` — portal, dashboard, patients_tab, history_panel | 169 · 190 · 259 · 196 |
| `features/prescriptions/` — doctor_review_form, medicine_row | 483 · 194 |
| `shared/widgets/` — loading_screen, connection_error_screen, stat_card, patient_card | 4 files |

26 widget classes that had been private to the monolith are now public with
`super.key`, because Dart privacy is per-file and the split would otherwise have
broken every cross-feature reference.

**Also landed in Step 3:**

- Both orphaned screens re-wired — Medicine Manager and Patient Report were
  unreachable from the UI. Two AppBar buttons restored them.
- Medicine dropdown restored to the clinic's own Firebase list (it had reverted
  to a hardcoded catalog); the catalog is now only a fallback for a clinic with
  no medicines yet. `MedicineRow` became stateful so it does not resubscribe to
  Firebase on every keystroke, and re-adds a since-deleted medicine to the
  options so editing an old prescription cannot trip the dropdown assertion.
- One palette, not three. `AppColors` was declared in `main.dart` and
  copy-pasted as a private `_C` into both screens. All three collapsed into
  `core/theme/`.
- Silent failures surfaced: a failed prescription-PDF upload now propagates as
  an `AppFailure` → `ClinicController.pdfUploadWarning` → a SnackBar, instead of
  vanishing into a `debugPrint`; a failed PDF *open* likewise.
- `ClinicController.error` was set but never rendered — a clinic with no
  connectivity saw a blank portal. Added `ConnectionErrorScreen` with Retry, and
  made `initialize()` re-entrant so Retry cannot leak a second listener.
- `FirebasePaths` validated the clinic id *after* touching
  `FirebaseDatabase.instance`, so the tenant-isolation assertion surfaced as a
  confusing Firebase error. Extracted a pure `clinicPath()` that validates first.
- `pdf_saver_web.dart` migrated off deprecated `dart:html` to `package:web` +
  `dart:js_interop`; the conditional import now keys on `dart.library.js_interop`
  so a WASM build is possible.
- Four deprecated `DropdownButtonFormField(value:)` → `initialValue:`.
- `test/widget_test.dart` declared `main()` twice, so its one test never ran.
  Replaced with `test/services/models_test.dart` (23 tests) and
  `test/core/rbac_test.dart` (19 tests, covering the two invariants that leak
  patient data if broken: role permissions and clinic-path isolation).

**Deferred from Step 3** (not blocking Step 4): the generic `shared/widgets/`
component set (AppButton, AppTextField, StatusBadge, EmptyState, ErrorView,
ResponsiveScaffold), `app_router.dart` and `app_scope.dart` — these are wanted
when the public `/track/{token}` and `/verify/{code}` routes land at steps 11
and 16, and the remaining `core/utils/` helpers (`id_gen`, `secure_token`,
`validators`, `result`) when the features that need them land.

**Next:** Step 4 — the `Doctor` aggregate and `doctorId`, which steps 5–9 depend on.

### Step 4 — doctors, clinic profile and named staff accounts — **complete** (2026-09-11)

Verification at close: `flutter analyze` → **no issues**; `flutter test` → **154 passing**
(up from 42).

**Data layer.** `FirebasePaths` gained the clinic-scoped nodes; every path still
throws `ArgumentError` on an empty clinic id, so the tenant boundary is checked
before any Firebase handle is touched.

| New file | What it is |
|---|---|
| `core/auth/pin_hasher.dart` | PBKDF2-HMAC-SHA256, per-user 16-byte salt, 50,000 iterations, run through `compute()`. Verifies the legacy `sha256(pin + 'clinic_salt_v1')` digest too, so no existing device is locked out. |
| `core/auth/session.dart` | The one adapter between the shipped device role and the `AuthContext` every new repository takes. |
| `core/utils/id_gen.dart` | `newId`, `secureToken`, `shortCode` + `normaliseShortCode`. |
| `data/models/` | `doctor.dart`, `working_hours.dart`, `clinic_profile.dart`, `clinic_user.dart`. |
| `data/repositories/` | `doctor_repository.dart`, `clinic_repository.dart`, `staff_repository.dart`, `token_repository.dart`. |
| `features/clinic/` | `clinic_admin_screen.dart` (hub) + settings / doctor-registry / staff-accounts tabs, two editor sheets, `widgets/sheet_chrome.dart`. |
| `shared/widgets/` | `empty_state.dart`, `failure_view.dart`, `form_section.dart`. |

**Security properties that are asserted, not merely intended:**

- `ClinicUser.toJson` omits **every** credential field. The test enumerates
  `pinHash`, `pinSalt`, `pinIterations`, `pinAlgorithm`, `legacyPinHash`, `pin`
  and additionally greps the serialised values for the real hash and salt
  strings. Credentials have exactly one write path: `StaffRepository.setPin`.
- The world-readable payloads are asserted by **exact key set**:
  `ClinicProfile.toPublicJson()` = `{name, logoUrl, phone, city}`,
  `Doctor.toPublicJson()` = `{name, specialization, roomNumber}`. Adding a field
  to either cannot pass silently — the test has to be edited, which makes it a
  decision. The clinic licence number, admin email, full address and doctor
  phone/registration number are each separately asserted absent.
- `StaffRepository.verifyPin` returns null identically for a wrong PIN, an
  unknown user and a deactivated one, so it cannot enumerate accounts.
  `listSignInCandidates` returns names and roles only.
- A clinic admin cannot mint a `SUPER_ADMIN`; refused in the repository and not
  offered in the UI.
- `Session` refuses an identity from another clinic with `CrossTenantIdentityError`
  rather than coercing it, and `signOut` is asserted to leave **every**
  `Permission` denied.
- An unknown role on the wire falls back to `receptionist` — the least-privileged
  role — rather than to anything permissive.

**Two real defects found by the new tests, both in `working_hours.dart`:**

1. `windowsOn(day)..sort(...)` sorted the stored list **in place**. Every list in
   `WorkingHours.defaultSchedule` is `const`, so `slotsOn` and `nextOpening`
   threw `Unsupported operation: Cannot modify an unmodifiable list` on *every*
   call against the product's own out-of-the-box schedule. Fixed by sorting a
   copy. 13 tests were red on this alone.
2. `nextOpening` reported the clinic closed at its exact opening minute — at
   09:00 sharp it returned the evening window, wrong by eight hours. The guard
   was `from.isAfter(start)`; it is now `!start.isAfter(from)`.

   While fixing these, window times moved from `day.add(Duration(minutes: …))` to
   `DateTime(y, m, d, 0, minutes)`, so a schedule means wall-clock time and does
   not shift by an hour across a DST boundary.

**Migration behaviour — nothing existing breaks:**

- The two shared per-role PINs keep working, unchanged, forever. The account
  picker on the PIN screen only appears once a clinic has created accounts, and
  the shared PIN stays on that list afterwards so nobody is locked out mid-rollout.
- A legacy shared-salt hash upgrades itself to a per-user salted one on the first
  successful sign-in; the upgrade write is best-effort so a transient network
  failure cannot refuse a correct PIN.
- A legacy **doctor** device maps to `CLINIC_ADMIN`. That PIN already unlocks
  everything the clinic has, there is no other administrative identity on such a
  device, and mapping it to `DOCTOR` would lock every existing single-doctor
  clinic out of the new admin screens with no way back in.
- Doctors and staff are **deactivated, never deleted**, so prescriptions, queue
  history and analytics stay attributable.

**Also landed in Step 4:** the admin hub is reachable from both portal app bars,
gated on `clinicViewSettings` (hidden, not disabled — a disabled control invites
someone to go looking for the permission); `Session` is threaded through
`app/app.dart`, created when the clinic code is known and **cleared on lock**, so
an unlocked context cannot survive the lock screen.

**Next:** Step 5 — appointments, which need the `doctorId` this step created.

---

### Step 5 — the appointment book — **complete** (2026-09-13)

Verification at close: `flutter analyze` → **no issues**; `flutter test` →
**196 passing** (up from 154); `flutter build web` → **succeeds**.

| New file | What it is |
|---|---|
| `data/models/appointment.dart` | The booking, its 10-state machine, and `patientKeyOf`'s counterpart fields. Separate from `QueueEntry` and `PatientRecord` because their lifetimes differ. |
| `data/repositories/appointment_repository.dart` | Every read and write, each guarded on both dimensions (`require(permission)` + `requireSameClinic`). Also `patientKeyOf`, the join between a patient's walk-ins and their bookings. |
| `features/appointments/appointment_controller.dart` | `ChangeNotifier`, matching `ClinicController`. One live subscription, switched on date change. |
| `features/appointments/appointments_screen.dart` | Day book + upcoming, filters, search, per-patient history sheet. |
| `features/appointments/appointment_editor_sheet.dart` | Book and edit. Slots are offered, not typed. |
| `features/appointments/widgets/appointment_card.dart` | One booking as a row: one permission-gated primary action, everything else behind the overflow. |
| `shared/widgets/status_badge.dart` | The shared status pill, with the appointment → colour and queue → colour mappings in one place so a status cannot be orange on one screen and red on the next. |

**The status machine is the spine, and it is enforced at the write.**
Transitions are declared once (`AppointmentStatusX.allowedNext`) as a whitelist,
not a blacklist: the moves that lose clinical information — `completed` →
`scheduled` would hide a consultation that happened, `cancelled` → `checkedIn`
would admit a patient the clinic told not to come — are absent, and absences are
only reviewable if the legal set is written down in one place. The repository
re-reads the stored status and re-validates before every update, because the
button that triggered the write was drawn from a snapshot that a second
receptionist may already have invalidated.

**Properties asserted by the new tests (42 of them):**

- `isTerminal` and `allowedNext.isEmpty` are asserted to *agree for every
  status*, so the two cannot drift and lie to the UI independently.
- Nothing leads out of a terminal state — asserted over the full cross product,
  not case by case.
- `completed` is reachable **only** from `inConsultation`. This is what makes the
  measured consultation duration, and therefore the step-9 ETA, trustworthy: a
  booking cannot be marked done without a consultation having been started.
- A patient who is present can never be recorded as a cancellation — only as a
  no-show. The reverse would flatter the clinic's own no-show rate.
- Every status transitions to itself, so a retried write is idempotent.
- `Appointment.toPublicJson()` is asserted by **exact key set**
  (`{appointmentNumber, doctorName, scheduledAt, status, queue}`) and separately
  greped for the patient's name, phone and patient key. A tracking link is
  readable by anyone holding it (security finding S8), so adding a field to that
  payload cannot pass silently — the test has to be edited, which makes it a
  decision.
- `patientKeyOf` is stable across the formatting a front desk actually types
  (`98765 43210`, `+91 9876543210`, `(987) 654-3210`, mixed case, stray
  whitespace). If it were not, a patient's history would silently split in two
  and the doctor would see half of it.
- An unknown status on the wire parses to `scheduled` rather than throwing —
  keeping the patient visible is the safe direction to be wrong in.

**Two defects found and fixed while building the screen:**

1. **Slots were computed against the wrong day.** `freeSlots` derived
   availability from the controller's `_all`, which only ever holds the
   *subscribed* day. The booking sheet lets someone pick any date, so it would
   have offered slots already taken on the day they actually chose. Split into a
   pure `slotsFrom(doctor, day, against, {excludeId})`, a synchronous
   `freeSlots` over the loaded day, and an async `availableSlots` that reads the
   day first when it differs. The pure function is directly testable, which is
   how the next defect surfaced.
2. **`occupiesSlot` is not `isActive`.** Slot availability used "is not
   terminal", which is wrong in both directions. `completed` is terminal but
   **does** hold its slot — a patient was genuinely seen in that time, and
   re-offering it double-books time the doctor already spent. `waitlisted` is
   active but holds **nothing** — that status means the clinic was full and the
   patient agreed to wait for a cancellation, so letting their row block the
   slot they are queued for means the cancellation they are waiting for can
   never free it. Now a named property on the status, with a test asserting the
   two states where it deliberately disagrees with `isActive`.

   Also caught in the same pass: the card's "Accept" on a patient-requested
   booking was wired to `confirm`, but `requested → confirmed` is not a legal
   transition — the booking has no slot yet. It now calls `accept`
   (→ `scheduled`), and "Mark confirmed" moved to the overflow where a
   reminder-acknowledged booking belongs.

**Editing does not move the booking.** Details and slot are separate writes with
separate permissions (`appointmentCreate` vs `appointmentReschedule`), saved in
that order: correcting a misspelled name needs no reschedule rights, and a failed
move does not take the spelling fix down with it. A booking being edited is
excluded from its own collision check (`excludeId`), or it could never be left
where it is.

**Degrading rather than blocking, in three places.** A token allocation failure
does not stop a check-in — a patient standing at the desk must be admitted even
when the counter is unreachable. A slot-list load failure falls back to the
manual time picker rather than refusing the booking. A doctor-registry read
failure costs the per-doctor filter, not the day's work.

**Also landed:** the book is reachable from both portal app bars, gated on
`appointmentView` — hidden, not disabled, matching step 4's settings entry point.
A receptionist gets create/reschedule/cancel/check-in; a doctor gets view,
reschedule and consult, so they never see a Cancel they cannot use.

**Known gap, deliberately deferred to step 14:** `clinics/{id}/appointments`
wants `.indexOn: ["scheduledAt", "patientId"]`. There is no `database.rules.json`
in the repo yet — it is step 14's deliverable — and an RTDB deploy **replaces the
entire ruleset**, so committing a file containing only an index and no read/write
rules would default-deny everything and take the live app down the moment anyone
ran `firebase deploy`. Until then Firebase serves these queries with a
client-side filter and logs a warning: correct, but it downloads more than it
needs, so this must land before a clinic has a large book.

**Next:** Step 6 — tokens wired through the check-in path, then step 7's live
queue, which is what the `queue` field on the booking already anticipates.
