# GradeFlow / InstructOS handover

Shared checkpoint for ChatGPT, Work, Codex and Antigravity. Sessions with access to the private repo can read this file. Sessions with write access can update it after a verified checkpoint.

## Checkpoint — 2 December 2026 (Taiwan · A3 Frozen, Local Slice B1, Classroom Mode Architecture Alignment)

- Implementation branch: `commercial-basic/teacher-journey-parity` (unchanged)
- Implementation commit: `e952e723e8c092d046bc9e6fd4070b6ace739a17` (untouched; follows `edd9ba343dcbae1d19d28d3b00f34bc2551dbd6e`)
- Frozen & approved Communication Centre preview: `preview/communication-review-antigravity-20261202`, local commit `1798b712af6dc6ab508bbabd3553e0e8c6fb5d8e` (unpushed local checkpoint; remote at `2dfdc26`; **direction frozen & approved — no redesign**)
- Isolated local Slice B1 (School Notices): worktree `C:\Users\stuar\.gemini\antigravity\scratch\Gradeflow-slice-b1`, branch `feat/comm-slice-b1-notices`, local commit `4a114761c6833b2ebb06b1e63c3082abfb9cb746` (unpushed; 10/10 real local Auth+Firestore emulator security/persistence checks passed, 7/7 Flutter tests passed, `flutter analyze` 0 issues)
- Isolated local Phase 1A Classroom Display POC: worktree `C:\Users\stuar\.gemini\antigravity\scratch\Gradeflow-display-poc`, branch `feat/classroom-display-phase1a-poc`, local commit `1f1b602ff6e27a4c61ddc0f0bef8c2a200b544a7` (unpushed; 43/43 Flutter 3.38.0 sync + regression tests passed, `flutter analyze` 0 issues, 6/6 dual-tab Chrome BroadcastChannel protocol checks passed at `0–6 ms` ack latency)
- Integrated classroom baseline: [PR #190](https://github.com/gastonstuart-lab/Gradeflow/pull/190), commit `a5f927f`
- Deployment status: No merge, no deploy, and no live Firebase Auth, Firestore rules, Functions, or Hosting changes. `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` remains `false` (disabled); checked-in `firestore.rules` and `firestore.staging.rules` are unchanged.
- Active issues: [#198](https://github.com/gastonstuart-lab/Gradeflow/issues/198) (Communication Centre), [#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196) (Private teacher pilot gate), [#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195) (Timetable validation), [#197](https://github.com/gastonstuart-lab/Gradeflow/issues/197) (Handover automation discovery).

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
  - **Real dual-tab Chrome `BroadcastChannel` wire-protocol test (`verify_dual_tab_broadcast.mjs`, 2 real headless Chrome tabs on `127.0.0.1`):** **6/6 passed** (`lateJoinRecovered`, `staleDropped`, `displayRefreshRecovered`, `teacherRefreshEpochAccepted`, `timeoutAutoBlanked`, `endSessionBlanked`), measured cross-tab ack latencies **`0–6 ms`** (`[5, 6, 0, 0] ms` across 4 acks).
- **Honest Limits & Still Untested (do not treat as verified yet):**
  - **Dave's browser-storage challenge CONFIRMED in real Chrome:** `sameOriginBrowserStorageStillAccessibleInDevTools: true`. Branching before `FirebaseService.maybeInitialize()` and `AppProviders` prevents Flutter/Dart from hydrating private services or reading Auth/Firestore, **but does NOT erase same-origin `localStorage`/`IndexedDB` at the browser-origin level** if someone opens DevTools or navigates the display tab. Full credential isolation requires either a separate origin/unauthenticated browser profile or Milestone 2 independent-device remote display (`displaySessions/{sessionId}` with a short-lived display-only token on an unauthenticated classroom PC).
  - **Compiled Flutter Web dual-tab E2E (`/display/:sessionId`):** `flutter test --platform chrome` timed out at 120s during initial Flutter web SDK DDC compile, so `WebBroadcastClassroomDisplayTransport` (`dart:js_interop`) is verified by `flutter analyze` (0 issues) + the dual-tab Chrome protocol harness; a compiled `flutter build web` dual-tab E2E + Auth emulator check remains pending.
  - **Communication Slice B2:** Slice B1 (`4a11476`) remains untouched; Slice B2 (1:1 Colleague Messaging) is next on Track 1.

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
