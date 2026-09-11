# Doctor Portal — Codebase Analysis Report

**Date:** 2026-09-08
**Analysed commit:** `03bce3e` + uncommitted working-tree changes
**Scope:** read-only audit. No source file was modified to produce this report.

---

## 0. Executive summary

| Question | Answer |
|---|---|
| Does the app work today? | Yes. `flutter analyze` = **0 errors, 4 warnings, 15 infos**. It builds and runs. |
| Total Dart code | **7,288 lines across 12 files** in `lib/` |
| Largest file | `lib/main.dart` — **3,984 lines (54.7% of the whole codebase)** |
| Database actually used | **Firebase Realtime Database**, not Firestore |
| `cloud_firestore` dependency | Declared in `pubspec.yaml`, **0 usages in `lib/`** |
| Authentication | **No Firebase Auth.** 6-digit local PIN + clinic code typed on first launch |
| Multi-tenancy | Path-prefix only: `clinics/{clinicCode}/…`, enforced **client-side only** |
| Appointments / tokens / queue | **Do not exist** in any form |
| RBAC | 2 device-level roles (doctor, receptionist). No super admin, no clinic admin, no per-user identity |
| Blocking risk for a sellable SaaS | **Security.** Without Firebase Auth, Realtime Database rules cannot isolate clinics — any client with any clinic code can read every patient record |

The good news: the existing code is **cleanly written, consistently styled, and the data layer is already clinic-scoped**. Nothing needs to be thrown away. The SaaS layer can be added *additively* on top of the existing Realtime Database tree, and the existing `records` node can stay exactly where it is with zero data migration.

---

## 1. Existing project analysis

### 1.1 File inventory

| File | Lines | Role | Status |
|---|---:|---|---|
| `lib/main.dart` | 3,984 | Bootstrap + theme + auth + **all 30+ UI widgets** | ⚠️ monolith |
| `lib/services/clinic_controller.dart` | 610 | `ChangeNotifier` data layer **+ duplicate model definitions** | ⚠️ mixed concerns |
| `lib/services/models.dart` | 304 | Second, divergent copy of the same models | ❌ **100% dead code** |
| `lib/services/medicine_service.dart` | 92 | RTDB CRUD for the clinic medicine catalogue | ✅ clean |
| `lib/services/pdf_builder.dart` | 342 | Prescription PDF generator | ✅ works, hardcoded branding |
| `lib/services/patient_report_builder.dart` | 533 | Multi-page patient report PDF | ✅ works |
| `lib/screens/patient_report_screen.dart` | 698 | Report date-range picker + preview | ⚠️ **orphaned** |
| `lib/screens/medicine_manager_screen.dart` | 524 | Medicine catalogue CRUD UI | ⚠️ **orphaned** |
| `lib/platform_bridge/firebase_bridge.dart` | 59 | PDF → Storage upload, PDF open | ✅ works |
| `lib/platform_bridge/pdf_saver_web.dart` | 32 | Web download via `dart:html` | ⚠️ deprecated API |
| `lib/platform_bridge/pdf_saver_stub.dart` | 32 | IO save + `open_file` | ✅ works |
| `lib/firebase_options.dart` | 78 | FlutterFire config, project `donation-2a91c` | ⚠️ see §4.4 |
| `test/widget_test.dart` | 36 | Placeholder, `main()` commented out | ❌ no real tests |

### 1.2 Features that exist today (must all keep working)

**Onboarding / auth**
1. First-launch clinic-code entry (min 4 chars, uppercased, stored in `SharedPreferences`).
2. Device role selection: Doctor or Receptionist.
3. 6-digit PIN creation with confirmation step, SHA-256 hashed.
4. PIN unlock screen with custom keypad and animated dots.
5. Role switching via bottom sheet (requires the other role's PIN).
6. Auto-lock after **10 minutes** of inactivity (`Listener` on pointer events + `Timer`).
7. PIN hash mirrored to RTDB per clinic per role so a re-installed device can recover.

**Receptionist portal** (3 tabs)
8. Dashboard: 6 stat cards (today's patients, follow-ups today, pending, completed, revenue, prescriptions).
9. Live patient list with pending/confirmed status chips.
10. Register patient: name, age, address, phone, case description, case type (New Case / Follow-up).
11. Returning-patient detection by phone number, with a banner showing visit count and total fees paid, and auto-fill of demographics.
12. Auto-generated `patientId` (2 name letters + last 4 phone digits) and `appointmentNumber` (`YYYYMMDD-NNN`).
13. Follow-ups tab: overdue / today / upcoming legend + colour-coded cards.
14. WhatsApp follow-up reminder via `wa.me` deep link, with `reminderSent` flag persisted.
15. Prescription preview and PDF open/download per record.

**Doctor portal** (2 tabs)
16. Dashboard with the same stats + recent patients section.
17. Patient list with search.
18. Patient history panel (all visits for a phone number, newest first, total fees).
19. Prescription form: doctor notes, dynamic medicine rows (name + dosage from presets), consultation fee.
20. Confirm prescription → writes `status: confirmed` + `prescription` to RTDB and fires a background PDF upload to Storage.
21. Set / clear follow-up date.
22. Medicine catalogue management (add/delete, duplicate-safe) — **reachable in commit `03bce3e`, unreachable in the working tree**.
23. Patient report generation (weekly / monthly / custom range, print, share) — **same problem**.

### 1.3 Working-tree regression (must be restored)

`git diff` on the uncommitted `lib/main.dart` shows two `IconButton`s were deleted from the DoctorPortal `AppBar`, along with their imports:

```dart
// present in HEAD (03bce3e), missing in the working tree:
IconButton(icon: Icon(Icons.medication_outlined), …  MedicineManagerScreen(clinicCode: …))
IconButton(icon: Icon(Icons.assessment_outlined), … PatientReportScreen(controller: …))
```

Also reverted: `_MedicineRow` lost its `clinicCode` parameter and its
`StreamBuilder<List<String>>` medicine dropdown, falling back to the hardcoded
`medicineCatalog` list. **Net effect: Medicine Management and Report Generation
are dead code in the current working tree.** Per the "do not remove or break
existing features" rule, both must be re-wired during the refactor.

---

## 2. Architecture analysis

### 2.1 Current shape

```
main()
 ├── Firebase.initializeApp(DefaultFirebaseOptions.currentPlatform)
 ├── SharedPreferences.getInstance()
 ├── if (clinicCode != null) ClinicController(clinicId: code)..initialize()
 └── runApp(MyApp(prefs, controller))
        └── _AppScreen state machine { loading, clinicCode, setup, pin, portal }
               ├── ClinicCodeScreen / SetupScreen / PinScreen
               └── DoctorPortal | ReceptionistPortal
                      └── AnimatedBuilder(animation: controller)  ← the only "state management"
```

### 2.2 Strengths

- Single, clearly-named data layer (`ClinicController`) with one RTDB listener and a 10-second timeout guard.
- All reads/writes already go through `clinics/$clinicId/…` — the multi-tenant *shape* is correct.
- Consistent design tokens (`AppColors`) and Material 3 theming.
- Platform-specific PDF handling is properly isolated behind a conditional import.
- Sensible defensive JSON parsing (`as String? ?? ''`, `DateTime.tryParse`).
- Genuinely useful UX touches already built: returning-patient banner, follow-up colour coding, auto-lock.

### 2.3 Weaknesses

| # | Problem | Evidence | Impact |
|---|---|---|---|
| A1 | 3,984-line `main.dart` holding 30+ widget classes, theme, auth, crypto and both portals | `lib/main.dart` | Unmergeable, untestable, unsellable |
| A2 | **Duplicate model definitions** in `clinic_controller.dart` *and* `models.dart` with divergent enums (`pending` vs `registered`) and field names (`createdAt` vs `confirmedAt`) | both files | Real bug risk; already papered over |
| A3 | The duplication is hidden by an 8-line `hide` clause in `main.dart` | `main.dart:44` | Analyzer now reports the whole import unused → `models.dart` is dead |
| A4 | `patient_report_builder.dart` carries a comment explaining it *must* import `clinic_controller.dart` instead of `models.dart` | `patient_report_builder.dart` header | Confirms A2 has already cost debugging time |
| A5 | No dependency injection — `ClinicController` is constructed in `main()` and hand-threaded through constructors | `main.dart` | Cannot add a second controller (queue, appointments) without touching every widget |
| A6 | No routing at all (`home:` only) | `MyApp.build` | Blocks web deep links → blocks the public patient tracking page (`/track/…`) |
| A7 | Whole-table listener: every record for all time is loaded into memory on every change | `clinic_controller.dart:301` | Fails at ~10k records; unbounded Firebase bandwidth cost |
| A8 | `appointmentNumber` computed from a **client-side count** of today's records | `clinic_controller.dart:358` | Two receptionists registering simultaneously produce the same number |
| A9 | Business logic embedded in widgets (fee maths, date maths, stats) | `main.dart` throughout | Untestable |
| A10 | Two fully-built screens are orphaned | §1.3 | Paid-for features invisible to users |
| A11 | No `Result`/error type; some failures only `debugPrint` | `firebase_bridge.dart:38` | Violates "do not silently fail" |
| A12 | Colour tokens duplicated as a private `_C` class inside `patient_report_screen.dart` | that file | Theme drift |

### 2.4 Static analysis baseline (before any change)

```
19 issues found — 0 errors, 4 warnings, 15 infos
warning  Unused import: 'services/models.dart'                     main.dart:44
warning  Unused import: 'models.dart'                              clinic_controller.dart:18
warning  Unused field 'successLight'                               medicine_manager_screen.dart:20
warning  Unused import + unreferenced main()                       test/widget_test.dart
info     'crypto' isn't a dependency of the importing package      main.dart:34
info     'dart:html' is deprecated                                 pdf_saver_web.dart:3
info     DropdownButtonFormField 'value' is deprecated  (×4)        main.dart
info     … 8 more style infos
```

Two findings deserve attention beyond style:

- **`crypto` is imported but not declared in `pubspec.yaml`.** It resolves only
  transitively through `firebase_*`. The day that transitive edge disappears,
  the build breaks. It must be declared.
- **The analyzer confirms `models.dart` is entirely unreachable**, which makes
  the model unification (A2) far cheaper than it first appears.

---

## 3. Feature gap analysis

Legend: ✅ exists · 🟡 partially exists · ❌ missing

### Phase 1 — Smart Patient Flow

| Requirement | Now | Gap |
|---|---|---|
| 1. Appointment management (`appointmentId`, `clinicId`, `doctorId`, `patientId`, date, time, token, status) | ❌ | No appointment entity. `PatientRecord` is a *walk-in visit*: no date/time slot, no `doctorId`, and only 2 statuses. Needs a new `appointments` node + 10-state machine. |
| 2. Smart token management (unique per doctor per clinic, daily reset, duplicate-safe) | 🟡 | `appointmentNumber` exists but is clinic-wide, not per doctor, and is race-prone (client-side count). Needs an RTDB **transaction** counter. |
| 3. Live patient queue (WAITING → NOTIFIED → READY → IN_CONSULTATION → COMPLETED / SKIPPED / NO_SHOW) | ❌ | Nothing. This is the flagship feature and is 100% new. |
| 4. Doctor queue control (current/next, start/complete, call next, skip, recall, no-show) | ❌ | Doctor sees an unordered patient list only. |
| 5. Smart waiting time (patients ahead × rolling avg of last ~20 consultations) | ❌ | No consultation start/end timestamps exist, so there is no data to average yet. Must be captured from day one. |
| 6. 5-level escalating notifications behind a provider abstraction | ❌ | Only a manual WhatsApp deep link for follow-ups. |
| 7. WhatsApp via official Business API, configurable | 🟡 | `wa.me` deep link requires a human to press Send. Needs a provider interface + Cloud API implementation, keys from env. |
| 8. Live public queue tracking page (no patient login) | ❌ | No routing, no public view. |
| 9. Secure tracking links `/track/{token}` with expiry + revocation | ❌ | New. Must never expose `patientId`. |
| 10. Receptionist queue dashboard (waiting / in-consult / completed / no-show + manual notify + history) | 🟡 | Dashboard exists but counts *records*, not queue states. |
| 11. Follow-up reminders at 7 / 3 / 1 / 0 days | 🟡 | Follow-up dates + manual WhatsApp exist; no schedule, no per-offset tracking, no automation. |
| 12. RBAC: SUPER_ADMIN / CLINIC_ADMIN / DOCTOR / RECEPTIONIST with explicit deny rules | 🟡 | 2 roles, device-level, no user identity, no permission checks anywhere in the code. |

### Phase 2 — Product depth

| Requirement | Now | Gap |
|---|---|---|
| 13. Advanced prescription (clinic branding, doctor qualification + registration no., diagnosis, dosage/frequency/duration/instructions, signature, drafts) | 🟡 | PDF exists with **hardcoded** "Medical Clinic Portal" header and a `+` glyph logo. Medicine has only `name` + `dosage`. No diagnosis field, no doctor identity, no draft state. |
| 14. QR prescription verification (`RX-2026-00125`, verification token, public page, revoke, expiry, audit) | ❌ | New. `pdf` already bundles `barcode`, so QR drawing needs no new dependency for the PDF. |
| 15. Patient mobile portal backend (reusable models/services) | ❌ | Logic currently lives in widgets, so nothing is reusable yet. Repository extraction is the prerequisite. |
| 16. Advanced analytics (clinic / doctor / queue, daily-weekly-monthly-custom) | 🟡 | `DashboardStats` computed in memory over all records; `patient_report_builder.dart` already does date-ranged aggregation and medicine frequency — a good base. |
| 17. Multi-clinic SaaS (super admin, clinic registry, isolation) | 🟡 | Path isolation only; no clinic registry, no clinic profile, no super-admin surface, no server-side enforcement. |
| 18. Subscription plans (STARTER / PROFESSIONAL / ENTERPRISE, status, dates, usage, limits — **no fake billing**) | ❌ | New. Model + limit enforcement + usage metering only; payment provider left as a documented interface. |

### Phase 3 — Differentiators

| Requirement | Now | Gap |
|---|---|---|
| 19. AI assistant (never claims to replace a doctor, fixed disclaimer, `AIService` → provider → prompts → safety layer, **keys server-side only**) | ❌ | New. Flutter side must call a backend, never a model vendor directly. |
| 20. "Smart Patient Flow" as the flagship, sellable narrative | ❌ | Packaging + docs + demo path. |

### Cross-cutting

| Requirement | Now | Gap |
|---|---|---|
| Reusable component library (AppButton, AppTextField, StatusBadge, PatientCard, …) | ❌ | Widgets are private `_ClassName`s inside `main.dart`, unusable elsewhere. |
| Responsive mobile / tablet / desktop / web | 🟡 | Some `LayoutBuilder` use; no breakpoint system; no reception-desk desktop layout. |
| Audit log | ❌ | None. |
| Firestore/RTDB security rules | ❌ | No `database.rules.json` in the repo. `FIREBASE_SETUP.md` documents `allow read, write: if true`. |
| Pagination / query limits | ❌ | Full-table listener. |
| Tests | ❌ | Placeholder only. |
| Documentation | 🟡 | One file, `FIREBASE_SETUP.md`, and it documents the **wrong database**. |

---

## 4. Database analysis

### 4.1 What is actually in Firebase today

Derived from every `FirebaseDatabase.instance.ref(...)` and Storage call in the code:

```
clinics/
  {clinicCode}/                        ← e.g. "DRSHAH01", typed by the user, never validated
    records/
      {pushId}/                        ← ClinicController._recordsRef
        patientId          : "PA1234"
        patientName        : "Parth A"
        age                : 34
        address            : "…"
        phoneNumber        : "9876543210"
        caseDescription    : "…"
        caseType           : "New Case" | "Follow-up"
        status             : "pending" | "confirmed"
        createdAt          : "2026-09-08T10:15:00.000"   (ISO string)
        appointmentNumber  : "20260908-003"
        reminderSent       : false
        followUpDate?      : "2026-09-15T00:00:00.000"
        prescription?/
          doctorNotes      : "…"
          consultationFee  : 500
          createdAt        : "2026-09-08T10:42:00.000"
          medicines/[ { name, dosage } ]
    pins/
      doctorPin            : "<sha256(pin + 'clinic_salt_v1')>"
      receptionistPin      : "<sha256(...)>"
    medicines/
      {pushId}             : "Paracetamol 500mg"        ← plain string values
                             (legacy List<String> format also tolerated)

Firebase Storage:
  clinics/{clinicId}/prescriptions/{recordId}.pdf
```

### 4.2 Observations

1. **It is Realtime Database, not Firestore.** `cloud_firestore` is dead weight
   in `pubspec.yaml` and `FIREBASE_SETUP.md` documents a Firestore path
   (`/clinic/data/records/{recordId}`) that the app never touches. The doc is
   stale and actively misleading.
2. **RTDB is a good fit for the queue.** Sub-second `onValue` fan-out, cheap
   presence, and transactions for token counters are exactly what a live queue
   needs. Recommendation: **stay on RTDB, drop `cloud_firestore`.** Do not run a
   dual-database architecture.
3. **`records` is a flat visit log keyed by push ID.** There is no `patients`
   collection — a "patient" is *implied* by grouping records on
   `phoneNumber.replaceAll(RegExp(r'\D'), '')`. That grouping is done in Dart on
   every call (`getAllPatientHistories`).
4. **Timestamps are ISO strings, not epoch millis.** That blocks
   `orderByChild('createdAt').startAt(...)` range queries from being efficient
   and blocks server-side rule validation on time. New nodes should store
   `int` epoch millis *and* keep the ISO string where existing readers need it.
5. **No `doctorId` anywhere.** Multi-doctor clinics are impossible today. Every
   new node needs `doctorId` from the start.
6. **No indexes declared** (`.indexOn`), because no query uses `orderByChild`.
7. **PIN hashes are stored in the database** next to patient data. With open
   rules they are world-readable, and the salt is a compile-time constant in the
   client (`'clinic_salt_v1'`), so a 6-digit PIN is brute-forceable offline in
   milliseconds (10⁶ SHA-256 = well under a second).

### 4.3 Security posture — the blocking issue

| Finding | Severity | Detail |
|---|---|---|
| No authentication of any kind reaches Firebase | 🔴 Critical | No Firebase Auth ⇒ `auth` is always `null` in rules ⇒ any working rule set must be `true`. Clinic isolation is **client-side only**. |
| Clinic code is a bearer secret, unvalidated | 🔴 Critical | Any string ≥4 chars is accepted locally; guessing/knowing a code grants full read/write to that clinic's patient data. |
| PIN salt hardcoded in the client | 🟠 High | `sha256(pin + 'clinic_salt_v1')`, no per-device salt, no iteration count, no rate limiting on attempts. |
| `FIREBASE_SETUP.md` recommends `allow read, write: if true` | 🔴 Critical | Documented insecurity; also for the wrong database. |
| Patient PII (name, age, address, phone, case notes) unencrypted and openly readable | 🔴 Critical | Direct medical-privacy exposure. |
| Prescription PDFs in Storage | 🟠 High | Storage rules not in the repo; assumed open. |
| No audit trail | 🟠 High | Cannot answer "who changed this prescription". |

**Conclusion:** the app cannot be sold to clinics in this state, and no amount
of Flutter-side work fixes it. Real authentication is the gate. The migration
must be **additive and reversible** so existing installs keep working while
clinics move over.

### 4.4 Platform configuration

`lib/firebase_options.dart` supports web, Android and iOS. **macOS, Windows and
Linux throw `UnsupportedError`** — relevant because the target "reception desk"
experience is desktop. Either register desktop apps in the Firebase project or
ship the reception desk as a **web** app (recommended: it also gives the
tracking page a URL for free).

### 4.5 Recommended target tree (additive — no migration of `records`)

```
clinics/{clinicId}/
  profile/           name, logoUrl, address, phone, timezone, branding      NEW
  subscription/      plan, status, startDate, endDate, limits, usage        NEW
  users/{userId}/    role, name, pinHash, active, doctorId?                 NEW
  doctors/{doctorId}/ name, qualification, registrationNo, specialisation,
                     avgConsultationMinutes, slotMinutes, schedule          NEW
  patients/{patientId}/ demographics + phoneKey (index)                     NEW (built lazily from records)
  appointments/{appointmentId}/  doctorId, patientId, dateKey, time, token,
                                 status, timestamps                          NEW
  queue/{dateKey}/{doctorId}/{appointmentId}/  token, state, position,
                                 calledAt, startedAt, completedAt            NEW
  tokenCounters/{dateKey}/{doctorId}  : int                                  NEW (transaction)
  consultations/{doctorId}/{id}   durationSeconds, completedAt               NEW (wait-time source)
  notifications/{appointmentId}/{id}  level, channel, status, sentAt         NEW
  trackingTokens/{token}/  appointmentId, expiresAt, revoked                 NEW
  prescriptions/{rxId}/    rxNumber, verifyToken, revoked, …                 NEW
  auditLogs/{logId}/       actorId, role, action, entity, before/after, ts    NEW
  records/{pushId}         ← UNCHANGED, keeps working exactly as today
  medicines/{pushId}       ← UNCHANGED
  pins/…                   ← kept for backwards compatibility, superseded by users/
```

Every new node lives **under `clinics/{clinicId}/`**, so a single rule guard on
that path enforces the "a clinic must never access another clinic's data"
requirement for all present and future features at once.

---

## 5. What comes next

The refactoring plan and the phase-by-phase implementation roadmap are in
[`02_IMPLEMENTATION_PLAN.md`](02_IMPLEMENTATION_PLAN.md).
