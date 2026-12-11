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

### A. Observed Environment, Billing, Size & Access Readiness (2026-12-04)

Verified read-only against live `gradeflow-20260113` via `firebase` CLI (`15.5.1`) and Google Cloud Control Plane / Monitoring APIs (zero writes, zero data exports, zero charges incurred):

- **Billing Plan:** **Blaze (Pay-as-you-go)** confirmed via `cloudbilling.googleapis.com` (`billingEnabled: true`, linked to `billingAccounts/01346F-EE182F-1C5E5B`, `"Firebase Payment"`, `open: true`, `currencyCode: "TWD"`). The `(default)` Standard Edition Firestore database retains `freeTier: true` for base daily quotas (1 GiB storage, 50k reads, 20k writes, 20k deletes/day).
- **Database Location, Size & 7-Day Activity (`(default)`):**
  - Location & Edition: `asia-east1` (Taiwan), `FIRESTORE_NATIVE`, `STANDARD`, `PESSIMISTIC` concurrency.
  - Observed Size (`2026-12-04T01:06Z` Cloud Monitoring): `data_and_index_storage_bytes` = **`39,511,757` bytes (~39.51 MB / 0.0368 GiB)**; `pitr_storage_bytes` = **`39,511,757` bytes (~39.51 MB / 0.0368 GiB)**; `backups_storage_bytes` = **none (`NO DATA`)**.
  - 7-Day Usage (`2026-11-27`–`2026-12-04`): `7,962` query document reads, `24` document updates (`billable_read_units`/`billable_write_units` = `NO DATA`, within free daily quota); `6` Auth sign-ins (`identitytoolkit`, within 50k MAU free tier).
- **Backup, Delete Protection & Recovery Coverage:**
  - **Firestore PITR:** **ENABLED** (`versionRetentionPeriod: 604800s` / 7 days, `earliestVersionTime: 2026-11-30T13:29:00Z`).
  - **Firestore Delete Protection:** **`DELETE_PROTECTION_DISABLED`** *(blocker gap: enable `DELETE_PROTECTION_ENABLED` before production cutover)*.
  - **Firestore Managed Backups & Schedules:** **0 snapshots** (`firestore:backups:list` = `{}`) and **0 schedules** (`firestore:backups:schedules:list` = `[]`).
  - **GCS Buckets & Storage:** Only Cloud Functions v2 buckets exist (`gcf-v2-sources-851087972500-us-central1`, `gcf-v2-uploads-851087972500.us-central1.cloudfunctions.appspot.com`). **No private Firestore backup bucket exists**, and **no default Firebase Storage bucket (`gradeflow-20260113.firebasestorage.app`) is provisioned** (`firebasestorage.googleapis.com` is not enabled — required later for Stage 3).
  - **Firebase Auth Export:** Not yet exported (`auth:export` + `SCRYPT` hash parameters withheld pending owner approval).
  - **Hosting & Rules Baseline:** Live `gradeflow-20260113:live` (`4f40a8ddcfe87768`, 825 files, `35,643,030` bytes, `2026-11-30T14:33:18Z`); rollback channel `before-classroom-46439417994` (expires `2026-12-07T14:33:05Z`). Active Firestore ruleset `bd02ad94-41f9-4b5d-a5d5-178a41cbeea3` matches repo `firestore.rules` (18 lines). Deployed Cloud Function: `askInstructOS` (`gcfv2`, `nodejs20`, `us-central1`).
- **IAM & GitHub Protections:** `roles/owner` is `Gastonstuart@gmail.com` (`gastonstuart@googlemail.com` CLI alias); `gradeflow-github-deployer@gradeflow-20260113.iam.gserviceaccount.com` holds **only** `roles/firebasehosting.admin` and `roles/serviceusage.serviceUsageConsumer` (cannot write Firestore, Auth, Functions, or Storage). GitHub `production` environment enforces `branch_policy` + required reviewer (`gastonstuart-lab`) + WIF (`GRADEFLOW_WIF_PROVIDER` / `GRADEFLOW_WIF_SERVICE_ACCOUNT`).
- **Workstation CLIs & Staging Inventory:** `firebase` (`15.5.1`) is logged in (`gastonstuart@googlemail.com`). **`gcloud` CLI (`594.0.1`) is now installed locally** (`%LOCALAPPDATA%\Google\Cloud SDK\google-cloud-sdk\bin`, `core/project = gradeflow-20260113`) and awaits interactive owner `gcloud auth login` (or pre-authenticated **Google Cloud Shell**: `https://shell.cloud.google.com/?project=gradeflow-20260113`). `firebase projects:list` confirms **0 dedicated GradeFlow staging projects exist yet**.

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

---

## 7. Estimated One-Off & Monthly Costs (USD)

Calculated against official Google Cloud `asia-east1` (Taiwan) rates and observed `gradeflow-20260113/(default)` size (`39,511,757` bytes ≈ **0.0368 GiB**), with a **1 GiB** growth sensitivity column:

| Item | Unit Rate (`asia-east1`) | Est. at Current ~40 MB (`0.0368 GiB`) | Est. at `1 GiB` | Notes |
| --- | --- | --- | --- | --- |
| **One-off: Pre-cutover GCS export (`gcloud firestore export`)** | `$0.00` export fee + `$0.020/GB-mo` Standard + Class A ops (`$0.005/1k`) | **< $0.01** | **~$0.02** | Co-locate bucket in `asia-east1` (`$0` cross-region egress) |
| **One-off: Staging restore rehearsal (`firestore:import` / restore)** | `$0.20/GiB` managed restore (or `$0` service fee on GCS `import`, write ops only) | **~$0.01** | **~$0.20** | Auth `auth:export`/`import` is `$0.00` |
| **One-off: Staging initial Functions/Storage deploy (Stage 2/3)** | Blaze free tier + Artifact Registry | **$0.00 – $0.05** | **$0.00 – $0.05** | Stage 1 staging needs Hosting/Auth/Firestore only (`$0.00`) |
| **Total One-Off Estimate** | — | **~$0.01 – $0.10** | **~$0.22 – $0.27** | Under ~NT$5 TWD at current DB size |
| **Monthly: Production Firestore PITR (already active)** | `$0.15/GiB-mo` (no free tier) | **~$0.006/mo** | **$0.15/mo** | 7-day version retention already enabled |
| **Monthly: Production Scheduled Backups (daily 7d / weekly 4w)** | `$0.03/GiB-mo` per snapshot retention line | **< $0.01/mo** | **~$0.03 – $0.12/mo** | Proportional to retained snapshots |
| **Monthly: Private `asia-east1` GCS Backup Bucket** | `$0.020/GB-mo` Standard (`$0.010/GB-mo` Nearline, 30d min) | **< $0.01/mo** | **~$0.02/mo** | Pre-cutover + monthly portable exports |
| **Monthly: Minimal Isolated Staging Project** | Free tier (`<1 GiB`, `<50k` reads/d, `<20k` writes/d, `minInstances: 0`) | **$0.00 – $0.25/mo** | **$0.00 – $0.25/mo** | Stage 1: `$0.00/mo`. Stage 2/3: Artifact Registry (`$0.10/GB-mo` >0.5 GB free) + test Storage (`<$0.02`); OpenAI spend only if `askInstructOS` invoked |
| **Total Recurring Monthly Estimate** | — | **~$0.01 – $0.30/mo** | **~$0.20 – $0.54/mo** | Base Firestore storage (<1 GiB) & Auth (<50k MAU) stay in free tier |

---

## 8. Minimum Safe Infrastructure Required Per Stage

| Stage | Minimum Safe Infrastructure | Current Status on `gradeflow-20260113` |
| --- | --- | --- |
| **Stage 1: Protected Hosting-Only Publication** | 1) Firestore `DELETE_PROTECTION_ENABLED` on `(default)` (`asia-east1`).<br>2) Private `asia-east1` GCS backup bucket (Uniform Bucket-Level Access + Public Access Prevention `enforced`) + initial `gcloud firestore export` + daily/weekly Firestore backup schedule (`asia-east1`).<br>3) Encrypted off-repo `firebase auth:export` + `SCRYPT` hash parameters.<br>4) 1 minimal isolated staging project (`asia-east1` Firestore + Auth + Hosting) with verified restore rehearsal.<br>5) PR #200 merge to `main` + `publish-instructos-live-candidate-20261203.yml` (`action=deploy`, `confirmation=REPLACE`, `database_backup_verified=true`, `expected_commit=<main-sha>`). | PITR active (`604800s`), Hosting WIF & rollback clone ready, client flags safely `false`. **Blockers remaining:** Delete Protection off, 0 backup schedules/snapshots, no GCS backup bucket, no Auth export, 0 staging projects/restore rehearsal. |
| **Stage 2A & 2B: Grading Periods, Score Vault & Participation** | 1) Upgrade/use isolated Blaze staging project (`asia-east1` Firestore + `gradingPeriodBooks` rule + 4 grading/participation Cloud Functions v2).<br>2) **Region review note:** Live Firestore is in `asia-east1` while `functions/src/*.ts` & `EmulatorClassroomParticipation` target `us-central1` (matching `askInstructOS`); cross-region works functionally, or align region before Stage 2 deploy.<br>3) Stage 2A approval: merge `gradingPeriodBooks` rule segment into `firestore.rules`, deploy 4 functions, rebuild Hosting with `--dart-define=GRADEFLOW_CLOUD_GRADING_PERIODS=true`, smoke-test adoption/rollover/XLSX.<br>4) Stage 2B approval: separately rebuild Hosting with `GRADEFLOW_CLOUD_GRADING_PERIODS=true` and `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true`. | **Held (Red/Black).** Verified on local emulators only; staging & production rules/functions untouched. |
| **Stage 3: Communication Centre & Staff Documents** | 1) Enable `firebasestorage.googleapis.com` and provision default Storage bucket `gradeflow-20260113.firebasestorage.app` (not yet created).<br>2) Staging validation of full `firestore.staging.rules`, `storage.staging.rules`, `getAuthorizedStaffDocumentPdf`, and `scripts/provision-communication-staff.mjs`.<br>3) Owner-approved staff manifest JSON → dry-run → `--apply --project gradeflow-20260113 --confirm gradeflow-20260113` → two-account live smoke + `active: false` immediate revocation check. | **Held (Red/Black).** Default Storage bucket missing & API disabled; production rules keep `/communicationAccess/*` & legacy channels closed. |

---

## 9. Candidate Verification Status & Owner Approval Request (`7121fc0`)

### A. Verification Status Against Latest Candidate (`7121fc0`)

- **Obsolete Nov 30 check resolved:** Merging `origin/main` in `b210b77` eliminated the PR path diff on `.github/workflows/publish-reviewed-classroom-20261130.yml` (`git diff origin/main...7121fc0 -- .github/workflows/publish-reviewed-classroom-20261130.yml` is empty); `Publish verified GradeFlow classroom tools` no longer triggers on PR #200.
- **GitHub PR #200 CI (`7121fc0`):**
  - `Publish verified InstructOS / GradeFlow candidate` (`47240207203`): **PASS** (`3m40s`; artifact `instructos-hosting-candidate-47240207203`, ID `15790543653`, `35,984,966` bytes, `sha256:fd129749cd139618a31c6dbec82527cd60471ac514e6394891350cdd962f016b`).
  - `Teacher appearance PR checks` (`47240207133`): **PASS** (`4m30s`, rerun after initial runner cancellation).
  - `Vercel` / `Vercel Preview Comments`: **PASS**.
  - `Verify Hosting release control` (`47086439819`) & `Check communication containment` (`47086439951`): **PASS** on `e17b226` (workflow/rule paths unchanged since).
- **Local Verification (`7121fc0`):**
  - `npm.cmd --prefix functions run lint && npm.cmd --prefix functions test`: **13/13 PASS**.
  - `node --test scripts/verify-hosting-release.test.mjs`: **4/4 PASS** (with Git Bash on `PATH`).
  - `npm.cmd --prefix teacher-tools-preview run build`: **PASS** (`tsc --noEmit` + Vite build `24.04s`).
  - `flutter analyze --no-pub --no-fatal-infos`: **0 issues** (`156.7s`).
  - `flutter test --no-pub` (10 candidate suites): **65/65 PASS** (`1m57s`).

### B. Final Stage 1 Release Approval Request (All Pre-Cutover Gates Passed)

All approved pre-cutover protection, backup, encrypted Auth recovery, and isolated staging restore gates have been executed and verified within budget (`<$0.10` setup / `<$0.30/mo` recurring, well inside `NT$100` setup / `NT$50/mo` limits). **Stage 2 & Stage 3 remain strictly OFF / un-deployed.**

To execute **Stage 1 (Protected Hosting-Only Publication)** into live `https://gradeflow-20260113.web.app`:

1. **Merge PR #200** (`release/instructos-live-candidate-20261203` → `main`).
2. **Dispatch** `.github/workflows/publish-instructos-live-candidate-20261203.yml` on `main` with:
   - `action`: `deploy`
   - `confirmation`: `REPLACE`
   - `database_backup_verified`: `true`
   - `expected_commit`: `<40-char main merge SHA>`
3. **Approve** the GitHub `production` environment deployment gate (`gastonstuart-lab`).

---

## 10. Executed Pre-Cutover Protection, Backup & Staging Restore Receipts (2026-12-04)

Executed under owner-approved budget (`NT$100` setup / `NT$50/mo` recurring). Zero real student records or Auth secrets were placed in Git, chat, or public environments.

| Gate | Verified Receipt |
| --- | --- |
| **1. `gcloud` CLI Auth** | `gastonstuart@googlemail.com` authenticated (`Google Cloud SDK 594.0.1`), `core/project = gradeflow-20260113`. |
| **2. Firestore Delete Protection** | `DELETE_PROTECTION_ENABLED` on `projects/gradeflow-20260113/databases/(default)` (`asia-east1`), op `BhBWxaq4EAbYyLCDCAsKDxo` (`updateTime: 2026-12-04T01:31:47Z`); PITR `POINT_IN_TIME_RECOVERY_ENABLED` (`604800s`). |
| **3. Private GCS Backup Bucket** | `gs://gradeflow-20260113-backups-ae1` (`ASIA-EAST1`, `STANDARD`), `uniformBucketLevelAccess: enabled`, `publicAccessPrevention: enforced`. Temporary staging reader IAM binding was immediately revoked post-rehearsal (`get-iam-policy` verified). |
| **4. Recurring Backup Schedules** | Daily (`604800s` / 7d): `backupSchedules/6a6a4446-66b9-496f-ad4f-9b940340a97c`.<br>Weekly (`8467200s` / 14w, Sunday): `backupSchedules/074b3275-d101-4077-aca9-c281da4df56d`. |
| **5. Pre-Cutover Firestore Export** | `gs://gradeflow-20260113-backups-ae1/pre-cutover-20261204`, op `ASAwNTJkZjE0NThlYTUtMzJiOC0yZWM0LWNiNDUtZTk3OTE4ZjIkGnNlbmlsZXBpcAkKMxI`, **`SUCCESSFUL`** (`2026-12-04T01:33:03Z`–`01:34:02Z`), **`8,307` documents** (`3,959,465` bytes). |
| **6. Encrypted Off-Repo Auth Recovery** | Stored locally off-repo under `%USERPROFILE%\GradeFlow-Recovery\20261204\` via Windows DPAPI (`CurrentUser`), plaintext temp files deleted:<br>- `auth-users-20261204.json.dpapi` (`3` accounts, SHA-256: `D6915F769B52E96BAFAA27D9A392318B92FCD624D97EFF9BF02E43340525DE0F`)<br>- `auth-hash-config-20261204.json.dpapi` (`SCRYPT`, `rounds=8`, `memoryCost=14`, SHA-256: `A9AD89F4E8F820E1933D4D7D0B9F4E38B3DB4475759F5D374118462547DB86D9`) |
| **7. Isolated Staging Environment** | `gradeflow-staging-20261204` (`77921732172`), linked to `billingAccounts/01346F-EE182F-1C5E5B`, `(default)` Firestore in `asia-east1` (`PITR` disabled), locked closed `firestore.rules` (`allow read, write: if false;`), Auth Email/Password initialized. |
| **8. Staging Restore Verification & Purge** | - Firestore import op `AiA0MTE1YTBmYzAyMjYtNTgzYi1kZjY0LWI5ZjUtNTc4YWRhNTEkGnNlbmlsZXBpcAkKMxI` (**`SUCCESSFUL`**, `01:39:09Z`–`01:40:26Z`): **`8,307` / `8,307` documents** (`4,025,941` bytes).<br>- Auth `SCRYPT` import into staging: **`3` / `3` accounts** imported cleanly; synthetic `SCRYPT` probe verified real `accounts:signInWithPassword` (`scryptSignInVerified: true`) and was purged.<br>- Post-rehearsal cleanup: restored `schools`/`users` collections and all staging Auth accounts purged (`0` Auth users and `0` restored Firestore docs remaining in staging). |

---

## 11. Stage 1 Production Publication Receipt (`2026-12-04` — Published)

- **Existing Live Application URL:** `https://gradeflow-20260113.web.app`
- **PR #200 Merged to `main`:** `acadaa7ec93166c9be16d9173b4dbcfb64801f57`
- **Protected Workflow Run:** [`47247201883`](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/47247201883) (**`success`** — Job 1 `144753391151` + Job 2 `144755432937` approved via `production` environment)
  - Candidate artifact: `instructos-hosting-candidate-47247201883` (`15794258381`, `35,984,960` bytes, `sha256:e1117e393bf3444586db037f752b55cdcfe9e11b36ce5690043f4de8147262d1`)
  - Receipt artifact: `instructos-production-release-receipt` (`15794851718`, `859` bytes, `sha256:db5458c14f8aa3358d8f223a8725e82fcd1101ab9afeb0b0e7081756d9ef2bc4`)
- **Pre-Publish Rollback Release:**
  - Channel: `before-instructos-47247201883` (`https://gradeflow-20260113--before-instructos-47247201883-jfasbb6m.web.app`)
  - Cloned Version: `projects/gradeflow-20260113/sites/gradeflow-20260113/versions/4f40a8ddcfe87768` (`2026-12-04T01:58:54Z`, expires `2026-12-11T01:58:54Z`)
  - Rollback Command: `firebase hosting:clone gradeflow-20260113:before-instructos-47247201883 gradeflow-20260113:live --project gradeflow-20260113`
- **Live Hosting Release & Verification:**
  - Version: `projects/gradeflow-20260113/sites/gradeflow-20260113/versions/e09a4b22f2dd7094` (`825` files, `35,711,460` bytes, `2026-12-04T01:59:04Z`)
  - `review-manifest.json`: `commit = acadaa7ec93166c9be16d9173b4dbcfb64801f57`, `tree = 9b644e36d06ed677bbc792834c750cd3b6e1b783`, `flutter = 3.38.9`, `run = 47247201883`, `822` tracked files
  - Routes byte-verified (`200 OK` + SHA-256 match): `/`, `/os/home`, `/main.dart.js`, `/flutter_bootstrap.js`, `/teaching-studio/`, `/teaching-studio/index.html`, `/teaching-studio/pdfjs/web/viewer.html`, `/teaching-studio/pdfjs/web/gradeflow-pen.mjs`, `/teaching-studio/pdfjs/web/gradeflow-pen.css`, `/teaching-studio/pdfjs/build/pdf.worker.mjs`
  - **Targeted Stage 1 Browser Acceptance (unauthenticated, zero real grades touched):** `/` sign-in view, `/os/home` SPA rewrite, `/teaching-studio/` whiteboard/toolbars, `/teaching-studio/pdfjs/web/viewer.html` + `gradeflow-pen.mjs` (`23/23` HTTP 200), and `/review-manifest.json` all rendered cleanly with `0` console errors and `0` failed requests.
- **Stage 2 & Stage 3 Isolation Confirmed:** Active Firestore ruleset remains `bd02ad94-41f9-4b5d-a5d5-178a41cbeea3` (`2026-11-16T15:54:42Z`), deployed Cloud Functions remain `askInstructOS` only, and cloud grading-period/participation flags remain `false`.

---

## 12. Stage 2A Staging Verification & Exact Stage 2A / 2B Production Activation Approvals

### A. Stage 2A Verification on `gradeflow-staging-20261204` (`2026-12-04`)

- **Blocker Found & Fixed (PR [#202](https://github.com/gastonstuart-lab/Gradeflow/pull/202)):** Deploying Functions failed on `"node": "20"` (`Error: Runtime Node.js 20 was decommissioned on 2026-10-30`). Upgrading `functions/package.json` `engines.node` to `"22"` passed `tsc --noEmit` + `13/13` unit tests and deployed all 4 Stage 2 Cloud Functions (`us-central1`, `nodejs22`, `ACTIVE`) to `gradeflow-staging-20261204` with a 1-day Artifact Registry cleanup policy.
- **Scoped Stage 2A Staging Rules:** Deployed owner-only `/users/{userId}/{document=**}`, `gradingPeriodBooks/{uid}/classes/{classId}` + `/periods/{periodId}` (`allow get` owner-only; `allow list, write: if false`), and kept Communication Centre closed.
- **Live Staging Verification (`PASS 1`–`PASS 6`, synthetic records purged afterward):**
  1. Unauthenticated (`401`) and cross-teacher (`403`) `ensureClassroomParticipationPeriod` denied.
  2. Legacy class adoption read-only, idempotent (`created: true` → `false`), preserving existing `/users/{uid}/classes/{classId}` scores (`80`) and exams (`90`) verbatim.
  3. Scoped rules verified: owner `get` (`200`), owner `list` (`403`), direct `PATCH`/`DELETE` (`403`), cross-teacher/unauth `get` (`403`), Communication paths (`403`).
  4. Server rollover sealed `period-initial` (`results.s1.finalGrade = 85`, `s2 = null`), seeded 20-item `term-2` (`2/6/6/6`) preserving custom weights (`35/25/20/20`, `50/50` split), handled replay (`replayed: true`) and stale/mismatched CAS (`409`).
  5. Active edits (`revision: 2`), sealed immutability (`409`), `schemaVersion: 2` old-client fence, and `recordClassroomParticipation` (`start`/`deduct`/`undo` + server ledger preservation) passed.
  6. Sealed archive survived deletion of `/users/{uid}/classes/{classId}`.
- **Historical Excel Parity & Old-Client Compatibility:** Reused verified Dart suites `test/grading_period_test.dart` & `test/period_gradebook_workspace_test.dart` (exact `ExportService` cell-for-cell XLSX parity for legacy/native periods and rejection of unsupported `schemaVersion`).

### B. Exact Production Activation Approval Needed (Stage 2A, Then Stage 2B)

> **Hold Boundary:** Keep Communication Centre (`Stage 3`: `communicationAccess`, `schools/**`, `storage.rules`, `getAuthorizedStaffDocumentPdf`) **completely un-deployed and separate**.

1. **Stage 2A Approval (Grading Periods, Previous-Score Vault & Historical Excel — `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` stays `false`):**
   - Approve merging PR [#202](https://github.com/gastonstuart-lab/Gradeflow/pull/202) (`functions/package.json` `engines.node: "22"`).
   - Approve adding **only** the 8-line `gradingPeriodBooks` read-only (`allow get`, `allow list, write: if false`) rule to `firestore.rules` and deploying `firestore:rules` to `gradeflow-20260113`.
   - Approve deploying `ensureClassroomParticipationPeriod`, `rolloverGradingPeriod`, `updateActiveGradingPeriod`, and `recordClassroomParticipation` (`nodejs22`) to `gradeflow-20260113` (retaining `askInstructOS` with `OPENAI_API_KEY`).
   - Approve rebuilding & deploying Stage 2A Hosting (`--dart-define=GRADEFLOW_CLOUD_GRADING_PERIODS=true`, leaving `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=false`) via a reviewed release workflow, followed by owner smoke-test of adoption, rollover, and historical Excel export.
2. **Stage 2B Approval (Persistent Classroom Participation — Separate Sign-Off After Stage 2A Smoke Pass):**
   - After owner confirms Stage 2A smoke test passes in live GradeFlow, separately approve rebuilding & deploying Hosting with both `--dart-define=GRADEFLOW_CLOUD_GRADING_PERIODS=true` and `--dart-define=GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true`.
   - Rollback trigger restores the prior Hosting version (`firebase hosting:clone`) while leaving `gradingPeriodBooks/**` archives and receipts intact.


## 13. Codex Continuation

### Reviewed checkpoint

- PR #201 complete diff at `c99aeb21655119302139516742e80f0730de704d`: two documents only. Independently confirmed Stage 1 run successful and current live manifest at `acadaa7ec93166c9be16d9173b4dbcfb64801f57`, run `47247201883`, 822 files.
- Draft #202 complete diff at `e50ed359a991ccd6cba4f0b230a5e4b2e0887c20`: runtime setting only. Found and aligned root lockfile engine and Functions CI to Node 22 without changing dependency versions.
- Consolidated branch starts from current `main acadaa7` and carries both original PRs' content. Owner can merge the consolidated PR, then close #201/#202 as superseded. No merge performed.
- Independently confirmed staging: four ACTIVE/nodejs22 functions; Firestore asia-east1; ruleset `8b36b955-8f02-4162-93d9-c5f8eff33d21`. Recovered/reviewed original probe, replayed PASS 1-6 without using Antigravity, then independently verified zero Auth users and zero documents in all fixture collection groups, including orphan subcollections. [Raw evidence](evidence/stage2a-20261204/README.md).
- Local checks: clean locked Node 22.23.2 install, TypeScript lint/build, 13 function tests; 31 Dart grading-period/workspace/backend compatibility tests (historical Excel parity included); 4 Hosting byte-verification tests; 9 publication guard tests; YAML and all shell-block syntax; isolated emulator checks against the actual candidate firestore.rules. All PASS. Full Flutter/Studio release bundle remains a PR CI gate, not claimed locally.

### Security review

Candidate rules add owner get only on class books and period documents. Lists, writes, operations and rollover receipts remain denied. Existing users ownership and Communication containment stay intact. Storage rules, indexes, app code and Functions source are unchanged. Candidate emulator confirmed owner get/no-list/no-write, cross-owner/unauth denial, private receipts, Communication denial and retained legacy ownership.

Production metadata read only: askInstructOS ACTIVE/nodejs20, revision `askinstructos-00005-zuk`, OPENAI_API_KEY binding version 1. No secret value read. Shared package engine 22 changes future deployments only: exact selective deployment must exclude askInstructOS and getAuthorizedStaffDocumentPdf.

Separate `publish-stage2a-grading-vault-20261204.yml` fixes grading=true / participation=false, records flags in the manifest and rechecks the downloaded artifact. Deployment requires manual main dispatch, exact full SHA, ACTIVATE_STAGE_2A, backup and backend verification, both CI jobs and existing production owner approval. Confirmed production environment reviewer is the owner and allowed branch is main only. WIF stays scoped to original project. Hosting-only config and selector exclude rules/Functions/Storage. Rollback channel version must match baseline before live replacement. No IAM, secret, billing, production data or resource changed. Safe to proceed with review; production blocked on explicit owner approval and green candidate CI. Stage 2B/3 remain off.

### Exact owner approval and activation order

Owner must approve the final pushed checkpoint SHA shown in the PR/chat, covering:

1. Merge the consolidated preparation PR. Confirm resulting main tree equals approved release tree; obtain renewed review if it differs. Record the resulting full main SHA as Hosting expected_commit.
2. Confirm existing backup/recovery receipts are still suitable. Deploy only `firestore:rules` from approved source to `gradeflow-20260113`, compare active rules before/after. No indexes or Storage deployment.
3. On Node 22, build Functions and deploy only this selector (never broad Functions or --force):

   ```text
   npm --prefix functions ci --ignore-scripts --no-audit --no-fund
   npm --prefix functions run build
   firebase deploy --project gradeflow-20260113 --only functions:ensureClassroomParticipationPeriod,functions:rolloverGradingPeriod,functions:updateActiveGradingPeriod,functions:recordClassroomParticipation
   ```

   Four functions must be ACTIVE/nodejs22. Compare before/after askInstructOS runtime, revision and secret binding to baseline. No secret change or Stage 3 function approved.
4. Dispatch Stage 2A Hosting workflow on resulting exact main SHA, action=deploy, confirmation=ACTIVATE_STAGE_2A, expected_commit=<full reviewed main SHA>, database_backup_verified=true and backend_ready_verified=true only after those checks pass. Owner approves production environment. Grading true; participation false.
5. Owner performs live adoption, rollover and historical Excel comparison on an explicitly chosen class. Those actions create/seal real grading records and are not authorized by this preparation checkpoint. No autonomous real-data probes, migrations, bulk adoption, edits or deletion. Record acceptance before separate Stage 2B approval.

Rollback: restore workflow-created `before-stage2a-<run>` Hosting channel. Preserve vault and receipts. Hosting rollback does not undo adoption/sealing; do not delete archives or remove read access without separate review. Do not redeploy askInstructOS to roll back Stage 2A. Stage 2B/3 remain disabled.


## 14. Stage 2A Production Publication Receipt

This section supersedes the preparation-only status in sections 12-13. Deployment complete; owner real-data acceptance pending.

- **Approval:** Owner replied "i approve" to the exact approval covering checkpoint `203adde3a4b1eee73605dab459c2b0fc959d77ad`, merge, narrow production rules, four named Node22 functions, and protected SHA-pinned Hosting (grading true / participation false). Real-data acceptance remains owner-performed.
- **Source:** PR #203 merged as `0b1ec9eaccc7001eef31f6398bf019ecdbbcf366`. Exact diff to approved checkpoint is empty; tree `f322e6d69953a5df0c99b154a0b7982f6e15dfba`. Original #201/#202 closed as superseded.
- **Backup preflight:** deletion protection enabled, Firestore asia-east1, daily/weekly schedules present. Existing pre-cutover export independently confirmed SUCCESSFUL (8,307 documents; 77 objects). Encrypted Auth recovery-file SHA-256 values match section 10 receipts; files were hashed without decrypting or importing real accounts.
- **Rules:** only firestore:rules deployed, source compiled, active ruleset `8bccbd7c-3e80-465d-9562-d7c6706e846f`, released `2026-12-04T03:07:45Z`. Read back and compared exactly to approved firestore.rules. No indexes or Storage rules deployed; Communication Centre remains closed.
- **Functions:** clean locked install and build on Node 22.23.2; exact four-function selector deployed successfully. All ACTIVE/nodejs22, with revisions:
  - ensureClassroomParticipationPeriod: `ensureclassroomparticipationperiod-00001-piy`
  - rolloverGradingPeriod: `rollovergradingperiod-00001-suz`
  - updateActiveGradingPeriod: `updateactivegradingperiod-00001-qom`
  - recordClassroomParticipation: `recordclassroomparticipation-00001-yez`
- **AI invariant:** askInstructOS ACTIVE/nodejs20, revision `askinstructos-00005-zuk`, OPENAI_API_KEY binding version 1, identical before/after. No secret values accessed. Stage 3 function not deployed. Unauthenticated calls with empty payloads to all four new endpoints returned 401/UNAUTHENTICATED, before data access.
- **Hosting:** [protected workflow run 47257237174](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/47257237174), action deploy, expected_commit exactly `0b1ec9eaccc7001eef31f6398bf019ecdbbcf366`. Candidate and emulator checks PASS. Existing production environment gate approved through the owner's authenticated account under the explicit chat approval; no protection bypass or configuration change. Publication and byte-verification PASS.
- **Live:** https://gradeflow-20260113.web.app ; version `a17aa2e1140d422d`, released `2026-12-04T03:14:31Z` (11:14 Taipei). Public manifest: exact commit/tree/run, 822 files, cloudGradingPeriods=true / cloudClassroomParticipation=false. Independent 10 critical routes returned 200 and matched manifest SHA-256, including SPA, Flutter, Studio and PDF viewer/pen/worker assets.
- **Rollback:** `before-stage2a-47257237174`, previous live Stage 1 version `e09a4b22f2dd7094`, expires `2026-12-11T03:14:13Z`. Workflow checked backup version equals baseline before publication. Command:

  ```text
  firebase hosting:clone gradeflow-20260113:before-stage2a-47257237174 gradeflow-20260113:live --project gradeflow-20260113
  ```

  Preserve period vault, operation receipts and owner-read access. Hosting rollback does not undo adoption or sealing; never delete real grading records as rollback.
- **Remaining acceptance:** owner chooses a class and checks adoption, rollover/previous-score vault, historical Excel export and existing grades. No autonomous authenticated production-data probe, migration, adoption, rollover, grade change or deletion performed. Stage 2B participation flag and Stage 3 remain OFF pending separate acceptance/approval. No Antigravity execution used.

[Raw metadata, release receipt, rollback receipt and independent checks](evidence/stage2a-production-20261204/).


## 15. Planner incident: Hosting rollback

Recorded 2026-12-04T03:35:34.032040+00:00. Owner reported classroom planner no longer works as before. Immediately cloned `before-stage2a-47257237174` back to live using the recorded rollback procedure. CLI succeeded; independent public manifest verified restored Stage 1 SHA `acadaa7ec93166c9be16d9173b4dbcfb64801f57`, run `47247201883`, 822 files. Narrow rules and backend functions are retained; grading vault and real data untouched. Further activation paused.

Stage 2A did not change planner source; this does not rule out a regression from runtime behavior or the earlier combined Stage 1 release. Asked owner for exact symptoms/page. Root cause and signed-in planner recovery remain unconfirmed. The successful deployment/HTTP checks did not prove signed-in planner acceptance. Investigate the reported behavior before any reactivation; do not replay real-data grading operations.
