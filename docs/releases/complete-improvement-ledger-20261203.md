# Complete improvement ledger — live InstructOS release

Reconciled 3 December 2026, Asia/Taipei. Window: 26 November–3 December, plus
earlier fixes carried into the live baseline. This is the release acceptance list,
not a proposal for another redesign. No row may disappear between handovers.

## Authority and recovered evidence

- [Original 27 November requirements](classroom-v2-original-requirements-20261127.txt)
  recovered from the actual attachment to **GradeFlow Project Update**, rather
  than reconstructing it from abbreviated progress messages.
- Conversation contents reviewed: **GradeFlow Upgrade Plan**, **GradeFlow Project
  Update**, **Review InstructOS Preview**, **Coding handoff brief**, **Continue
  Project Coordination**, **Continue GradeFlow Development**, **GradeFlow
  Development Pass**, **Communication Build Plan**, **Overnight work rundown**,
  and the established **Communication Centre Access** context. Historical agent
  assertions are leads, not current deployment receipts.
- [Machine-readable source coverage](last-week-source-coverage-20261203.json):
  **96 source-changing commits and 211 divergent source paths**, comparing live,
  main, #190, #199, commercial, communication, display and current release heads.
  Every discovered source commit is retained with its changed paths. Ancestry
  alone does not prove shipping: source has often been copied selectively.
- Scope is GradeFlow/InstructOS. TaiLearn's parent/student redesign and unrelated
  school documents are not GradeFlow release work and must remain separate.

## Exact source heads

| Track | Revision | Meaning |
|---|---|---|
| Actual live Hosting | `9cf91518a5523f6f445d87a4d0397d8c8b7da62a` | Manifest freshly retrieved; existing timer/screensaver/Studio package |
| Main | `5ebcaa9521980516197a5639a6e5078b1d37786f` | Production controls; older app tree is not a faithful picture of what is served |
| Classroom #190 | `a5f927fdb26558955d8512805101488d3dd2849a` | Period/participation integration, tested in isolation |
| Safe Hosting #199 | `a7dfa0bd2d069984cda3798ee09ce26d04c28501` | Exact live app plus seven reviewed Home/timetable/font files, main containment retained |
| Commercial/teacher journey | `e952e723e8c092d046bc9e6fd4070b6ace739a17` | Later signup, actual owner-scoped timetable sync, config defaults, cloud participation prototype, validation |
| Completed Communication review | `391622bf48f0562c4dc710169cfd4a38ce1d0a9c` | Inherits commercial/classroom source plus reviewed communication/privacy repairs |
| Antigravity's current release | `28be49f26691e5fc49dd54344e56e6992ec28529` | Pushed dock/attendance fixes; main/live unchanged |
| Separate classroom-display POC | `1f1b602ff6e27a4c61ddc0f0bef8c2a200b544a7` | Timer/picker transport proof; same-origin credential-isolation concern unresolved |

Fresh live manifest: tree `f4d2bf9f3c20cd11d63a6670432cccac45e364e1`,
package run `46434406261`, JS digest
`c883ab9afdc969d0551dc9d92bbf3ca878a9c1ece6aecb71acbf3a5b09150835`.
Earlier direct byte comparison matched; this reconciliation fetched the manifest,
not a new complete package verification. No new production release occurred here.

## Academic periods and score vault — release priority

| ID | Requirement | Actual position / exact remaining work |
|---|---|---|
| G01 | Start a named new grading period after exams | Domain, isolated workspace and synthetic native review exist in #185/#190. In the real `native_gradebook_screen.dart`, `_reviewGradingPeriods` is guarded by `syntheticOnly` and labelled **Grading periods demo**. Connect a real authenticated active-period workflow; a merge or flag alone is insufficient. |
| G02 | Vault previous scores without alteration | Preserve roster, assessments, marks, exams, saved weights, policy version and labels as an immutable historical period. Existing model/codec/native-vs-legacy policy source must be reused. Production adoption/sealing not established. |
| G03 | View historical periods and export their original results | Read-only historical UI and versioned XLSX adapter tested on fictional records. Wire actual saved periods and preserve historical calculation/export parity. |
| G04 | Fresh editable assessment template | **2 quizzes + 6 classwork + 6 homework + 6 participation** = 20 defaults, with add/rename/delete. `GradingPeriodTemplate` implements counts. Confirm actual active UI, custom saved weights and blanks/zeros; never apply defaults retrospectively to archives. |
| G05 | Preserve class, roster, seating, timetable and settings | Additive period change must reuse these records; no class recreation or destructive reset. Verify against a fictional copy of current storage shapes. |
| G06 | Safe rollover/recovery | Existing receipt/CAS/interruption/concurrency tests and synthetic restoration evidence are reusable. Complete production bootstrap/rollover boundary, old-client fence, backup validation and demonstrated restore before live adoption. Keep archive protection across class deletion. |

## Participation and classroom records

| ID | Requirement | Actual position / exact remaining work |
|---|---|---|
| P01 | Chair menu, each lesson starts at 100, −10 per occurrence, floor zero | Implemented on #190 with private seat panel and ten original behaviour reasons. Not active in production. Preserve the actual occupied-seat entry and rapid lesson workflow. |
| P02 | Record pupil/class/period/lesson/time/reason and individual history | Scoped immutable ledger exists. Private by default; never project behaviour/grades/notes or expose another teacher's records. Verify real authenticated period wiring. |
| P03 | Undo, corrections, exceptions and teacher override | Implemented, including correction explanation and atomic receipts. Deduction/reload/undo preserves quiz 94 in prior authenticated emulator evidence. Do not substitute the session-only demo. |
| P04 | Correct Gradebook participation assessment, including lesson seven onward | Stable lesson binding and beyond-six tests exist. Saved lesson marks are separate from old aggregate grades; decide/verify how they count without silently recalculating existing totals. |
| P05 | Double-click/retry protection and reliable persistence | Existing exact-operation replay, stale revision and lost-ack tests must survive production integration. The Cloud Function exists on the later commercial lineage; it is not missing code to rebuild. |
| P06 | Custom behaviour categories and deduction values | Domain `BehaviourPolicy` supports values for its fixed enum, but a full persisted teacher category editor is not established. Do not claim the original customization requirement delivered by the fixed ten-button menu. |
| P07 | Production cloud participation | Keep `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=false` until the trust gate passes. Existing proposal documents **client reads/bootstrap return 403** even after a server write. Implement trusted server bootstrap plus scoped readback; keep all ledger/receipt mutations server-only. Source: `docs/releases/cloud-participation-firestore-rules-proposal.md` on the commercial/current candidate lineage. |
| P08 | Seating, saved arrangements and picker | Preserve deployed seating/roster/room identity and reload behavior. New attendance card and private participation controls must not disrupt drag/undo, selection or student-safe display. |

## Home, timetable and first teacher journey

| ID | Requirement | Actual position / exact remaining work |
|---|---|---|
| T01 | Home current/next lesson, correct quick-action class | Reviewed source on #190, #199 and current candidate; unpublished. Owned active-class filtering and ambiguous-name rejection must remain. |
| T02 | Manual override and return to automatic scheduling | Retained across navigation within a lesson context; resets on account/schedule change. Verify lesson boundaries, no timetable, break/day/week transitions, subject/time and quick actions in the actual main app. Do not equate a generic next-week lesson with every originally requested status label. |
| T03 | One Home/Planner timetable selection and safe deletion fallback | `f206a34`/#199 source; unpublished. Reuse rather than reopening divergent local resolvers. |
| T04 | School Excel import, worksheet/room/multiline formats | #178 parsing baseline already live. Preserve actual school import formats and device-local original workbook. |
| T05 | Correct invalid/overlapping timetable times before import | **Previously easy to overlook:** issue #195 / `e952e72` implements inline highlights, correction and revalidation in import review. Present in current release lineage, absent from live. |
| T06 | Timetable available across browser/installed app/devices | Distinguish `2bc13c9` emulator CAS prototype from **actual later implementation** `c04d544`: `FirestoreUserTimetableCloudStore` under `/users/{uid}/teacherTimetableSync/current`, minimized confirmed lessons, excludes raw workbook bytes/grids. Present in later candidate, absent from live. Verify account isolation, failure/retry, concurrent/conflicting device recovery and source compatibility; do not drop it as merely emulator-only. |
| T07 | Email registration/first-run onboarding | **Previously omitted from narrow classroom packet:** `75beaf3` adds real Firebase email signup and prevents inappropriate local fallback; `2049287` covers a fictional independent-teacher journey with native Gradebook Excel. Reuse the later implementation; verify configured Auth providers, empty account and errors before exposing live signup. No automatic role/access grants. |
| T08 | Commercial school/location defaults and independent teachers | `c4df7e9` replaces hardcoded school defaults with configuration. Preserve existing account names/settings, account isolation and normal production login; no unrelated rebrand. |
| T09 | New-teacher journey and legacy-route parity | Create class → roster → seating → timetable → teach → mark → save/reopen → Excel. Reuse existing journey evidence and fix actual route regressions, not another onboarding redesign. |

## Communication and attendance

| ID | Requirement | Actual position / exact remaining work |
|---|---|---|
| C01 | Teacher/colleague and confidential messages | Implemented in reviewed source, not live. Preserve authoritative identity/timestamps, simultaneous first creation, body listeners after commit, drafts, one durable retry, unread/read state and account clearing. |
| C02 | Department and class spaces, shared documents | Implemented with canonical scoped PDF metadata/authorized bytes. Existing documents must not be mistaken for local-file upload capability. Preserve preview/download revocation checks and audience isolation. |
| C03 | Administration to individual/department/all staff; notices, correction and acknowledgement | Existing audience-scoped notices/provisioned colleague workflows. Verify each intended audience and author permission; UI preview alone is not provisioning. General-purpose admin compose breadth beyond these implementations remains to be checked explicitly. |
| C04 | Attendance recording, late/absent, private teacher notes and Office replies/handled status | Implemented in class/roster/seat entrypoints. Private notes separate from shared operational records; correcting attendance clears obsolete Office handling; never implies parent contact. |
| C05 | Attendance discoverability with zero records | **Antigravity now pushed `28be49f`**: visible provisioned attendance entry, class-header Attendance action, teacher empty-state guidance/Open Classes. Retain Teach Mode concealment and deny unprovisioned accounts. |
| C06 | Communication in bottom navigation | **Antigravity now pushed `28be49f`**: registry + actual dock, route/surface highlight, phone Comms label, omitted in Teach Mode. Source tests/browser evidence recorded, not live. |
| C07 | Conversation file attachments | **Unfinished**: composer/repository sends text; Storage rules deny uploads. Implement an authenticated type/size/audience/revocation-aware upload path; no fake paperclip, open storage rules or public file URLs. |
| C08 | Communication → Planner task/calendar with source conversation/PDF link | Recovered from **Communication Build Plan** as approved desired workflow. No matching implementation found in inspected unified composer. Track as unfinished, including review before saving. Do not lose it behind completed inbox UI. |
| C09 | Search colleague/topic/attachment, attention and notifications | Scoped colleague/thread search and redacted notifications exist. Full message-body/attachment search and complete Needs-attention behavior must be checked rather than assumed. |
| C10 | AI catch-up/deadline extraction/draft reply | Discussed as desired assistance, not established production functionality. Preserve as planned/unfinished; do not call external AI with school content or add spend while claiming this is already developed. |
| C11 | Current approved A3 design, responsive layout, PDF reader, language | Preserve reviewed desktop/Surface/phone layout. Traditional Chinese/i18n discussed in mockup lineage is not proof of complete application translation. Record unsupported UI explicitly. |
| C12 | Real production access | Still requires verified staff/school membership provisioning, exact rules/Functions/runtime review and isolation/revocation checks. Never copy client-writable emulator rules into production or reopen contained legacy communication channels. |

## PDF, whiteboard, timer and screensaver

| ID | Requirement | Actual position / exact remaining work |
|---|---|---|
| W01 | PDF quick colours, custom picker, thickness, highlighter, eraser, undo/redo | Core Studio package already live at `9cf9151`; keep one-tap colour/panel-close/draw-stays-active behavior and saved preferences. Do not replace with an older viewer. |
| W02 | Annotated PDF save/download/reopen repeatedly, original preserved | Existing production package contains the reviewed export adapters. Reuse multi-page download/parse/re-export/failure-recovery evidence; verify physical Surface Pen/Edge alignment/zoom/scroll/palm/eraser behavior where not established. |
| W03 | True fullscreen and visible denial/exit behavior | Already in the live Studio source; focus mode alone is not projector fullscreen. Preserve PDF ink when leaving; physical projector acceptance remains open. |
| W04 | Whiteboard save/open and image export | Already in live Studio. Manual files reopen; refresh/crash draft recovery is not established and must remain an explicit item, not silently called saved. |
| W05 | Whiteboard left toolbar manual open/close, auto-collapse, pin, unobstructed edges | Original requirement is broader than the existing Studio toolbar toggle. Full pin/automatic-collapse behavior is not established. Preserve pen operation at all edges and approved canvas layout. |
| W06 | Image/GIF/sticker/icon/educational illustration search and insertion | **Unfinished, not hidden**. Media provider/search integration absent from inspected active Studio source/history. Original request also includes resize/move/rotate/layer/delete, attribution/licensing/filtering, no uncontrolled costs and no student content sent to providers. |
| W07 | Presentation timer durations, presets, pause/restart, ±time, styles, labels, progress | Core native timer already live; shared deadline persists across navigation. Retain the same timer in classroom, fullscreen and Teach mode. |
| W08 | Timer sound/expiry/fullscreen | Live source has optional system alert and expiry logic. Actual audibility/device behavior and uninterrupted navigation require physical acceptance; do not call them unfinished code merely because hardware acceptance is open. |
| W09 | Full-display screensaver, enable/delay/themes/clock/date/message/speed/reduced motion | Core live package already implements these settings. Preserve safe idle exclusions and no lost drafts. Nature/custom-image backgrounds or other modes from the original possibilities are not automatically delivered by the six existing themes. |
| W10 | Screensaver/projector performance and active teaching exclusions | Preserve suppression during timer/ink/presentation use. Physical Surface/projector performance and audio are separate from synthetic viewport evidence. |

## Existing safety, appearance and separate projection work

| ID | Requirement | Actual position / exact remaining work |
|---|---|---|
| S01 | Home/Gradebook button and dropdown labels | Extra bundled-font fixes are on #190/#199/current source but absent from live baseline. Keep actual rendered labels, custom options and dark/light contrast. |
| S02 | Compact dock clearance and no click-through | Original Home clearance/hit-target fixes were carried selectively into the live lineage; added Communication item must retain phone/short-height clearance and touch targets. Verify source paths, not old PR open/closed badges. |
| S03 | Gradebook/Excel policy, snapshot and assessment parity | Preserve live grading calculation, blanks/zeros, saved category/split weights, shared export snapshot, rapid edits, bulk undo, save acknowledgement and recovery. New period integration must not fall back to older legacy semantics. |
| S04 | Roster/class/category/exam/room save safeguards | Preserve duplicate/stale roster checks, failed-save propagation, partial category-import retry, class setup, room/seating identity, exam save and account isolation already in deployed source. Exact live-source restoration in #199 retains these. |
| S05 | Approved Home/Planner V2/Classroom/Studio, backgrounds and personalisation | Preserve existing approved layouts, local font/assets, wallpaper/background scoping, light/dark, account menu and sign-out behavior. Historical draft PR state does not justify porting an older competing UI. |
| S06 | Independent student-safe projection/display | Separate `1f1b602` POC: timer/picker transport, epochs/acks/timeouts/blanking tested. **Not live-ready**: same-origin browser storage credential access remains a known concern; compiled full flow/device/security contract not complete. Keep explicitly blocked rather than silently forgotten or published as secure isolation. |
| S07 | Main release controls and contained communication | Preserve main workflows, rollback/hash checks and denied legacy namespaces. Existing production publisher pins `9cf9151`; it cannot publish the new source without a reviewed new artifact pin. |

## Continuation on the existing release candidate — no new competing app branch

Antigravity owns implementation on `release/instructos-live-candidate-20261203`.
This reconciliation added no application patches to its branch and did not rerun
its 65 focused/15 browser checks. Its `28be49f` and shared handover `2652399` have
been fetched and preserved. #199 remains an independently verified source package.

1. Treat this table and the original attachment as the complete acceptance scope.
   Correct the previous narrow handover statements about T06/T07/T08; later real
   implementations exist on the commercial lineage and are inherited by the release
   candidate. Preserve them while reviewing their production write/auth effects.
2. Finish **G01–G06 and P07**, using existing code: real Gradebook entrypoint,
   trusted bootstrap/rollover, exact readback, archived-score/Excel preservation,
   weighting compatibility and backup/restore/old-client safeguards. These are
   concrete implementation gaps, not reasons to restart a broad audit.
3. Verify the combined app from real main entrypoint with fictional current-shape
   records: period adoption → vault old scores → new editable 20-item period →
   participation/reload/undo → old/new exports, while old quiz/exam marks and
   class/seating/timetable remain unchanged. Then owner review/controlled live use.
4. Reconcile/provision the scoped Communication production backend and the later
   Auth/timetable path, retaining all reviewed confidentiality fixes. Record the
   exact remaining operator/cost/security decisions; do not let old preview-only
   assignments be mistaken for a ban on preparing the owner-requested release.
5. Implement genuinely unfinished original requirements separately from recovered
   completed work. Cosmetic polish can follow a safe release, as the owner asked;
   C07/C08/P06/W05/W06/S06 must stay visibly tracked until delivered or explicitly
   deferred by the owner. Do not promise they are implemented or manufacture toggles.
6. Freeze candidate/code/artifact/config hashes, run only affected checks plus the
   integrated critical teaching journey, preserve rollback, then use the protected
   release path under the owner's current release direction. Main merge and
   successful Hosting publication are separate receipts; feature flags are separate
   activation receipts. Do not enable participation before its reviewed gate passes.

## Definition of finished

For every row, record **source SHA → main inclusion → published artifact/manifest →
reachable live control → passed acceptance** (and data-write activation, where
applicable). A green test, draft PR, mockup, demo, merge, or disabled flag alone does
not close a feature. Retain blocked/unfinished rows, name the exact next action and
keep their source/evidence links. Final handoff must enumerate shipped rows and
remaining rows; never replace this list with “everything done.”

## Status update — 7 December 2026 (Teacher Pilot Combined Preview `5be73af`)

All 52 original rows above plus newer pilot items are reconciled below without dropping any item:

| Category | Items | Current state | Next gate |
| --- | --- | --- | --- |
| **Shipped live on `gradeflow-20260113` (`93020e5`)** | `T01`–`T09` (including `#209`–`#212` `Within reach` & earlier Home sizing), `P01`–`P05`, `P07` (verified live participation deduction/reload/Undo), `P08`, `C01`–`C06`, `C09` baseline, `C11`, `W01`–`W04`, `W07`–`W10`, `S01`–`S05`, `S07` | Running in live production (`93020e5`); Communication UI routes remain gated by per-account `/communicationAccess/{uid}` provisioning (`C12`) | Preserve; do not disable saved participation or Communication containment |
| **Consolidated in PR #219 (`46fec69`)** | `G01`–`G06` (with `2/6/6/6` native defaults + separate exams, 4-block calendar, cycle rollover guard & frozen XLSX exports), `T01`–`T09` + compact Planner & per-block dated Cover Handover (`#213`–`#217`), Phase 1 Global Quick Navigator (`Teach stage` duplicate removed, legacy `/os/teach` & saved boards preserved), Phase 2 Presenter Mode (`Alt+P`, projector-safe Home, `ClassroomPresentationView` privacy across tap/touch/keyboard over plain neutral `OSColors.teachBg`, unboxed Classroom Dark/Light room floor maximizing height above dock, `Random groups`/`Quick poll`, reload anti-flash scrim), Phase 3 unified workspace wallpaper convention across Home, Planner, Classroom, Classes, Gradebook, Knowledge Hub & demo Equipment (`TeacherAppearanceOverlay.scaffoldColor`), `showTeacherAppearanceStudio`, `W09`/`W10` connected **3-min** & `Custom photo` screensaver + active overlay `Settings`, Knowledge Hub destination chips. **(Demo/local Equipment Centre UI verified on preview but fail-closed/inaccessible in production builds until backend/device approvals)** | `flutter analyze` (`0` issues), `121/121` local regression & synthetic period/participation/export tests (`96` consolidated incl. 7-surface wallpaper test + `24` `GRADEFLOW_LIVE_CLASSROOM_V2=true` + `1` demo boot preview), wide `1440x900` Chromium screenshots verified, production release `flutter build web`, all 3 GitHub Actions workflows (`47998329940`, `47998329856`, `47998330078`), and Vercel Preview (`AYucXkvgE1DJNya2dKcJxcX7bzsk`) Ready | Owner approval of exact SHA `46fec693435601d94c4ab0d7ab6368ccc18990ab` -> mark PR #219 Ready, merge to `main`, run protected Hosting rollout & verify live manifest |
| **Still open (human/ops or held from production)** | Live **Equipment Centre** rollout (UI/flow built & preview-tested on PR #219, fail-closed in production pending Firestore rules, IT custom-claim roles, synthetic dual-account & physical phone camera acceptance), `C12` (`/communicationAccess/{uid}` live grants + repo `firestore.rules`/`storage.rules` sync), `C07` (conversation file attachments), `C08` (Communication -> Planner task with source link), class removal discoverability follow-up | Equipment prototype intentionally gated out of production build (`GradeFlowExistingProjectPreview.enabled`); backend/rule/role changes & real pupil writes untouched | Approve `/communicationAccess`, Storage/Equipment backend provisioning + physical device acceptance, or schedule follow-up post-release |
| **Explicitly deferred** | `P06` (custom behaviour category editor beyond 10 fixed categories), `W05` (full whiteboard auto-collapse customization), `W06` (external web stock/GIF search API beyond local SVG stickers), `C10` (AI catch-up/draft reply), `S06` (independent projection security/same-origin credential isolation), cloud multi-device sync for dated cover handovers, cover PDF cosmetic polish | Preserved visibly as deferred so consolidated release ships cleanly without unapproved cost/risk | Revisit post-release only with explicit scope/cost approval |

