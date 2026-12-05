# Classroom grade entry after rollover · 5 December 2026

## Confirmed live problem

The owner approved one labelled fictional class, two invented pupils and participation tests in the live account. The new period successfully created 20 assessments. The classroom seat still displayed “No assessments yet. Add one in the full Gradebook.” Its Quick grade editor and Add score / Gradebook action used the original repository, while the new assessments were in the separate grading-period repository. For a class with old assessments this path could offer the original marks instead of the active-period assessments.

## Scoped correction

The seat's existing grade-entry section now checks for an existing active native period. It does not adopt records, create periods, migrate data or change any scores when opening the panel.

- Original/unadopted periods retain the original inline Quick grade editor and original gradebook action.
- Native periods identify the active period and route the same Add score / Gradebook button to the existing `PeriodGradebookWorkspace`. This reuses its established score services, revision checks, archive controls and export path. It does not introduce a second score writer or new calculation.
- Recheck on click, including when the panel initially found no native period: another device may have created or rolled over a period since it opened.
- Lookup errors, unresolved rollover, archived classes and owner mismatch block the new entry path instead of falling back to the original writer. Returning from the editor refreshes the classroom entry state.

The correction is limited to the classroom seat entry. Original routes, full Gradebook landing, grading formulas, rules, Functions, dependencies and approved room/Planner/Studio designs remain unchanged. Inline quick editing of native-period scores is not introduced; the existing period editor is the supported path.

## Verification

Local Flutter 3.38.0 (Dart 3.10), locked dependencies:

```text
flutter test --no-pub test/classroom_surface_test.dart test/period_gradebook_workspace_test.dart test/gradebook_workspace_test.dart
39 PASS
```

Seven new resolver/widget regressions are registered by the existing `classroom_surface_test.dart` entry point, so the current release CI runs them without workflow changes. They cover original/unadopted behavior without writes, active native selection and sealed-data preservation, owner/archive rejection, pending rollover, navigation into the actual period editor, original quick-entry callback, creation on another device before click, and failure without a legacy fallback. Initial test attempts used a legacy-only fixture with an invalid native category policy and an exact widget-type locator that excluded `FilledButton.icon`; the fixture and locator were corrected without weakening assertions.

Targeted static analysis and exact-commit cloud build outcomes are recorded in the draft PR. The scoped source is not deployed by this engineering pass. Further production publication remains an owner decision through the protected workflow.

## Completed live acceptance of the existing release

On live source `7b24707`, the labelled fictional class passed:

1. Two invented pupil records, test-only room and occupied-seat control restored after refresh.
2. A new named period confirmed 20 editable assessments; only the test class's initial period was archived.
3. Start a saved lesson with initial `100/100` and zero incidents.
4. Deduct once to `90/100`, refresh the whole browser, explicitly reopen the same lesson and recover `90/100`.
5. The independent Gradebook Saved participation reader showed first pupil `90`, second pupil `100`.
6. Undo from the classroom persisted `100`; the independent Gradebook reader showed `100/100` for both pupils.
7. With explicit owner permission, staff Messages reached its conversation-selection workspace. No conversation was opened and no message was sent.

These observations verify the existing live participation release, not this new grade-entry patch. The fictional class is retained for owner review. Real class marks, periods, attendance and seating were not modified; no fixture deletion or owner permission change was performed. No real pupil identifiers or staff message contents are included in this evidence.

## Review and rollback

Amber, draft-only classroom workflow fix. Review the active-period message and reuse of the existing period editor. Merge and production publication require the owner; no infrastructure or schema change is needed. A Git revert restores the former seat entry without deleting any period, mark, receipt or archive.
