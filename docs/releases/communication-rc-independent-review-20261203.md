# Communication RC independent release-readiness review — 3 December 2026

Decision: **hold cloud staging approval until the isolated review patch is reviewed and the rehearsal below is completed**. No production, main merge, cloud provisioning or deployment is authorized by this report.

## Exact scope

- Candidate reviewed: `7bba624e3947f8a38b1f8c8ae1f52ffedd99feeb`, `feat/comm-a3-design-fidelity`.
- Shared handover read: `87915b5a5793b5f915b859ccd3a6a68eeac0c1e3`, `docs/shared-handover`.
- Gallery inspected: all eight PNGs at `19d5317`, `review/compiled-a3-fidelity-screenshots-20261203`. The gallery documents **`eed7547` in-memory demo**, not authenticated integrated acceptance at `7bba624`.
- Review changes are isolated on `review/comm-rc-7bba624`; the original candidate and shared workspaces are preserved. Final reviewed patch SHA is recorded in the PR and shared handover.
- Local environment: Flutter 3.38.9 / Dart 3.10.8, Node 22.23.2, Java 21. Existing locked dependencies restored only; no manifest/lockfile upgrades. Functions declare Node 20, so deployed Node 20 parity is still a gate.

## PDF callable authorization and revocation

Inspected `functions/src/staff_documents.ts`, its tests, the client loader, repository/service, PDF modal, and Storage rules. The callable authenticates the UID, reads current server-managed staff access and document metadata, checks active role/school/audience and Storage prefix, then caps the downloaded result at 6 MiB. It returns base64 bytes rather than a signed URL.

Reproduced original 10 Functions unit tests and original unified emulator 10 check groups, including exact PDF byte delivery followed by `active:false` and HTTP 403 on the next call. This is **next-request authorization**, not a guaranteed zero-second revocation of content. An authorized response already in flight, bytes already returned to memory, a Blob/iframe, browser cache, printed copy or saved download cannot be recalled. The modal downloads its already loaded bytes; pressing Download does not make another callable request. No claim of erasing a recipient's copy is valid.

The original Storage rule permitted any sibling object under an authorized document directory and did not validate staff role. The patch aligns direct authenticated reads with the canonical metadata `storagePath` and allowed roles. New emulator assertions accept the canonical PDF and reject an unlisted sibling and a synthetic `student` grant. All client writes remain denied. Provisioning must avoid public ACLs and persistent bearer download tokens; their absence is not established by emulator rule tests.

A delayed-result unit test demonstrated PDF bytes returning after service sign-out. The patch discards results/errors from a previous authentication generation. This prevents a pending old-session result entering the new session; it does not revoke previously delivered content.

## Unified Firestore rules and ownership

Inspected the unified rules against the previous staging owner boundary and B1–D slices. The `/users/{uid}` owner boundary is preserved; peers, Office and anonymous callers cannot read teacher private notes. Server access grants, staff directory, spaces and canonical metadata cannot be self-provisioned by clients. Unknown paths and legacy `communicationChannels` remain denied. Existing notice publisher/audience rules and participant-only immutable message boundaries remain.

Original test coverage skipped the real repositories' existence reads. A baseline REST probe returned **403 for the first attendance GET**, before creation could run. Direct-message creation uses the same read-before-create pattern. The patch permits an active same-school member's single-document missing-record GET, while existing record reads and collection queries retain their scoped restrictions. Regression checks expect missing GET 404, anonymous 403 and peer denial on existing private records.

The unified test's “rule merge syntax compatible” check only runs the rule-composition script; it does **not compile or execute the composed grading-period rules**. Do not count it as full participation integration acceptance. This review does not reopen the separate grading/participation release workstream.

## Attendance corrections and private notes

Baseline probe reproduced:

- A teacher could add `privateTeacherNote` to the shared operational record; Office could read that sentinel (HTTP 200).
- A reporting teacher could change `classId` and forge `handledByUid`/`handledByName` while keeping the follow-up open (HTTP 200).
- The actual `/users/{uid}/privateAttendanceNotes` document remained inaccessible to Office (HTTP 403).

The patch restricts shared create fields to operational attendance metadata; teacher corrections can change status/revision/time and reopen a record while clearing handling fields. Record identity remains unchanged; Office handling cannot change the attendance status or impersonate a different handler UID. Replies remain immutable and separate private-note documents remain owner-only.

The Firestore repository now uses a transaction for revision increments and clears obsolete Office handling during correction. A failing unit test also showed that saving an empty private note retained its old content; an explicitly supplied empty note now persists. Authentication-generation checks discard private-note reads and stop dependent private-note saves after an account switch.

Operational attendance remains the existing reporting-teacher model. This patch does not introduce class assignment provisioning, roster attestation or student identity migration. Teacher-defined text can be deliberately typed into any permitted message/body field; rules cannot determine its meaning. Physical school policy and trusted provisioning remain necessary before real records.

## Separate account contexts and integrated UI

### Verified resume checkpoint

Security/attendance fixes were published and remote-verified at `728d6c352c070571fbbf0d56eb09cc26e81bda77`. The first-conversation listener repair was published at `1fbbf70f0e5e6d01088cb5897a3ebf10f273c3ff`. Runtime logging confirmed the new parent appeared as a pending local write and its message listener failed `permission-denied`. The repository now exposes a newly created thread only after commit acknowledgement, retaining responsive updates for already committed threads. Message/read-state listener errors are handled; selecting the same thread can recover a stopped listener. Targeted messaging/design/safety tests: 11 PASS; targeted analysis clean.

The static **debug build of the actual `lib/main.dart`**, served on loopback port 7359, passed the complete two-context checkpoint: first thread, body visible in both panes (not merely sidebar), persistence across reload, attendance/private note → Office reply/handled → Present correction, canonical PDF iframe and byte-identical download, reopened PDF denial after revocation. Two independent authenticated contexts, zero attempted live Auth/Firestore/Storage/Functions requests, zero page exceptions. The development DDC server stalled on reload after resumption; switching to the repository's existing CI static-debug build approach removed that test-environment problem. Release emulator startup remains deliberately forbidden.

The owner’s [additional review](https://github.com/gastonstuart-lab/Gradeflow/issues/198#issuecomment-7365985033) has been read alongside the issue specification. Additional synthetic probes reproduced accepted forged names and string timestamps in DM, shared-space and attendance messages (HTTP 200). Server-controlled message identity/time, simultaneous creation, interruption/retry and extended switching/confidentiality verification are the next scoped increment; they are not claimed complete at this checkpoint.

Two genuinely independent Chromium contexts, each signing into the actual `lib/main.dart` debug app against loopback emulators, reproduced the initial route defect: `?tab=attendance` opened Notices for teacher and Office. The patch passes attendance/documents tabs through to the existing shared view. No visual redesign or feature expansion.

The eight historical gallery images were visually inspected: light/dark Messages, live PDF modal, Notices, Documents, Office, Surface 1280×800 and phone 390×844. Layout, palette, quiet restricted-access indicators and native PDF rendering are coherent with the approved A3 direction. Historical clipped confidential title, raw department label and demo dock highlight are already addressed by candidate source. English-only chrome remains the known deferral; owner visual acceptance and physical Surface/projector checks remain outstanding. Historical images cannot establish current authentication or persistence.

## Reproduced versus reported evidence

| Check | Candidate author's report | Independently reproduced |
| --- | --- | --- |
| Focused Flutter | 72 tests | Original 72 PASS; patch 74 PASS including two new regressions |
| Full analyzer | 0 issues | Original full analyzer PASS; patched full analyzer PASS |
| Functions | 10 tests, TypeScript clean | 10/10 PASS; lint/build PASS (host Node 22, not declared Node 20) |
| B1/B2/C/D under unified rules | 31 groups | 10 + 9 + 6 + 6 PASS; clear synthetic Auth fixtures between fixed-email suites |
| Unified rules + live callable | 10 groups | Original 10 PASS; strengthened patch 12 PASS |
| Authenticated integrated browser | Console smoke reported | See final evidence addendum / PR for completed journey and limits |
| Main release compilation | Success reported | See final evidence addendum / PR; compilation alone does not establish staged runtime safety |

The first attempt to run all old slice scripts in one emulator session hit `EMAIL_EXISTS` in D because those scripts reuse fixed synthetic emails. D passed after clearing **only this local demo Auth emulator's** accounts. No cloud account was touched. Two new unit tests were observed failing before their fixes, then passing.

## Staging project isolation

The original report's `GRADEFLOW_V2_STAGING` and `GRADEFLOW_V2_FIREBASE_*` names are wrong. Actual source uses `GRADEFLOW_PLANNER_V2_STAGING` and `GRADEFLOW_STAGING_FIREBASE_*`. Its local command omits required Firebase options and will not start the guarded emulator app correctly.

The default `.firebaserc` points to production `gradeflow-20260113`, and default `firebase.json` selects production `firestore.rules`. The report's unqualified deployment command must not be executed. `firebase.staging.deploy.json` contains Hosting/Firestore but omits Storage/Functions. Select an explicit config and project for each separately approved operation, and select **only** the PDF function rather than deploying every exported function.

## Concrete safe rehearsal checklist

### Local rehearsal, already authorized

1. Pin the reviewed patch SHA and check clean manifests/lockfiles. Use a dedicated checkout and empty synthetic fixtures. Confirm only loopback ports are used and no other agent owns the emulator processes.
2. Restore locked dependencies (`npm ci --prefix functions --ignore-scripts`; `flutter pub get --enforce-lockfile`), then build/lint Functions. Do not update versions.
3. Start `firebase emulators:start --config firebase.staging.json --project demo-gradeflow-v2-staging --only 'auth,firestore,storage,functions'`. Keep all service hosts `127.0.0.1`.
4. Start the actual main app in **debug** mode with the full configuration below. Release web emulator startup is deliberately blocked by the existing Auth safety guard.

```powershell
flutter run -d web-server --web-hostname=127.0.0.1 --web-port=7358 --no-pub `
  --dart-define=GRADEFLOW_PLANNER_V2_STAGING=true `
  --dart-define=GRADEFLOW_V2_LOCAL_EMULATORS=true `
  --dart-define=GRADEFLOW_STAGING_FIREBASE_PROJECT_ID=demo-gradeflow-v2-staging `
  --dart-define=GRADEFLOW_STAGING_FIREBASE_API_KEY=emulator-only-not-a-real-api-key `
  --dart-define=GRADEFLOW_STAGING_FIREBASE_APP_ID=1:1234567890:web:local-emulator `
  --dart-define=GRADEFLOW_STAGING_FIREBASE_SENDER_ID=1234567890 `
  --dart-define=GRADEFLOW_STAGING_FIREBASE_AUTH_DOMAIN=demo-gradeflow-v2-staging.firebaseapp.com `
  --dart-define=GRADEFLOW_STAGING_FIREBASE_STORAGE_BUCKET=demo-gradeflow-v2-staging.appspot.com
```

5. Use independent browser contexts, not ordinary tabs sharing one profile. Seed teacher, Office, unprovisioned and wrong-school accounts using local Admin privileges only. Include actual model fields (`displayTitle`, `rawFileName`, `schoolKey`, `storagePath`, audiences), teacher-owned class/roster and a genuine synthetic PDF.
6. Verify teacher first attendance → Office live arrival; private sentinel absent from shared record and denied to Office; Office reply/handled → teacher correction to present → follow-up removal, stale handling cleared, revision increment and replies/private note preserved. Reopen/reload and clear the private note; repeat from the seat inspector.
7. Create the first direct conversation through UI; send/reply/reload across both contexts; deny unrelated staff and wrong-school callers. Verify sign-out/account switch removes prior session state and pending PDF/note results.
8. Open the canonical PDF in the real modal; compare downloaded bytes. Revoke audience membership and then active access; deny subsequent callable/direct object fetches. Confirm prior bytes remain readable. Deny sibling object paths, metadata/client writes, self-provisioning and anonymous access.
9. Capture desktop light/dark, Surface and phone screenshots, client exceptions and requests. Any live Auth/Firestore/Storage/Functions request from this emulator build is a stop condition. Stop only the processes created by this rehearsal.

### Online staging — approval required, not executed

1. Obtain owner approval for an **exact patch SHA, named non-production project and scoped rules/PDF function/Hosting operations**. Verify project ID, app ID, API key, Auth domain and bucket all belong to that same dedicated project; reject production and existing-production preview modes. Never reuse real school records.
2. Prepare the specific project/config commands for review. Rules/PDF function deployment would use `--config firebase.staging.json --project <APPROVED_STAGING_ID> --only 'firestore:rules,storage,functions:getAuthorizedStaffDocumentPdf'`. Hosting would separately use `--config firebase.staging.deploy.json --project <APPROVED_STAGING_ID> --only hosting`. These are review templates, not authorization to run them.
3. Review required Storage cross-service permissions, runtime Node 20 parity, billing/provisioning and synthetic Admin seeding with the owner. Record the previous staging rules/Functions/Hosting versions and rollback receipts first.
4. Build `lib/main.dart` with `GRADEFLOW_PLANNER_V2_STAGING=true`, **no local emulator flag**, and all six matching `GRADEFLOW_STAGING_FIREBASE_*` options. Verify startup refuses missing/mismatched/production configuration. Inspect built/served artifact hashes and project/network targets.
5. Run the same teacher/Office/privacy/correction/PDF/revocation/reload checks on the exact staged artifact. Test independent computers later when the owner is available; today’s browser-context rehearsal does not replace device/browser/network acceptance.
6. On isolation, persistence or privacy failure, stop the rehearsal, disable candidate entry points or restore the recorded **staging** version, and preserve synthetic evidence. No main merge, production publish or real-data migration follows automatically.

## Rollback and next gate

This is a Red-risk draft patch. To discard it, return to `7bba624` in a separate clean checkout; there are no deployed services to roll back. Preserve approved A3, the eight class tool cards, existing ownership, main, production rules, both dependency lockfiles and the separate Classroom Display branch. Next gate is owner/security review of the exact isolated patch and its evidence, then separately approved named-project staging rehearsal.

## Final saved increment — credit-constrained checkpoint

The original security repairs and first-message runtime fix are already published at `728d6c3`, `1fbbf70` and the real-app proof checkpoint `9e16bb5`. The following bounded follow-up is saved on the same isolated review branch:

- Message sender names must equal server-provisioned identity, and `createdAt` must be the server commit timestamp. Attendance replies must carry the correct provisioned Office/teacher role label. Before/after synthetic probes changed from HTTP 200 to HTTP 403 for forged names/string timestamps in all three message namespaces.
- First DM creation uses a transaction, resolving concurrent creation without overwriting immutable thread metadata. DM sends atomically commit message, preview and sender read position; staff-space sends atomically commit message and preview. A retry ID must match its original sender/body. Authoritative message timestamps use server transforms.
- Account-generation guards reject stale thread-creation and send completions after sign-out. Two new lifecycle assertions were observed failing before the guard and passing afterwards; the third stale-error regression also passes.
- The expanded actual-app run reproduced simultaneous first creation, body in each conversation pane, Office reply and unread/read clearing. It then exposed draft loss when switching Centre tabs. The existing message workspace is now retained across those tabs without constructing hidden notice views; its browser confirmation is part of the still-running final rehearsal. Nonvisual semantic identifiers allow assertions inside message bodies rather than sidebar previews. Initial selection waits for both message/space providers.

**Completed validation for this increment:** 77 focused Flutter/teaching regression tests PASS; full analysis clean; updated static emulator debug build PASS; strengthened unified suite 13 groups PASS; B2/C/D suites 9 + 6 + 6 groups PASS under the updated rules. Original Functions source is unchanged from the independently reproduced 10-test/lint pass. No new dependency or lockfile changes, no production rule changes, no cloud operations, deployment or merge.

**Acceptance gate remains open:** the final expanded browser run and its fault injection must be reviewed to completion. In particular, do not claim completed lost-acknowledgement retry, offline retry, rapid switching, department/class live journeys, account switching or the new draft-retention browser assertion unless their PASS evidence is present in the final progress log. A prior complete two-context main-app checkpoint at `9e16bb5` already covers attendance/private notes/Office corrections, first-message panes/reload, authorized PDF preview and byte-identical download, and reopened PDF denial. Historical/earlier successes are not a substitute for these additional checks on the final increment.

Next session: resume this exact checkout/branch and inspect the progress log before doing further work. Do not clone or restart the audit. Finish only remaining browser assertions and verified blockers, then obtain approval for an explicitly named isolated staging project. Physical two-computer and Node 20 deployed-runtime parity remain deferred acceptance gates. Already delivered PDF bytes cannot be revoked.

### Extended browser acceptance completion — Antigravity continuation

- Verified on `890d2c7` static debug build (`build/web-comm-emulator`, zero app/rules/functions source changes) against loopback Firebase emulators (`demo-gradeflow-v2-staging`) with `COMM_REVIEW_EXTENDED=true`.
- Draft-retention failure (`extended-browser-progress.txt`) inspected at runtime: the app retains `"Private draft retained across tabs"` visually and in `TextEditingController` via `IndexedStack`, while Flutter Web clears the unfocused offstage `<textarea>` DOM `.value` until the composer is clicked/focused. Updated `staging-tests/communication-browser-review.mjs` to click the composer before asserting `toHaveValue`, and updated the account-switch button locator from `getByLabel('Account and settings')` to `text(t, /Account and settings/)` (since `Tooltip` merges into button text).
- All 15 extended browser assertions PASS (`docs/releases/evidence/comm-rc-20261203/extended-browser-pass.txt`): Office deep link; teacher attendance + private sentinel + Office live update/reply/handling; handled absence corrected to present; simultaneous first creation; cross-context delivery; direct replies & unread clearing; draft retention across Centre tabs; offline failure & retry with one durable message; lost commit ack retry with one body & consistent preview; rapid thread switching; department (`science`) & class (`class-7b`) live conversations; callable PDF iframe & byte-identical download; real sign-out/account switching (`Mei Synthetic`) & scoped 403 server denials; reopened PDF denied after revocation; revoked saved conversation link exposes no private pane/thread. `INDEPENDENT_CONTEXTS 2`, `CLOUD_REQUESTS 0`, `PAGE_ERRORS []`.
- Captured missing evidence screenshots: `integrated-class-staff-conversation.png` and `account-switch-isolation.png`. Prior `890d2c7` checks (77 focused Flutter tests, clean analysis, B2/C/D 9+6+6, unified 13, Functions 10) remain valid on unchanged app/rules/Functions source.
- Remaining gates: owner review, physical two-computer acceptance, Node 20 deployed-runtime parity, and explicit approval for a named isolated staging project.