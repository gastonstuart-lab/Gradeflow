# GradeFlow / InstructOS handover

Shared checkpoint for ChatGPT, Work, Codex and Antigravity. Sessions with access to the private repo can read this file. Sessions with write access can update it after a verified checkpoint.

## Checkpoint — 2 December 2026 (Taiwan · A3 Frozen, Local Slice B1, Classroom Mode Architecture Alignment)

- Implementation branch: `commercial-basic/teacher-journey-parity` (unchanged)
- Implementation commit: `e952e723e8c092d046bc9e6fd4070b6ace739a17` (untouched; follows `edd9ba343dcbae1d19d28d3b00f34bc2551dbd6e`)
- Frozen & approved Communication Centre preview: `preview/communication-review-antigravity-20261202`, local commit `1798b712af6dc6ab508bbabd3553e0e8c6fb5d8e` (unpushed local checkpoint; remote at `2dfdc26`; **direction frozen & approved — no redesign**)
- Isolated local Slice B1 (School Notices): worktree `C:\Users\stuar\.gemini\antigravity\scratch\Gradeflow-slice-b1`, branch `feat/comm-slice-b1-notices`, local commit `4a114761c6833b2ebb06b1e63c3082abfb9cb746` (unpushed; 10/10 real local Auth+Firestore emulator security/persistence checks passed, 7/7 Flutter tests passed, `flutter analyze` 0 issues)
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
6. **Toolchain Compatibility (Flutter SDK vs. `google_fonts 6.2.1`):**
   - Root cause verified: CI pins **Flutter `3.38.0` / `3.38.7`** (Dart 3.10), while this PC has **Flutter `3.41.9`** (Dart 3.11.5), which rejects a `const` `FontWeight` map in locked `google_fonts 6.2.1`.
   - Smallest reproducible fix: Pin local dev to **Flutter `3.38.7`** (side-by-side or via FVM) to match CI with zero `pubspec.yaml`/`pubspec.lock` churn. Defer upgrading `google_fonts` until a dedicated toolchain PR updates CI and all dev machines together.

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

1. **Local Flutter SDK alignment:** Install/pin Flutter `3.38.7` alongside `3.41.9` on this PC to unblock full Flutter-web-in-Chrome builds and legacy widget tests importing `google_fonts 6.2.1`.
2. **Approval before Phase 1A POC or Slice B2:** Awaiting owner confirmation on whether to run the **Classroom Display Phase 1A POC** in parallel with **Communication Slice B2**, or finish **Slice B2** first.
3. **Cloud participation rules & pilot gate ([#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196)):** Remain open on their own tracks; production `firestore.rules` remains untouched.

## Updating this handover

Read this file before starting. Verify the implementation branch and full SHA, then use the linked issue or PR for task context. Update this file with the new implementation SHA, changed behavior, test evidence, deployment status, blockers, and one next task. Keep the handover on `docs/shared-handover` so its updates do not move the implementation checkpoint. Keep student data and credentials out of GitHub.
