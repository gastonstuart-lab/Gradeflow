# Proposal: Cloud Classroom Participation Firestore Read & Period Bootstrap

- **Status:** Plan-only proposal (Red risk — requires explicit owner approval before changing `firestore.rules`, `firestore.staging.rules`, Cloud Functions deployment, or enabling `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION`).
- **Baseline:** `commercial-basic/teacher-journey-parity` (post-`2049287eccad161495648cb34f52c172f5f70efb`).
- **Feature flag:** `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` remains `false` (disabled). No live Firebase settings, production rules, or Hosting artifacts are modified by this proposal.

## 1. Problem Verified in Local Emulators

The opt-in cloud participation flow separates writes and reads:

1. **Writes:** `_CloudFunctionParticipationRecorder.record` (`lib/services/emulator_classroom_participation.dart`) invokes the authenticated callable `recordClassroomParticipation` (`functions/src/classroom_participation.ts`), which verifies `request.auth.uid`, class ownership under `users/{uid}/classes/{classId}`, active period invariants, and idempotency receipts via Admin SDK.
2. **Reads & bootstrap:**
   - `ClassroomSurface._openSavedParticipation` (`lib/os/surfaces/classroom_surface.dart`) calls `repository.load(classId)` against `gradingPeriodBooks/{uid}/classes/{classId}` and, when missing, attempts a client-side `GradingPeriodService(repository).create(...)`.
   - `_CloudFunctionParticipationRecorder.record` immediately calls `store.load()` to confirm readback from `gradingPeriodBooks/{uid}/classes/{classId}` and `periods/{periodId}`.
   - `GradebookParticipationDialog` (`lib/screens/native_gradebook_screen.dart`) reads `gradingPeriodBooks/{uid}/classes/{classId}` and its active period document.

Checked-in `firestore.rules` (and `firestore.staging.rules`) default-deny `gradingPeriodBooks/**`. Local emulator verification confirmed that even when `recordClassroomParticipation` succeeds via Admin SDK, authenticated teacher client initial load, client bootstrap, and post-write readback all fail with `HTTP 403 PERMISSION_DENIED`.

## 2. Recommended Option (Option A): Owner Read-Only Rules + Server-Side Period Bootstrap

Keep all writes to `gradingPeriodBooks/**` server-only (Cloud Functions Admin SDK) and grant clients minimal owner-scoped read access only for the documents the UI actually reads.

### 2.1 Minimal Firestore Rules Addition (Proposed — Not Yet Applied)

```firestore
    // Owner-scoped read-only access for cloud classroom participation readback.
    // All mutations to gradingPeriodBooks, periods, operations, rollovers, and
    // participationReceipts remain server-only via authenticated Cloud Functions.
    match /gradingPeriodBooks/{uid}/classes/{classId} {
      allow get: if request.auth != null && request.auth.uid == uid;
      allow list, write: if false;

      match /periods/{periodId} {
        allow get: if request.auth != null && request.auth.uid == uid;
        allow list, write: if false;
      }
    }
```

Why `allow get` only (no `list`, no `write`):
- `FirestoreGradingPeriodRepository.load(classId)` (`lib/repositories/firestore_grading_period_repository.dart`) fetches exact document paths (`gradingPeriodBooks/{uid}/classes/{classId}` and `periods/{periodId}` using `periodIds` from the control doc) inside a transaction — it never runs collection queries (`list`).
- Keeping `allow write: if false` on `gradingPeriodBooks/**` ensures no client can forge `participationReceipts`, mutate `operations`, tamper with `datasetJson` scores/history, alter `revision`, or seal/delete periods.
- Existing `users/{userId}/{document=**}` isolation and `/schools/{schoolKey}/communicationChannels/{document=**}` containment (`allow read, write: if false`) stay untouched.

### 2.2 Server-Side Period Bootstrap Callable (Proposed — Not Yet Implemented)

Instead of allowing client-side `create` on `gradingPeriodBooks`, add one bounded authenticated callable (e.g., `ensureClassroomParticipationPeriod` in `functions/src/classroom_participation.ts`):

- Verifies `request.auth` (`owner = request.auth.uid`) and validates `classId`.
- Runs a single Firestore transaction reading `users/{owner}/classes/{classId}`, `users/{owner}/classes/{classId}/students` (or bounded roster query before transaction + ownership re-check inside transaction), and `gradingPeriodBooks/{owner}/classes/{classId}`.
- Rejects missing, non-owned, or archived classes (`permission-denied`).
- If the book already exists, returns its `activePeriodId` and `revision` idempotently without modifying data.
- If absent, creates revision `0` (`gradingPeriodBooks/{owner}/classes/{classId}`, `periods/{periodId}` with native `gradeflow-native-v2` template and 6 reserved participation items, and `operations/0`) atomically, enforcing the 600 KB document ceiling.
- Client update (`lib/os/surfaces/classroom_surface.dart`): in cloud mode, call `ensureClassroomParticipationPeriod` instead of client-side `GradingPeriodService(repository).create(...)`, and update the setup confirmation copy at line 99 (currently says `"fictional classroom"`).

## 3. Alternative Considered (Option B — Not Recommended for Production)

Porting `test/emulator/firestore.rules` (which grants client `create` and `update` on `gradingPeriodBooks`, `periods`, and `operations`) to production `firestore.rules`.

- **Why rejected:** Client-writable rules add ~75 lines of complex cross-document `getAfter`/`existsAfter` rules that still cannot validate `datasetJson` internals, prevent tampering with non-participation grades, or protect against malformed participation ledgers. Option A keeps production rules to 10 lines, read-only for the owner, and centralizes all mutation invariants in tested TypeScript Cloud Functions.

## 4. Required Verification & Rollback Gates Before Approval

Before requesting owner approval to deploy rules or Functions or flip `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true`:

1. **Rules emulator tests (synthetic):** Verify Teacher A `get` allowed on own book + period; Teacher A `list`/`create`/`update`/`delete` denied on book, period, operations, rollovers, and `participationReceipts`; Teacher B and unauthenticated `get`/`list`/`write` denied on all `gradingPeriodBooks/**` and `users/{uidA}/**`; `/schools/.../communicationChannels/**` remains denied.
2. **Functions + Dart readback emulator tests (synthetic):** Verify `ensureClassroomParticipationPeriod` (idempotent repeat, archived/cross-teacher denial) followed by `recordClassroomParticipation` (`start`, `deduct`, `correct`, `undo`, replay, stale revision) and real Dart `FirestoreGradingPeriodRepository.cloud` / `ParticipationPeriodCodec.decode` readback across all three Base64URL padding lengths (`mod 3` = `0`, `1`, `2`).
3. **Optional emulator app hook:** Add a strictly guarded `PlannerV2EmulatorSafety`-only `useFunctionsEmulator('127.0.0.1', 5001)` path if full Flutter web Playwright testing of `_CloudFunctionParticipationRecorder` is needed locally before staging.
4. **Staging rehearsal:** Validate on an isolated staging project with fictional teachers and zero live school data.
5. **Rollback:** Rebuild/redeploy Hosting with `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=false` (or restore the recorded previous Hosting release via the protected workflow). Existing `gradingPeriodBooks` documents and receipts remain intact and separate from regular `/users/{uid}/classes/...` gradebook data.
