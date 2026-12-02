# GradeFlow / InstructOS handover

Shared checkpoint for ChatGPT, Work, Codex and Antigravity. Sessions with access to the private repo can read this file. Sessions with write access can update it after a verified checkpoint.

## Checkpoint — 2 December 2026 (Taiwan)

- Implementation branch: `commercial-basic/teacher-journey-parity`
- Implementation commit: `edd9ba343dcbae1d19d28d3b00f34bc2551dbd6e` (pushed and clean; follows `2049287eccad161495648cb34f52c172f5f70efb`)
- Integrated classroom baseline: [PR #190](https://github.com/gastonstuart-lab/Gradeflow/pull/190), commit `a5f927f`
- Deployment status: No merge, no deploy, and no live Firebase Auth, Firestore rules, Functions, or Hosting changes. `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` remains `false` (disabled); checked-in `firestore.rules` and `firestore.staging.rules` are unchanged.
- Teacher pilot: [#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196). Timetable validation: [#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195). Handover automation discovery: [#197](https://github.com/gastonstuart-lab/Gradeflow/issues/197).

## Changed behavior (`edd9ba343dcbae1d19d28d3b00f34bc2551dbd6e`)

- Fixed `scopeKey` in `functions/src/classroom_participation.ts` to emit RFC 4648 §5 Base64URL with `=` padding (matching Dart's `base64Url.encode` in `ParticipationLedgerCodec.keyFor`) and exported `scopeKey` and `StoredScope` for testing.
- Added checked-in Node test script (`npm --prefix functions test`, zero new dependencies) in `functions/package.json` and `functions/test/classroom_participation.test.mjs` covering `scopeKey` padding across `mod 3 = 0, 1, 2`, canonical `digest`, `computeStudentScore`, `start`/`deduct`/`correct`/`undo`, >6 assessment overflow, and invariant guards.
- Added Dart readback regression tests in `test/cloud_participation_readback_test.dart` covering all three Base64URL padding cases (`mod 3 = 0, 1, 2`), fail-closed rejection of unpadded keys, and live round-trip decoding of compiled `functions/lib/classroom_participation.js` output through `GradebookDataset.fromJson` and `ParticipationPeriodCodec.decode`.
- Drafted the owner-reviewable Firestore read & period-bootstrap proposal in `docs/releases/cloud-participation-firestore-rules-proposal.md` (recommending minimal owner `allow get` rules with `allow list, write: if false` on `gradingPeriodBooks/**` plus a server-side `ensureClassroomParticipationPeriod` bootstrap callable).

## Verification evidence (`edd9ba343dcbae1d19d28d3b00f34bc2551dbd6e`)

- **Cloud Functions lint, build, and unit tests — PASS (5/5):** `npm --prefix functions run lint` (`tsc --noEmit`) and `npm --prefix functions test` (`tsc` + `node --test test/classroom_participation.test.mjs`) passed with 0 errors (host Node `v24.16.0`; package targets Node `20`).
- **Flutter analysis — PASS:** `flutter analyze` passed with 0 issues (`No issues found!`, 19.2s).
- **Focused Dart / Flutter tests — PASS (153/153):** 25 focused test files passed, including the 3 new cross-language readback tests in `test/cloud_participation_readback_test.dart` (verifying `mod 3 = 0, 1, 2` plus live compiled Node-to-Dart decode) and all 150 previously verified auth, timetable, participation, grading-period, gradebook, classroom, safety, and communication tests.
- **Local Firebase Emulator checks (Auth + Firestore + Functions, synthetic `demo-gradeflow-v2-staging`) — PASS:**
  - `recordClassroomParticipation` commits `start`, exact idempotent retry (`replayed: true`), `deduct`, `correct`, `undo`, and all three scope padding lengths (`mod 3 = 0, 1, 2`, `rev 0 -> 8`); rejects unauthenticated (`401`), cross-teacher (`403`), `at < startsAt` (`400`), outside-roster student (`400`), mutated replay (`409`), stale `expectedRevision` (`409`), and archived class (`403`).
  - **Dart readback decode of live emulator output (all 3 padding cases) — PASS:** `GradingPeriod.fromJson` + `ParticipationPeriodCodec.decode` cleanly decoded all 3 lessons (`mod 3 = 0, 1, 2`, `revision=8`) written by the live Functions emulator with exact projected scores.
  - **Teacher data isolation — PASS:** Under both checked-in `firestore.rules` and composed emulator rules (`firestore.staging.rules` + `test/emulator/firestore.rules`), Teacher A accesses own `/users/{uid}` class/timetable (`200`); Teacher B and unauthenticated callers are denied (`403`) on `/users/{uidA}` and `/gradingPeriodBooks/{uidA}`; `/schools/.../communicationChannels/...` stays closed (`403`); direct client writes to `participationReceipts` are denied (`403`).
  - **Checked-in `firestore.rules` posture confirmed:** `gradingPeriodBooks/**` remains default-denied (`403`) for clients as intended while cloud participation stays disabled; under composed emulator rules, owner client readback returns `200 OK`.
- **Prior desktop Playwright E2E (from `2049287`, retained):** Passing local-emulator journey covering email signup, class/roster setup, timetable sync and fresh-browser hydration, grade persistence, and XLSX download.

## Blockers and unresolved pilot criteria

1. **Cloud participation rules & bootstrap (Red / owner approval required):** Review and approve `docs/releases/cloud-participation-firestore-rules-proposal.md` before changing `firestore.rules`, adding `ensureClassroomParticipationPeriod`, replacing `"fictional classroom"` copy in `lib/os/surfaces/classroom_surface.dart:99`, or enabling `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION`.
2. **Timetable validation ([#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195)):** Inline highlight/correction UI for invalid or overlapping lesson times remains open.
3. **Private teacher pilot gate ([#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196)):** Two-teacher end-to-end journey, legacy/synthetic route audit, failed-save/retry UX, and owner-approved onboarding/Auth policy remain open.
4. **Messages:** Firestore containment is verified closed; Messages UI and reviewed school/channel rules remain open.

## Next action

Obtain owner review of `docs/releases/cloud-participation-firestore-rules-proposal.md` (Option A: owner `allow get` / no client writes on `gradingPeriodBooks` + server-side period bootstrap). In parallel, on `commercial-basic/teacher-journey-parity`, implement the non-Red timetable inline time-validation correction flow in [#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195) using fictional XLSX fixtures while preserving the approved Home, Planner, Classroom, and Teaching Studio designs and keeping cloud participation disabled until rules and Functions changes are approved.

## Updating this handover

Read this file before starting. Verify the implementation branch and full SHA, then use the linked issue or PR for task context. Update this file with the new implementation SHA, changed behavior, test evidence, deployment status, blockers, and one next task. Keep the handover on `docs/shared-handover` so its updates do not move the implementation checkpoint. Keep student data and credentials out of GitHub.
