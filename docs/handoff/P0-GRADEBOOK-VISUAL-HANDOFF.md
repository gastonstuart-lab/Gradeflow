# P0 Native Gradebook visual fix: WIP handoff (9 December 2026)

**WIP branch:** `wip/p0-gradebook-visual-handoff` (based on `fix/p0-native-period-gradebook-recovery` @ `de8cd84`)
**PR:** #226 (draft, REJECTED visually). **Do not merge. Do not deploy. Do not push to the PR branch yet.**
**Authority:** `origin/docs/shared-handover:HANDOVER.md`, section "BLOCKING VISUAL REJECTION — PR #226 (9 December 2026)". Also `AGENTS.md`.

## Goal
Fix the Gradebook layout only. Keep every grading adapter, policy, save/undo, archive, participation and export contract exactly as it is. Get Stuart's approval on screenshots BEFORE any release build or full CI run.

## What this WIP changes (layout only)
- `lib/screens/period_gradebook_workspace.dart`: removed the tall stacked `_periodControls()` block and the idle "Grading period ready · N editable assessments" line. Now passes structured props to `NativeGradebookView`: `periods`, `selectedPeriodId`, `periodBusy`, `periodError`, `calendarYearLabel`, `onSelectPeriod`, `onStartNewPeriod`, `onEditCalendar`, `onRecoverRollover`, `onReloadPeriod`.
- `lib/screens/native_gradebook_screen.dart`:
  - Adds 26px left padding when the floating Quick Navigator edge handle is showing. It reads `GradeFlowOSController` (optional provider), `kQuickNavigatorPinBreakpoint`, `navigatorPinned` and `presenterMode`.
  - Desktop/Surface (≥700px wide): one header row (Back, title/class, period dropdown, New grading period when ≥1120px, Private participation, Export Excel / Export historical Excel, and a `⋮` More menu holding Calendar, Reload and New period on narrower widths). One compact teal status bar with no duplicate period label. One toolbar `Wrap`. One row with Search, hint and the "Save unfinished entries" slot. Dense `DataTable`: 40px header, 42px rows, Exam and assessment headers centred over the `- [score] +` controls.
  - Mobile (<700px): single-row header (Back, title, Export, `⋮`). The `⋮` menu holds Participation, New period, Calendar, Reload, Undo, Fill column, GPA/Exam split, Category weights, Add assessment, Paste and Save unfinished. Below that: a compact period dropdown with a teal split pill, a single horizontally scrolling category chip strip, compact search, and a table that fills the rest of the screen and scrolls internally (`pinnedCardLayout = maxHeight >= 460`).
  - Alerts only appear for an error or a pending rollover (Recover rollover). A progress bar only appears while busy.
  - Keeps `Scaffold.backgroundColor == Colors.transparent` when `TeacherAppearanceOverlay.showsWorkspaceWallpaper` is true.
- `test/native_period_gradebook_recovery_test.dart`: the responsive test now covers 1440×900, 1280×800, 390×844 and 360×800 in light and dark themes. It checks that the edge handle doesn't overlap the Card, that there is no idle status text, that the chips and table header are visible, and that enough complete rows are visible: at least 10, 8, 3 and 3 respectively. It also checks that the mobile `⋮` menu can reach the moved actions.
- `docs/handoff/p0-gradebook-visual-acceptance.mjs`: copy of the emulator + Playwright script. It seeds populated grades: numeric values, an explicit `0` on syn-02 Quizzes, and a blank on syn-03 Quizzes. It captures `after_v2_*` screenshots at all 4 sizes before rollover, opens the overflow menu, rolls over, then captures the archived period at 1280×800. **Before running it, edit the `repoRoot` and `outDir` constants at the top to match the desktop paths.**

## Verification status
- `flutter analyze --no-pub lib test`: **No issues found** (before the last 3 fixes below; re-run it).
  - Note: a plain `flutter analyze` from the repo root picks up about 41 bogus errors under `staging-tests/node_modules/gradeflow-e2e/`. These are not our code. Use `flutter analyze --no-pub lib test`.
- First run of the 4 focused test files: 39 passed, 3 failed:
  1. `period_gradebook_workspace_test.dart` "archived gradebook is read only…": RenderFlex overflowed by 2px in the archived column header (the 2-line header in a 34px heading row).
  2. `native_period_gradebook_recovery_test.dart` "full 20-student workflow…": "Edit category weights" ended up off-screen (x≈1750) because the desktop toolbar was a horizontal scroller and the test font is wide.
  3. `native_period_gradebook_recovery_test.dart` "responsive layout…": "Summary" chip not found on mobile because the lazy `ListView` never built it.
- **Fixes applied but NOT yet re-tested:** heading row is now 40px with tight line height on the archived and editable tables; the desktop toolbar is now a `Wrap`; the mobile chip strip is now an eagerly built `SingleChildScrollView(Row)`.
- NOT done yet: debug emulator build, Playwright run, screenshots.

## Next steps (in order)
1. Run `flutter analyze --no-pub lib test`.
2. Run:
   `flutter test --no-pub --dart-define=GRADEFLOW_LIVE_CLASSROOM_V2=true --dart-define=GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true --dart-define=GRADEFLOW_CLOUD_GRADING_PERIODS=true test/native_period_gradebook_recovery_test.dart test/period_gradebook_workspace_test.dart test/connected_academic_classroom_test.dart test/classroom_surface_test.dart`
   Fix any failures in the two screen files only.
   - Warning: if the desktop toolbar `Wrap` wraps to 2 rows at 1280px with real fonts, that brings back a rejection item. Check it in the screenshots.
3. Build the debug emulator app. Do NOT pass `GRADEFLOW_LIVE_CLASSROOM_V2=true` together with the emulator flag, or `lib/main.dart` blocks the app:
   `flutter build web --debug --no-wasm-dry-run --no-pub --dart-define=GRADEFLOW_V2_LOCAL_EMULATORS=true --dart-define=GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true --dart-define=GRADEFLOW_CLOUD_GRADING_PERIODS=true`
   If `build/web/teaching-studio` is missing, copy it from `teacher-tools-preview/dist`.
4. Run the script against the emulators:
   `$env:FUNCTIONS_DISCOVERY_TIMEOUT="60000"; .\staging-tests\node_modules\.bin\firebase.cmd emulators:exec --config firebase.staging.json --project demo-gradeflow-v2-staging --only auth,firestore,functions "node docs/handoff/p0-gradebook-visual-acceptance.mjs"`
   - Needs `staging-tests/node_modules` installed and the Playwright `chromium` browser.
   - The script assertions for syn-01 (Quiz 96 → GPA 91.50, Final 89.55 at 70/30) assume syn-01's other scores are Part 80, HW 100, CW 90 and Exam 85. The seed keeps those values for syn-01.
5. Look at all 5 screenshots and check them against the BLOCKING VISUAL REJECTION list:
   - the edge handle overlaps nothing
   - 1440×900 shows at least 10 complete rows, 1280×800 at least 8, 390×844 and 360×800 at least 3 each, plus chips and the table header
   - single header row and single toolbar row
   - no idle status text
   - Exam header lines up with its controls
   - 0 and `—` both visible
   - archived period is read only
6. **STOP. Show Stuart the screenshots.** Only after he approves: tidy up, commit onto `fix/p0-native-period-gradebook-recovery` (leave out `docs/handoff/` or remove it), push, let CI run, and update the PR #226 report. No merge.

## Constraints (from Stuart)
Save credits. No broad audits, no new features, no redesign, no unnecessary builds, no release build before approval, no merge, no production deploy. Do not touch `PeriodGradebookAdapter`, `GradebookWorkspace`, `functions/`, Firestore rules or schemas.

## Windows tool notes
In the agent sandbox, `flutter`, `git commit/push/fetch` and `firebase.cmd` need BypassSandbox (they fail with access denied or lock-file errors otherwise). `rg` is not installed; use `Select-String`.
