# InstructOS / GradeFlow Production Cutover, Backup Verification, and Staged Activation Runbook

Target Firebase Project: `gradeflow-20260113` (`https://gradeflow-20260113.web.app`)  
Candidate Branch: `release/instructos-live-candidate-20261203`  
Workflow: `.github/workflows/publish-instructos-live-candidate-20261203.yml`

---

## 1. Pinned Release Toolchain

| Component | Pinned Version / Source | Enforcement |
| --- | --- | --- |
| Flutter / Dart SDK | Flutter `3.38.9` (`channel: stable`) / Dart `3.10.8` | `.github/workflows/publish-instructos-live-candidate-20261203.yml` (`subosito/flutter-action@v2`) |
| Pub packages | Exact `pubspec.lock` | `flutter pub get --enforce-lockfile` |
| Cloud Functions runtime | Node `20`, `typescript ^5.7.3`, `firebase-admin ^12.7.0`, `firebase-functions ^6.6.0` | `functions/package.json` (`engines.node: "20"`) + `npm --prefix functions ci` |
| Studio / Hosting CI runner | Node `22`, `firebase-tools@14.27.0` | `teacher-tools-preview/package-lock.json` (`npm ci --ignore-scripts`) |
| Hosting-only Firebase config | `firebase.live.json` (`hosting.public = build/web`) | Verified JSON has only key `["hosting"]` |
| Exact source & artifact | 40-char `expected_commit` SHA + `review-manifest.json` per-file SHA-256 | Re-verified in Job 2 before `firebase deploy --only hosting` |

---

## 2. Production Backup & Recovery Verification (Required BEFORE `database_backup_verified=true`)

> **IMPORTANT:** Emulator backup/restore tests in `staging-tests/grading-periods-participation-emulator.test.mjs` (`PASS 6c`) prove the transaction/restore logic on synthetic fixtures only. **They do NOT constitute production backup verification.**

Before approving ANY production deployment (`database_backup_verified=true`), the owner/operator must complete and record receipts for:

1. **Managed Firestore Backup / PITR Check (`gradeflow-20260113`):**
   - Confirm Firestore Point-in-Time Recovery (PITR) or daily scheduled backup is enabled on `gradeflow-20260113`, AND trigger an on-demand managed export into a private GCS backup bucket prior to cutover:
     ```bash
     gcloud firestore export gs://<private-backup-bucket>/gradeflow-pre-cutover-YYYYMMDD \
       --project=gradeflow-20260113
     ```
   - Record the GCS operation ID & output URI (`operationId` / timestamp).
2. **Firebase Auth Account Inventory Export:**
   - Export existing Auth user metadata so UID mappings are recoverable:
     ```bash
     firebase auth:export auth-backup-YYYYMMDD.json --format=JSON --project=gradeflow-20260113
     ```
   - Store encrypted off-repo (never commit real user data to GitHub).
3. **Staging Recovery Rehearsal:**
   - Import the exported backup (or an isolated anonymized snapshot) into a **non-production staging/scratch project** and confirm existing teacher `/users/{uid}/classes/*`, `students/*`, `categories/*`, `gradeItems/*`, `scores/*`, and `exams/*` read back accurately.
4. **Live Hosting Rollback Clone (Automated inside workflow):**
   - `publish-instructos-live-candidate-20261203.yml` clones `gradeflow-20260113:live` to `gradeflow-20260113:before-instructos-$GITHUB_RUN_ID` and verifies the backup channel response before deploying Hosting.

---

## 3. Compatibility Guarantee Against Current Deployed Production Backend

When **Stage 1 (Hosting-only)** is published before backend Rules/Functions changes are activated:

- **`/users/{uid}/teacherTimetableSync/current`** uses the **already-active** `/users/{userId}/{document=**}` rule in production `firestore.rules`. Home automatic current/next lesson, Timetable upload/sync, email signup, and existing Classes/Planner/Gradebook/Seating/Studio tools operate immediately.
- **Grading Periods & Score Vault (`GRADEFLOW_CLOUD_GRADING_PERIODS=false`):** Hidden/disabled unless explicitly opted in (`--dart-define=GRADEFLOW_CLOUD_GRADING_PERIODS=true`), preventing live teachers from hitting undeployed `ensureClassroomParticipationPeriod` Functions or closed `gradingPeriodBooks` rules. Even on error, `GradingPeriodUiController` returns a safe non-jargon message and leaves existing gradebooks editable.
- **Persistent Participation (`GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=false`):** Strictly off by default; `Private participation` does not mount on live classrooms until separately enabled after Stage 2 verification.
- **Communication Centre (`firestore.rules` containment active):** `FirestoreSchoolNoticeRepository`, `FirestoreDirectMessageRepository`, `FirestoreStaffSpaceRepository`, and `FirestoreAttendanceFollowUpRepository` treat `permission-denied` on `/communicationAccess/{uid}` cleanly as unprovisioned (`null` grant), so Navigation/Home/Planner/Gradebook stay error-free while Communication shows calm `Access unavailable`.

---

## 4. Exact Backend Changes (Gated on Owner Red/Black Approval)

### A. Firestore Rules Diff (`firestore.rules` vs `firestore.staging.rules`)

Currently production `firestore.rules` (17 lines) allows only `/users/{userId}/{document=**}` for `request.auth.uid == userId` and denies all other paths (plus explicit deny on `/schools/{schoolKey}/communicationChannels/**`).

Activating **Stage 2** and **Stage 3** requires merging from `firestore.staging.rules`:
1. **Grading Periods Read Rule (Stage 2):**
   - `match /gradingPeriodBooks/{uid}/classes/{classId}` and `periods/{periodId}`: `allow get: if isSignedIn() && request.auth.uid == uid; allow list, write: if false;`
   - Ensures all mutations (rollover, score vaulting, active period edits, participation projection) go exclusively through authenticated, atomic server transactions in Cloud Functions.
2. **Communication Centre Rules (Stage 3):**
   - Helper functions (`hasActiveSchoolAccess`, `isActiveMemberInSchool`, `canReadAudience`, `canPublishToAudience`, `hasOfficeAccess`, `isThreadParticipant`, `canAccessSpace`, `isReportingTeacherOrOffice`) and scoped rules for:
     - `/communicationAccess/{uid}` (`allow get` by owner only; `allow list, write: if false`)
     - `/schools/{schoolKey}/staffDirectory/{memberUid}`
     - `/schools/{schoolKey}/notices/{noticeId}` (+ `/receipts/{readerUid}`)
     - `/schools/{schoolKey}/directThreads/{threadId}` (+ `/messages/*`, `/readStates/{readerUid}`)
     - `/schools/{schoolKey}/staffSpaces/{spaceId}` (+ `/messages/*`)
     - `/schools/{schoolKey}/sharedDocuments/{docId}` (metadata only; bytes gated by callable Function + `storage.staging.rules`)
     - `/schools/{schoolKey}/attendanceRecords/{recordKey}` (+ `/replies/*`; private teacher notes remain under `/users/{uid}/privateAttendanceNotes/*`).
   - Keeps `/schools/{schoolKey}/communicationChannels/{document=**}` permanently closed (`allow read, write: if false`).

### B. Storage Rules (`storage.staging.rules`) (Stage 3)

- Denies all direct Storage reads/writes globally; allows authenticated staff with matching active `schoolKey` + `audienceIds` + `mimeType == 'application/pdf'` access strictly when reading via `getAuthorizedStaffDocumentPdf` (verified in emulator Check 10–13).

### C. Cloud Functions (`functions/src/index.ts`, Node 20, `us-central1`)

| Function | Stage | Purpose & Auth Guard |
| --- | --- | --- |
| `ensureClassroomParticipationPeriod` | Stage 2 | Adopts existing `/users/{uid}/classes/{classId}` records verbatim read-only into revision 0 or creates 20 default assessments (`2 quiz + 6 classwork + 6 homework + 6 participation`). |
| `rolloverGradingPeriod` | Stage 2 | Idempotent transaction (`operationId` digest receipt) sealing active period with frozen `legacy-v1` / `native-v2` results and creating fresh editable active period. |
| `updateActiveGradingPeriod` | Stage 2 | Saves active period updates while rejecting sealed period writes and preserving server-owned `participationJson`. |
| `recordClassroomParticipation` | Stage 2 (separate flag flip) | Server-authoritative lesson start / deduction / override / undo with deterministic grade projection into `participation:*` items. |
| `getAuthorizedStaffDocumentPdf` | Stage 3 | Streams authorized PDF bytes (`MAX_INLINE_PDF_BYTES = 6 MiB`) after live server-side verification of `/communicationAccess/{uid}` (`active == true`, matching `schoolKey` & `audienceIds`), achieving immediate revocation. |

---

## 5. Staff Provisioning Requirements (Stage 3)

Before any school staff member can use Notices, 1:1 DMs, Staff Spaces, Documents, or Attendance Office views:

1. Prepare a validated JSON staff manifest containing `{ uid, schoolKey, role: "admin"|"deptLead"|"teacher", active, displayName, audienceIds, department }`.
2. Preview exact writes safely via dry-run:
   ```powershell
   node scripts/provision-communication-staff.mjs --manifest staff.json --project gradeflow-20260113
   ```
3. Only after Stage 3 approval & verified backup, execute explicit confirmed writes:
   ```powershell
   node scripts/provision-communication-staff.mjs --manifest staff.json --project gradeflow-20260113 --confirm gradeflow-20260113 --apply
   ```
4. Verify immediate revocation by toggling `"active": false` for one test staff member and confirming reads + `getAuthorizedStaffDocumentPdf` fail closed immediately.

---

## 6. Staged Live Activation Sequence & Owner Approvals Needed

| Stage | Scope | Risk | Owner Approval Required |
| --- | --- | --- | --- |
| **Stage 1: Protected Hosting-Only Cutover** | Merge PR to `main` → run `publish-instructos-live-candidate-20261203.yml` with `action=deploy`, `confirmation=REPLACE`, `database_backup_verified=true`, `expected_commit=<main-merge-sha>` | **Amber/Black** (Production Hosting only; zero backend mutations) | Approve PR merge to `main`, confirm real production Firestore/Auth backup verified, approve GitHub `production` environment deployment. |
| **Stage 2A: Grading Period Backend & Rules** | Deploy `gradingPeriodBooks` read rule in `firestore.rules` + deploy `ensureClassroomParticipationPeriod`, `rolloverGradingPeriod`, `updateActiveGradingPeriod`, `recordClassroomParticipation` Functions | **Red/Black** | Explicit sign-off on rules diff & Cloud Functions deploy to `gradeflow-20260113`, then authorize Hosting rebuild with `--dart-define=GRADEFLOW_CLOUD_GRADING_PERIODS=true`. |
| **Stage 2B: Live Cloud Participation** | Rebuild/deploy Hosting with `--dart-define=GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true` | **Red** | Explicit owner smoke test pass of Stage 2A grading period adoption/rollover/Excel first, then sign-off to flip cloud participation flag. |
| **Stage 3: Communication Centre Activation** | Deploy full `firestore.staging.rules` → `firestore.rules`, `storage.staging.rules` → `storage.rules`, deploy `getAuthorizedStaffDocumentPdf`, run `provision-communication-staff.mjs --apply` | **Red/Black** | Explicit owner sign-off on staff manifest, rules/Storage deployment, and two-computer live smoke + revocation check. |
