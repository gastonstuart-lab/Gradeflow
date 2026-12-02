# GradeFlow Communication — Design Review, Integration Plan & Pilot Blueprint (#198)

- **Status:** Preview and integration design only (no merge, no app integration, no Firebase/Auth/Storage/Hosting changes, no real school data).
- **Implementation baseline preserved untouched:** `commercial-basic/teacher-journey-parity` at `e952e723e8c092d046bc9e6fd4070b6ace739a17`.
- **Preview lineage:** Extended from `preview/communication-workflow-refinements-20261202` (`54e44d4af13b05a84de20d167db6e598e7fab447`) on branch `preview/communication-review-antigravity-20261202`.
- **Clickable preview file:** `review-hub/communication-preview.html` (zero external dependencies, fictional data only, zero Firebase calls).

---

## 1. Independent Product Review (Teacher Between Lessons)

### Keep
- **Three stable jobs (`School notices`, `Messages`, `Shared documents`)**: Keeps critical school decisions out of chat threads so bell/room changes never get buried between periods.
- **Separate Read vs. Confirm I've read this**: Opening a notice marks it read once loaded; **Needs confirmation** remains visible until the teacher explicitly confirms once (idempotent, no toggle). Aggregate counts stay publisher-only.
- **Audience beside title and send/publish action**: Eliminates staff hesitation about accidentally messaging the wrong group or exposing notes to students/parents.
- **Strict scope discipline**: Deferring parent/student messaging, Drive sync, chat reactions/typing indicators, and silent timetable auto-edits protects trust and school data boundaries.

### Change First (Top Priority)
1. **Unify School Notices into a calm `Needs your attention` triage list → detail view with explicit versioned corrections (v1 → v2)**:
   - Replacing stacked full-body notice cards with a collapsible list + detail pane (and on-demand PDF inspector) lets a teacher scan unread/unconfirmed notices in seconds on a Surface or phone.
   - Adding a **substantive correction workflow** (v2 supersedes v1, displays a plain-language *What changed* banner, preserves the v1 confirmation timestamp in audit history, and explicitly requests fresh confirmation for v2) solves the real-world timetable-change hazard where a teacher confirmed an earlier bell/room time.
2. **Simplify the Class Workspace shortcut**:
   - Replacing the previous tall bordered banner above `"What do you need for this class?"` with a **single compact secondary row** (`Staff notes & shared documents`, one click into the 7B space defaulting to the 7B thread with a built-in `7B Documents` sub-tab and `← Return to Grade 7 Science · 7B`) keeps all 8 approved teaching tool cards prominent and uncluttered. The preview includes a side-by-side toggle so Stuart can compare both placements.
3. **Tab-owned left list**:
   - The left column shows items for the active tab (notices, threads, or documents) with clearly scoped search (`authorized notice titles`, `scoped thread names`, `authorized document titles`) instead of always showing chat channels on every tab.

### Defer for Pilot v1
- **1:1 Colleague DMs** (keep preview-only / Phase C2 until verified staff discovery & membership rules exist; class-linked + department spaces deliver the core coordination value without directory risk).
- **Multi-format inline previews (DOCX/XLSX)** — start with staff-shared **PDFs** only plus download fallback.
- **Message-body full-text search, global people discovery, cross-school workspaces, reminders/digests, and Drive sync**.

### Overlooked Workflows & Risks Highlighted
- **Classroom projection ("shoulder-surfing") leak**: `lib/os/os_notification_shade.dart:243` currently prints raw `alert.text` in the notification shade and routes teachers to `/admin` (`line 247`). Notices and messages must keep bodies, audience details, and private filenames out of generic notifications and projected Teach Mode surfaces.
- **Routine typo edit vs. substantive correction**: Editing a typo must not reset 28 staff acknowledgements (confirmation fatigue); changing a bell time or lab room must issue v2 and explicitly request fresh confirmation while keeping the v1 audit record and updating the canonical PDF.
- **Between-lessons flaky Wi-Fi & duplicate taps**: Client idempotency keys + explicit `Sending → Couldn't send (Retry) → Sent` states ensure replies and confirmations never duplicate or falsely claim delivery before durable server confirmation.

---

## 2. Existing Route, Entry-Point & Reuse Audit (`e952e72` + PR #148)

| Existing Surface / Code | Current Behavior (`e952e72`) | Target Integrated Behavior | Reuse / Migration Action |
| --- | --- | --- | --- |
| `OSAppRegistry` (`lib/os/os_app_model.dart:164-173`) | `OSAppId.messages` routes to `/communication`, `hideInTeachMode: true`, but description says `"Staff and student communication"`. | Staff-only copy: `"School notices, staff threads & shared PDFs"`. Keep `hideInTeachMode: true`. | **Fix copy before integration** (explicit migration item). |
| `OSNotificationShade` (`lib/os/os_notification_shade.dart:222-251`) | Shows `totalUnreadCount` AND repeats `adminAlertMessages.take(2)` with raw `alert.text`, tapping routes teachers to `AppRoutes.admin` (`/admin`). | Count each unread item once; distinguish `Needs confirmation` vs `Unread`; redact bodies/filenames when generic/projected; deep-link to `/communication?tab=notices&noticeId=...`. | **Refactor notification tile & routing** in Slice B. |
| `GlobalSystemShell` (`lib/components/global_system_shell.dart:70,210`) & `OSWidgetHost` (`lib/os/os_widget_host.dart:420-424`) | Launches `/communication` and displays `CommunicationService.totalUnreadCount`. | Bind badge to unified deduplicated attention count (`needsConfirm + unreadNotices + unreadThreads`); honor last global tab or explicit deep link. | **Reuse shell hooks**, swap count getter. |
| `CommunicationHubScreen` (`lib/screens/communication_hub_screen.dart`) | 4 flat channels (`admin-alerts`, `all-staff`, `teaching-team`, `shared-files`), client-side "Create staff group" dialog, no 3-tab model, no PDF inspector, no acknowledgement button. | Replace inner workspace with 3-tab (`School notices`, `Messages`, `Shared documents`) responsive list → detail → inspector layout inside existing `WorkspaceShell`/InstructOS shell; support `?tab=...&noticeId=...&threadId=...&docId=...&classSpaceId=...`. | **Reuse shell framing & loading/error/empty patterns**; retire client-side group creation & `shared-files` text placeholder. |
| `AdminWorkspaceScreen` (`lib/screens/admin_workspace_screen.dart:91-186`) | `_showAdminAlertComposer` posts raw text + severity into `admin-alerts` without audience selector, acknowledgement toggle, whole-school confirmation, correction versioning, or tally. | Upgrade to authorized-publisher composer (audience, PDF attachment, ack toggle, urgency reason, whole-school/urgent confirm gate, publisher-only tally, v2 correction, withdraw). | **Extend existing admin composer** in Slice B behind publisher grant check. |
| `CommunicationService` & `FirestoreCommunicationRepository` + **PR #148** (`security/communication-access-20261116`) | Live `e952e72` uses client-seeded channels & unverified school keys (currently blocked by `firestore.rules` containment). PR #148 adds `CommunicationAccess`, strict `communicationAccess/{uid}` grants, atomic summary writes, account-switch state clearing, and emulator attack tests. | **Reuse PR #148's `CommunicationAccess`, auth-scoped session reset, atomic write pattern, and emulator rules harness** as the security core; extend models for canonical `Notice` (with `version`, `requiresAck`, `status`, `changeSummary`) and `SharedDocument`. | **Direct security foundation** — do not reinvent PR #148's grant check or session safety. |
| `/os/inbox` (`SchoolDataInboxScreen` / `"Knowledge Hub"`) & `OSAppId.files` (`lib/os/os_app_model.dart:184-211`) | `/os/inbox` is private teacher ingestion (timetables, rosters, exams, Drive). `OSAppId.files` has `route: null`. `shared-files` channel is a text placeholder. | **Preserve `/os/inbox` strictly as private teacher imports.** Keep `shared-files` placeholder retired behind legacy containment; wire shared PDFs into Communication's `Shared documents` tab & class space sub-tab. | **Explicit boundary & migration item** (zero mixing with `/users/{uid}`). |
| `ClassSurface` (`lib/os/surfaces/class_surface.dart`) | Renders 8 approved tool cards; no class staff link. | Add one compact secondary **Staff notes & shared documents** row outside the 8 tool cards, shown only when the signed-in teacher holds a server-provisioned mapping to that class's staff space. | **Additive, non-disruptive** in Slice C after owner approves placement. |
| Legacy `/dashboard` & `CommunicationWorkspaceService` | Redirects to `/os/planner` (`lib/nav.dart:114-118`); right-rail preview unmounted. | Keep retired; do not resurrect legacy dashboard rail. | **No action / archive**. |

---

## 3. Proposed Identity, Authorization & Data Architecture

### Trusted School Identity & Membership
- **Single source of truth**: `schools/{schoolId}/members/{uid}` (or PR #148's `communicationAccess/{uid}`), written **only** by trusted administrator/server processes — never writable by client apps and never inferred from email domains or `/users/{uid}` profile strings.
- **Explicit roles & capabilities**:
  - `active: bool`, `schoolId: string`, `role: 'admin' | 'dept_lead' | 'teacher'`, `canPublishAudiences: string[]`, `audienceIds: string[]`, `classSpaceLinks: { [localClassId]: sharedSpaceId }` (provisioned separately — owning a private class ID under `/users/{uid}/classes/{id}` **never** grants shared staff membership).
- **Enforcement on every operation**:
  - List, read, write, scoped title search, notification deep-link resolution, and Firebase Storage PDF preview/download all check `request.auth.uid` against the same server-enforced membership record.
  - Account switch, sign-out, or revoked grant immediately clears all in-memory communication state and drops listeners (reusing PR #148's generation token guard against late async responses).
  - Private academic trees (`/users/{uid}/classes`, gradebooks, rosters, seating, `/os/inbox`) remain completely isolated from Communication pipelines.

### Canonical Data Model, Versioning & Idempotency
- **Canonical IDs**:
  - Notice: `schools/{schoolId}/notices/{noticeId}` (fields: `canonicalId`, `version`, `status: 'active' | 'withdrawn'`, `audienceId`, `title`, `body`, `urgent`, `urgencyReason`, `requiresAck`, `documentId?`, `publishedByUid`, `publishedByName`, `publishedAt`, `updatedAt`, `changeSummary?`, `idempotencyKey`). Subcollection `versions/{version}` preserves immutable history of who published what and when.
  - Per-user read & acknowledgement: `schools/{schoolId}/notices/{noticeId}/receipts/{uid}` (fields: `readAt`, `readVersion`, `ackedVersion`, `ackedAt`, `priorAcks[]`). Authoritative writes use server timestamps (`FieldValue.serverTimestamp()`) and enforce `uid == request.auth.uid`.
  - Routine metadata/typo edit updates copy without incrementing `version` (existing `ackedVersion` remains valid). Substantive correction increments `version` (e.g., `v1 → v2`), appends immutable version history, and (when `requestFreshAck == true`) causes clients to show **Needs confirmation** again until `ackedVersion == notice.version`.
  - Provisioned Thread: `schools/{schoolId}/threads/{threadId}` + `messages/{clientIdempotencyMessageId}` (deterministic doc ID prevents duplicate messages on retry).
  - Canonical Shared PDF: `schools/{schoolId}/documents/{documentId}` (fields: `canonicalId`, `version`, `title`, `audienceId`, `storagePath`, `mimeType: 'application/pdf'`, `sizeBytes`, `status: 'uploading' | 'ready' | 'replaced' | 'withdrawn'`). Notice/message references are only published once `status == 'ready'`. Storage security rules mirror Firestore audience membership checks.

### Queries, Pagination, Listeners & Offline Policy
- **Minimum indexed queries**:
  - Notices list: `where('audienceId', 'in', grantedAudiences).orderBy('updatedAt', 'desc').limit(25)` (cursor pagination via `startAfterDocument`).
  - Threads list: fetch by explicit granted `threadId` set (no broad collection scan); messages: `orderBy('createdAt', 'desc').limit(30)` with explicit "Load older messages".
  - Documents list: `where('audienceId', 'in', grantedAudiences).where('status', '==', 'ready').orderBy('updatedAt', 'desc').limit(25)`.
- **Listener lifecycle**: Attach scoped listeners only while authenticated with an active grant; unsubscribe on sign-out/account switch; compute attention badge from a single deduplicated selector so opening the workspace never loads full history or counts the same event twice.
- **Offline writes (Pilot v1)**: Prefer local unsent drafts + explicit **Couldn't send → Retry** (idempotent key). Never mark a reply `Sent` or a notice `Confirmed` before durable server acknowledgement.

### Privacy-Safe Pilot Metrics & Operator Workflow
- **Allowed telemetry (zero contents, zero titles, zero filenames)**:
  - `comm_notice_open_latency_ms`, `comm_notice_confirm_success_rate`, `comm_reply_send_failure_rate`, `comm_reply_retry_success_rate`, `comm_pdf_upload_failure_rate`, `comm_pdf_preview_fallback_rate`, `comm_access_denied_count`.
- **Operator workflow & pre-pilot school policy decisions**:
  - Onboarding/offboarding checklist: provision `communicationAccess/{uid}` on hire, map class staff spaces at term start, flip `active: false` on departure (immediately revokes future Firestore + Storage reads including saved deep links; note that already-downloaded local files cannot be remotely wiped).
  - Required owner/school decisions before live data: (1) who holds notice-publisher authority, (2) whether acknowledgement reporting is used operationally (not punitively), (3) retention duration for withdrawn notices and legacy `communicationChannels` history (preserved behind containment until integrity review).

---

## 4. Sequenced Build Order & Minimum Proof

| Checkpoint | Scope | Minimum Verification & Denial Proof |
| --- | --- | --- |
| **A. Review prototype (This deliverable)** | Fictional-data Teacher + Admin journeys, v2 correction after confirmation, non-7B teacher (`Mr. Leo Wu`), revoked PDF, failed send + retry, empty inbox, light/dark, EN/繁中, desktop/Surface/phone viewports. | Headless Chromium automated verification + screenshots across `1440×900`, `1280×800`, and `390×844` tied to exact commit. |
| **B. Authenticated School Notices (Recommended First Build Slice)** | Native Flutter `/communication` Notices tab + upgraded Admin publisher composer + fixed `OSNotificationShade` routing + fixed `OSAppRegistry` copy, backed by PR #148's `communicationAccess/{uid}` model on local emulator / isolated staging. | Two fictional users (publisher + teacher) + cross-school/unprovisioned denial tests; v1 confirm persists across reload & two sessions; v2 substantive correction re-requests confirm while routine edit preserves it; duplicate-click publish creates 1 notice; existing Home/Planner/Classroom/Gradebook regression tests pass. |
| **C. Provisioned Class Staff Threads** | Class-scoped staff threads (`7B`) + approved Class Workspace shortcut + bounded history + idempotent reply/retry + scoped read markers. (1:1 DMs only if discovery is approved.) | Two authorized 7B teachers see persisted reply; retry creates 1 message; removed/non-7B teacher denied server read including via saved deep link; account switch clears state. |
| **D. Shared PDF Lifecycle** | Canonical `documents/{docId}` + Storage audience rules + PDF type/size intake validation + inline preview with download fallback + revoke/replace behavior. | Same canonical PDF opens from Notice, Thread, and Shared Docs; failed upload leaves zero broken shares; download & preview enforce identical audience; revoked PDF returns `Access unavailable`. |
| **E. Private School Pilot** | Full end-to-end rehearsal across independent sessions + documented rollback to `firestore.rules` containment + separate owner production approval. | Cross-school denial, account-switch clearing, zero regressions on approved teaching routes, signed-off school policy decisions. |

---

## 5. Browser Verification & Pass/Fail Evidence (Checkpoint A)

_Verified against `review-hub/communication-preview.html` in headless Chrome (DevTools Protocol) across `1440×900`, `1280×800`, and `390×844`, Light & Dark themes, EN & 繁體中文 — **11/11 checks passed, 0 console/runtime errors**._

| Check | Scope / Viewport | Result |
| --- | --- | --- |
| Initial load lands on `School notices` (`Needs your attention`), deduplicated notification badge, zero horizontal overflow | Desktop `1440×900` | **PASS** |
| Notification shade & Classroom Projection (`Teach Mode`) guard redacts notice titles/bodies/filenames | Desktop `1440×900` | **PASS** |
| Opening notice from notification marks `Read` while keeping `Needs confirmation` active; hides aggregate tally from teacher | Desktop `1440×900` | **PASS** |
| Duplicate-click `Confirm I've read this` confirms v1 once (idempotent, button disabled with timestamp) | Desktop `1440×900` | **PASS** |
| Admin Publisher: publisher-only tally (`19 / 28 confirmed`), draft → audience preview → explicit whole-school/urgent confirmation modal → idempotent single publish | Desktop `1440×900` | **PASS** |
| Corrected timetable notice (v2) after v1 confirmation → teacher sees `What changed` callout, `You confirmed v1` audit note, updated v2 PDF in side inspector, and fresh `Confirm I've read v2` | Desktop `1440×900` | **PASS** |
| Class 7B shortcut (8 approved tool cards intact, compact vs tall banner comparison) → 7B staff thread → draft retained across tabs → simulated Wi-Fi drop (`Couldn't send` → `Retry` → `Sent`) → canonical PDF reopened from thread & 7B Documents → Return to 7B | Surface `1280×800` | **PASS** |
| Second teacher (`Mr. Leo Wu`, no 7B membership) sees All-Staff notice, gets `Access unavailable` on saved 7B deep link with zero leaked titles/members/filenames | Desktop `1440×900` | **PASS** |
| Unavailable/revoked PDF (`Document unavailable`) + simulated PDF render fallback + empty inbox state | Desktop `1440×900` | **PASS** |
| Dark mode legibility + Traditional Chinese (`繁體中文`) label wrapping + deep-link reload preservation (`#persona=...&surface=...&tab=...&notice=...`) | Desktop `1440×900` | **PASS** |
| Narrow mobile single-pane navigation (`List → Detail → Document → Back`) with auto-collapsed simulator guide and zero horizontal overflow | Mobile `390×844` | **PASS** |
| Zero console / runtime page errors across entire interactive test run | All viewports | **PASS (0 errors)** |
