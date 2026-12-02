# GradeFlow / InstructOS handover

Shared checkpoint for ChatGPT, Work, Codex and Antigravity. Sessions with access to the private repo can read this file. Sessions with write access can update it after a verified checkpoint.

## Checkpoint — 2 December 2026 (Taiwan)

- Implementation branch: `commercial-basic/teacher-journey-parity` (unchanged)
- Implementation commit: `e952e723e8c092d046bc9e6fd4070b6ace739a17` (untouched; follows `edd9ba343dcbae1d19d28d3b00f34bc2551dbd6e`)
- Isolated Communication design preview branch: `preview/communication-design-review-20261202`, commit `226e6603a719fe8b2f9b6465e150b613ce0cd147` (design review only; stopped before integration)
- Integrated classroom baseline: [PR #190](https://github.com/gastonstuart-lab/Gradeflow/pull/190), commit `a5f927f`
- Deployment status: No merge, no deploy, and no live Firebase Auth, Firestore rules, Functions, or Hosting changes. `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` remains `false` (disabled); checked-in `firestore.rules` and `firestore.staging.rules` are unchanged.
- Teacher pilot: [#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196). Timetable validation: [#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195) (implemented on branch; awaiting pilot/owner review). Handover automation discovery: [#197](https://github.com/gastonstuart-lab/Gradeflow/issues/197).

## Communication design preview & route audit (`preview/communication-design-review-20261202` @ `226e660`)

- **Preview access (isolated, fictional data only, zero Firebase writes):**
  - Preview file on GitHub: [review-hub/communication-preview.html](https://github.com/gastonstuart-lab/Gradeflow/blob/preview/communication-design-review-20261202/review-hub/communication-preview.html)
  - Route audit & review notes on GitHub: [docs/design/communication-design-review.md](https://github.com/gastonstuart-lab/Gradeflow/blob/preview/communication-design-review-20261202/docs/design/communication-design-review.md)
  - Open locally without touching `commercial-basic/teacher-journey-parity`:
    ```powershell
    git fetch origin preview/communication-design-review-20261202
    git show origin/preview/communication-design-review-20261202:review-hub/communication-preview.html > $env:TEMP\gradeflow-comm-preview.html
    Start-Process $env:TEMP\gradeflow-comm-preview.html
    ```
  - Verified interactively in headless Chrome (`1440×900`, Light and Dark modes, 0 console/page errors): (1) search and confirm a school notice, (2) reply to a colleague (`Ms. Mei Lin`) with inline audience guardrail, (3) filter and reopen a class-shared document (`7B_Lab3_Safety_and_Rubric_v2.pdf`) with `"Who can see this document"` boundary inspection, (4) inspect visibility pills on every item (`Students: Never`, `Parents: Never`, `Private gradebooks: Isolated`), and (5) test the shortcut from `Class Workspace: 7B Science` (approved 8 tool cards preserved) into the 7B staff thread / 7B shared docs and back via `← Return to Grade 7 Science · 7B`.
- **Verified current & legacy route findings at `e952e72`:**
  - `/communication` (`CommunicationHubScreen`): Reached from OS Launcher, Home mini-app, OS Notification Shade, OS Widget Host, and Global System Shell. In cloud mode, `firestore.rules` intentionally denies `/schools/{schoolKey}/communicationChannels/{document=**}` (`allow read, write: if false`), showing `"Messages are not ready"` (`PERMISSION_DENIED`). Only 4 default text channels exist (`admin-alerts`, `all-staff`, `teaching-team`, `shared-files`); no colleague DM picker, no class-linked staff spaces, no real document reopen flow, and no per-item visibility badges. `OSAppRegistry` (`lib/os/os_app_model.dart:169`) still says `"Staff and student communication"`, which conflicts with the staff-only design and should be fixed before integration.
  - `/admin` (`AdminWorkspaceScreen`) + `admin-alerts`: Posts school alerts into `admin-alerts`, surfaced in the notification shade, but teachers cannot filter notices by urgency or confirm read-acknowledgement in Messages.
  - Legacy `/dashboard`: Redirects to `/os/planner` (`lib/nav.dart:114-118`); legacy right-rail communication preview cards (`CommunicationWorkspaceService`) are no longer mounted on the primary OS Home/Planner flow.
  - `/os/inbox` (`SchoolDataInboxScreen` / `"Knowledge Hub"`) & `OSAppId.files`: `/os/inbox` is a private teacher import inbox (timetables, rosters, exams, calendars, Drive), not shared staff documents. `OSAppId.files` (`route: null`) is not wired into `ClassSurface`, and `shared-files` is a text-only placeholder.
  - `/os/class/:classId` (`ClassSurface`; legacy `/class/:classId/*` redirects here): Displays 8 approved tool cards with no shortcut to class-linked staff communication or shared class documents; `/communication` does not yet accept `?classId=...` or `?tab=...` query parameters.

## Implementation verification evidence (`e952e723e8c092d046bc9e6fd4070b6ace739a17`)

- **Timetable inline validation ([#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195)):** `flutter analyze` passed (0 issues, 23.2s); **61/61** focused Flutter/Dart tests passed across 10 files including 6 new synthetic XLSX/UI tests in `test/timetable_time_validation_test.dart`; Functions lint/build/unit tests **5/5** passed.
- **Prior emulator & E2E evidence (retained; no rules/Functions/auth files changed since `edd9ba3`):** Local Auth + Firestore + Functions emulator checks (`edd9ba3`) passed `recordClassroomParticipation` + Dart readback decode across all 3 Base64URL padding cases (`mod 3 = 0, 1, 2`), teacher isolation, and checked-in `firestore.rules` containment. Desktop Playwright E2E (`2049287`) passed the full commercial new-teacher journey.

## Blockers and unresolved pilot criteria

1. **Communication design review (current stop gate):** Owner review of `review-hub/communication-preview.html` and `docs/design/communication-design-review.md` on `preview/communication-design-review-20261202` (confirm staff-only scope, `ClassSurface` shortcut placement, and school-membership Firestore/Storage rules) before any Communication integration.
2. **Cloud participation rules & bootstrap (Red / owner approval required):** Review and approve `docs/releases/cloud-participation-firestore-rules-proposal.md` before changing `firestore.rules`, adding `ensureClassroomParticipationPeriod`, replacing `"fictional classroom"` copy in `lib/os/surfaces/classroom_surface.dart:99`, or enabling `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION`.
3. **Private teacher pilot gate ([#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196)):** Two-teacher independent authenticated emulator rehearsal, legacy/synthetic route audit from the current shell, and owner-approved onboarding/Auth policy remain open.

## Next action

**Antigravity — next Communication assignment:** [Issue #198](https://github.com/gastonstuart-lab/Gradeflow/issues/198). Extend the isolated preview with the complete notices → class staff thread → shared document → return journey. Post the visual and test evidence on #198 and update this checkpoint. Preview/design work can proceed. Owner review of scope, visibility, class shortcut and the proposed authorization model is required before application integration or changes to Firebase. For engineering on `commercial-basic/teacher-journey-parity`, run the two-teacher independent authenticated local-emulator pilot verification and shell route audit required by [#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196) while keeping cloud participation disabled and live Firebase untouched.

## Updating this handover

Read this file before starting. Verify the implementation branch and full SHA, then use the linked issue or PR for task context. Update this file with the new implementation SHA, changed behavior, test evidence, deployment status, blockers, and one next task. Keep the handover on `docs/shared-handover` so its updates do not move the implementation checkpoint. Keep student data and credentials out of GitHub.