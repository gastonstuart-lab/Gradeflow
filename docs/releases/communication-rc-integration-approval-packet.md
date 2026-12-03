# Integration & Security Approval Packet — Integrated Communication Release Candidate (#198)

> **Status:** **PLAN-ONLY / AWAITING OWNER APPROVAL** (Red Risk per `AGENTS.md` and `docs/ai-agents/task-risk-model.md`).
> No production deployment, no production `firestore.rules` / `storage.rules` change, no merge to `main` or `commercial-basic/teacher-journey-parity`, and no `pubspec.yaml`/`pubspec.lock` edits have been made.

---

## Title

Integrate Verified Communication Centre (`eed7547`) with Unified Staging Security Rules, Authorized Firebase PDF Delivery, ClassSurface Shortcut & Lesson Attendance Handoff for Two-Computer Independent-Account Testing

## Goal

Produce **one integrated staging Release Candidate** on an isolated candidate branch (preserving `commercial-basic/teacher-journey-parity` @ `e952e72` and `feat/classroom-display-phase1a-poc` @ `1f1b602` untouched) so Stuart can physically test all four Communication Centre journeys on **two separate computers with two independent teacher accounts** (plus an Attendance Office / Admin account) against a real isolated Firebase staging project — with real cloud persistence, real file-level PDF authorization, automatic lesson attendance → Office visibility, and zero regressions to existing GradeFlow workflows.

## User Problem

All four Communication Centre slices (B1 Notices, B2 1:1 Direct Messages, C Department/Class Spaces & Canonical PDFs, D Attendance Follow-Up, Office View & Teacher↔Office Replies) and the approved A3 InstructOS UI (`feat/comm-a3-design-fidelity` @ `eed7547`) are implemented and verified against local Firebase emulators (**31/31 emulator checks** + **36/36 Flutter tests**). However, four Red-risk integration gates remain before two physical computers can test the real integrated app end-to-end:

1. **Unified Staging Rules:** Currently, verified Firestore/Storage rules live in 4 separate local emulator rule files (`test/emulator/notices/`, `communication_b2/`, `communication_c/`, `communication_d/`), while `firestore.staging.rules` still denies all `/schools/{schoolKey}/**` paths and no `storage.staging.rules` is configured.
2. **Real Cloud PDF Byte Delivery:** `FirestoreStaffSpaceRepository.loadDocumentPdfBytes` currently returns `null` until a live Firebase Storage byte-delivery path is wired (`pubspec.yaml` has `cloud_functions: ^7.0.0`, but does **not** include `firebase_storage`).
3. **Class Workspace Shortcut:** `ClassSurface` (`lib/os/surfaces/class_surface.dart`) does not yet render the approved compact `Staff notes & shared documents` shortcut for classes with a provisioned `StaffSpace`.
4. **Lesson Attendance → Office Handoff:** Existing class roster/seating attendance controls do not yet invoke `AttendanceFollowUpService.recordLessonAttendance` (so routine `Present / Late / Absent` status does not yet flow automatically from class attendance into Office View while keeping teacher private notes isolated under `/users/{uid}/privateAttendanceNotes/{recordKey}`).

---

## Architectural Decision Required from Owner — Firebase PDF Delivery

Two clean, secure options exist to power `FirestoreStaffSpaceRepository`'s `StaffDocumentPdfBytesLoader` hook (`lib/repositories/staff_space_repository.dart`):

| Criterion | **Option A (Recommended): Authenticated Callable Cloud Function (`getAuthorizedStaffDocumentPdf`)** | Option B: Direct `firebase_storage` Flutter SDK + `storage.staging.rules` |
| --- | --- | --- |
| **`pubspec.yaml` / `pubspec.lock` impact** | **Zero changes.** Reuses already-installed `cloud_functions: ^7.0.0` (Flutter) and `firebase-admin: ^12.7.0` / `firebase-functions: ^6.6.0` (`functions/`). Zero risk to Flutter `3.38.x` / `google_fonts 6.2.1`. | Requires adding `firebase_storage` to `pubspec.yaml`, updating `pubspec.lock`, and re-verifying all CI workflows on Flutter `3.38.0`. |
| **File-level authorization & instant revocation** | Server checks `request.auth.uid` → `communicationAccess/{uid}` (`active == true`, matching `schoolKey`, overlapping `audienceIds`) → `sharedDocuments/{docId}`, then streams bytes / returns a short-lived (60s) V4 signed URL. Direct client Storage rules stay fail-closed (`allow read, write: if false`). | Enforced via `storage.staging.rules` using `firestore.get(...)` (already proven 6/6 in `test/emulator/communication_d/storage.d.rules`). |
| **File size ceiling** | Up to ~10 MB via callable bytes (or unlimited via short-lived signed URL). | Unlimited native Storage downloads. |
| **Staging deployment footprint** | Deploy 1 callable function (`functions/`) + fail-closed `storage.staging.rules`. | Deploy `storage.staging.rules` + Flutter dependency upgrade. |

**Engineering recommendation:** Approve **Option A** (callable `getAuthorizedStaffDocumentPdf` returning a short-lived 60-second signed download URL — or direct base64 bytes for PDFs `<= 6 MB` — paired with fail-closed `storage.staging.rules` denying direct client reads/writes) for the 2-computer staging RC so `pubspec.yaml` / `pubspec.lock` stay 100% locked and server-side revocation + auditability are airtight.

---

## Acceptance Criteria

1. **Unified Staging Rules (`firestore.staging.rules` + `storage.staging.rules`):**
   - Consolidates all 4 verified isolated rulesets (`notices`, `communication_b2`, `communication_c`, `communication_d` + `messages` subcollection) into a single unified staging ruleset, keeping `/users/{uid}/**` (including `/users/{uid}/privateAttendanceNotes/{recordKey}`) strictly owner-only and legacy `communicationChannels` strictly denied (`if false`).
   - All **31/31** existing B1/B2/C/D emulator checks pass against the **single unified ruleset** (zero regressions).
   - Checked-in production `firestore.rules` remains **100% unchanged**.
2. **Live Authorized PDF Delivery:**
   - Authorized teacher opens a canonical PDF from a Notice, 1:1 thread, Department space, Class space, or Documents tab and views actual rendered `%PDF-1.4` bytes in `PdfWebViewer` plus working `Download PDF`.
   - Unauthorized colleague (different department/class, unassigned, wrong school, or revoked mid-session) receives HTTP `403` / permission denied and zero PDF bytes.
3. **ClassSurface Compact Shortcut (Non-Disruptive):**
   - All **8 approved tool cards** in `ClassSurface` (`lib/os/surfaces/class_surface.dart:140-190`) remain unchanged in order, copy, and routing.
   - When a teacher has a provisioned `StaffSpace` matching `widget.classId`, a compact `Staff notes & shared documents` card appears below the class header (or below the tool grid) linking to `/communication?tab=messages&classId=<classId>`, hidden automatically in Teach Mode and hidden for unprovisioned classes.
4. **Lesson Attendance → Office View Integration (Zero Double-Entry):**
   - Recording `Present / Late / Absent` in class attendance calls `AttendanceFollowUpService.recordLessonAttendance` using deterministic key `(classId, dateIso, period, studentCode)` — updating cleanly on teacher correction with incremented `revision`.
   - Optional private teacher note saves strictly to `/users/{uid}/privateAttendanceNotes/{recordKey}` and never appears in `schools/{schoolKey}/attendanceRecords` or Office View.
   - Authorized Office / Admin user on Computer B sees the `Late`/`Absent` record automatically, can exchange immutable replies with the teacher on Computer A, and can click neutral `Mark as handled`.
5. **Minor A3 Polish Fixes (Bundled cleanly without feature creep):**
   - Map `'science-dept'` → `'Science Department'` in `SchoolNotice.audienceLabelFor`.
   - Allow `maxLines: 2` on sidebar thread titles (`Principal Grace Wu (Confidential)`).
   - Sync active dock highlight when switching to/from Office View via the header pill.
6. **Two-Computer Physical Rehearsal Ready:**
   - Deterministic staging-only provisioning helper script seeds 3 fictional test accounts (`claire`, `mei`, `grace-office`) + 1 unprovisioned control account (`leo`) into the isolated staging Firebase project (`demo-gradeflow-v2-staging` or designated staging project), with documented teardown/revocation commands.

---

## In Scope

- Unified candidate staging rules: `firestore.staging.rules`, `storage.staging.rules`, and unified local emulator verification config + test runner (`staging-tests/communication-unified-emulator.test.mjs`).
- PDF delivery wiring: `functions/src/staff_documents.ts` (if Option A approved) + `StaffDocumentPdfBytesLoader` wiring in `lib/providers/app_providers.dart` & `lib/repositories/staff_space_repository.dart`.
- Additive `ClassSurface` compact shortcut (`lib/os/surfaces/class_surface.dart`) when `StaffSpaceService` has a provisioned space for `classId`.
- Lesson attendance recording trigger wired to `AttendanceFollowUpService.recordLessonAttendance` + private note save (strictly separate from `SeatingLayout`).
- The 3 one-line A3 polish fixes noted in `docs/reviews/compiled-a3-fidelity-20261203/README.md`.
- Staging-only provisioning script (never touching production Firebase project `gradeflow-20260113`).

## Out of Scope (Strict Feature Freeze)

- **No production deployment** (`gradeflow-20260113` Hosting, Firestore rules, Storage rules, or Functions).
- **No changes to checked-in production `firestore.rules`**.
- **No merges** into `main` or `commercial-basic/teacher-journey-parity` without explicit owner approval after 2-PC staging sign-off.
- **No changes to `feat/classroom-display-phase1a-poc` (`1f1b602`)** or Classroom Display Milestone 2 remote transport.
- **No seating visual personalisation / classroom theme redesign** (Phase 2 roadmap stays parked).
- **No Traditional Chinese (`繁中`) full-app localization pass** during this freeze.
- **No parent/student accounts, email lookup, open user search, or external messaging**.

---

## Likely Files

- `firestore.staging.rules` (consolidate verified B1–D rules)
- `storage.staging.rules` (new staging Storage rules — fail-closed for Option A, or `firestore.get(...)` for Option B)
- `functions/src/index.ts` & `functions/src/staff_documents.ts` (if Option A approved)
- `lib/providers/app_providers.dart` (wire `StaffDocumentPdfBytesLoader`)
- `lib/os/surfaces/class_surface.dart` (additive compact shortcut preserving all 8 tool cards)
- `lib/screens/student_list_screen.dart` (and/or existing lesson attendance trigger)
- `lib/models/school_notice_models.dart` (`audienceLabelFor` polish)
- `lib/components/communication/unified_messages_workspace.dart` (`maxLines: 2` polish)
- `lib/components/communication/communication_centre_view.dart` (`onTabChanged` dock sync)
- `staging-tests/communication-unified-emulator.test.mjs` (runs all 31+ checks against the unified ruleset)
- `test/class_surface_communication_shortcut_test.dart` (new regression test proving all 8 tool cards preserved + Teach Mode/unprovisioned hiding)

## Forbidden Files / Areas (Without Separate Explicit Approval)

- `firestore.rules` (production rules — untouched)
- `firebase.json` production target / `.firebaserc` production deploys (`gradeflow-20260113`)
- Live school, student, parent, or staff data
- `pubspec.yaml` / `pubspec.lock` (locked under Option A; requires explicit approval if Option B chosen)
- Billing, IAM, secrets, or parent/student messaging
- `lib/models/seating_layout.dart` (must remain pure geometry + assignments)

---

## Risk Level

**Red**

**Reason:** Touches Firebase security rules (`firestore.staging.rules` / `storage.staging.rules`), Cloud Functions (`functions/`), staff-only document byte delivery, and attendance data flow between teacher workspaces and Office View. Plan-only until Stuart explicitly approves implementation and chooses Option A vs. Option B for PDF delivery.

## Required Agents

- **Firebase and Security Agent:** Audit unified rules consolidation, verify zero privilege escalation, confirm `communicationAccess/{uid}` cannot be self-written, verify private note isolation and instant revocation on PDFs & replies.
- **Flutter Engineer Agent:** Wire `StaffDocumentPdfBytesLoader`, additive `ClassSurface` shortcut, lesson attendance handoff, and the 3 minor A3 polish items.
- **QA and Release Agent:** Run unified emulator suite, full Flutter test & web release build, and verify the 2-computer rehearsal checklist before recommending staging release candidate sign-off.

---

## Required Tests & Verification Gates

```powershell
# 1. Static analysis
flutter analyze --no-pub

# 2. Focused + regression Flutter test suite
flutter test --no-pub test/communication_a3_design_fidelity_test.dart test/attendance_office_slice_d_test.dart test/staff_spaces_docs_slice_c_test.dart test/direct_messages_slice_b2_test.dart test/school_notices_slice_b1_test.dart test/communication_layout_test.dart test/communication_service_test.dart test/os_app_registry_test.dart test/os_shell_surfaces_test.dart test/class_detail_tool_grid_test.dart

# 3. Cloud Functions lint, build & unit tests (if Option A approved)
npm --prefix functions run lint
npm --prefix functions test

# 4. Unified local Firebase Auth + Firestore + Storage Emulator suite (31+ checks against single ruleset)
firebase.cmd emulators:exec --only 'firestore,auth,storage,functions' --project demo-gradeflow-v2-staging --config test/emulator/unified/firebase.json "node staging-tests/communication-unified-emulator.test.mjs"

# 5. Full Flutter Web Release Candidate compile
flutter build web --release --no-wasm-dry-run
```

---

## Manual QA — Two-Computer Independent-Account Rehearsal Protocol

Test physically on **Computer A (Surface Pro)** and **Computer B (Desktop)** using completely separate browsers/sessions on the isolated staging RC:

| Step | Computer A (`Claire` — Teacher) | Computer B (`Mei` — Dept Lead, then `Grace` — Office/Admin) | Pass Criteria |
| --- | --- | --- | --- |
| **1. Notices** | Opens `Communication` → `Notices` | `Grace` publishes an ordinary notice + an urgent notice requiring confirmation | Both appear on Computer A after reload; ordinary notice marks `Read` with no ack button; urgent notice requires explicit `Confirm I've read this` and updates publisher tally on Computer B. |
| **2. 1:1 Messaging** | Opens `Messages` → `+ New 1:1` → messages `Mei` | `Mei` receives unread badge + redacted `OSNotificationShade` alert (no body leak), replies | Real-time sync across computers; refreshing both browsers preserves history & read state. |
| **3. Mid-Session Revocation** | Continues viewing thread | Admin sets `communicationAccess/{mei}.active = false` | Computer B (`Mei`) is immediately blocked (`403`) from reading/sending messages and downloading PDFs; Computer A (`Claire`) retains access. |
| **4. Canonical PDF** | Opens PDF from `Science Department`, `Class 7B` shortcut, and `Documents` | Unassigned control account (`Leo`) attempts same PDF | Computer A renders real `%PDF-1.4` bytes + downloads `.pdf`; `Leo` gets `Access unavailable` / `403`. |
| **5. Attendance → Office** | Marks a fictional 7B student `Late` + saves a private teacher note | `Grace (Office)` opens `Office View` | `Grace` sees the `Late` record automatically, **never** sees Claire's private note, sends a factual reply (visible to Claire), and clicks neutral `Mark as handled` (no parent-contact assertion). |
| **6. Teach Mode & Regression** | Toggles `Teach Mode` ON; checks Home, Planner, Classes (8 tool cards), Gradebook, Seating | Confirms `OSNotificationShade` redacts sender & student details | Zero private messages, filenames, or student attendance details visible in Teach Mode; zero regressions on existing teacher workflows. |

---

## Rollback & Containment Notes

- Staging RC lives on an isolated branch and isolated staging Firebase project; production `firestore.rules`, production Hosting (`gradeflow-20260113`), and `commercial-basic/teacher-journey-parity` remain untouched.
- Instant containment kill-switch: deploying fail-closed `match /schools/{schoolKey}/{document=**} { allow read, write: if false; }` immediately halts all shared staff communication while leaving every teacher's private `/users/{uid}/**` classes, seating plans, and gradebooks 100% operational.

---

## Owner Decisions Needed to Authorize Implementation

1. **PDF Delivery Architecture:** Approve **Option A** (authenticated callable Cloud Function `getAuthorizedStaffDocumentPdf` + fail-closed `storage.staging.rules`, zero `pubspec` changes) or **Option B** (add `firebase_storage` dependency + `storage.staging.rules`)?
2. **Staging Firebase Project:** Confirm which isolated staging Firebase project ID should host the 2-computer physical rehearsal (never production `gradeflow-20260113`).
3. **Go/No-Go on Scoped RC Branch:** Approve creating `rc/communication-staging-2pc` from `feat/comm-a3-design-fidelity` (`eed7547`) to execute this packet.
