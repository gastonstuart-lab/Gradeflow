# GradeFlow / InstructOS handover

## Checkpoint — 3 December 2026 (Late Night) · Combined Draft PR #200, Toolchain Pinning, Production Compat & Cutover Approval Packet (`e17b226`)

- **Combined draft PR against `main`:** [`#200`](https://github.com/gastonstuart-lab/Gradeflow/pull/200) (`release/instructos-live-candidate-20261203` → `main`) at exact commit `e17b22644fb0311feee59653b6b3280ef344e1f0` (tree `7a88e75c15f245dd623000a8ac61e1dcf1ce1bb5`). Zero live deploys, rules writes, or real-data migrations executed.
- **Pinned toolchain & immutable CI package:**
  - `.github/workflows/publish-instructos-live-candidate-20261203.yml` pins Flutter `3.38.9` (`channel: stable`), `flutter pub get --enforce-lockfile`, Node `20` Cloud Functions tests, Node `22` Studio build + `firebase-tools@14.27.0`, per-file SHA-256 `review-manifest.json`, and deploy-enforced 40-char `expected_commit` matching `HEAD` + `workflow_dispatch` on `main` (`action=deploy`, `confirmation=REPLACE`, `database_backup_verified=true`).
  - **PR #200 CI runs on `e17b226`:**
    - `Publish verified InstructOS / GradeFlow candidate` ([`47086439964`](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/47086439964)): **PASS** (`3m27s`) → produced immutable artifact `instructos-hosting-candidate-47086439964` (ID `15708604392`, `35,984,963` bytes, `expired: false`, digest `sha256:483865c0929c9ef81bebd3cd81777415df45ec3d9822f6d97a3770c5bc528991`).
    - `Teacher appearance PR checks` ([`47086439803`](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/47086439803)): **PASS** (`5m36s`, incl. LIVE-mode build, mobile/desktop Playwright visual acceptance).
    - `Check communication containment` ([`47086439951`](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/47086439951)): **PASS**.
    - `Verify Hosting release control` ([`47086439819`](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/47086439819)): **PASS**.
    - *(Expected historical baseline check note)* Legacy Nov 30 workflow `Publish verified GradeFlow classroom tools` (`47086439793`) failed solely because its PR baseline step compares live `gradeflow-20260113` against pre-Nov-30 `11c214e`, which was already superseded on live by `9cf9151`.
  - **Local candidate verification on `e17b226`:** `flutter analyze --no-pub --no-fatal-infos` (exit `0`), `test/production_backend_compat_test.dart` (`3/3 PASS`), combined 10-suite CI test run (`65/65 PASS`), and assembled local `build/web` + `teaching-studio` bundle (`92.4s`, **823 SHA-256 files verified**).
- **Production backend compatibility guarantees (`e17b226`):**
  - `EmulatorClassroomParticipation.cloudPeriodsFlag` (`GRADEFLOW_CLOUD_GRADING_PERIODS`) and `cloudEnabledFlag` (`GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION`) both default `false` so **Stage 1 Hosting-only** cutover cannot invoke undeployed `grading_periods.ts` / `recordClassroomParticipation` Functions or fail on closed `gradingPeriodBooks` rules; `GradingPeriodUiController` uses teacher-safe error copy without emulator jargon.
  - All 4 Communication repositories (`FirestoreSchoolNoticeRepository`, `FirestoreDirectMessageRepository`, `FirestoreStaffSpaceRepository`, `FirestoreAttendanceFollowUpRepository`) return `null` on `FirebaseException(code: 'permission-denied')` from `/communicationAccess/{uid}` under production containment `firestore.rules`, preventing startup/navigation errors while existing `/users/{uid}/*` academic + `/users/{uid}/teacherTimetableSync/current` flows work normally.
- **Production backup, rules/Functions diffs, staff provisioning & staged activation runbook:**
  - Authored `docs/releases/instructos-live-production-cutover-runbook.md` covering:
    1. **Production Backup & Recovery (`database_backup_verified=true` prerequisite):** real `gcloud firestore export` / PITR + `firebase auth:export` + non-production staging restore rehearsal (emulator `PASS 6c` explicitly marked insufficient for production backup sign-off).
    2. **Exact Backend Changes (Red-gated):** Stage 2 `gradingPeriodBooks` rule + 4 Cloud Functions (`ensureClassroomParticipationPeriod`, `rolloverGradingPeriod`, `updateActiveGradingPeriod`, `recordClassroomParticipation`), followed by Stage 3 `firestore.staging.rules` + `storage.staging.rules` + `getAuthorizedStaffDocumentPdf`.
    3. **Staff Provisioning:** `scripts/provision-communication-staff.mjs` (dry-run default, `--apply --project gradeflow-20260113 --confirm gradeflow-20260113`, plus immediate `active: false` revocation drill).
    4. **Staged Activation Sequence:** Stage 1 (PR #200 merge + Hosting-only dispatch) → Stage 2A (`grading_periods` backend + rules + `--dart-define=GRADEFLOW_CLOUD_GRADING_PERIODS=true`) → Stage 2B (`--dart-define=GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true` after Stage 2A smoke) → Stage 3 (Communication rules + Storage + `getAuthorizedStaffDocumentPdf` + staff provisioning + two-computer acceptance).

---
## Checkpoint — 3 December 2026 (Night) · Steps 2–5 Verified Complete Release Candidate (`f4ee868`)

- **Candidate branch advanced & pushed:** `release/instructos-live-candidate-20261203` @ `f4ee8683c3fc57cb947861712cc09225d3f7ede5` (checkpoints `3c91d3a` → `da66f08` → `f4ee868`). Preserved `review/comm-rc-7bba624` (`391622b`), `#199` (`a7dfa0b`), `#190` (`a5f927f`), `main` (`5ebcaa9`), and live Hosting `9cf9151`. Zero production deploys, rules changes, or real-data modifications were performed.
- **Step 2 closing gates (`3c91d3a`):**
  - Extended `staging-tests/grading-periods-participation-emulator.test.mjs` and verified in isolated Auth + Firestore Rules + Functions emulators: **PASS 1..7 including PASS 6b** (lesson 2..7+ dynamic overflow creating `participation:lesson-7` & score `90`) and **PASS 6c** (full JSON backup of live class + `gradingPeriodBooks` + `periods` + `operations` → wipe → 404 verify → full restore → 100% field parity + idempotent `rolloverGradingPeriod` replay returning `replayed: true`).
  - Added `test/grading_period_test.dart` historical Excel parity check (`HistoricalGradeExportAdapter.generateXlsx` vs `ExportService.generateXlsx` cell-for-cell on adopted legacy-v1 and `40%/60%` native-v2 headers): **25/25 PASS**.
- **Step 3 sync, auth, Node 20 & Communication readiness (`3c91d3a`):**
  - Added `staging-tests/timetable-sync-cloud-emulator.test.mjs`: verified email signup UID isolation and `/users/{uid}/teacherTimetableSync/current` round-trip reload + unauthenticated/cross-teacher `403` denials (**3/3 PASS**).
  - Re-verified `staging-tests/communication-unified-emulator.test.mjs` against updated `firestore.staging.rules` + `storage.staging.rules` (**13/13 checks PASS**, incl. `getAuthorizedStaffDocumentPdf` & instant revocation).
  - Audited `functions/src/*.ts` (`engines.node: "20"`, `es2022` CommonJS, zero Node 22/24-only APIs) + `npm test` in `functions`: **13/13 PASS**.
  - Added safe dry-run-by-default CLI `scripts/provision-communication-staff.mjs` (`--apply --project <id> --confirm <id>` gate, Windows UTF-8 BOM handling, dry-run verified) and `docs/releases/communication-production-provisioning-runbook.md`.
- **Step 4 independent Amber/Green improvements (`da66f08`):**
  - **P06** (`lib/services/behaviour_policy_preferences.dart`, `PeriodParticipationDialog`, `ParticipationTeacherPanel`): persisted teacher customization of behaviour button labels and deduction points (`1–100`) without altering historical snapshotted events.
  - **C08** (`lib/services/planner_quick_add_service.dart`, `UnifiedMessagesWorkspace`, `SchoolNoticesWorkspace`): added **To Planner** / **Add to Planner** review dialogs saving linked tasks into scoped `dashboard_reminders_v1:<uid>`.
  - **C09** (`UnifiedMessagesWorkspace`): scoped search now also filters loaded message bodies inside active 1:1 threads and staff spaces with match count indicator (`dm-search-matches-pill`).
  - **`dart analyze`** (0 issues on all 7 modified/test Dart files) & `test/step4_improvements_test.dart`: **3/3 PASS**.
  - **W04/W05/W06** (`teacher-tools-preview/src/main.tsx`, `src/stickers.ts`, `src/style.css`, `scripts/vendor.mjs`): added class-scoped local draft auto-save & restore/dismiss banner (`W04`), persistent toolbar Pin / Auto-hide toggle (`W05`), and offline bundled educational SVG sticker search + local image upload insertion (`W06`, `npm run build` / `tsc --noEmit` **PASS**, Windows `vendor.mjs` unzip fallback added). Note: external third-party stock/GIF web search remains disabled pending API/cost/filtering approval.
- **Step 5 protected release controls & combined build verification (`f4ee868`):**
  - Reconciled `origin/main` release guards (`check-communication-containment.yml`, `verify-hosting-release-control.yml`, `publish-reviewed-classroom-20261130.yml`, `firebase.communication-containment.json`, `scripts/test-communication-containment.cjs`, `scripts/verify-hosting-release.sh`, `scripts/verify-hosting-release.test.mjs`) — `verify-hosting-release.test.mjs` **4/4 PASS**.
  - Added `.github/workflows/publish-instructos-live-candidate-20261203.yml` (PR runs read-only checks; `workflow_dispatch` on `main` requires `action=deploy`, `confirmation=REPLACE`, `database_backup_verified=true`, WIF identity for `gradeflow-20260113`, clones `live` → `before-instructos-$GITHUB_RUN_ID`, deploys **Hosting only**, byte-verifies 10 endpoints).
  - Built release Flutter Web (`GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=false`, `131.5s`) + Teaching Studio `dist/` → `build/web/teaching-studio`: **823 SHA-256 files verified** with all 8 core Flutter/Studio files present.
- **52-row ledger summary & Red/Black owner approvals still required:**
  - **Actually live on `gradeflow-20260113` (`9cf9151`):** `W01–W03`, `W04` manual export/PNG, `W07–W10`, `T04` baseline, `S03–S05` baseline.
  - **Verified on `f4ee868` ready for protected Hosting cutover (`main` PR + manual `workflow_dispatch`):** `T01–T09` (home/timetable cloud sync & email signup), `C08–C09` (UI search & Planner add), `W04–W06` (draft recovery, bar pin, offline stickers & local image insert), `P06` preferences UI, `S01–S02`/`S07` protected workflow.
  - **Verified on `f4ee868`, gated on Red/Black owner approval (`firestore.rules` + `storage.rules` + Cloud Functions + provisioning + `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true`):** `G01–G06` (period rollover, immutable score vault, backup/restore, historical XLSX), `P01–P05`/`P07`/`P08` (server participation & flag flip), `C01–C06`/`C11–C12` (Communication Centre live backend & staff provisioning via `scripts/provision-communication-staff.mjs`).
  - **Genuinely unfinished / externally blocked:** `C07` conversation local file attachments, `C10` AI catch-up/deadline/draft reply, external third-party image/GIF search APIs (`W06` web API portion), and `S06` external compliance/pen-test sign-off.

---
## Checkpoint — 3 December 2026 (Night) · Step 2 Grading Periods, Score Vault & Participation Trusted Backend (`6a67b57`)

- **Candidate branch advanced:** `release/instructos-live-candidate-20261203` @ `6a67b57dec78cbbeb0b4e44e822555e37e11d058` (builds on `28be49f`). Preserved `review/comm-rc-7bba624` (`391622b`), `#199` (`a7dfa0b`), `main` (`5ebcaa9`), and live Hosting `9cf9151`. Production `firestore.rules` untouched; `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` stays `false`; zero live merges, deployments, or real-data migrations performed.
- **Step 2 implementation (`G01`–`G06`, `P01`–`P05`, `P07`) & Red-risk approval packet:** [docs/releases/grading-periods-participation-approval-packet.md](https://github.com/gastonstuart-lab/Gradeflow/blob/6a67b57dec78cbbeb0b4e44e822555e37e11d058/docs/releases/grading-periods-participation-approval-packet.md)
  - Added trusted server endpoints in `functions/src/grading_periods.ts` (exported in `functions/src/index.ts`):
    - `ensureClassroomParticipationPeriod`: adopts existing `/users/{uid}/classes/{classId}` records (`students`, `categories`, `gradeItems`, `scores`, `exams`, `courseworkWeightPercent`) read-only into revision 0 without touching legacy docs, or seeds 20 defaults (`2 quizzes + 6 classwork + 6 homework + 6 participation`) for fresh empty classes.
    - `rolloverGradingPeriod`: idempotent receipt-checked (`rollovers/{digest(operationId)}`) transaction sealing the active period with server-computed `gradeflow-legacy-v1` / `gradeflow-native-v2` results and creating the fresh 20-item active period preserving roster and weights.
    - `updateActiveGradingPeriod`: saves active-period assessments/scores/categories while rejecting archived-period edits and preserving server-owned `participationJson` + `schemaVersion`.
  - Added minimal owner `allow get` / `allow list, write: if false` rules for `gradingPeriodBooks/{uid}/classes/{classId}` and `/periods/{periodId}` in `firestore.staging.rules`.
  - Connected `FirestoreGradingPeriodRepository.cloud` to authenticated Cloud Functions, added authenticated `Grading periods` (`gradebook-periods-btn`) opening `PeriodGradebookWorkspace` with real `AuthService` + historical Excel export in `NativeGradebookScreen`, and updated `ClassroomSurface._openSavedParticipation` to use `repository.ensurePeriod` and guide adopted legacy classes to vault before recording participation.
- **Verification on `6a67b57`:**
  - `npm.cmd --prefix functions run lint` (`tsc --noEmit`) clean; `npm.cmd --prefix functions test` **13/13 PASS** (including `grading_periods.test.mjs`).
  - `dart analyze` across all 6 modified Dart files: **0 issues**.
  - **89/89** grading-period/participation/gradebook Flutter tests PASS (`period_gradebook_workspace_test.dart` 3/3 + 86/86 existing) + **60/60** Step 3 Home/timetable/cloud-sync/auth tests PASS (2 private-file skips in `timetable_actual_file_acceptance_test.dart`) + prior **65/65** dock/communication/classroom tests & **15/15** browser checks on `28be49f`.
  - **7/7** Firebase Auth + Firestore Rules + Cloud Functions emulator integration checks PASS (`staging-tests/grading-periods-participation-emulator.test.mjs`, saved in `docs/releases/evidence/grading-periods-20261203/emulator-verification.txt`).
  - `flutter build web --release --no-wasm-dry-run --no-pub` (`build/web`, `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=false`, 124.2s): **PASS**.
- **52-row ledger position:**
  - **Live (`gradeflow-20260113` @ `9cf9151`, run `46439417994`, rollback `before-classroom-46439417994`, artifact `15385957998`):** `W01–W03`, `W04` manual save/PNG, `W07–W10`, `T04` baseline, `S03–S05` baseline.
  - **Implemented & verified on `6a67b57`, blocked on Red/Black owner gates:** `G01–G06` (needs staging backup/restore proof + owner approval of `firestore.rules` 8-line read rule & 3 grading Functions), `P01–P05`/`P07`/`P08` (needs `recordClassroomParticipation` deploy + explicit `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true` approval), `T01–T09` (needs main merge + new SHA-pinned protected Hosting publication; `#199` `a7dfa0b` also available as interim Hosting-only slice), `C01–C06`/`C11–C12` (needs named staging project, real staff provisioning, `firestore.staging.rules` + `storage.staging.rules` + `getAuthorizedStaffDocumentPdf` approval, Node 20 parity, two-computer acceptance), `S01–S02`/`S07` (new SHA-pinned protected workflow).
  - **Genuinely unfinished (Step 4 — retained open):** `P06` persisted teacher category/deduction customization UI, `C07` conversation local-file uploads, `C08` Communication → Planner task/calendar with source link, `C09` full message/attachment search & attention check, `C10` AI catch-up/deadline/draft reply, `W04` whiteboard crash/refresh draft recovery, `W05` auto-collapse/pinned whiteboard toolbar, `W06` image/GIF/sticker/icon search & transforms, `S06` credential-isolated classroom display.

---

## Execution plan ready for Antigravity — 3 December 2026

Owner asked for a concrete plan followed by Antigravity getting the existing app up and running live. Read [Antigravity live execution plan](docs/releases/antigravity-live-execution-plan-20261203.md) and the [52-row improvement ledger](docs/releases/complete-improvement-ledger-20261203.md), then continue the existing `release/instructos-live-candidate-20261203` track. Sequence: (1) preserve/reconcile one candidate, (2) real grading-period/vault/participation wiring and protection, (3) scoped Auth/timetable/Communication production connections, (4) genuinely unfinished original requirements, (5) protected publication and per-feature live verification. Safe independent releases may ship incrementally to the same live app while the rest remains actively tracked. Do not treat plan delivery, another preview, or a merge alone as completion. No application code, merge, deployment, data migration or participation activation occurred while preparing this plan; exact cloud/data/release approvals remain scoped review gates.

---

## Recovered last-week release scope — 3 December 2026 · No improvements silently left behind

- Owner reiterated: reconcile **all fixes/improvements from the last week** and get them into the existing main/live app; Antigravity can help. [Complete improvement ledger](docs/releases/complete-improvement-ledger-20261203.md) now records **52 requirement rows**, based on the actual [27 November attachment](docs/releases/classroom-v2-original-requirements-20261127.txt), ten relevant conversation histories, exact Git heads and current production manifest. [Source coverage](docs/releases/last-week-source-coverage-20261203.json) retains **96 source-changing commits and 211 divergent source paths** across eight relevant source heads. This supersedes abbreviated scope summaries, not the underlying implementation evidence.
- **Previously omitted/reduced scope restored:** new active period's **2 quizzes/6 classwork/6 homework/6 participation**, immutable previous-score vault/historical weights+Excel, actual cloud timetable sync (`c04d544`), inline timetable corrections (#195 `e952e72`), Firebase email signup/new-teacher flow (`75beaf3`/`2049287`), configurable school defaults (`c4df7e9`), behaviour customization, whiteboard toolbar pin/auto-collapse, all media categories, Communication → Planner/calendar/source links, scoped search, and the separate classroom-display POC. Newer commercial implementations are inherited by the current candidate; do not treat all timetable sync as emulator-only or rebuild registration from the old live source.
- **Concrete period/participation gap:** regular `native_gradebook_screen.dart` only exposes `_reviewGradingPeriods` behind `syntheticOnly` as **Grading periods demo**. Domain/archive/20-default/Excel code exists, but production active-period entry/adoption is not delivered. The existing cloud participation proposal also proves owner client bootstrap/readback 403 and proposes trusted server bootstrap + scoped reads. Next implementation must close these exact gaps and demonstrate backup/restore/old-client/archived-score protection; flipping the cloud flag or merging #190 is insufficient.
- **Antigravity checkpoint received during reconciliation:** `release/instructos-live-candidate-20261203` @ `28be49f26691e5fc49dd54344e56e6992ec28529` pushed; its navigation/attendance changes, 65 focused tests and 15 browser checks are preserved in the next section. Work did not modify its branch, repeat those tests, or deploy. The candidate now exists remotely; earlier local/uncommitted observations are historical.
- **One implementation owner:** continue on Antigravity's existing candidate, use the ledger's G/P/T/C/W/S rows as release acceptance scope, and record each row's source → main inclusion → actual published manifest → reachable live feature → acceptance/write activation. No competing app branch or redesign. Reuse all test evidence and target changed code. Keep genuinely unfinished uploads/media/Planner handoff/customization/projection visible until delivered or explicitly deferred; do not call them hidden controls.
- Fresh live manifest still identifies `9cf9151`; main remains `5ebcaa9`. This pass recovered and verified scope only; it is not an application implementation, merge, deployment or feature activation. Next technical work is **G01–G06 and P07** (real period/vault entrypoint and trusted data gate), plus current-source Auth/timetable/communication production reconciliation. Owner wants release completion; do not stop at another preview or release-inventory document.

---

## Checkpoint — 3 December 2026 (Evening) · Isolated live candidate navigation/attendance reconciliation (`28be49f`) & release inventory

- **New isolated candidate branch:** `release/instructos-live-candidate-20261203` @ `28be49f26691e5fc49dd54344e56e6992ec28529` (branched from preserved `review/comm-rc-7bba624` @ `391622bf48f0562c4dc710169cfd4a38ce1d0a9c`, which itself inherits `#190` `a5f927f`). Original `review/comm-rc-7bba624`, `#199` (`a7dfa0b`), `#190` (`a5f927f`), `main` (`5ebcaa9`), and production `9cf9151` remain untouched; zero merges, zero deployments, zero rule/Function/model/lockfile changes.
- **Completed Amber/Green discoverability improvements (`28be49f`):**
  1. **Communication in bottom navigation:** Added `OSSurface.communication` (`lib/os/os_controller.dart`, `lib/nav.dart`, `lib/os/gradeflow_os_shell.dart`, `lib/screens/teacher_whiteboard_screen.dart`), added `OSAppId.messages` to `OSAppRegistry.dockDefaults` (`lib/os/os_app_model.dart`), and added `Communication` (`phoneLabel: 'Comms'`) to `OSDock` (`lib/os/os_dock.dart`) with active highlight on `/communication` and hidden in Teach Mode (`OSSurface.teach`).
  2. **Attendance discoverability & empty state:** Updated `CommunicationCentreView` (`lib/components/communication/communication_centre_view.dart`) so provisioned accounts always see `Attendance follow-ups` / `Office View` even when `totalFollowUps == 0` (still hidden in Teach Mode); added non-Office teacher guidance + `Open Classes` action in `AttendanceOfficeWorkspace` empty state (`lib/components/attendance_office_workspace.dart`); added top-header `Attendance` button (`class-header-attendance:<classId>`) in `ClassSurface` (`lib/os/surfaces/class_surface.dart`) when provisioned and outside Teach Mode.
- **Verification on `28be49f`:**
  - Targeted `flutter analyze --no-pub` and `dart analyze` across all 12 modified files: **0 issues**.
  - **65/65** focused Flutter unit/widget tests PASS (`os_app_registry_test`, `os_dock_activation_test`, `os_shell_surfaces_test`, `communication_rc_integration_test`, `communication_a3_design_fidelity_test`, `communication_layout_test`, `communication_listener_lifecycle_test`, `class_detail_tool_grid_test`, `classroom_surface_test`, `student_list_screen_test`, `communication_service_test`, `planner_v2_staging_safety_test`, `planner_v2_emulator_safety_test`, `gradeflow_launch_gate_test`).
  - Rebuilt static debug app (`build/web-comm-emulator`, 129.7s) and re-ran `COMM_REVIEW_EXTENDED=true staging-tests/communication-browser-review.mjs` against loopback emulators: **15/15 PASS**, `INDEPENDENT_CONTEXTS 2`, `CLOUD_REQUESTS 0`, `PAGE_ERRORS []`. Evidence saved in `docs/releases/evidence/comm-rc-20261203/extended-browser-pass.txt`, `integrated-class-staff-conversation.png`, and `integrated-phone-documents.png`.
- **Honest status of unfinished capabilities (not hidden controls):**
  - **Conversation local-file attachment uploads:** **Unfinished** (not implemented). `DirectMessageRepository.sendMessage` only sends text (`body`, `clientMessageId`); `storage.staging.rules` enforces `allow write: if false`; `sharedDocuments` only renders pre-provisioned canonical PDFs. Requires a separate Red-risk scoped upload/type/size/audience/revocation PR before adding UI upload controls.
  - **Whiteboard image/GIF/sticker search:** **Unfinished** (not implemented in `teacher-tools-preview/src/main.tsx` or `lib/components/teacher_whiteboard.dart`, nor in git history). Requires media provider, filtering, licensing/attribution, cost, and zero-student-data privacy review before implementation.
- **Release status & receipts:**
  - **Live production (`gradeflow-20260113`):** Still serves `9cf91518a5523f6f445d87a4d0397d8c8b7da62a` (run `46439417994`, rollback channel `before-classroom-46439417994`, artifact `15385957998`, digest `sha256:53321d2d97deced307a026161419663def8cd6f243da6346b39069c3a628f0f1`), which already includes custom timer, screensaver, Teaching Studio PDF pen/highlighter/colors/erase/export/fullscreen, whiteboard save/open/PNG, and #178 timetable parsing.
  - **Implemented, awaiting owner/Red-Black gates:** `#199` (`a7dfa0b`, 7-file Home/timetable Hosting delta) awaits owner acceptance + new protected publication packet; `#190` grading periods/score vault & persistent participation remain blocked on migration inventory, backup+restore demonstration, old-client fence, trusted rollover/participation server-rules review, and weighting compatibility; Communication Centre (`review/comm-rc-7bba624` / `28be49f`) awaits named staging project approval, real staff provisioning/rules/Functions deployment (`firestore.staging.rules`, `storage.staging.rules`, `getAuthorizedStaffDocumentPdf`), Node 20 runtime parity, and two-computer acceptance.

---

## Owner handoff to Antigravity — 3 December 2026 · Complete live teaching release

**Latest owner direction:** get all completed developments from the last several days into the existing live app for everyday use and testing with actual teaching information. #199 is an interim Hosting slice, not completion of this objective. Owner prefers Antigravity to continue from its completed Communication Centre verification and wants cosmetic issues handled after safe release. Owner specifically re-emphasized **Start new grading period and vault/archive the previous scores**: these must not be forgotten or silently excluded. Do not interpret this priority as proof that unresolved data/security gates have passed.

### Required release inventory — report each as live / implemented-unpublished / unfinished / blocked

1. **Grading periods and score vault:** start a named new period after exams; preserve the previous period's students, assessments, marks, saved grading policy/weights and historical calculations; immutable historical view and matching Excel; fresh editable active period; interrupted/concurrent rollover and safe recovery. No deleting, overwriting, recalculating or backfilling historical scores. Existing #190/#185 source and tests must be reused. Production migration inventory, backup plus demonstrated restore, old-client protection and trusted rollover gates remain unresolved; do not claim that changing Hosting alone activates this.
2. **Persistent participation:** explicit lesson starts at 100, −10 per recorded behavior, occupied-seat controls, private history, correction/undo, reload persistence, saved Gradebook synchronization; existing quiz/academic marks unchanged. Keep cloud participation flag off until separately reviewed server/rules/data-protection gate is met. Define aggregation compatibility explicitly rather than silently changing totals.
3. **Communication Centre:** Notices, colleague and department/class messages, shared PDFs, confidential access, attendance-to-Office follow-ups and private notes. Reuse `review/comm-rc-7bba624` @ `391622bf48f0562c4dc710169cfd4a38ce1d0a9c` and its 15/15 extended browser evidence. Real staff access provisioning and production backend/revocation gates still need reconciliation; do not activate unscoped school access or copy prototype rules blindly.
4. **Home and timetable:** automatic current/next lesson, correct class matching/manual override, shared Home/Planner version selection, existing #178 Excel/worksheet/room/multiline parsing, validation/recovery. Do not describe emulator-only timetable CAS as live cross-device sync. #199 `a7dfa0bd2d069984cda3798ee09ce26d04c28501` is the already verified safe seven-file Hosting delta on the exact live source.
5. **Gradebook, Excel and academic safety:** preserve current calculations, blanks/zeros, saved weights, acknowledged saves/retries, roster safeguards, export parity and existing records. Reconcile current source rather than wholesale beta promotion.
6. **Classroom and teaching tools:** seating persistence/picker and approved layout; PDF pen/highlighter, quick/custom colors, erase/undo, multi-page annotated export/reopen, fullscreen; whiteboard/manual save/open, timer, screensaver and exclusions. Many timer/screensaver/Studio changes are already live in `9cf9151`; verify scope instead of claiming them as new releases.
7. **Latest visible gaps:** owner cannot find attendance; wants Communication in bottom navigation alongside Home/Planner; cannot find conversation file attachment; image/GIF/sticker search missing from whiteboard. These are explicit owner requests, not evidence they were implemented. Cosmetic/discoverability gaps should not hold safe verified classroom releases, but do not advertise unfinished upload/media capabilities as live.

### Read-only findings from this session — no implementation since #199

- Attendance recording already exists on the selected **Class workspace**, `lib/os/surfaces/class_surface.dart` (`Record attendance` → `showLessonAttendanceSheet`), not on the Planner or as a global recording button. In `communication_centre_view.dart`, the teacher attendance entry pill is hidden until `totalFollowUps > 0`; authorized teachers with no records therefore see no pill. Fix discoverability and the empty state without weakening access or revealing attendance during Teach Mode.
- Bottom dock is manually constructed in `lib/os/os_dock.dart` and separately listed in `OSAppRegistry.dockDefaults` (`lib/os/os_app_model.dart`): currently Home, Planner, Classes. Update both, active-route state and phone layout as appropriate; retain student-safe projection behavior.
- The message composer currently sends text; `DirectMessageRepository.sendMessage` accepts body/clientMessageId, not uploaded file metadata. Existing canonical PDF attachment cards display already provisioned documents; that does not establish local-file upload. Determine and implement the intended scoped attachment workflow separately, including type/size/audience/revocation handling; no fake attachment button.
- No image/GIF/sticker search integration found in current `teacher-tools-preview/src/main.tsx`. Existing plan says media needs provider/filtering/attribution/cost decisions and no student context sent to a media provider. Search/recover prior implementation before adding dependencies or services; do not treat it as a hidden production toggle.

### Live source and release controls

- Production remains `9cf91518a5523f6f445d87a4d0397d8c8b7da62a`; main remains `5ebcaa9521980516197a5639a6e5078b1d37786f` at latest fetch. No new merge/deployment/data migration/production write activation in this session.
- [#199](https://github.com/gastonstuart-lab/Gradeflow/pull/199), `release/classroom-priority-20261203` @ `a7dfa0b`: 69 focused tests, clean targeted analysis, Flutter/Studio builds, release-verifier 4/4 and strict source-scope check pass. No exact-head browser/device/CI pass claimed. [Release inventory/approval packet](https://github.com/gastonstuart-lab/Gradeflow/blob/a7dfa0bd2d069984cda3798ee09ce26d04c28501/docs/releases/classroom-priority-20261203.md). Main's containment and release controls retained. Existing publisher is still pinned to old `9cf9151`; it cannot publish #199 without a separately reviewed new-artifact packet.
- Existing Git-connected Vercel preview auto-attempts for #199 were ERROR/explicitly CANCELED; none READY. Avoid wasting credits/restarting those builds. Production rollback artifact `15385957998` remains unexpired; hash reference is in the packet.
- Local owner trial currently uses `build/web-comm-emulator` at `http://127.0.0.1:7359`, with existing local Auth/Firestore/Storage/Functions emulators. Separate fictional review accounts and a sample class/pupil, staff spaces and PDF were created **only in emulators**. Owner successfully inspected the UI at `http://localhost:7359/os/planner`; fresh fictional teacher sign-in and `/communication` entry were independently checked. No real school data copied into the trial. Account details are in the owner's current chat and local scratch JSON, not committed.
- Continue implementation/reconciliation on an isolated release track. Preserve original Antigravity/Work branches. Reuse evidence and target only changed candidate code. Commit/push each verified checkpoint. Maintain this handover by adding a section, not replacing prior tracks. Publish an exact per-feature live receipt, manifest/commit, rollback reference and any remaining blockers; never describe a preview or emulator pass as production delivery.

---

## Checkpoint — 3 December 2026 · Independent priority classroom Hosting candidate

- **Draft [#199](https://github.com/gastonstuart-lab/Gradeflow/pull/199)** on `release/classroom-priority-20261203` at `a7dfa0bd2d069984cda3798ee09ce26d04c28501`. Checkpoints `3cefb91` (exact live-source reconciliation), `8a67765` (reviewed Home/timetable slice), `a7dfa0b` (evidence/approval packet) committed and pushed immediately. No merge/deployment/live-data access/migration/participation activation.
- Production public manifest plus fetched JS hash matched `9cf91518a5523f6f445d87a4d0397d8c8b7da62a`; main `5ebcaa9`. This branch starts from main, restores the deployed app source, and keeps main's containment rules, Functions, all workflows and original release scripts. **Actual app delta from live is exactly seven files**, all exact #190 `a5f927f` source blobs: automatic Home current/next lesson and scoped class choice/manual override, shared Home/Planner local timetable selection, bundled-font legibility fixes. Other app source, academic writers/calculations, dependencies, assets and Studio remain byte-identical to live. Main's older application tree explains the large PR diff.
- **Passing exact application-tree evidence:** 69 focused live-mode tests; targeted analysis of ten changed files (zero issues); Flutter release web build; locked unchanged Studio install/typecheck/build; main Hosting verifier 4/4; strict source-scope verifier. Local Flutter 3.38.9/Dart 3.10.8; no new exact-head CI/browser/device claim. Full analyzer stalled/stopped; targeted analysis passed. Build environment missing Bash/unzip PATH corrected without source/dependency edits. Evidence tested on `8a67765`; final `a7dfa0b` changes docs/verifier only, app blobs checked unchanged.
- **Inventory and exact approval packets:** [classroom-priority-20261203.md](https://github.com/gastonstuart-lab/Gradeflow/blob/a7dfa0bd2d069984cda3798ee09ce26d04c28501/docs/releases/classroom-priority-20261203.md). Timer/screensaver/Studio/PDF improvements and #178 timetable baseline already live. Persistent participation, grading periods/archives/rollover remain implemented only on isolated #190 source, with trusted-server/rules/backup/restore/old-client and migration gates outstanding. Production cloud participation remains inactive. No backend code imported into this Hosting slice.
- **Release blockers:** owner signed-in/mobile/device acceptance and explicit frozen-SHA merge/publication approval. Existing protected main workflow remains pinned to old `9cf9151`; do not dispatch it and claim #199 published. A separate reviewed publication packet must pin the new complete artifact/hash/run and retain verified `9cf9151` rollback artifact `15385957998` (unexpired; digest in packet). No changes to protected workflows made here.
- **Automatic preview disclosure:** existing Vercel Git integration attempted previews after the required candidate pushes: `3cefb91`/`8a67765` ended ERROR; queued `a7dfa0b` deployment `dpl_2adJ9WK5bAPqmtQWWKmRGkSDb9ja` explicitly canceled and CANCELED receipt verified. No READY preview or successful staging/production deployment. Candidate SHA unchanged; PR records the intentionally canceled preview check. Production remains `9cf9151`.
- **Antigravity's completed track is preserved below:** `review/comm-rc-7bba624` @ `391622b`, extended browser 15/15 with zero cloud requests. Read its final evidence; do not repeat it or copy communication activation into classroom release. Physical two-computer, Node 20 parity and named staging approval remain separate.
- **Next task:** owner review of #199's seven-file delta and Home/timetable acceptance; prepare protected new-artifact publication only under separate owner approval. In parallel, review the academic-data approval packet before any production participation/period implementation or activation. Classroom Hosting improvements do not depend on Communication Centre release.

---

## Checkpoint — 3 December 2026 (Afternoon) · Extended browser acceptance complete on `review/comm-rc-7bba624`

- **Updated review branch:** `review/comm-rc-7bba624` @ `391622bf48f0562c4dc710169cfd4a38ce1d0a9c` (advances Work checkpoint `890d2c7efda55c23c0a3d79550d61ef5c124a52a`; zero app, rules, or Functions source changes; zero merges, deployments, or lockfile edits).
- **Assignment completed:** [issue #198 comment](https://github.com/gastonstuart-lab/Gradeflow/issues/198#issuecomment-7371050460).
- **Draft-retention investigation & browser test fixes (`staging-tests/communication-browser-review.mjs`):**
  - Inspected the failing draft-retention assertion at runtime on `890d2c7` (`build/web-comm-emulator`): the app retains `"Private draft retained across tabs"` visually and in `TextEditingController` via `IndexedStack`; Flutter Web clears the unfocused offstage `<textarea>` DOM `.value` until the composer is clicked/focused. Updated `communication-browser-review.mjs` to click the composer before asserting `toHaveValue`.
  - Updated the account-switch trigger locator from `getByLabel('Account and settings')` to `text(t, /Account and settings/)` because `Tooltip` merges into the button text.
- **Full extended browser suite (`COMM_REVIEW_EXTENDED=true`) — 15/15 PASS** against loopback emulators (`demo-gradeflow-v2-staging`) and `build/web-comm-emulator`:
  - Office deep link; teacher attendance + private sentinel + Office live update/reply/handling; handled absence corrected to present; simultaneous first creation; cross-context delivery; direct replies & unread/read clearing; draft retention across Centre tabs; offline failure & explicit retry with 1 durable message; lost commit ack retry with 1 body & consistent preview; rapid thread switching; department (`science`) & class (`class-7b`) live conversations; callable PDF iframe & byte-identical download; real sign-out/account switching (`Mei Synthetic`) & scoped 403 server denials; reopened PDF denied after revocation; revoked saved conversation link exposes no private pane or thread.
  - `INDEPENDENT_CONTEXTS 2`, `CLOUD_REQUESTS 0`, `PAGE_ERRORS []`.
- **Evidence recorded on `review/comm-rc-7bba624` (`391622b`):** [independent review addendum](https://github.com/gastonstuart-lab/Gradeflow/blob/391622bf48f0562c4dc710169cfd4a38ce1d0a9c/docs/releases/communication-rc-independent-review-20261203.md), [extended-browser-pass.txt](https://github.com/gastonstuart-lab/Gradeflow/blob/391622bf48f0562c4dc710169cfd4a38ce1d0a9c/docs/releases/evidence/comm-rc-20261203/extended-browser-pass.txt), and missing actual main-app screenshots `integrated-class-staff-conversation.png` + `account-switch-isolation.png`. Prior `890d2c7` checks (77 focused Flutter tests, clean analysis, B2/C/D 9+6+6, unified 13, Functions 10) remain unchanged and valid.
- **Remaining gates:** owner review of `review/comm-rc-7bba624`, physical two-computer acceptance, Node 20 deployed-runtime parity, and explicit owner approval for a named isolated staging project.

---

## Checkpoint — 3 December 2026 · Independent Work review preserved

- Verified remote security/integration checkpoint: `review/comm-rc-7bba624` @ `728d6c352c070571fbbf0d56eb09cc26e81bda77`, based on candidate `7bba624e3947f8a38b1f8c8ae1f52ffedd99feeb`. Original candidate branch remains unchanged; no merge/deployment/cloud provisioning occurred.
- Completed repairs: missing attendance/DM existence reads; shared attendance field injection and immutable identity; transactional attendance corrections clearing stale Office handling; Office/Documents tab routing; explicitly cleared private notes and safe note hydration; stale PDF/private-note results after account change; Storage exact canonical object + staff-role binding; corrected staging flags/config instructions and next-request PDF revocation wording. Already delivered bytes cannot be recalled.
- Independently reproduced: original 72 Flutter tests; patched 74 tests; full analysis clean; 10 Functions unit tests and TypeScript checks; 31 B1–D emulator groups plus strengthened unified 12 groups. Main release compilation passed. Evidence and corrected checklist: [independent review](https://github.com/gastonstuart-lab/Gradeflow/blob/728d6c352c070571fbbf0d56eb09cc26e81bda77/docs/releases/communication-rc-independent-review-20261203.md).
- Actual main-app browser rehearsal reproduced teacher attendance/private-note save → independent Office live update/reply/handled → Present correction with private sentinel absent from shared records. Two independent authenticated Chromium contexts, synthetic loopback-only accounts.
- Messaging P0 runtime cause established: a newly created parent thread entered the local thread snapshot before server commit; its child message listener failed `permission-denied`, leaving the conversation pane empty while persisted bodies/sidebar previews worked. A targeted local change waits for commit acknowledgement before exposing new threads; fresh strict body-in-both-panes/reload checks passed. This follow-up is still being verified and is NOT included in `728d6c3`.
- Continue from the same workspace. Follow [owner's reconciliation comment](https://github.com/gastonstuart-lab/Gradeflow/issues/198#issuecomment-7365985033). Remaining: simultaneous first creation, replies/unread, interrupted-send retry without duplicates, account/thread switching, revocation/confidentiality, department/class conversations, final real-app screenshots and staging acceptance gates. Do not duplicate patches in Antigravity.

---

Shared checkpoint for ChatGPT, Work, Codex and Antigravity. Sessions with access to the private repo can read this file. Sessions with write access can update it after a verified checkpoint.

## Checkpoint — 3 December 2026 (Taiwan · Surface Pro · Integrated Release Candidate, Consolidated Security Rules, Cloud Function PDF Delivery & Attendance → Office Integration)

- Implementation baseline branch: `commercial-basic/teacher-journey-parity` @ `e952e723e8c092d046bc9e6fd4070b6ace739a17` (**untouched**)
- **Updated isolated release-candidate branch pushed & verified:** `origin/feat/comm-a3-design-fidelity` @ `7bba624` (builds directly on `eed7547`; zero merges, zero force-pushes, zero `pubspec.yaml`/`pubspec.lock` edits, zero changes to production `firestore.rules` or `gradeflow-20260113`).
- **Two-Computer Staging Runbook & Integration Report:** [docs/releases/communication-rc-integration-report.md](https://github.com/gastonstuart-lab/Gradeflow/blob/7bba624/docs/releases/communication-rc-integration-report.md)
- **Classroom Display Phase 1A POC:** `origin/feat/classroom-display-phase1a-poc` @ `1f1b602ff6e27a4c61ddc0f0bef8c2a200b544a7` (**untouched**).
- **What changed (`7bba624`):**
  1. **Consolidated Staging Security Rules (`firestore.staging.rules`, `storage.staging.rules`, `firebase.staging.json`):** Merged all Slice B1 (notices/receipts), B2 (`staffDirectory`, 1:1 DMs, confidential threads, immutable messages, `readStates`), C (`staffSpaces`, immutable space messages, `sharedDocuments`), D (`attendanceRecords`, automatic Office View, Teacher↔Office replies, private `/users/{uid}/privateAttendanceNotes/*`), and existing `/users/{teacherUid}` ownership + fail-closed `/communicationChannels` boundaries into a single ruleset, compatible with `staging-tests/classroom-participation-emulator.mjs`. Storage rules preserve file-level `firestore.get(...)` checks with `allow write: if false`.
  2. **Authorized Cloud Function PDF Delivery (`functions/src/staff_documents.ts`, `lib/services/staff_document_cloud_loader.dart`, `lib/providers/app_providers.dart`, `lib/services/firebase_service.dart`):** Implemented `getAuthorizedStaffDocumentPdf` (`onCall`, `<= 6 MB`) checking live `communicationAccess/{uid}` + `sharedDocuments/{docId}.audienceIds` + `storagePath` integrity before streaming Storage bytes. Wired `FirebaseFunctions.instance.useFunctionsEmulator('127.0.0.1', 5001)` in `FirebaseService` and `loadAuthorizedStaffDocumentPdfViaCloudFunction` into `AppProviders`. Direct byte streaming gives **0s permission-revocation delay** vs short-lived signed URLs without adding `firebase_storage` to `pubspec.yaml`.
  3. **Real App `ClassSurface` Shortcuts & Lesson Attendance → Office View Integration:**
     - `lib/os/surfaces/class_surface.dart`: Preserves all 8 approved teaching tool cards intact and adds a compact `_ClassCommunicationShortcutBar` below the grid when provisioned and outside Teach Mode (`OSSurface.teach`), linking directly to Class staff spaces/PDFs (`tab=messages&classId=...`), Lesson Attendance (`showLessonAttendanceSheet`), and Office View (`tab=attendance`).
     - `lib/components/communication/lesson_attendance_sheet.dart`, `lib/components/classroom/classroom_seat_panel.dart`, `lib/screens/student_list_screen.dart`: Added `ClassroomSeatAttendanceCard` inside the seat drawer panel and `showLessonAttendanceSheet` to both `ClassSurface` and `StudentListScreen`, synced live to `AttendanceFollowUpService` (status corrections, isolated `/users/{uid}` private notes, and Teacher↔Office reply dialogs).
  4. **A3 Polish & Shell Navigation:** Mapped `'science-dept'` cleanly in `SchoolNotice.audienceLabelFor`, enabled 2-line preview text on confidential 1:1 cards in `UnifiedMessagesWorkspace`, surfaced `PERMISSION_DENIED` alerts cleanly in `CanonicalPdfModal`, added `← Back to Home` (`comm-back-to-home-btn`) in `CommunicationHubScreen`, and synced dock highlight via `onTabChanged` in `lib/communication_demo_main.dart`.
- **Verification Evidence (`7bba624`):**
  - `flutter analyze`: **0 issues** (`19.4s`).
  - Flutter unit, widget & RC integration tests: **72/72 passed** across 16 test files (`communication_rc_integration_test.dart`, `communication_a3_design_fidelity_test.dart`, B1/B2/C/D slices, `communication_layout_test.dart`, `communication_service_test.dart`, `os_shell_surfaces_test.dart`, `os_app_registry_test.dart`, `class_detail_tool_grid_test.dart`, `classroom_surface_test.dart`, `student_list_screen_test.dart`, `planner_v2_staging_safety_test.dart`, `planner_v2_emulator_safety_test.dart`, `gradeflow_launch_gate_test.dart`).
  - Firebase Functions (`npm.cmd --prefix functions run lint` + `npm.cmd --prefix functions test`): `tsc --noEmit` **clean**, **10/10** unit tests passed (5 `classroom_participation` + 5 `staff_documents`).
  - Consolidated Firebase Emulator suite (`auth:9099`, `firestore:8180`, `storage:9199`, `functions:5001` via `firebase.staging.json`): **all 5 suites / 41 check groups passed** (B1 `10/10`, B2 `9/9`, C `6/6`, D+Storage `6/6`, Unified+Live `getAuthorizedStaffDocumentPdf`+0s revocation `10/10`).
  - Release & preview web builds: `flutter build web --release --no-wasm-dry-run` (`lib/main.dart`, `95.2s`) and `flutter build web --release --no-wasm-dry-run --target lib/communication_demo_main.dart --output build/web-comm-demo` (`89.7s`) both succeeded; real headless Chrome checks verified **0 uncaught exceptions/console errors** on Desktop (`1440×900`) and Mobile (`390×844`).
- **Remaining Release Blockers (Requires Explicit Owner Approval):**
  1. Approval to deploy `firestore.staging.rules`, `storage.staging.rules`, and Cloud Function `getAuthorizedStaffDocumentPdf` strictly to an isolated **staging** Firebase project (never `gradeflow-20260113`).
  2. Supply staging `FirebaseOptions` defines and seed two independent synthetic Auth accounts (`Claire` teacher, `Grace` admin/office) + sample Storage `.pdf` files for physical two-computer testing (runbook documented in `docs/releases/communication-rc-integration-report.md`).

---

## Checkpoint — 3 December 2026 (Taiwan · Surface Pro · A3 Design Fidelity, Shared `CommunicationCentreView`, Real PDF Renderer & Teacher↔Office Replies Verified)

- Implementation baseline branch: `commercial-basic/teacher-journey-parity` @ `e952e723e8c092d046bc9e6fd4070b6ace739a17` (**untouched**)
- **New isolated feature branch pushed & verified:** `origin/feat/comm-a3-design-fidelity` @ `eed7547b953d978fdd7f50f9e5ac5d2f0d60d29c` (branched from `feat/comm-slice-d-attendance-office` @ `c287c7a2a42bd8975cc551eeb570567ff3a59f3f`; zero merges, zero force-pushes, zero `pubspec.yaml`/`pubspec.lock` changes, zero live Firebase/production rule changes).
- **Fresh 8-Screenshot Gallery (`eed7547`) & Red-Risk RC Approval Packet:** `origin/review/compiled-a3-fidelity-screenshots-20261203` @ `19d5317`:
  - Gallery & A3 comparison: [docs/reviews/compiled-a3-fidelity-20261203/README.md](https://github.com/gastonstuart-lab/Gradeflow/blob/review/compiled-a3-fidelity-screenshots-20261203/docs/reviews/compiled-a3-fidelity-20261203/README.md)
  - Scoped Integration & Security Approval Packet (2-computer staging RC): [docs/releases/communication-rc-integration-approval-packet.md](https://github.com/gastonstuart-lab/Gradeflow/blob/review/compiled-a3-fidelity-screenshots-20261203/docs/releases/communication-rc-integration-approval-packet.md)
- **Classroom Display Phase 1A POC:** `origin/feat/classroom-display-phase1a-poc` @ `1f1b602ff6e27a4c61ddc0f0bef8c2a200b544a7` (**preserved untouched**).
- **What changed (`eed7547`):**
  1. **Shared `CommunicationCentreView` architecture (`lib/components/communication/`):** Both production `CommunicationHubScreen` (`lib/screens/communication_hub_screen.dart`) and the interactive review build (`lib/communication_demo_main.dart`) now render the **exact same** `CommunicationCentreView`, `CommPalette` (mapped 1:1 to `InstructOSDesign` Light/Dark tokens `#173b63`/`#187f79`/`#f0f5fa`/`#102332`), and InstructOS `lightTheme`/`darkTheme`. Legacy `Create group` button and stale `CommunicationService` bar are retired when provisioned B1–D services are active (legacy fallback preserved for existing legacy tests).
  2. **Faithful A3 layout & visual hierarchy:** 3 equal gradient-pill tabs (`Notices`, `Messages`, `Documents`) + quiet `🔒 Attendance follow-ups` / `Office View` pill + `🔒 Staff only` badge; unified `Messages` sidebar grouping `1:1 COLLEAGUES & CONFIDENTIAL ADMIN` (teal & purple left accents), `DEPARTMENT SPACES` (with `Discussion` & `Resources` sub-tabs), and `CLASS STAFF SPACES`; upgraded `SchoolNoticesWorkspace` (search, `Urgent` filter, PDF attachments, `Version & provenance log`), `StaffDocumentsWorkspace` (search, scope filters, rich PDF cards), and `AttendanceOfficeWorkspace` (Office gradient banner, 3 KPI cards, `All/Open/Handled` filters, 2-pane detail with structured metadata card, neutral `Mark as handled`, and Teacher↔Office reply thread).
  3. **Genuine backend gap closures (not visual simulation):**
     - **Teacher ↔ Office follow-up conversations:** Added `AttendanceFollowUpMessage`, `watchMessages` & `sendFollowUpMessage` to `AttendanceFollowUpRepository` (both `FirestoreAttendanceFollowUpRepository` & `InMemoryAttendanceFollowUpRepository`), `AttendanceFollowUpService`, and isolated Slice D emulator rules (`test/emulator/communication_d/firestore.d.rules` `match /messages/{messageId}` — strictly scoped to reporting teacher + Office/Admin, immutable, private teacher notes remain isolated under `/users/{uid}`).
     - **Actual PDF rendering & download:** Added `loadDocumentPdfBytes` on `StaffSpaceRepository`/`StaffSpaceService` + `buildCanonicalStaffPdfBytes` (generates genuine `%PDF-1.4` bytes via bundled `pdf` package for in-memory/demo) and wired `showCanonicalDocumentReaderModal` to existing `PdfWebViewer` (`<iframe src="blob:..." type="application/pdf">`) + `downloadBrowserBytes`.
     - **Explicit remaining backend dependency (reported honestly):** `pubspec.yaml` does not yet include `firebase_storage` (left untouched per lockfile policy). `FirestoreStaffSpaceRepository` accepts a typed `StaffDocumentPdfBytesLoader` hook so once `firebase_storage` (or signed URL delivery) is approved in a dedicated Red-risk PR, live Firebase Storage PDF bytes flow into the exact same `PdfWebViewer` + `Download PDF` pipeline with zero UI rewrite.
  4. **Slice D notifications:** Updated `OSNotificationShade` (`lib/os/os_notification_shade.dart`) to surface redacted attendance follow-up updates (`"Attendance follow-up update (<className>)"`, zero student names/statuses, fully redacted in Teach Mode).
- **Surface Pro Verification Evidence (`Flutter 3.38.9`, Dart `3.10.8`, Node `v24.16.0`, OpenJDK `21.0.11`, Firebase CLI `15.5.1`):**
  - `flutter analyze --no-pub` across all 16 modified/new Dart files: **0 issues**.
  - Flutter unit, widget, responsive & shell tests: **24/24** communication + A3 fidelity tests passed (`test/communication_a3_design_fidelity_test.dart`, Slice D/C/B2/B1, `communication_layout_test.dart`, `communication_service_test.dart`, `os_app_registry_test.dart` — verified Light & Dark across `1440×900`, `1280×800`, `390×844`) + **12/12** `test/os_shell_surfaces_test.dart` passed (**36/36 total**).
  - Real local Firebase Auth + Firestore + Storage Emulator suites (all 4 suites re-verified on Surface Pro):
    - Slice B1 Notices: **10/10 passed**
    - Slice B2 Direct Messages: **9/9 passed**
    - Slice C Spaces & Docs: **6/6 passed**
    - Slice D Attendance + Immutable Teacher↔Office Replies + File-Level Storage PDF bytes & revocation: **6/6 passed** (**31/31 total emulator checks**)
  - Compiled Flutter Web bundle (`flutter build web --no-wasm-dry-run --pwa-strategy=none -t lib/communication_demo_main.dart -o build/web-comm-demo`): built cleanly (`75.5s`), verified in real headless Chrome across Desktop Light/Dark (`1440×900`), Live PDF Renderer (`PDF_IFRAME_PRESENT: true`), Notices, Attendance Office View, Surface (`1280×800`), and Mobile (`390×844`) with **0 console/runtime errors**.
- **Next Recommended Task (after owner side-by-side visual sign-off):**
  1. Owner & ChatGPT side-by-side visual approval of `feat/comm-a3-design-fidelity` (`eed7547`) vs. `preview/communication-review-antigravity-20261202` (`1798b71`).
  2. When ready to proceed toward pilot integration: open scoped Red-risk approval packet for (a) consolidating verified B1–D emulator Firestore & Storage rules into staging rules, (b) approving `firebase_storage` (or signed URL Cloud Function) for live Storage PDF byte fetch in `FirestoreStaffSpaceRepository`, and (c) wiring compact Class 7B shortcut + attendance follow-up entry on `ClassSurface`.

---

## Checkpoint — 3 December 2026 (Taiwan · Surface Pro Continuation Ready — All Overnight Branches Pushed & Verified)

- Implementation branch: `commercial-basic/teacher-journey-parity` (unchanged)
- Implementation commit: `e952e723e8c092d046bc9e6fd4070b6ace739a17` (untouched on `origin`; follows `edd9ba343dcbae1d19d28d3b00f34bc2551dbd6e`)
- **All overnight development branches safely pushed & verified on `origin` (zero merges, zero force-pushes, zero live Firebase/production changes):**
  - Frozen & approved A3 preview: `origin/preview/communication-review-antigravity-20261202` @ `1798b712af6dc6ab508bbabd3553e0e8c6fb5d8e` (**direction frozen & approved — no redesign**)
  - Slice B1 (School Notices): `origin/feat/comm-slice-b1-notices` @ `4a114761c6833b2ebb06b1e63c3082abfb9cb746` (10/10 local Auth+Firestore emulator checks, 7/7 Flutter tests, `flutter analyze` 0 issues)
  - Slice B2 (Provisioned 1:1 Colleague Messaging): `origin/feat/comm-slice-b2-direct-messages` @ `bd9aaeb5a2740b36326dc63698d9d37325f9eaa2` (9/9 B2 emulator including mid-conversation revocation + 10/10 B1 emulator regression + 16/16 Flutter 3.38.0 tests incl. `1440×900`/`1280×800`/`390×844` & `OSNotificationShade`, `flutter analyze` 0 issues)
  - Slice C (Department/Class Staff Spaces & Canonical PDFs): `origin/feat/comm-slice-c-spaces-docs` @ `46d8c02f38ed2b6fb08406f364db7dd35a9b2a80` (6/6 Auth+Firestore emulator checks, 18/18 Flutter 3.38.0 tests, `flutter analyze` 0 issues)
  - Slice D (Attendance Follow-Up, Office View, File-Level Storage PDF Rules & Compiled B1–D Web Demo): `origin/feat/comm-slice-d-attendance-office` @ `c287c7a2a42bd8975cc551eeb570567ff3a59f3f` (5/5 Auth+Firestore+Storage emulator checks incl. actual PDF byte gating & revocation, 20/20 Flutter 3.38.0 tests, `flutter analyze` 0 issues, compiled Flutter Web `build/web-comm-demo` verified in real Chrome across `1440×900`, `1280×800`, and `390×844` with 0 runtime errors)
  - Classroom Display Phase 1A POC: `origin/feat/classroom-display-phase1a-poc` @ `1f1b602ff6e27a4c61ddc0f0bef8c2a200b544a7` (preserved at checkpoint; 43/43 Flutter 3.38.0 sync + regression tests, `flutter analyze` 0 issues, 6/6 dual-tab Chrome BroadcastChannel checks at `<1–6 ms` ack latency)
  - Compiled Flutter 3.38.0 Review Screenshots (8 real Chrome screenshots): `origin/review/compiled-b1d-screenshots-20261203` @ `62f440411f6ebdc7adadcc26708c12431614ec80` — gallery at [docs/reviews/compiled-b1d-display-20261203/README.md](https://github.com/gastonstuart-lab/Gradeflow/blob/review/compiled-b1d-screenshots-20261203/docs/reviews/compiled-b1d-display-20261203/README.md)
- Integrated classroom baseline: [PR #190](https://github.com/gastonstuart-lab/Gradeflow/pull/190), commit `a5f927f`
- Deployment status: No merge, no deploy, and no live Firebase Auth, Firestore rules, Storage rules, Functions, or Hosting changes. `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` remains `false` (disabled); checked-in `firestore.rules` and `firestore.staging.rules` are unchanged.
- Active issues: [#198](https://github.com/gastonstuart-lab/Gradeflow/issues/198) (Communication Centre), [#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196) (Private teacher pilot gate), [#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195) (Timetable validation), [#197](https://github.com/gastonstuart-lab/Gradeflow/issues/197) (Handover automation discovery).

## Surface Pro Continuation & Reproduction Guide

### 1. Prerequisites on Surface Pro
- **Flutter `3.38.0`** (Dart `3.10.0`, matching 55+ CI workflows; required because Flutter `3.41+` / Dart `3.11+` rejects a `const` `FontWeight` map in locked `google_fonts 6.2.1` — do not upgrade `pubspec.yaml`/`pubspec.lock`).
- **Node.js 22+**, **Java (for Firebase Emulators)**, and **`firebase-tools` CLI** (`firebase --version`).
- On Windows, pass `-c core.fsmonitor=false` if git fsmonitor stalls.

### 2. Fetch & Checkout the Consolidated B1–D Branch
```powershell
git fetch --all --prune
# Consolidated Communication Centre (Slices B1 + B2 + C + D + Compiled Web Demo):
git checkout -B feat/comm-slice-d-attendance-office origin/feat/comm-slice-d-attendance-office
flutter pub get
```
*(To inspect Classroom Display Phase 1A separately without disturbing Slice D, use `git worktree add ../Gradeflow-display-poc origin/feat/classroom-display-phase1a-poc`.)*

### 3. Reproduce the Consolidated Communication Centre B1–D Interactive Demo
Run directly in Chrome on Surface Pro (uses real Flutter B1–D widgets & services on isolated in-memory repositories — zero live Firebase writes):
```powershell
# Option A: Interactive hot-reload session in Chrome
flutter run -d chrome -t lib/communication_demo_main.dart

# Option B: Compile static web bundle (same command verified overnight)
flutter build web --no-wasm-dry-run -t lib/communication_demo_main.dart -o build/web-comm-demo
npx --yes http-server build/web-comm-demo -p 8095 -c-1
# Open http://127.0.0.1:8095 in Chrome/Edge
```
In the demo top bar, use the persona chip (**Claire / Mei / Grace Office**), the **Revoke Mei** toggle, and the **Teach Mode** toggle to inspect Notices, 1:1 Messages, Spaces & Canonical PDFs, and Office View across Desktop, Surface (`1280×800`), and Mobile viewports.

### 4. Reproduce All Automated Tests on Surface Pro
```powershell
# Flutter unit, widget, responsive layout & regression tests (20/20 on Slice D branch):
flutter test --no-pub test/attendance_office_slice_d_test.dart test/staff_spaces_docs_slice_c_test.dart test/direct_messages_slice_b2_test.dart test/school_notices_slice_b1_test.dart test/communication_layout_test.dart test/communication_service_test.dart test/os_app_registry_test.dart

# Real Local Firebase Emulator security suites (quote '--only' in PowerShell!):
firebase emulators:exec --only 'firestore,auth' --project demo-gradeflow-v2-staging --config test/emulator/notices/firebase.json "node staging-tests/school-notices-emulator.test.mjs"
firebase emulators:exec --only 'firestore,auth' --project demo-gradeflow-v2-staging --config test/emulator/communication_b2/firebase.json "node staging-tests/direct-messages-b2-emulator.test.mjs"
firebase emulators:exec --only 'firestore,auth' --project demo-gradeflow-v2-staging --config test/emulator/communication_c/firebase.json "node staging-tests/spaces-docs-c-emulator.test.mjs"
firebase emulators:exec --only 'firestore,auth,storage' --project demo-gradeflow-v2-staging --config test/emulator/communication_d/firebase.json "node staging-tests/slice-d-attendance-and-storage-pdf-emulator.test.mjs"
```

### 5. Outstanding Issues & Known Risks
1. **Classroom Display Phase 1A (`1f1b602`) browser credential isolation gap:** Branching before `FirebaseService.maybeInitialize()` prevents Flutter from hydrating private services, but same-origin `localStorage`/`IndexedDB` remains accessible at the browser-origin level, and separate browser profiles cannot communicate via `BroadcastChannel`. True credential isolation requires the Milestone 2 remote transport (`displaySessions/{sessionId}` with a short-lived display-only token), even on a single computer.
2. **Compiled Flutter Web E2E against live local emulators:** `build/web-comm-demo` currently uses isolated in-memory repositories for safe owner UI inspection while backend security (Auth + Firestore + Storage PDF bytes + revocation) is proven by the 4 emulator suites. Wiring an emulator-backed compiled web E2E run (two browser sessions messaging + attendance correction + PDF download live against local emulators) is still pending.
3. **Production rules consolidation:** Checked-in `firestore.rules` and `storage.rules` are untouched; consolidating the verified isolated rules (`notices`, `communication_b2`, `communication_c`, `communication_d`) into a single unified candidate ruleset requires owner + Dave review before any merge.
4. **Pilot gate (#196) & cloud participation:** Remain open on their own tracks; `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` stays `false`.

### 6. Recommended Next Development Task (on Surface Pro)
1. **Owner & Dave inspection on Surface Pro:** Launch `lib/communication_demo_main.dart` on `feat/comm-slice-d-attendance-office` (`c287c7a`) and reproduce the 4 emulator suites + 20 Flutter tests.
2. **Next engineering milestone (before any merge):** Create a unified local emulator ruleset (`firestore` + `storage`) combining Slices B1–D, add an interactive attendance correction + private-note demo flow in `communication_demo_main.dart` (or emulator-backed web mode), and run a compiled Flutter Web E2E check against the live local emulators so both UI and backend enforcement are verified in one end-to-end run.

## Agreed Architectural Decisions — Classroom Mode, Personalisation, Attendance & Toolchain (2 Dec 2026)

1. **Unified Classroom Display (Approved in principle):**
   - Consolidate `TeachSurface` (`lib/os/surfaces/teach_surface.dart`) and `ClassroomPresentationView` (`lib/os/surfaces/classroom_presentation_view.dart`) into **one** unified `ClassroomDisplay` surface rather than creating a third competing presentation mode.
   - Preserve every approved teaching capability (Whiteboard, PDF Studio, Seating Picker, Timer, Quick Poll, approved activities).
   - Support a private presenter-style teacher workspace with a live mini-preview, independent navigation, private notifications, and persistent display controls.
2. **Transport-Agnostic Display Sync (Same-Device First, Independent-Device Designed In):**
   - Define one allowlisted `ClassroomDisplaySnapshot` contract + `ClassroomDisplayTransport` interface.
   - Milestone 1: Same-device dual-screen via `BroadcastChannel` (offline-safe, zero latency) + single-screen display lock with deliberate exit confirmation.
   - Milestone 2 (explicit product requirement, e.g. iPad controlling separate classroom PC): Secure remote transport (`displaySessions/{sessionId}` with short-lived QR/6-char pairing token, read-only for display, write-only for authenticated teacher, auto-expiring). **Never sign the teacher's account into the classroom PC.**
3. **Real Display Privacy Boundary & Security Acceptance Criteria:**
   - Dedicated display entry/shell must **not** mount private app-wide providers (`AuthService` teacher session on remote displays, `CommunicationService`, `SchoolNoticeService`, `StudentScoreService`, `GradeItemService`, `GoogleDriveService`).
   - Same-browser dual-screen windows inherit IndexedDB/localStorage auth, so the display shell must bypass private provider hydration and block accidental URL/shell escape while locked.
   - Independent classroom displays use anonymous/token-scoped read-only access to allowlisted display payloads only — zero grades, zero attendance, zero messages, zero private notes ever enter display state or network traffic.
4. **Controlled Classroom Personalisation (Separate from Seating Geometry):**
   - Keep `SeatingLayout` (`lib/models/seating_layout.dart`) 100% pure geometry + seat assignments; store appearance preferences separately in `TeacherAppearanceController`.
   - Ship curated, professionally designed presets as the default experience, plus controlled customisation (custom backgrounds, table styles/graphics, seat colours) protected by automatic WCAG contrast calculation (auto-computed foreground text/badge colours, scrim overlays on busy/photo backgrounds, opacity/saturation clamps, and Dark Mode safe fallbacks).
5. **Automatic Lesson Attendance → Authorised Admin Visibility (No Double Entry):**
   - Attendance is a daily/per-lesson time-series record (`schools/{schoolKey}/attendance/{classId}_{date}_{period}` or dual-written canonical summary + private teacher note tree), strictly separate from `SeatingLayout` and overlaid on the seating view for 1-tap `Present / Late / Absent` + optional private note.
   - Routine status (`Present / Late / Absent` + timestamp + correction revision) becomes automatically visible to authorised Attendance Office / Admin roles via server-provisioned `communicationAccess/{uid}` grants — teachers never re-report routine attendance manually.
   - Private teacher notes remain strictly under `/users/{uid}` (never copied into shared school attendance or admin views unless the teacher explicitly shares a follow-up note via the frozen Communication Centre Slice D workflow).
   - Deterministic composite key `(schoolKey, classId, date, period, studentId)` prevents duplicates and supports clean teacher corrections with revision timestamps.
6. **Toolchain Compatibility (Flutter SDK vs. `google_fonts 6.2.1` — Verified 2 Dec 2026):**
   - Root cause verified: 55+ CI workflows in `.github/workflows/*.yml` pin **Flutter `3.38.0`** (with 2 at `3.38.7`, 2 at `3.38.10`; Dart 3.10), while `C:\src\flutter` is **Flutter `3.41.9`** (Dart 3.11.5), which rejects a `const` `FontWeight` map in locked `google_fonts 6.2.1`.
   - **Verified local fix:** `C:\src\flutter-3.38.0` (Flutter `3.38.0`, Dart `3.10.0`) is already installed on this PC. Running `C:\src\flutter-3.38.0\bin\flutter.bat test --no-pub test/school_notices_slice_b1_test.dart test/communication_layout_test.dart test/os_app_registry_test.dart` in `Gradeflow-slice-b1` passed **9/9 tests** — including `test/communication_layout_test.dart` (which failed on `3.41.9`) — with zero `pubspec.yaml` or `pubspec.lock` changes committed.

## Classroom Display Contract Spec Sanity-Check Against Codebase (2 Dec 2026)

Audited Dave's proposed contract (`versioned immutable snapshot`, `publish vs display-only permissions`, `timer + picker first`, `acknowledge rendered state`, `drop stale updates`, `blank on end or auth fail`, `optional presenter visual preview`) against `lib/main.dart`, `lib/nav.dart`, `lib/providers/app_providers.dart`, `lib/services/firebase_service.dart`, `lib/os/surfaces/teach_surface.dart`, `lib/os/surfaces/classroom_presentation_view.dart`, and `lib/components/seating/classroom_picker_animator.dart`.

### Concrete Codebase Conflicts & Required Hard Boundaries
1. **Hard Boundary 1 — `main.dart` restores inherited web Auth BEFORE `runApp()`:**
   - `lib/main.dart:119-140` calls `FirebaseService.maybeInitialize()` before `runApp(const MyApp())`, and `lib/services/firebase_service.dart:39-41, 78-85` awaits `FirebaseAuth.instance.authStateChanges().first` on web.
   - **Conflict:** Branching only before `AppProviders` is **not enough** — a same-browser `/display/:sessionId` tab would still hydrate the teacher's inherited IndexedDB/localStorage Firebase Auth session!
   - **Required design:** Branch inside `main()` **before `FirebaseService.maybeInitialize()` and before `AppProviders`** when `Uri.base.path` matches `/display/...`. Same-device `BroadcastChannel` displays must skip Firebase initialization entirely; future remote displays must use a separate display-only client with a short-lived display-only token (never teacher Auth).
2. **Hard Boundary 2 — `AppRouter.router` enforces teacher `AuthService` redirects:**
   - `lib/nav.dart:68-99` reads `Provider.of<AuthService>(context, listen: false)` in `GoRouter.redirect` and redirects unauthenticated routes to `LoginScreen`.
   - **Required design:** Mount `DisplayOnlyApp` as a standalone minimal `MaterialApp` outside `AppRouter.router`, `GradeFlowOSShell`, `OSNotificationShade`, and `AppProviders`.
3. **Timer state conflict (`_ClassroomClock`):**
   - `ClassroomTimer` (`lib/os/surfaces/classroom_presentation_view.dart:270-370`) uses a mutable singleton `_ClassroomClock` backed by `SharedPreferences`.
   - **Required adaptation:** Keep `ClassroomTimer` untouched for existing surfaces in Phase 1A; define an immutable timer snapshot payload (`durationSeconds`, `remainingSeconds`, `endsAtEpochMs`, `isRunning`, `theme`, `activityLabel`) so the display renders deterministically from versioned snapshots.
4. **Picker & Roster coupling:**
   - `ClassroomPresentationView` (`lines 58-108`) and `TeachSurface` (`lines 184-206`) read `StudentService` / `SeatingService` (`List<Student>`) directly.
   - **Required adaptation:** Run `ClassroomPickerAnimator` on the teacher's private presenter side and publish **only allowlisted display strings** (e.g. first name or table label, animation state) in `ClassroomDisplaySnapshot` — never `Student` objects, IDs, grades, attendance, or private notes.
5. **Optional Presenter Visual Preview (Feasible, WYSIWYG):**
   - Because `ClassroomDisplayStage(snapshot)` will be a pure stateless renderer with zero provider dependencies, the teacher's private presenter panel can optionally render the exact same widget inside a scaled `16:9` mini-preview (toggleable alongside a compact status/ack badge).

### Phase 1A Classroom Display POC Verification Results (`1f1b602` on `feat/classroom-display-phase1a-poc`)
- **Implemented (isolated local commit `1f1b602ff6e27a4c61ddc0f0bef8c2a200b544a7`, unpushed):**
  - `lib/models/classroom_display_snapshot.dart` (strictly allowlisted immutable snapshot + `(publisherEpoch, revision)` freshness + wire envelope v1 + `parseClassroomDisplaySessionId`)
  - `lib/services/classroom_display_transport.dart` + `_stub.dart` + `_web.dart` (transport-agnostic interface; `InMemoryClassroomDisplayTransport` + `WebBroadcastClassroomDisplayTransport` via `BroadcastChannel`)
  - `lib/services/classroom_display_controller.dart` (authoritative teacher `ClassroomDisplayPublisherController` with `stateRequest` full-snapshot reply, renderer `ack` + latency tracking, heartbeats, epoch rollover on teacher refresh; isolated `ClassroomDisplayReceiverController` with stale-drop, reconnect recovery, and heartbeat-timeout / `endSession` fail-closed blanking)
  - `lib/components/classroom_display_stage.dart` (pure stateless student-safe Timer/Picker/Standby renderer with zero `Provider` lookups, reused in both `DisplayOnlyApp` and optional 16:9 WYSIWYG presenter preview)
  - `lib/screens/classroom_display_screen.dart` (`DisplayOnlyApp` standalone root + `ClassroomDisplayPresenterPanel`)
  - `lib/main.dart` (web boot branch for `/display/:sessionId` **before** `FirebaseService.maybeInitialize()`, `AppProviders`, and `AppRouter`)
- **Verified (real evidence landed):**
  - **Static analysis (`flutter 3.38.0 analyze --no-pub`):** 0 issues across all 10 new/modified files.
  - **Flutter unit & widget sync + regression suite (`flutter 3.38.0 test --no-pub`):** **43/43 passed** across 8 test files:
    - `test/classroom_display_sync_test.dart` (6/6: path validation, late-join & refresh `stateRequest` recovery + ack + latency, stale drop + teacher browser refresh `publisherEpoch` rollover, heartbeat-timeout + `endSession` blanking, privacy allowlist check, `DisplayOnlyApp` zero-private-provider widget tree check for `AuthService`/`CommunicationService`/`StudentScoreService` + live Timer/Picker UI)
    - Existing regressions (37/37): `classroom_picker_animator_test.dart`, `classroom_surface_test.dart`, `native_presentation_timer_test.dart`, `communication_layout_test.dart`, `communication_service_test.dart`, `os_app_registry_test.dart`, `os_shell_surfaces_test.dart`.
  - **Real defect caught & fixed during testing:** First run (42/43) caught a real reconnect-after-timeout bug where a timed-out display dropped the teacher's recovery snapshot because the revision hadn't incremented since disconnect. Fixed `ClassroomDisplayReceiverController` to accept equal `(publisherEpoch, revision)` when recovering from `timedOut`/`connecting` while still dropping strictly older revisions and duplicates while `synced`.
  - **Real dual-tab Chrome `BroadcastChannel` wire-protocol test (`verify_dual_tab_broadcast.mjs`, 2 real headless Chrome tabs on `127.0.0.1`):** **6/6 passed** (`lateJoinRecovered`, `staleDropped`, `displayRefreshRecovered`, `teacherRefreshEpochAccepted`, `timeoutAutoBlanked`, `endSessionBlanked`), measured cross-tab ack latencies **`<1–6 ms`** (`[5, 6, 0, 0] ms` across 4 acks; `0 ms` indicates sub-millisecond latency below `Date.now()` 1 ms measurement resolution, not instantaneous).
- **Honest Limits & Outstanding Known Risks (Phase 1A preserved at `1f1b602`):**
  - **Outstanding browser security gap (known risk — confirmed in Chrome):** `sameOriginBrowserStorageStillAccessibleInDevTools: true`. Branching before `FirebaseService.maybeInitialize()` and `AppProviders` stops Flutter/Dart from hydrating private services or reading Auth/Firestore, **but does NOT erase same-origin `localStorage`/`IndexedDB` at the browser-origin level**. Furthermore, **separate browser profiles generally cannot communicate via `BroadcastChannel`**, so true credential isolation may require the future remote transport (`displaySessions/{sessionId}` with a short-lived display-only token) **even on a single computer**.
  - **Compiled Flutter Web dual-tab E2E (`/display/:sessionId`):** `flutter test --platform chrome` timed out at 120s during initial Flutter web SDK DDC compile; compiled `flutter build web` dual-tab E2E remains pending.

### Communication Centre Slice B2 Verification Results (`c247515` on `feat/comm-slice-b2-direct-messages`)
- **Implemented (isolated local commit `c247515135c9f86e80b16191e2f731331d796f1a`, unpushed; built atop Slice B1 `4a11476`; production `firestore.rules` untouched):**
  - `lib/models/direct_message_models.dart` (`StaffDirectoryMember`, `DirectMessageThread`, `DirectMessageItem`, `DirectThreadReadState`, deterministic `canonicalDirectThreadId`, `PendingDirectMessage`)
  - `lib/repositories/direct_message_repository.dart` (`FirestoreDirectMessageRepository` using deterministic `clientMessageId` document IDs for idempotent reconnect delivery + `InMemoryDirectMessageRepository`)
  - `lib/services/direct_message_service.dart` (school-scoped 1:1 messaging, immediate state clear on sign-out/account switch, unread counts, mark-read, outbox retry)
  - `lib/components/direct_messages_workspace.dart` (preserves approved A3 layout: scoped colleague picker, single `Private 1:1 · Staff only` badge beside title, `Send to <Colleague>` button, unread dots, Teach Mode redaction, unprovisioned fail-closed)
  - Wired into `lib/providers/app_providers.dart`, `lib/screens/communication_hub_screen.dart` (live `Messages` tab with unread badge alongside `School notices`), and `lib/nav.dart` (`?tab=messages&threadId=...`).
  - Isolated emulator rules & tests: `test/emulator/communication_b2/firebase.json`, `test/emulator/communication_b2/firestore.b2.rules`, `staging-tests/direct-messages-b2-emulator.test.mjs`, `test/direct_messages_slice_b2_test.dart`.
- **Verified (real evidence landed):**
  - **Real local Firebase Auth (`127.0.0.1:9099`) + Firestore (`127.0.0.1:8180`) emulator checks:** **9/9 passed**:
    1. Claire reads School A staff directory; Leo (unassigned) and Kai (School B) DENIED (`403`).
    2. Claire creates deterministic thread `dm__claire__mei` and sends message 1 (`client_msg_001`).
    3. Mei reads thread & message 1 (persistence verified), marks read, and replies with message 2.
    4. Duplicate prevention & immutability: re-creating `client_msg_001`, editing, or deleting is DENIED.
    5. Same-school 3rd teacher (Sam) DENIED from reading/posting in Claire↔Mei 1:1 thread or reading readStates.
    6. Unassigned (Leo) and wrong-school (Kai) DENIED from reading/creating threads in School A.
    7. Spoofing (`senderUid` mismatch, unprovisioned recipient, mutating `participantUids`) DENIED.
    8. **Mid-conversation membership revocation:** Setting `communicationAccess/{mei}.active = false` mid-conversation immediately blocked Mei at the Firestore backend (`403`) from reading the thread, reading messages, sending new messages, or updating readStates, while Claire retained access.
    9. Legacy `communicationChannels` remains DENIED (`403`).
  - **Static analysis (`flutter 3.38.0 analyze --no-pub`):** **0 issues** across all 8 Dart files.
  - **Flutter unit & widget tests (`flutter 3.38.0 test --no-pub`):** **16/16 passed** across `direct_messages_slice_b2_test.dart` (5/5: deterministic thread IDs, unread increment/clear, reconnect retry duplicate prevention, A3 guardrails, Teach Mode redaction, unprovisioned fail-closed, responsive Desktop `1440×900` / Tablet `1280×800` / Phone `390×844` zero-overflow & phone Back nav, plus `OSNotificationShade` unread 1:1 DM without body leak + Teach Mode sender redaction) + existing regressions (`school_notices_slice_b1_test.dart`, `communication_layout_test.dart`, `communication_service_test.dart`, `os_app_registry_test.dart`).
  - **Slice B1 Notices emulator regression on Slice B2 branch:** **10/10 passed** (`school-notices-emulator.test.mjs`).

### Communication Centre Slice C Verification Results (`46d8c02` on `feat/comm-slice-c-spaces-docs`)
- **Implemented (isolated local commit `46d8c02f38ed2b6fb08406f364db7dd35a9b2a80`, unpushed; built atop Slice B2 `bd9aaeb`; production `firestore.rules` untouched):**
  - `lib/models/staff_space_models.dart`, `lib/repositories/staff_space_repository.dart`, `lib/services/staff_space_service.dart`, `lib/components/staff_spaces_documents_workspace.dart` — scoped Department & Class staff spaces, single canonical staff documents shared identically across Department space, Class resources, and Documents tab, readable expanded PDF modal, on-demand `Details` modal (raw filename + `docId` + staff-only visibility), Teach Mode redaction, and `Spaces`/`Documents` tabs in `CommunicationHubScreen`.
  - Isolated emulator rules & tests: `test/emulator/communication_c/firebase.json`, `test/emulator/communication_c/firestore.c.rules`, `staging-tests/spaces-docs-c-emulator.test.mjs`, `test/staff_spaces_docs_slice_c_test.dart`.
- **Verified (real evidence landed):**
  - **Real local Firebase Auth + Firestore emulator checks (`spaces-docs-c-emulator.test.mjs`):** **6/6 passed** (Claire reads Science Dept space, Class 7B space, and canonical PDF; idempotent space message & duplicate `clientMessageId` denial; same-school Math-only teacher Sam DENIED `403` from Science spaces & PDF; unassigned Leo & wrong-school Kai DENIED `403`; mid-conversation revocation immediately blocks Claire `403`; legacy `communicationChannels` DENIED `403`).
  - **Static analysis (`flutter 3.38.0 analyze --no-pub`):** **0 issues** across all 8 Dart files.
  - **Flutter unit & widget tests (`flutter 3.38.0 test --no-pub`):** **18/18 passed** (caught & fixed a real `40px` horizontal composer button overflow on narrow widths during testing).
### Communication Centre Slice D, File-Level PDF Storage Rules & Compiled Web Demo (`c287c7a` on `feat/comm-slice-d-attendance-office`)
- **Implemented (isolated local commits `d8ea7f3` + `c287c7a`, unpushed; built atop Slice C `46d8c02`; production `firestore.rules` & `storage.rules` untouched):**
  - `lib/models/attendance_followup_models.dart`, `lib/repositories/attendance_followup_repository.dart`, `lib/services/attendance_followup_service.dart`, `lib/components/attendance_office_workspace.dart` — operational lesson attendance auto-visible to provisioned Office/Admin roles, strictly neutral `"Mark as handled"` status (never asserting parent contact), private teacher notes strictly under `/users/{uid}/privateAttendanceNotes/{recordKey}`, full Teach Mode redaction, role-aware `Office` tab in `CommunicationHubScreen`.
  - `test/emulator/communication_d/firebase.json`, `firestore.d.rules`, `storage.d.rules`, `staging-tests/slice-d-attendance-and-storage-pdf-emulator.test.mjs` — **file-level PDF Storage rules** using `firestore.get(...)` to verify active school membership & `audienceIds` on actual PDF file downloads.
  - `lib/communication_demo_main.dart` — single coherent **compiled Flutter 3.38.0 Web interactive demo** (`build/web-comm-demo`) uniting Slices B1 (Notices), B2 (1:1 Messages), C (Spaces & Canonical PDFs), and D (Office View) with persona switcher (Claire / Mei / Grace Office), live Mei revocation toggle, and Teach Mode toggle.
- **Verified (real evidence landed):**
  - **Real local Firebase Auth (`9099`) + Firestore (`8180`) + Storage (`9199`) emulator checks (`slice-d-attendance-and-storage-pdf-emulator.test.mjs`):** **5/5 PASSED** (Claire logs 7B attendance + private note; Grace Office sees record & marks handled neutrally while DENIED `403` on Claire's private note; Sam/Leo/Kai DENIED `403`; **Claire downloads actual `%PDF-1.4` bytes `200` from Storage Emulator while Sam/Leo/Kai are DENIED `403`**; **revoking Claire immediately blocks actual PDF byte downloads `403`**).
  - **Display privacy (Dave's check #1):** `DisplayOnlyApp` (`1f1b602`) never imports or mounts `OSNotificationShade`, `DirectMessageService`, `SchoolNoticeService`, or `AuthService`, so private notifications cannot appear on `/display/:sessionId`.
  - **Flutter `3.38.0` static analysis & tests:** **0 analyze issues**; **20/20 tests passed** across Slice D, C, B2, B1, and Communication regressions.
  - **Compiled Flutter `3.38.0` Web Bundle (`build/web-comm-demo`) in real headless Chrome (`verify_compiled_web_comm_demo.mjs`):** **0 runtime errors**; verified Desktop (`1440×900`), Surface (`1280×800`), and Mobile (`390×844`) — all tabs, Mei 1:1 thread, and `Private 1:1` guardrail confirmed; screenshots saved in session scratch dir (`comm-web-desktop-1440x900.png`, `comm-web-surface-1280x800.png`, `comm-web-mobile-390x844.png`).
- **Transparent Tradeoffs & Pending Approval:**
  - `build/web-comm-demo` runs on isolated in-memory repositories for safe zero-Firebase interactive owner inspection, while real backend security (Auth + Firestore + Storage PDF bytes + mid-conversation revocation) is proven against local Firebase emulators.
  - No merges, no deployments, and no live Firebase rule changes. Ready for Dave & Stuart inspection/reproduction before any merge or production rule consolidation.

## Reconciled Roadmap & Parallel Tracks

- **Track 1 (Primary — Active):** Continue **Communication Centre** without derailment:
  - Slice B1 (`SchoolNotices` local emulator proof complete @ `4a11476`) → Slice B2 (Provisioned 1:1 Colleague Messaging) → Slice C (Department/Class Spaces + Shared PDFs) → Slice D (Restricted Attendance Follow-Up & Office View).
- **Track 2 (Independent — Parallelizable after Phase 0 toolchain pin):**
  - **Phase 0:** Pin local Flutter `3.38.7` (matches CI).
  - **Smallest Meaningful POC (Phase 1A):** Build `ClassroomDisplaySnapshot` + `ClassroomDisplayTransport` (`BroadcastChannel` implementation) + isolated `/display/:classId` shell (zero private providers mounted) driving a live Timer + Student First-Name Picker from a private presenter panel with live mini-preview — proving the security boundary and dual-screen sync before unifying full Whiteboard/PDF tools.
  - **Phase 1B:** Unify `TeachSurface` + `ClassroomPresentationView` onto the proven `ClassroomDisplay` shell; add remote pairing transport (`displaySessions`) for iPad → classroom PC.
  - **Phase 2:** Seating visual modernisation + controlled personalisation with automatic WCAG contrast protection in `TeacherAppearanceController`.
  - **Phase 3:** Lesson Attendance overlay on seating view with automatic authorised-admin visibility (converging cleanly with Communication Slice D Office View) and strictly isolated private teacher notes.

## Implementation verification evidence (`e952e723e8c092d046bc9e6fd4070b6ace739a17`)

- **Timetable inline validation ([#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195)):** `flutter analyze` passed (0 issues, 23.2s); **61/61** focused Flutter/Dart tests passed across 10 files; Functions lint/build/unit tests **5/5** passed.
- **Local Slice B1 (`4a11476` on `feat/comm-slice-b1-notices`):** 10/10 real local Auth+Firestore emulator checks passed (Grace publisher, Claire recipient + refresh persistence + v2 correction, Leo unassigned denial, Claire non-publisher denial, outsider denial, legacy channel containment); 7/7 Flutter unit/widget tests passed; `flutter analyze` 0 issues.

## Blockers and unresolved pilot criteria

1. **Local Flutter SDK alignment (Resolved for `3.38.0`):** `C:\src\flutter-3.38.0` matches 55+ CI workflows and passed 9/9 focused tests including `communication_layout_test.dart`; note 2 CI workflows use `3.38.7` and 2 use `3.38.10`.
2. **Approval before Phase 1A POC or Slice B2:** Awaiting owner & Dave review of the Classroom Display contract sanity check above before writing Phase 1A code (or confirming whether to run Phase 1A in parallel with Communication Slice B2).
3. **Cloud participation rules & pilot gate ([#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196)):** Remain open on their own tracks; production `firestore.rules` remains untouched.

## Updating this handover

Read this file before starting. Verify the implementation branch and full SHA, then use the linked issue or PR for task context. Update this file with the new implementation SHA, changed behavior, test evidence, deployment status, blockers, and one next task. Keep the handover on `docs/shared-handover` so its updates do not move the implementation checkpoint. Keep student data and credentials out of GitHub.
