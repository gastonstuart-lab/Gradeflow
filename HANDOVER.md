# GradeFlow / InstructOS handover

Shared checkpoint for ChatGPT, Work, Codex and Antigravity. Sessions with access to the private repo can read this file. Sessions with write access can update it after a verified checkpoint.

## Checkpoint — 2 December 2026 (Taiwan)

- Implementation branch: `commercial-basic/teacher-journey-parity`
- Implementation commit: `2049287eccad161495648cb34f52c172f5f70efb` (verified desktop push and clean Surface checkout)
- Integrated classroom baseline: [PR #190](https://github.com/gastonstuart-lab/Gradeflow/pull/190), commit `a5f927f`
- Teacher pilot: [#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196). Timetable validation: [#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195). Handover automation discovery: [#197](https://github.com/gastonstuart-lab/Gradeflow/issues/197).

## Evidence and next task

The desktop recorded one passing Playwright journey against local Firebase emulators covering email signup, class and roster setup, timetable sync and fresh-browser hydration, grade persistence, and XLSX download. Messages changes were limited to Firestore access restrictions. The Messages UI upgrade remains open.

Next, verify the exact implementation commit with Flutter analysis, focused Dart tests, Functions build and tests, and emulator coverage for the opt-in cloud participation path, including owner isolation and readback. Record results and unresolved pilot criteria before proposing release. Preserve the approved Home, Planner, Classroom and Teaching Studio designs. Production Auth, Firestore rules, Functions and Hosting changes require owner approval.

## Updating this handover

Read this file before starting. Verify the implementation branch and full SHA, then use the linked issue or PR for task context. Update this file with the new implementation SHA, changed behavior, test evidence, deployment status, blockers, and one next task. Keep the handover on `docs/shared-handover` so its updates do not move the implementation checkpoint. Keep student data and credentials out of GitHub.
