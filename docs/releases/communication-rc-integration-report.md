# Communication Centre Release Candidate — Integration & Two-Computer Staging Report

> **Superseded release instructions:** Read the [independent review and corrected rehearsal checklist](communication-rc-independent-review-20261203.md) before using commands below. The original shorthand build flags are incorrect, and unqualified Firebase deployment selects the default production rules/config. No cloud operation is authorized. Revocation denies subsequent authorized fetches; previously delivered/downloaded bytes and in-flight responses cannot be recalled. The PDF modal downloads its loaded bytes without a fresh authorization call.

**Branch:** `feat/comm-a3-design-fidelity`  
**Status:** Integrated in local release-candidate workspace (`flutter analyze`: 0 issues; all consolidated emulator security & Cloud Function checks passing; release web bundles built cleanly).  
**Production Safety:** `firestore.rules` (production), live project `gradeflow-20260113`, `pubspec.yaml` / `pubspec.lock`, `commercial-basic/teacher-journey-parity`, and `feat/classroom-display-phase1a-poc` remain untouched.

---

## 1. Authorized PDF Delivery Evaluation (`getAuthorizedStaffDocumentPdf` vs Direct Storage / Signed URLs)

### Implemented Architecture
- **Server (`functions/src/staff_documents.ts`):** `getAuthorizedStaffDocumentPdf` (`onCall`, region `us-central1`) checks `request.auth?.uid`, fetches `communicationAccess/{uid}` and `schools/{schoolKey}/sharedDocuments/{docId}` concurrently from Firestore, validates `active == true`, exact `schoolKey`, allowed staff role (`admin`, `deptLead`, `teacher`), overlapping `audienceIds`, and path integrity (`storagePath` prefixed strictly by `schools/{schoolKey}/sharedDocuments/{docId}/` with no `..`), enforces a `<= 6 MB` cap, and streams raw PDF bytes from Firebase Admin Storage (`base64Bytes`).
- **Client (`lib/services/staff_document_cloud_loader.dart` + `lib/providers/app_providers.dart`):** Wired into `AppProviders` via `StaffDocumentPdfBytesLoader`, propagating `permission-denied` / `unauthenticated` as an explicit access error (`PERMISSION_DENIED`) rather than silently falling back.
- **Storage Rules (`storage.staging.rules`):** Preserves file-level `firestore.get(...)` audience checks on `/schools/{schoolKey}/sharedDocuments/{docId}/{fileName}` with `allow write: if false;` and `/{allPaths=**} allow read, write: if false;` as defense-in-depth.

### Comparison vs Direct Firebase Storage Client SDK & V4 Signed URLs

| Dimension | Cloud Function Byte Streaming (`getAuthorizedStaffDocumentPdf`) | Direct `firebase_storage` SDK (`getData`) | Short-Lived Signed URL (`getSignedUrl`) |
| --- | --- | --- | --- |
| **Permission revocation** | Each new callable fetch re-evaluates live grants and metadata. Emulator verified `200` → `active:false` → `403` on the next call. Already returned bytes, in-flight responses and downloads remain usable; the modal's Download action uses loaded bytes. | Rechecked on the next authenticated fetch if rules cross-check Firestore; existing bytes remain usable. | A previously issued bearer URL may remain valid until expiry; existing bytes remain usable. |
| **URL sharing / leakage** | Zero shareable download URL; bytes stay inside authenticated memory / browser Blob URL (`PdfWebViewer`). | Requires Storage download token or authenticated XHR. | Bearer token embedded in query string; can be copied/cached briefly. |
| **Dependencies (`pubspec`)** | **Zero dependency changes** (`cloud_functions: ^7.0.0` already in `pubspec.yaml`). | Requires adding `firebase_storage` (+ lockfile diff, requires explicit approval). | Zero client package needed, but requires `iam.serviceAccounts.signBlob` IAM permission in GCP + CORS setup on Storage bucket. |
| **Emulator & CORS parity** | Identical local Functions emulator behavior (`127.0.0.1:5001`) and Cloud Functions v2 `cors: true`. | Works with Storage emulator, requires bucket CORS rules for browser `Blob` fetch on web. | Signed URL generation fails in standard local Storage emulator unless using Cloud IAM / mocked signing. |
| **Payload size limit** | Best for `<= 6 MB` PDFs (canonical policy docs, lab rubrics, rosters/agendas). | Streaming / larger files natively. | Best fallback if future files exceed `6 MB`. |

**Conclusion:** Keep `getAuthorizedStaffDocumentPdf` as the primary canonical PDF delivery path for `<= 6 MB` staff documents (superior revocation security, zero `pubspec` churn, clean local emulator parity, and zero CORS friction). Only add a Cloud-Function-minted 60s signed URL fallback later if multi-dozen-MB assets become required.

---

## 2. Consolidated Staging Security Rules

`firestore.staging.rules` and `storage.staging.rules` now consolidate all slices into a single verified staging ruleset:
- `/users/{teacherUid}/{document=**}` — strictly owner-only (classes, seating layouts, students, grades, private attendance notes `/users/{uid}/privateAttendanceNotes/{recordKey}`).
- `/schools/{schoolKey}/communicationChannels/{document=**}` — remains fail-closed (`if false`).
- `/communicationAccess/{uid}` — `allow get` for own `uid` only; `allow list, write: if false`.
- **Slice B1:** Notices (`notices/{noticeId}` + `receipts/{receiptUid}` publisher/audience/version checks).
- **Slice B2:** `staffDirectory` + 1:1 `directThreads` + immutable `messages` + participant `readStates`.
- **Slice C:** `staffSpaces` (department/class audience scoped) + immutable `messages` + read-only `sharedDocuments`.
- **Slice D:** `attendanceRecords` (reporting teacher + automatic Office/Admin read + scoped Office handling) + immutable Teacher↔Office `messages` + private notes isolation.
- **Compatibility:** Passes `staging-tests/classroom-participation-emulator.mjs` rule concatenation alongside `test/emulator/firestore.rules` with zero helper collisions.

---

## 3. Application Integration Summary

- **OS Shell & Routing (`lib/screens/communication_hub_screen.dart`, `lib/components/communication/communication_centre_view.dart`):** Integrated A3 `CommunicationCentreView` inside the InstructOS shell with a non-intrusive `← Back to Home` header action (`comm-back-to-home-btn`) and `onTabChanged` synchronization, while keeping `lib/communication_demo_main.dart` identical.
- **Firebase Emulators (`lib/services/firebase_service.dart`, `lib/providers/app_providers.dart`):** Wired `FirebaseFunctions.instance.useFunctionsEmulator('127.0.0.1', 5001)` under `PlannerV2EmulatorSafety.enabled` and connected `StaffSpaceService` to `loadAuthorizedStaffDocumentPdfViaCloudFunction`.
- **Class Workspace Shortcuts (`lib/os/surfaces/class_surface.dart`):** Preserves all 8 approved class tool cards (`Classroom`, `Gradebook`, `Students`, `Class plan`, `Exams`, `Results`, `Reports & export`, `Grading settings`) and adds a compact `_ClassCommunicationShortcutBar` below the grid when provisioned and outside Teach Mode (`OSSurface.teach`), linking directly to class spaces/PDFs, lesson attendance, and Office View.
- **Lesson Attendance → Office View (`lib/components/communication/lesson_attendance_sheet.dart`, `lib/components/classroom/classroom_seat_panel.dart`, `lib/screens/student_list_screen.dart`):** Added `ClassroomSeatAttendanceCard` inside the seat inspector panel and `showLessonAttendanceSheet` in both `ClassSurface` and `StudentListScreen` (gated cleanly on `AttendanceFollowUpService.hasAccess`). Teachers can log/correct `Present`/`Late`/`Absent` per period, write private `/users/{uid}` notes, and exchange follow-up replies with Attendance Office without double-entry.
- **A3 Visual Polish:** Mapped `'science-dept'` cleanly in `SchoolNotice.audienceLabelFor`, enabled 2-line preview text on confidential 1:1 thread cards, and surfaced explicit `PERMISSION_DENIED` alerts in `CanonicalPdfModal` when Cloud Function access is revoked.

---

## 4. Remaining Release Blockers Before Two-Computer Staging Testing

1. **Staging Cloud Functions Deployment (Requires Explicit Approval):** `getAuthorizedStaffDocumentPdf` is implemented and verified in `functions/src/staff_documents.ts` and tests pass in the Functions Emulator, but **has not been deployed** to an online Firebase project (per freeze on live/staging backend deploys without explicit approval).
2. **Staging Firebase Project Configuration & Provisioning:** Supply staging `FirebaseOptions` (`GRADEFLOW_PLANNER_V2_STAGING=true` + all `GRADEFLOW_STAGING_FIREBASE_*` defines; see corrected checklist) and, only after approval, run a one-time server/Admin provisioning script to seed:
   - Two independent fictional Auth accounts (e.g. `claire.teacher@staging.local` as teacher & `grace.office@staging.local` as admin/office)
   - Corresponding `communicationAccess/{uid}` docs, `staffDirectory/{uid}` entries, `staffSpaces`, `sharedDocuments` metadata + Storage `.pdf` objects under `schools/{schoolKey}/sharedDocuments/{docId}/...`
   - Deploy `firestore.staging.rules`, `storage.staging.rules`, and `functions` (`getAuthorizedStaffDocumentPdf`) to that isolated staging Firebase project (**never** `gradeflow-20260113`).

---

## 5. Exact Steps to Begin Two-Computer Testing

### Option A — Local Same-LAN Emulator Host (Zero Cloud Deploy Needed)
If testing on two computers on the same private local Wi-Fi/LAN without deploying Firebase yet, note `PlannerV2EmulatorSafety` restricts emulator priming strictly to loopback (`127.0.0.1` / `localhost`) for safety; therefore **two-computer remote testing should use Option B (isolated staging Firebase project)**, while **two independent browser profiles / Chrome windows on one machine** work immediately against local emulators:

```powershell
# Terminal 1: Start unified Auth + Firestore + Storage + Functions emulators
firebase.cmd emulators:start --config firebase.staging.json --project demo-gradeflow-v2-staging --only auth,firestore,storage,functions

# Terminal 2: Run the integrated InstructOS app wired to local emulators
# Use the complete guarded flutter run command from the independent review.
# GRADEFLOW_PLANNER_V2_STAGING and all six staging Firebase options are required.
```

### Option B — True Two-Computer Online Staging Test (Recommended)
1. Approve deploying **strictly to your isolated staging Firebase project** (not `gradeflow-20260113`):
   - Review-only command template after separate approval: `firebase deploy --config firebase.staging.json --only 'firestore:rules,storage,functions:getAuthorizedStaffDocumentPdf' --project <APPROVED_STAGING_ID>`. Never use default config/project; do not deploy unrelated Functions.
2. Seed synthetic staff grants (`communicationAccess/{claireUid}`, `communicationAccess/{graceUid}`), `staffDirectory`, `staffSpaces`, and upload sample synthetic PDFs to `schools/<schoolKey>/sharedDocuments/<docId>/<fileName>.pdf`.
3. After separate approval, build the staging web app (`flutter build web --release --no-wasm-dry-run --target lib/main.dart` with `--dart-define=GRADEFLOW_PLANNER_V2_STAGING=true` and all six matching `GRADEFLOW_STAGING_FIREBASE_*` options). Deploy only Hosting using explicit `--config firebase.staging.deploy.json --project <APPROVED_STAGING_ID> --only hosting`; that config does not deploy Storage/Functions. See the independent review for exact isolation gates.
4. **Computer 1 (Teacher `Claire`):** Sign in with Claire's fictional teacher account, open **Class Workspace → Grade 7B → Record attendance** (or Classroom seat inspector), mark a student `Late` / `Absent`, save a private `/users/{uid}` note, and verify `Staff notes & PDFs` opens the real PDF inside the A3 modal.
5. **Computer 2 (Office/Admin `Grace`):** Sign in independently with Grace's fictional admin account, open **Communication → Office View**, confirm Claire's attendance alert appears automatically **without Claire's private note**, send an Office follow-up reply, publish a notice with acknowledgement required, and verify real-time sync on Computer 1.
