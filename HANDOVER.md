# GradeFlow / InstructOS handover

Shared checkpoint for ChatGPT, Work, Codex and Antigravity. Sessions with access to the private repo can read this file. Sessions with write access can update it after a verified checkpoint.

## Checkpoint — 2 December 2026 (Taiwan · Updated Checkpoint A2)

- Implementation branch: `commercial-basic/teacher-journey-parity` (unchanged)
- Implementation commit: `e952e723e8c092d046bc9e6fd4070b6ace739a17` (untouched; follows `edd9ba343dcbae1d19d28d3b00f34bc2551dbd6e`)
- Isolated Communication design preview branch: `preview/communication-review-antigravity-20261202`, commit `2dfdc26b8916f7967676246a5d0a88b86e96e2ad` (design review only; stopped before integration)
- Integrated classroom baseline: [PR #190](https://github.com/gastonstuart-lab/Gradeflow/pull/190), commit `a5f927f`
- Deployment status: No merge, no deploy, and no live Firebase Auth, Firestore rules, Functions, or Hosting changes. `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION` remains `false` (disabled); checked-in `firestore.rules` and `firestore.staging.rules` are unchanged.
- Teacher pilot: [#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196). Timetable validation: [#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195) (implemented on branch; awaiting pilot/owner review). Handover automation discovery: [#197](https://github.com/gastonstuart-lab/Gradeflow/issues/197). Communication review: [#198](https://github.com/gastonstuart-lab/Gradeflow/issues/198).

## Everyday Staff Communication Preview (`preview/communication-review-antigravity-20261202` @ `2dfdc26`)

- **Preview access (isolated, fictional data only, zero Firebase writes):**
  - Live HTML review preview: [Open Everyday Staff Communication Preview](https://htmlpreview.github.io/?https://github.com/gastonstuart-lab/Gradeflow/blob/preview/communication-review-antigravity-20261202/review-hub/communication-preview.html)
  - Preview file on GitHub: [review-hub/communication-preview.html](https://github.com/gastonstuart-lab/Gradeflow/blob/preview/communication-review-antigravity-20261202/review-hub/communication-preview.html)
  - Design review & revised shipping plan: [docs/design/communication-design-review.md](https://github.com/gastonstuart-lab/Gradeflow/blob/preview/communication-review-antigravity-20261202/docs/design/communication-design-review.md)
  - Open locally without touching `commercial-basic/teacher-journey-parity`:
    ```powershell
    git fetch origin preview/communication-review-antigravity-20261202
    git show origin/preview/communication-review-antigravity-20261202:review-hub/communication-preview.html > $env:TEMP\gradeflow-comm-preview-v3.html
    Start-Process $env:TEMP\gradeflow-comm-preview-v3.html
    ```
- **Verified interactively in headless Chrome across Desktop (`1440×900`), Tablet (`1280×800`), and Phone (`390×844`) — 19/19 passed, 0 console/page errors, Light & Dark, EN & 繁體中文:**
  1. **Teacher ↔ Teacher (1:1):** Routine follow-up & reply (`Ms. Claire Lin` ↔ `Ms. Mei Lin`) + `+ New 1:1` picker scoped strictly to provisioned staff accounts.
  2. **Department Space:** `Science Department` assessment instructions discussion + canonical `Science_Term2_Assessment_Instructions.pdf` open in side PDF inspector and indexed in `Shared documents`.
  3. **Admin → All Staff & Confidential 1:1:** Ordinary All-Staff notices require no acknowledgement unless explicitly opted in; Admin Confidential 1:1 delivers privately to one teacher with audience preview before sending.
  4. **Class Attendance → Restricted Follow-Up → Office View:** From `Class 7B → Students & Attendance` (8 approved Class Workspace tool cards preserved), teachers record fictional late/absent students and send minimal follow-ups reusing recorded attendance (duplicate send locked). Dedicated **Office View** (`Ms. Rachel Ho`) receives, replies, and marks **Handled** (synced back to Teacher Inbox & Class 7B Attendance). Student details stay excluded from general/department threads, Teach Mode projection, and generic notification previews.
  5. **Secondary edge coverage preserved:** Timetable v1 → v2 correction, unauthorized deep-link & Office View denial (`Mr. Leo Wu`), Wi-Fi drop & idempotent retry, revoked PDF, and empty inbox state.
  - Revised shipping order documented in `docs/design/communication-design-review.md`: **Slice B1** (Admin Notices + Confidential 1:1 + notification shade redaction) → **Slice B2** (Provisioned 1:1 Colleague Messaging, moved up per 2 Dec direction) → **Slice C** (Department & Class spaces + canonical PDFs) → **Slice D** (Restricted Attendance Follow-Up & Office View) → **Slice E** (Private School Pilot).

## Implementation verification evidence (`e952e723e8c092d046bc9e6fd4070b6ace739a17`)

- **Timetable inline validation ([#195](https://github.com/gastonstuart-lab/Gradeflow/issues/195)):** `flutter analyze` passed (0 issues, 23.2s); **61/61** focused Flutter/Dart tests passed across 10 files including 6 new synthetic XLSX/UI tests in `test/timetable_time_validation_test.dart`; Functions lint/build/unit tests **5/5** passed.
- **Prior emulator & E2E evidence (retained; no rules/Functions/auth files changed since `edd9ba3`):** Local Auth + Firestore + Functions emulator checks (`edd9ba3`) passed `recordClassroomParticipation` + Dart readback decode across all 3 Base64URL padding cases (`mod 3 = 0, 1, 2`), teacher isolation, and checked-in `firestore.rules` containment. Desktop Playwright E2E (`2049287`) passed the full commercial new-teacher journey.

## Blockers and unresolved pilot criteria

1. **Communication design review (current stop gate — [#198](https://github.com/gastonstuart-lab/Gradeflow/issues/198)):** Owner review of the 4-journey everyday preview (`review-hub/communication-preview.html` @ `2dfdc26`), Teacher Inbox + Office View split, restricted attendance workflow, and revised B1 → B2 → C → D shipping order before starting Slice B1 Flutter/emulator integration.
2. **Cloud participation rules & bootstrap (Red / owner approval required):** Review and approve `docs/releases/cloud-participation-firestore-rules-proposal.md` before changing `firestore.rules`, adding `ensureClassroomParticipationPeriod`, replacing `"fictional classroom"` copy in `lib/os/surfaces/classroom_surface.dart:99`, or enabling `GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION`.
3. **Private teacher pilot gate ([#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196)):** Two-teacher independent authenticated emulator rehearsal, legacy/synthetic route audit from the current shell, and owner-approved onboarding/Auth policy remain open.

## Next action

- **Owner review on [#198](https://github.com/gastonstuart-lab/Gradeflow/issues/198):** Review the live 4-journey preview (`preview/communication-review-antigravity-20261202` @ `2dfdc26`) and approve the **Teacher Inbox + Office View** workflow and **B1 → B2 → C → D** build order to unlock isolated emulator-backed Slice B1 implementation.
- **Parallel engineering on `commercial-basic/teacher-journey-parity` (if prioritized before Slice B1):** Run the two-teacher independent authenticated local-emulator pilot verification and shell route audit required by [#196](https://github.com/gastonstuart-lab/Gradeflow/issues/196) while keeping cloud participation disabled and live Firebase untouched.

## Updating this handover

Read this file before starting. Verify the implementation branch and full SHA, then use the linked issue or PR for task context. Update this file with the new implementation SHA, changed behavior, test evidence, deployment status, blockers, and one next task. Keep the handover on `docs/shared-handover` so its updates do not move the implementation checkpoint. Keep student data and credentials out of GitHub.
