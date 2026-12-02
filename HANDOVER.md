# GradeFlow / InstructOS handover

Shared checkpoint for ChatGPT, Work, Codex and Antigravity. Sessions with access to the private repo can read this file. Sessions with write access can update it after a verified checkpoint.

## Checkpoint — 2 December 2026 (Taiwan)

- Implementation branch: `commercial-basic/teacher-journey-parity`
- Implementation commit: `2049287eccad161495648cb34f52c172f5f70efb` (verified intact and clean; no implementation code changed)
- Integrated classroom baseline: [PR #190](https://github.com/gastonstuart-lab/Gradeflow/pull/190), commit `a5f927f`
- Deployment status: No merge, no deploy, and no live Firebase Auth, Firestore rules, Functions, or Hosting changes. Production remains untouched.
- Teacher pilot: [#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196). Timetable validation: [#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195). Handover automation discovery: [#197](https://github.com/gastonstuart-lab/Gradeflow/issues/197).

## Verification evidence (`2049287eccad161495648cb34f52c172f5f70efb`)

- **Prior desktop Playwright E2E (retained):** One passing Playwright journey against local Firebase emulators covering email signup, class and roster setup, timetable sync and fresh-browser hydration, grade persistence, and XLSX download. Messages changes were limited to Firestore containment; the Messages UI upgrade remains open.
- **Flutter analysis — PASS:** `flutter analyze` passed with 0 issues (`No issues found!`).
- **Focused Dart / Flutter tests — PASS (150/150):** 24 focused test files passed (`auth_fallback_safety`, `login_screen`, `user_timetable_cloud_store`, `home_weekly_timetable_service`, `timetable_import_dialog`, `timetable_reliability`, `lesson_participation_ledger`, `participation_grade_projection`, `participation_ledger_repository`, `participation_period_transaction`, `participation_teacher_panel`, `grading_period_participation_store`, `grading_period`, `native_period_grade_policy`, `native_period_review`, `period_gradebook_workspace`, `gradebook_export_projection`, `gradebook_workspace`, `classroom_surface`, `planner_v2_emulator_safety`, `planner_v2_staging_safety`, `planner_v2_firebase_config`, `communication_service`, `communication_layout`).
- **Cloud Functions build & tests — BUILD/LINT PASS; NO CHECKED-IN SUITE; 1 PARITY FAILURE:**
  - `npm --prefix functions ci` (host Node `v24.16.0`; package engines targets Node `20`), `npm --prefix functions run lint` (`tsc --noEmit`), and `npm --prefix functions run build` (`tsc`) all passed with 0 errors.
  - `functions/package.json` currently has no `test` script and no checked-in test files.
  - Synthetic unit checks against compiled `functions/lib/classroom_participation.js`: **5 PASS** (canonical `digest`, `computeStudentScore`, `start` -> `deduct` -> `correct` -> `undo` + double-undo rejection, >6 reserved assessment overflow to `participation:<lessonId>`, duplicate-start and outside-roster student rejection); **1 FAIL** (`scopeKey` Base64URL padding mismatch against Dart on 2 of 3 scope byte lengths).
- **Local Firebase Emulator checks (Auth + Firestore + Functions, synthetic `demo-gradeflow-v2-staging`):**
  - **`recordClassroomParticipation` Cloud Function — PASS:** Rejects unauthenticated caller (`401 UNAUTHENTICATED`), cross-teacher Teacher B -> Teacher A class (`403 PERMISSION_DENIED`), invalid timestamp `at < startsAt` (`400 INVALID_ARGUMENT`), student outside roster (`400 INVALID_ARGUMENT`), mutated operation replay (`409 ABORTED`), stale `expectedRevision` (`409 ABORTED`), and archived class (`403 PERMISSION_DENIED`). Atomically commits `start` (`0 -> 1`), exact idempotent retry (`replayed: true`, matching receipt), `deduct` (`1 -> 2`, score `100 -> 90`), `correct` (`2 -> 3`, score `85`), `undo` (`3 -> 4`, score `90`), and a second lesson `start` (`4 -> 5`).
  - **Teacher data isolation — PASS:** Under both checked-in `firestore.rules` and composed emulator rules (`firestore.staging.rules` + `test/emulator/firestore.rules`), Teacher A reads/writes own `/users/{uid}/classes/...` and `/users/{uid}/teacherTimetableSync/current` (`200`); Teacher B and unauthenticated callers are denied (`403`) on Teacher A's `/users/{uid}` and `/gradingPeriodBooks/{uid}`; `/schools/.../communicationChannels/...` stays denied (`403` read and write); direct client writes to `participationReceipts` are denied (`403`).
  - **Client readback & bootstrap — BLOCKED BY RULES + FAILED ON DART DECODE:**
    - **BLOCKED (checked-in rules):** Checked-in `firestore.rules` (and `firestore.staging.rules`) default-deny `gradingPeriodBooks/{uid}/classes/{cid}`. Authenticated Teacher A client initial read (`ClassroomSurface._openSavedParticipation`) and post-call readback (`_CloudFunctionParticipationRecorder.record` -> `store.load()`) both fail with HTTP `403 PERMISSION_DENIED` even after `recordClassroomParticipation` succeeds via Admin SDK. Under composed emulator rules (`firestore.staging.rules` + `test/emulator/firestore.rules`), Teacher A client readback returns `200 OK` while isolation remains enforced.
    - **FAILED (Dart readback decode):** Decoding the exact Firestore period document written by the live `recordClassroomParticipation` emulator through `GradingPeriod.fromJson` / `ParticipationPeriodCodec.decode`:
      - Scope UTF-8 JSON length `% 3 == 0` (`lesson-x`): **PASS** (`revision=4`, `s-1=90`, `s-2=100`).
      - Scope UTF-8 JSON length `% 3 != 0` (`lesson-xx`, `mod 3 == 1`): **FAIL** with `FormatException: Unknown participation lesson binding` at `lib/services/participation_period_codec.dart:55`. Cause: `functions/src/classroom_participation.ts:176` uses `Buffer.from(...).toString("base64url")` (omits `=` padding), while Dart `ParticipationLedgerCodec.keyFor` (`lib/services/participation_ledger_repository.dart:25`) uses `base64Url.encode(...)` (emits `=` padding on ~2/3 of scopes).

## Blockers and unresolved pilot criteria

1. **Cloud participation readback bug (code):** `functions/src/classroom_participation.ts:176` must match Dart `ParticipationLedgerCodec.keyFor` Base64URL padding, and `functions/` needs checked-in unit + cross-language Dart decode tests.
2. **Cloud participation rules & bootstrap (owner approval required):** Checked-in `firestore.rules` denies client reads and period-book creation under `gradingPeriodBooks/{uid}/classes/{cid}`. Keep `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` disabled until owner-reviewed Firestore rules (and/or server-side period bootstrap) are approved. Also replace `"fictional classroom"` copy in `lib/os/surfaces/classroom_surface.dart:99`, and note `EmulatorClassroomParticipation.cloudEnabled` has no `useFunctionsEmulator` hook for full-app emulator runs.
3. **Timetable validation ([#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195)):** Inline highlight/correction UI for invalid or overlapping lesson times remains open.
4. **Private teacher pilot gate ([#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196)):** Two-teacher end-to-end journey, legacy/synthetic route audit, failed-save/retry UX, and owner-approved onboarding/Auth policy remain open.
5. **Messages:** Firestore containment is verified closed; Messages UI and reviewed school/channel rules remain open.

## Next action

On `commercial-basic/teacher-journey-parity`, fix the Base64URL padding mismatch in `functions/src/classroom_participation.ts` (`scopeKey` matching Dart `base64Url.encode` padding), add a checked-in `functions` test script covering `classroom_participation` plus cross-language Dart readback parity across `mod 3` lengths `0`, `1`, and `2`, and draft a minimal owner-reviewable proposal for `gradingPeriodBooks` read/bootstrap rules before requesting approval for any Auth, Firestore rules, Functions, or Hosting deployment. Preserve the approved Home, Planner, Classroom, and Teaching Studio designs.

## Updating this handover

Read this file before starting. Verify the implementation branch and full SHA, then use the linked issue or PR for task context. Update this file with the new implementation SHA, changed behavior, test evidence, deployment status, blockers, and one next task. Keep the handover on `docs/shared-handover` so its updates do not move the implementation checkpoint. Keep student data and credentials out of GitHub.
