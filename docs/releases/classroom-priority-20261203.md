# Independent daily-teaching release packet — 3 December 2026

Status: HOLD for owner acceptance and protected publication approval. No deployment,
merge, live-data access, migration, rule change or participation activation occurred.

## Exact revisions and reconciliation

- Production: `9cf91518a5523f6f445d87a4d0397d8c8b7da62a`, tree
  `f4d2bf9f3c20cd11d63a6670432cccac45e364e1`, package run `46434406261`.
  Public manifest and fetched `main.dart.js` SHA-256 matched on 3 December:
  `c883ab9afdc969d0551dc9d92bbf3ca878a9c1ece6aecb71acbf3a5b09150835`.
- Main: `5ebcaa9521980516197a5639a6e5078b1d37786f`.
- Reviewed classroom source: draft [#190](https://github.com/gastonstuart-lab/Gradeflow/pull/190)
  `a5f927fdb26558955d8512805101488d3dd2849a`.
- Independent branch: `release/classroom-priority-20261203`, from main.
  `3cefb91e3a79f762e6f4c93f42177691f4a50361` restores the exact deployed app,
  assets, dependencies, Studio, tests and Hosting-only config. Main's workflows,
  scripts, Functions, Firebase project config and containment rules remain intact.
- Release application checkpoint: `8a67765bd67461bc4493092c67514170c546af23`.
  Seven application files and three existing tests copied byte-for-byte from #190.
  Later documentation/scope-verifier commits do not change application source.
- The large diff against main is inherited deployed application source; the actual
  app change from live is seven files. Do not mistake main's older application
  tree for the currently served application.

## Feature inventory

| Improvement | Production position | Release decision |
|---|---|---|
| Custom timer, screensaver, Studio PDF quick/custom ink, eraser, export, fullscreen | Already in deployed `9cf9151`; source matches #190's Studio | Retain unchanged; reuse evidence, physical pen/projector/audio acceptance still open |
| #178 school timetable import, worksheet/room/multiline handling | Already live baseline | Retain; raw multi-teacher workbook remains local |
| Home current/next lesson, automatic matching class, manual override/reset at lesson change | Implemented in #190, unpublished | Include in first Hosting slice |
| Home/Planner consistent timetable version choice and deletion fallback | Implemented in #190, unpublished | Include; uses existing teacher-scoped local preferences; no cloud timetable sync |
| Bundled font on shared buttons, menus and class selector | Additional #190 fixes absent from live | Include; preserve approved designs |
| Participation: explicit lesson starts at 100, −10 per recorded behavior, seating controls, private history, undo, saved Gradebook view | Implemented/tested on #190 with fictional emulator records; absent from live | Separate trusted-server/data-protection gate; no cloud writes/flag activation in this slice |
| Grading periods, editable active period, immutable historical archives, native/legacy policy and Excel, rollover | Implemented/tested on #190; absent from live | Separate academic-data approval and recovery rehearsal |
| Gradebook/Excel existing calculations, save acknowledgement, roster protections | Existing deployed source retained | Do not transplant #190's additional academic writer changes into Hosting slice |
| Timetable cross-device CAS adapter | Emulator prototype; not connected production sync | Deferred; explicit opt-in/conflict/recovery approval remains |
| Whiteboard refresh/crash recovery, wider media work | Not established complete by evidence | Do not claim shipped or introduce new features |

Saved participation's new lesson marks remain separate from existing assessment
totals in #190. Aggregate weighting is an explicit unresolved compatibility decision.
No backfill or recalculation of existing marks is proposed for the first activation.
The new grading namespace/coordinator are not included in this Hosting candidate.

## Passing evidence and limits

On the `8a67765` application tree, Windows Flutter 3.38.9 / Dart 3.10.8:

- Locked dependency resolution passed; no lockfile or dependency delta from live.
- **69/69 focused tests passed** with `GRADEFLOW_LIVE_CLASSROOM_V2=true`:
  native teaching schedule, timetable reliability, control legibility, Home class
  context, weekly timetable, approved Home bindings, integration panel, Gradebook
  workspace, Excel projection and calculation completeness.
- Targeted Dart analysis of all ten changed source/test files: **no issues**.
- Main's Hosting release verifier: **4/4 passed**. Initial attempt lacked Git Bash
  in PATH; corrected environment only, no source change.
- Release `lib/main.dart` web build with live-classroom flag: **passed** (68.8s
  compilation). A diagnostic no-pub retry also passed using the build cache.
- Unchanged Studio locked install, pinned PDF.js checksum, TypeScript check and
  Vite build: **passed**. Initial vendor build lacked `unzip` in PATH; added the
  installed Git tools to the process environment and retried without source edits.
  Existing large-bundle warning retained; no dependency or bundle redesign.
- `node scripts/verify-classroom-priority-scope.mjs`: **passed**. Asserts exactly
  seven reviewed app blobs, all other app code/assets/dependencies equal live,
  and all main workflows/rules/Functions/original release scripts unchanged.
- Full Flutter analyzer stalled and was stopped. Only targeted analysis is claimed.
  Local SDK differs from historical CI's 3.38.0; no fresh exact-head CI pass claimed.
- Raw logs: [evidence directory](evidence/classroom-priority-20261203). No new
  signed-in browser, hosted, Surface Pen or projector pass is claimed for this slice.

Historical evidence reused, not rerun or upgraded into new-candidate acceptance:

- #190 all seven exact-`a5f927f` workflow conclusions confirmed success, including
  [grading/participation](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/46623202704),
  [browser](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/46623202775),
  [teaching card](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/46623202739)
  and [Studio](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/46623202776).
  Fictional authenticated 100 → 90 → reload → 90 → undo → 100 retained quiz 94.
- Live package [build](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/46434406261)
  and [protected publication](https://github.com/gastonstuart-lab/Gradeflow/actions/runs/46439417994).
  Rollback artifact `15385957998` remains unexpired; digest
  `sha256:53321d2d97deced307a026161419663def8cd6f243da6346b39069c3a628f0f1`.

## First safe production release: exact approval scope

1. Review this branch/PR and its seven-file app delta against `9cf9151`; accept Home
   current/next, class ownership/ambiguous-name handling, manual override and reset,
   no-timetable/break/day/week transitions, Planner version selection, mobile/dark
   legibility and approved layout. Signed-in and physical device acceptance is open.
2. Approve merge only of this Hosting slice at the frozen candidate SHA recorded in
   the PR. Participation and grading-period writers, archive adoption, rules,
   Functions, migrations, data-model changes and communication activation excluded.
3. Separately approve preparation/review of the protected publication packet pinned
   to that SHA, run, complete Flutter+Studio artifact and SHA-256 manifest. Existing
   main publication workflow is still pinned to `9cf9151`; dispatching it now would
   republish the old package. It must not be used to claim this candidate released.
4. Verify current manifest/receipt again, retain and hash-check rollback package
   `15385957998`, record backup/retention coverage, and require owner approval of
   the named artifact before Hosting-only publication to `gradeflow-20260113`.
   No deployment command or workflow modification is supplied by this PR.
5. After approved publication, verify manifest and every required endpoint against
   frozen artifact bytes, then owner signed-in smoke: Home → selected class →
   Gradebook/Excel → Planner → timer/Studio. On regression restore the retained
   `9cf9151` Hosting package through protected release controls. No academic rollback
   or migration is required by this slice; teacher-local timetable selection may
   have changed through ordinary use and is not reverted by Hosting rollback.

## Separate academic-data approval packet

Before participation or archives can join a live release, approve a scoped design
and implementation for verified Auth server identity, class ownership and active
period checks; transactionally committed revision/history/mark/operation receipts;
scoped read rules, denial for other accounts, immutable sealed periods and old-client
fence; no client-supplied scores or policy; explicit lesson occurrence and weighting
compatibility; migration inventory/dry run; backup plus proven restore; interrupted
and concurrent rollover recovery and rollback without deleting ledger/receipts.

Then approve a **named isolated staging project** and fictional account tests for
deduction/reload/undo, quiz preservation, replay, stale writes, account/class isolation,
correction explanations, archives/Excel parity, sealed-period denial and restore.
Keep production cloud participation disabled throughout. Rules/Functions deployment,
real-data migration and production write enablement each need explicit owner approval.

## Separate completed Communication Centre track

Antigravity published `review/comm-rc-7bba624` at
`391622bf48f0562c4dc710169cfd4a38ce1d0a9c`: extended browser suite **15/15**,
two independent emulator accounts, zero cloud requests and no page errors.
[Final evidence](https://github.com/gastonstuart-lab/Gradeflow/blob/391622bf48f0562c4dc710169cfd4a38ce1d0a9c/docs/releases/communication-rc-independent-review-20261203.md).
Physical two-computer acceptance, Node 20 runtime parity and staging approval remain.
No communication branch changes were made or copied. This does not block the first
Hosting slice; any later combined release needs explicit source/security reconciliation.
