# Grading Periods, Score Vault & Cloud Participation — Step 2 Evidence & Red-Risk Approval Packet

- **Candidate Branch:** `release/instructos-live-candidate-20261203`
- **Risk Classification:** Red (Firestore Rules + Cloud Functions + Production Flag Activation)
- **Production Status:** `firestore.rules` untouched; `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` remains `false`; zero live student/teacher data modified.

## 1. Implemented Changes (Verified Against Local Emulators & Unit Tests)

1. **Trusted Server Endpoints ([functions/src/grading_periods.ts](../../functions/src/grading_periods.ts), exported in [functions/src/index.ts](../../functions/src/index.ts)):**
   - `ensureClassroomParticipationPeriod`: authenticates `request.auth.uid`, verifies owned non-archived class under `/users/{uid}/classes/{classId}`, adopts existing `/users/{uid}/classes/{classId}` records (`students`, `categories`, `gradeItems`, `scores`, `exams`, `courseworkWeightPercent`) read-only into `gradingPeriodBooks/{uid}/classes/{classId}/periods/period-initial` without altering legacy documents, or seeds 20 defaults (`2 quizzes + 6 classwork + 6 homework + 6 participation`) for fresh empty classes. Idempotent on repeat calls.
   - `rolloverGradingPeriod`: verifies `expectedRevision`, `sourcePeriodId`, and `rollovers/{digest(operationId)}` idempotency receipt; computes and seals `resultsJson` server-side matching exact `gradeflow-legacy-v1` / `gradeflow-native-v2` policy; creates a fresh editable active period with 20 default assessments (`0` marks/exams) preserving roster, saved weights, and coursework split.
   - `updateActiveGradingPeriod`: verifies ownership, `expectedRevision`, active non-sealed status, and preserves server-owned `participationJson` and `schemaVersion` so clients cannot drop or forge private participation ledgers.
2. **Minimal Owner-Only Read Rules ([firestore.staging.rules](../../firestore.staging.rules#L105-L115)):**
   - Added `allow get` only on `/gradingPeriodBooks/{uid}/classes/{classId}` and `/periods/{periodId}` for `request.auth.uid == uid`; `allow list, write: if false` on all `gradingPeriodBooks/**` paths (including `operations`, `rollovers`, and `participationReceipts`).
3. **Real App Wiring:**
   - [lib/repositories/firestore_grading_period_repository.dart](../../lib/repositories/firestore_grading_period_repository.dart): `.cloud(...)` invokes `ensureClassroomParticipationPeriod`, `rolloverGradingPeriod`, and `updateActiveGradingPeriod` via authenticated `FirebaseFunctions`.
   - [lib/screens/native_gradebook_screen.dart](../../lib/screens/native_gradebook_screen.dart): adds authenticated `Grading periods` (`gradebook-periods-btn`) opening `PeriodGradebookWorkspace` with real `AuthService`, historical Excel download, `New grading period`, active editing, and `Saved participation`. Preserves `Grading periods demo` in `syntheticOnly` mode.
   - [lib/os/surfaces/classroom_surface.dart](../../lib/os/surfaces/classroom_surface.dart): uses `repository.ensurePeriod(classId)` in cloud mode and guides teachers to start a native period in Gradebook if an adopted legacy period precedes `gradeflow-native-v2`.

## 2. Weighting Compatibility & Data Safety Guarantees

- **No retroactive backfill:** Existing marks under `/users/{uid}/classes/{classId}` are adopted read-only into `Current period` and never overwritten or deleted. Class deletion (`FirestoreRepository.deleteClass`) does not touch `gradingPeriodBooks/**`.
- **Participation weighting:** Each started lesson binds to one of the 6 reserved `Participation` assessments (`maxScore: 100`, `100` start, `-10` per recorded behavior, clamped `[0, 100]`, or lesson 7+ overflow `participation:{lessonId}`) inside the active native period. Unused reserved slots are excluded by `NativePeriodGradePolicy` so future lessons do not skew averages.
- **Old-client fence:** `schemaVersion: 2` rejects legacy decoders lacking `participationJson`; `allow write: if false` prevents unvalidated client writes to `gradingPeriodBooks/**`.

## 3. Verification Evidence

- **Functions lint/build/tests:** `npm.cmd --prefix functions run lint` (`tsc --noEmit`) clean; `npm.cmd --prefix functions test` **13/13 PASS** (including 3 new tests in [functions/test/grading_periods.test.mjs](../../functions/test/grading_periods.test.mjs) covering 2/6/6/6 defaults, `gradeflow-native-v2` blank/unused-slot parity, and `gradeflow-legacy-v1` missing-vs-null parity).
- **Dart analysis:** `dart analyze` across all 6 modified Dart files — **0 issues**.
- **Flutter unit & widget tests:** **89/89 PASS** (`test/grading_period_test.dart` .. `test/gradebook_workspace_test.dart` 86/86 + `test/period_gradebook_workspace_test.dart` 3/3 including `ensureInitial` and `onClose`).
- **Firebase Auth + Firestore Rules + Cloud Functions Emulator:** `staging-tests/grading-periods-participation-emulator.test.mjs` **7/7 groups PASS** ([emulator-verification.txt](evidence/grading-periods-20261203/emulator-verification.txt)): unauthenticated/cross-teacher denial, legacy verbatim adoption + idempotency, owner `get`-only / `list,write: false` rules, server rollover + replay + stale CAS, active edits vs sealed immutability, `recordClassroomParticipation` start/deduct/undo + server ledger preservation, and archive survival across class deletion.

## 4. Exact Production Activation Gates (Owner Approval Required)

1. Approve isolated staging project verification of `firestore.staging.rules` + Cloud Functions (`ensureClassroomParticipationPeriod`, `rolloverGradingPeriod`, `updateActiveGradingPeriod`, `recordClassroomParticipation`) and confirm backup/restore procedure for `/users/{uid}/classes/**` and `/gradingPeriodBooks/{uid}/**`.
2. Explicitly approve copying the 8-line read-only `gradingPeriodBooks` rule into production `firestore.rules` and deploying the four grading/participation functions to `gradeflow-20260113`.
3. Separately approve flipping `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true` in the Hosting build once staging & backup/restore checks are signed off. Rollback disables the flag or restores the prior Hosting artifact while preserving `gradingPeriodBooks/**` archives and receipts intact.
