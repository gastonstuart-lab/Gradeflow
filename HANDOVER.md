# GradeFlow / InstructOS handover

Shared checkpoint for ChatGPT, Work, Codex and Antigravity. Sessions with access to the private repo can read this file. Sessions with write access can update it after a verified checkpoint.

## Checkpoint — 2 December 2026 (Taiwan)

- Implementation branch: `commercial-basic/teacher-journey-parity`
- Implementation commit: `e952e723e8c092d046bc9e6fd4070b6ace739a17` (pushed and clean; follows `edd9ba343dcbae1d19d28d3b00f34bc2551dbd6e`)
- Integrated classroom baseline: [PR #190](https://github.com/gastonstuart-lab/Gradeflow/pull/190), commit `a5f927f`
- Deployment status: No merge, no deploy, and no live Firebase Auth, Firestore rules, Functions, or Hosting changes. `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` remains `false` (disabled); checked-in `firestore.rules` and `firestore.staging.rules` are unchanged.
- Teacher pilot: [#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196). Timetable validation: [#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195) (implemented on branch; awaiting pilot/owner review). Handover automation discovery: [#197](https://github.com/gastonstuart-lab/Gradeflow/issues/197).

## Changed behavior (`e952e723e8c092d046bc9e6fd4070b6ace739a17`)

- **Timetable inline time validation & correction ([#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195)):**
  - `lib/services/timetable_import_plan.dart`: Added non-persisted `TimetableImportDraft`, `TimetableDraftLesson`, `TimetableTimeIssue`, and `TimetableImportPlan.draftFromGrid(...)` reusing the existing `#178` parser. Collects all recoverable time errors at once (end at/before start, overlapping lessons for the same teacher/schedule/day, invalid or missing times), distinguishes legitimate adjacent periods (`end == next start`) and parallel classes on distinct teacher schedules from real conflicts, and never silently guesses or auto-shifts school times. Strict `fromGrid(...)` / `toPlan()` continue to fail closed.
  - `lib/services/home_weekly_timetable_service.dart`: Added `inspectDraftBytes(...)`, extended `timetableSheetNames(...)` for long-form multi-teacher sheets, and added optional `validatedLessons` to `importForTeacher(...)` (re-validating via `TimetableImportPlan.validate` while preserving original workbook bytes untouched).
  - `lib/components/timetable_import_dialog.dart` & `lib/screens/school_data_inbox_screen.dart`: Updated the existing Planner/Home/Inbox import review dialog to highlight all invalid/conflicting rows inline with day, period, class, original workbook time, and conflicting period/range; allow live start/end editing with immediate revalidation, optional teacher-initiated `Apply to all Period X`, and in-place `Replace workbook`; require explicit confirmation once valid; and preserve existing saved timetable/selection on cancel, invalid input, or failed save with in-place retry.
  - `test/timetable_time_validation_test.dart`: Added 6 synthetic in-memory XLSX and widget regression tests covering backwards periods, overlaps, multiple errors at once, valid adjacent periods, distinct teacher schedules, inline edit + live revalidation + save/reload + unchanged original bytes, cancel, workbook replacement, failed-save retry, and teacher-initiated period-group apply.
- **Carried forward from `edd9ba343dcbae1d19d28d3b00f34bc2551dbd6e`:** Cloud Function `scopeKey` Base64URL padding fix (`functions/src/classroom_participation.ts`), checked-in `functions` test script (`functions/test/classroom_participation.test.mjs`), Dart cross-language readback tests (`test/cloud_participation_readback_test.dart`), and owner-reviewable Firestore rules/bootstrap proposal (`docs/releases/cloud-participation-firestore-rules-proposal.md`).

## Verification evidence (`e952e723e8c092d046bc9e6fd4070b6ace739a17`)

- **Flutter analysis — PASS:** `flutter analyze` passed with 0 issues (`No issues found!`, 23.2s).
- **Focused Dart / Flutter tests — PASS (61/61):** 10 focused test files passed (`timetable_time_validation_test`, `timetable_import_dialog_test`, `timetable_reliability_test`, `home_weekly_timetable_service_test`, `user_timetable_cloud_store_test`, `time_slot_timetable_test`, `school_data_inbox_screen_test`, `planner_teaching_workspace_test`, `home_teaching_class_context_test`, `cloud_participation_readback_test`).
- **Cloud Functions lint, build, and unit tests — PASS (5/5):** `npm --prefix functions run lint` (`tsc --noEmit`) and `npm --prefix functions test` (`tsc` + `node --test test/classroom_participation.test.mjs`) passed with 0 errors.
- **Prior emulator & E2E evidence (retained; no rules/Functions/auth files changed since `edd9ba3`):**
  - Local Firebase Auth + Firestore + Functions emulator checks (`edd9ba3`): `recordClassroomParticipation` + Dart readback decode passed across all 3 Base64URL padding cases (`mod 3 = 0, 1, 2`), teacher data isolation passed, checked-in `firestore.rules` confirmed closed on `gradingPeriodBooks/**` and `/schools/.../communicationChannels/**`.
  - Desktop Playwright E2E (`2049287`): Passing local-emulator new-teacher journey covering email signup, class/roster setup, timetable sync and fresh-browser hydration, grade persistence, and XLSX download.

## Blockers and unresolved pilot criteria

1. **Cloud participation rules & bootstrap (Red / owner approval required):** Review and approve `docs/releases/cloud-participation-firestore-rules-proposal.md` before changing `firestore.rules`, adding `ensureClassroomParticipationPeriod`, replacing `"fictional classroom"` copy in `lib/os/surfaces/classroom_surface.dart:99`, or enabling `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION`.
2. **Private teacher pilot gate ([#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196)):** Two-teacher independent authenticated emulator rehearsal (including `#195` timetable correction, seating, grade save, reload, XLSX reopen, failed-save/retry, and cross-teacher isolation), legacy/synthetic route audit from the current shell, and owner-approved onboarding/Auth policy remain open.
3. **Messages:** Firestore containment is verified closed; Messages UI and reviewed school/channel rules remain open.

## Next action

Run the two-teacher independent authenticated local-emulator pilot verification and shell route audit required by [#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196) on `commercial-basic/teacher-journey-parity` (exercising `#195` inline timetable correction, class/roster/seating/grade persistence, reload/XLSX reopen, failed-save retry, and cross-teacher isolation with synthetic accounts), while awaiting owner review of `docs/releases/cloud-participation-firestore-rules-proposal.md`. Keep cloud participation disabled and make no merge, deployment, or live Firebase changes.

## Updating this handover

Read this file before starting. Verify the implementation branch and full SHA, then use the linked issue or PR for task context. Update this file with the new implementation SHA, changed behavior, test evidence, deployment status, blockers, and one next task. Keep the handover on `docs/shared-handover` so its updates do not move the implementation checkpoint. Keep student data and credentials out of GitHub.
