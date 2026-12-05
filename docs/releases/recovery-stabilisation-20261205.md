# GradeFlow recovery verification · 5 December 2026

## Scope and recovered baseline

Continue the December 4 evening checkpoint using the existing audit, [shared handover](https://github.com/gastonstuart-lab/Gradeflow/blob/docs/shared-handover/HANDOVER.md) blob `537120c6eab95321aced981ac9098c234a61902e` and [Release Readiness Tracker](https://chatgpt.com/space/page_4dd81127fdfc8191b3cd2ce9b3448bb3). The scoped change repairs participation recovery verification. App code, approved UI, data contracts, rules, dependencies and publication workflows are unchanged.

## Current main and deployment checks

- Main: `7b24707184bb3a7f8ccb2bbdfe03bc4e25fc09b2`, tree `9811d7ef0e2302a2fb5af9f77a7d4cb9eb2035b8`, merged #206. Work starts from this baseline, not #190 or another historic candidate.
- Live manifest: same SHA/tree, Flutter `3.38.9`, run `47284672886`, `liveClassroomV2=true`, both cloud grading and participation flags true. Downloaded `main.dart.js` SHA-256 matches manifest: `5445ec29ed44a398f8bc92c9e76513d5eebb23edf3908ed525ce3373a8b0cc02`.
- GitHub [publication run](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/47284672886) confirms protected Hosting deployment and public byte checks passed. The preceding Stage 2A publication is historical, not current live state.
- Public rollback channel `before-stage2a-47284672886` still returns `172bf1d08ef835f2f7fd569b6910df37c04ae841`, run `47280801319`, Classroom V2/grading true and participation false. Handover reports expiry December 11; channel availability and manifest were freshly checked, expiry metadata was not re-read.
- Read-only `firebase functions:list`: `ensureClassroomParticipationPeriod`, `rolloverGradingPeriod`, `updateActiveGradingPeriod`, `recordClassroomParticipation`, `getAuthorizedStaffDocumentPdf` are deployed in `us-central1` on Node22. `askInstructOS` remains Node20. This verifies deployment metadata, not execution of live calls.
- Active Firestore ruleset `24c003bf-fddd-4e0b-855e-469f1a11163a` (353 lines) equals `firestore.staging.rules` after newline normalization. Active Storage ruleset `8288ad45-f3a1-48a6-8bd1-bc3f9568fd7a` (30 lines) equals `storage.staging.rules`. Root `firestore.rules` remains the older narrow ruleset; no root `storage.rules` exists. Do not blindly deploy the default config. Align canonical production sources only in a separately reviewed change; no live rules write is needed to repeat this read-only comparison.

## Live teacher workflow checks

Fresh browser reached the live sign-in screen. A service-worker preparation timeout was logged during slow initial startup, followed by successful rendering; no persistent startup failure was reproduced. The session has no authenticated teacher account, so classroom, gradebook, planner, account settings and Communication acceptance are still open.

Public live Teaching Studio rendered its whiteboard controls, navigation and local auto-save status. Timer Start changed to Pause; Reset returned to Start. Annotate PDF opened the PDF file-selection workspace. No Studio error log entries were observed. PDF ink/export/reopen, board recovery and physical pen/fullscreen tests were not performed in this browser pass. Reuse prior exact-revision evidence; do not treat these limited checks as a complete teacher-day acceptance test.

## Legacy and new feature reconciliation

| Area | Verified source relationship | Remaining acceptance |
| --- | --- | --- |
| Classes and students | `lib/nav.dart` mounts existing class detail, student list/detail and deleted-student screens within `/os/class/:classId/...`. These features are retained. | Signed-in navigation/import/reload. |
| Gradebook | New OS route mounts `NativeGradebookScreen`, with existing gradebook services plus Saved participation and Grading periods entry points. | Actual UI read-back/export; no automatic change to original grade totals is inferred. |
| Classroom participation | `EmulatorClassroomParticipation` supports cloud Functions when explicitly enabled; its historical name does not mean the live adapter is emulator-only. Classroom and Gradebook use the shared grading-period repository. Legacy adoption intentionally requires a new native period before recording lesson marks. | Signed-in start/deduct/reload/undo through real seat controls; do not roll over a real class solely for testing. |
| Planner/timetable, timer and Studio | Already integrated in main. Existing approved tools are preserved. | Full teacher journey, timetable cross-device/conflict recovery, PDF/board/Surface acceptance. |
| Communication | Routes, PDF Function and scoped rules are deployed. Owner reported opening the UI on December 4. | Owner grant receipt and two-account messaging/PDF/revocation acceptance remain unverified; do not re-provision on an assumption. |
| Separate Classroom Display POC | Not part of main according to recovered handover. | Keep excluded from this stabilisation slice; no new display integration. |

## Participation recovery regression

The handover's failed live start assertion searched for `operationId` in `participationJson`. Current source intentionally starts a lesson with zero behaviour incidents. `recordClassroomParticipation` returns an independent receipt and stores it under `participationReceipts/<digest(operationId)>`, where digest hashes canonical JSON. `operations/<revision>` is a distinct revision record. Verify these contracts, rather than inserting a fake behaviour event to satisfy the old assertion.

The existing emulator regression now checks the receipt and exact replay, persisted projected scores `100 → 90 → fresh sign-in → 90 → undo → 100`, both students' marks, unchanged quiz `92`, unchanged sealed dataset/results `85`/null, mismatched/stale/unauthenticated/cross-account rejection, and lesson seven overflow. The backup drill now actually wipes and restores all ten participation receipts before replaying the original deduction; it confirms the period is unchanged by replay. Previously that drill left receipts in place and therefore did not prove their recovery.

A fixed-demo/IPv4-loopback guard runs before requests. Defaults match `firebase.staging.json`; online and production targets are rejected. HTTP responses are drained, including status-only denials, with 30-second request limits. `finally` clears only the isolated demo emulator project and verifies no fixture classes, periods, receipts, assessment/roster subcollections or Auth users remain. The earlier port-mismatch attempt exercised failure cleanup successfully.

## Verification evidence

- Node22 Functions `npm test`: **13/13 PASS**; `npm run lint`: **PASS**.
- `node --test staging-tests/participation-emulator-guard.test.mjs`: **PASS**.
- `node --check staging-tests/grading-periods-participation-emulator.test.mjs`: **PASS**.
- Auth + Firestore + Functions emulator final run: **all ten PASS groups plus CLEANUP PASS**, script exit **0**, normal emulator shutdown. [Captured result](evidence/recovery-20261205/participation-emulator.txt).
- `git diff --check`: **PASS**. Flutter analysis/build/widget suites were not rerun for this test/documentation-only patch. Existing passing production build is linked above.

Reproduce with Node22, Java21 and the existing Firebase CLI (quote comma-separated lists in PowerShell):

```powershell
npm --prefix functions ci --ignore-scripts --no-audit --no-fund
npm --prefix functions test
npm --prefix functions run lint
node --test staging-tests/participation-emulator-guard.test.mjs
firebase.cmd emulators:exec --project demo-gradeflow-v2-staging --config firebase.staging.json --only 'auth,firestore,functions' 'node staging-tests/grading-periods-participation-emulator.test.mjs'
```

## Next bounded work and approvals

1. Use a signed-in, explicitly disposable fictional workspace to verify Home → classroom seat → saved lesson → deduction → Gradebook read-back → reload → undo → historical XLSX. The isolated callable test is not browser UI acceptance.
2. Preserve real current-period grades. Review existing live `part-synthetic-*`/Communication fixture inventories and exact cleanup scope before any production deletion; this pass did not inspect or remove them.
3. Obtain/reconcile the existing owner Communication grant receipt; UI access was reported, so do not duplicate grants. Real membership/publisher changes require exact manifest approval.
4. Review a separate canonical-rules source reconciliation matching the currently deployed, verified staging source. Any live rule or permission change remains consequential and separately gated.
5. Preserve the accepted UI. Fix only defects reproduced by those journeys. No merge, production write, provisioning, message, deployment or infrastructure change occurred here.
