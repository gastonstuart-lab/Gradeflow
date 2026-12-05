# Personal shortcut shelf · 6 December 2026

## Goal and owner authorization

Replace the oversized Within reach cards with the icon shelf and personal library refined with Stuart in this chat. His instruction, “let's get this done and onto the live app”, authorizes implementation and the scoped release. Keep unrelated recovery PRs #207/#208 separate; this branch starts at main `7b24707`.

## Approved design and scope

- Single labelled icon strip, native swipe/trackpad scrolling, arrow alternatives and a thin teal scroll thumb. Small plus and expand controls remain in the heading.
- Edit mode and long-press entry; selected-item move/unpin actions, pointer drag, keyboard-operable alternatives. A collapse control hides the shelf for presentation.
- Expanded responsive library with search by name/address/category and All/Pinned/category filters. Ordinary mode shows icons and names only. Manage selects one link and shows one contextual pin/unpin/edit/delete bar.
- Personal links: HTTP(S) addresses, short names, selectable icons, website favicon with fallback, or a decoded/resized personal image; Fit/Fill, category and pin choices. Add, rename, reorder and remove categories; category removal preserves links under Uncategorised. Built-in tools are retained and can be unpinned.
- Saved changes and Undo; explicit error/reload on save failure or revision conflict. The existing built-in callbacks retain current-class context. Personal sites open in a new tab.
- Shorten redundant desktop hero text and title size to give the agreed shelf room. Preserve header, class selector/rail, timetable, calendar, Planner, dock and existing tool routes.

## Data and security review

Uses only `/users/{authenticatedUid}/personalLinks/library`, covered by the existing private owner namespace. Firebase database `(default)` is Standard edition in asia-east1; metadata confirms PITR, scheduled backups and deletion protection. There are no rule, IAM, auth, bucket, Function, dependency, grade, roster or deployment-workflow edits.

The cloud store verifies the current Firebase UID before/after reads and before transaction writes. A server read is required; a failed cloud request never becomes a local-only save. A transaction compares the persisted revision with the loaded revision, rejecting a stale device rather than overwriting it. The view checks account identity again after asynchronous work; dialogs are guarded on account change. Unknown schema/owner and malformed libraries fail closed.

Images are selected as PNG/JPG/WebP, limited to 2 MB input/16 megapixels, decoded, reduced proportionally to at most 96 px and re-encoded as PNG without original metadata. Each thumbnail is limited to 30 KB; the library is bounded to 200 links, 40 categories and a 600 KB encoded payload. Small images travel with the owner document, avoiding an unprovisioned Storage bucket. Website icons request only the selected site's `/favicon.ico` in the browser, with an icon fallback; there is no backend fetch or third-party metadata service.

Existing private rules permit owners to edit their own subtree without enforcing these content limits. Client bounds protect normal operation, not malicious owner self-writes; other teachers remain excluded by authenticated path ownership. No school-wide or shared links are introduced.

## Verification and release evidence

New controller/model/widget regressions are registered in the existing `os_shell_surfaces_test.dart`, so the established candidate release checks execute them without workflow changes. The existing emulator rules job gains explicit private-link path tests for owner access and cross-owner/unauthenticated GET/list/create/update/delete denial.

Local initial tests exposed one invalid mutable-fixture assumption and a 13 px narrow-screen library header overflow. The fixture was corrected and header actions now wrap. The next pass: **31 tests passed**, including existing Home navigation/class-context/Planner/dock tests and nine new shortcut regressions. Subsequent tests add real drag/move and category rename/removal/undo coverage; their final results, full analysis, exact-commit cloud checks, preview review and release receipt are recorded in the PR.

The scoped local run reached **36 PASS** after duplicate-link recovery and image/header checks were added. Full repository analysis reports **No issues found**; subsequent changed-file analysis results and exact-commit cloud evidence are in the PR.

Actual synthetic Flutter browser review passed shelf/library appearance, one selected Unpin action, add/unpin/repin, personal-link management and reload/re-enter-demo recovery. A real image upload exposed that Flutter web's encoded `ImageDescriptor.width/height` are unsupported, although native tests pass. The implementation now reads bounded PNG/JPEG/WebP headers before using the supported image codec, retaining aspect ratio and existing limits. Added real bundled-PNG and malformed/oversized-header regressions. A local Chrome unit harness stalled before executing its test and was stopped; no Chrome unit pass is claimed. The corrected hosted image flow must pass before publication.

No mockup is used as evidence of Firebase persistence. Synthetic preview state is explicitly local and user-scoped. Production persistence and account isolation require the separate authenticated evidence. Physical touch hardware and school projector testing remain useful follow-up acceptance; pointer and keyboard tests do not establish those hardware results.

## Release and rollback

Publish through the existing protected Stage 2 workflow with the current Classroom V2, grading and participation flags preserved. Review the exact source, completed checks and a rollback Hosting clone before cutover. Do not use a synthetic Vercel bundle as the production artifact. Record deployed manifest/hash and smoke-test the signed-in shelf after publication. Existing database-backup/production-environment gates are retained.

A Hosting rollback restores the prior app without deleting any link library or academic data. No migration, cleanup or school-record write is needed. The new preferences remain available if the feature is released again.

## Deliberately later

Sharing, class-specific collections, nested folders, automatic rearrangement, import/export and AI suggestions are outside this release. The first release does not change the remaining Home tool workflows.
