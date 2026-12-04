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

### A. Observed Environment & Access Readiness (2026-12-03)

- **Workstation CLIs:** `firebase` (`15.5.1`) is logged in (`gastonstuart@googlemail.com`); **`gcloud` CLI is not installed locally**, and Firestore/Hosting Admin API REST calls failed from the restricted shell (`Failed to make request`), so live PITR/schedule/channel state could **not** be queried locally without owner Console / Cloud Shell verification.
- **Staging project inventory:** `firebase projects:list` confirmed `gradeflow-20260113` exists and **zero dedicated GradeFlow staging Firebase projects exist yet** under `gastonstuart@googlemail.com`.
- **GitHub protections:** `production` GitHub environment is active with `branch_policy` + required reviewer (`gastonstuart-lab`) and WIF variables `GRADEFLOW_WIF_PROVIDER` / `GRADEFLOW_WIF_SERVICE_ACCOUNT`. Note `main` branch protection rules return 404 (unprotected at branch level), so merge discipline relies on PR review + `production` environment approval.

### B. Required IAM Permissions, Resources & Chargeable Operations (Approval Needed First)

> **Chargeable / Real-Data Gate:** Enabling Firestore PITR, creating scheduled/on-demand backups, storing GCS exports, and creating/restoring to a Blaze staging project all require the **Blaze (Pay-as-you-go) Plan** with **no free backup/PITR/restore quota** and handle real teacher/student/credential records. **Obtain explicit owner approval before executing any command below.**

| Operation | Required Permissions / Roles | Required Resources | Cost / Billing Impact |
| --- | --- | --- | --- |
| **1. Firestore PITR & Scheduled Backups** | `roles/datastore.owner` (or `roles/datastore.backupsAdmin` + `roles/datastore.backupSchedulesAdmin`) | Blaze billing on `gradeflow-20260113` | Billed per GiB/month for retained PITR window & backup snapshots + per GiB restored |
| **2. Manual Managed Firestore Export** | `datastore.databases.export` + `roles/storage.objectAdmin` on target bucket | Private, non-Requester-Pays GCS bucket (`gs://<private-backup-bucket>`) + `gcloud` / Cloud Shell | Standard GCS storage & operation charges (not covered by free Spark tier) |
| **3. Firebase Auth Account Export & Hash Params** | **Firebase Project Owner or Editor** (required to read password hashes) | Firebase CLI + Firebase Console (`Authentication → Users → Password hash parameters`) | No direct export fee; produces sensitive PII & `SCRYPT` key material (store encrypted off-repo!) |
| **4. Staging Restore Rehearsal** | `roles/datastore.importExportAdmin` / Owner on separate staging project | **Dedicated staging Firebase project** (not yet provisioned; Blaze plan if testing Functions/backups) | Firestore import/write operations + Function invocations in staging |

### C. Execution Checklist (Run Only After Owner Approval of Billing & Data Access)

1. **Managed Firestore Backup / PITR Check (`gradeflow-20260113`):**
   - Enable PITR and/or daily scheduled backups in Firebase Console / `gcloud firestore backups schedules create`, AND run an on-demand managed export into a private GCS bucket:
     ```bash
     gcloud firestore export gs://<private-backup-bucket>/gradeflow-pre-cutover-YYYYMMDD \
       --project=gradeflow-20260113
     ```
   - Record the GCS operation ID & output URI (`operationId` / timestamp).
2. **Firebase Auth Export + Password Hash Parameters (`gradeflow-20260113`):**
   - Export existing Auth user accounts:
     ```bash
     firebase auth:export auth-backup-YYYYMMDD.json --format=JSON --project=gradeflow-20260113
     ```
   - Record `base64_signer_key`, `base64_salt_separator`, `rounds`, and `mem_cost` from Firebase Console → **Authentication → Users → ⋮ → Password hash parameters** (required for `firebase auth:import ... --hash-algo=SCRYPT` recovery), and encrypt both files off-repo.
3. **Staging Recovery Rehearsal (On Dedicated Staging Project):**
   - Import the exported Firestore/Auth backup into the dedicated staging project (isolated from live traffic; clean synthetic/restricted access only) and verify existing `/users/{uid}/classes/*`, `students/*`, `categories/*`, `gradeItems/*`, `scores/*`, and `exams/*` plus password sign-in restore cleanly.
4. **Live Hosting Rollback Clone (Automated inside workflow):**
   - `publish-instructos-live-candidate-20261203.yml` verifies baseline Hosting, clones `gradeflow-20260113:live` to `gradeflow-20260113:before-instructos-$GITHUB_RUN_ID`, and verifies the backup channel URL & metadata before deploying Hosting.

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
