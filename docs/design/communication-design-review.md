# GradeFlow Communication — Everyday Staff Communication Review & Pilot Blueprint (#198)

- **Status:** Preview and integration design only (no merge, no app integration, no live Firebase/Auth/Storage/Hosting changes, no real school data).
- **Implementation baseline preserved untouched:** `commercial-basic/teacher-journey-parity` at `e952e723e8c092d046bc9e6fd4070b6ace739a17`.
- **Preview branch:** `preview/communication-review-antigravity-20261202` (extended from `60f7ff5` per Stuart's 2 December product direction).
- **Clickable preview file:** `review-hub/communication-preview.html` (zero external dependencies, fictional data only, zero Firebase calls).

---

## 1. 2 December Product Direction — Everyday Staff Communication

Following Stuart's 2 December feedback, **everyday staff communication** replaces the timetable correction as the lead preview and pilot acceptance journey. The timetable v1 → v2 correction remains preserved as **secondary edge-case coverage**.

### How the Four Core Journeys Fit Together

All four journeys share one calm InstructOS shell across four coordinated surfaces:

| Journey | Entry Surface | Destination / View | Key Privacy & Workflow Rules |
| --- | --- | --- | --- |
| **1. Teacher ↔ Teacher (1:1)** | Teacher Inbox (`Messages` → `+ New 1:1` or existing thread) | Scoped 1:1 colleague conversation | Recipient picker is **strictly scoped to provisioned Demo Academy staff accounts** (role + department visible; never students, parents, or external emails). Ordinary messages require no acknowledgement. |
| **2. Department Space** | Teacher Inbox (`Messages` → `Science Department`) & `Shared documents` | Department discussion + `Department resources` sub-tab + side PDF Inspector | Dept Lead shares assessment instructions (`Science_Term2_Assessment_Instructions.pdf`); exact same canonical PDF is indexed in `Shared documents` and opens with identical audience enforcement. |
| **3. Admin → All Staff & Confidential 1:1** | `Admin` workspace (`All-Staff / Dept Notice` & `Confidential 1:1 to Teacher`) | Distinct Teacher Inbox experience (`School notices` vs. `🔒 Confidential Admin 1:1` in `Messages`) | Audience shown clearly before sending. Ordinary notices and confidential messages do **not** require acknowledgement by default — only when an authorized sender explicitly opts in. Confidential 1:1s are invisible to all other staff (including other teachers and office roles). |
| **4. Class Attendance → Office View** | `Class 7B` → `Students & Attendance` → `Send follow-up to Office` | Restricted `🔒 Attendance follow-ups` tab in Teacher Inbox ↔ dedicated `Office View` queue (`Ms. Rachel Ho`) | Reuses recorded class attendance directly (zero retyping) and locks the row to prevent duplicate sends. Office replies or marks **Handled**, syncing status back to Teacher Inbox and Class 7B Attendance. Student details are **never** posted to general/department threads, projected Teach Mode views, or generic notification previews. |

### Revisiting the Earlier Deferral of 1:1 Colleague Messaging

Earlier design notes deferred 1:1 colleague DMs to a later phase (C2) due to staff-directory discovery risk. Per the 2 December product direction—which makes everyday teacher ↔ teacher communication a core requirement—**1:1 colleague messaging is brought into early pilot scope (Slice B2)** with strict containment:
- **No open/global user search** and no unverified email lookup.
- Selection is strictly bounded to the school's server-provisioned `schools/{schoolId}/members` roster (`active == true`).
- Deterministic 2-member thread IDs prevent duplicate conversations and enforce identical `request.auth.uid in resource.data.memberUids` rules on read/write.

---

## 2. Existing Route, Entry-Point & Reuse Audit (`e952e72` + PR #148)

| Existing Surface / Code | Current Behavior (`e952e72`) | Target Integrated Behavior | Reuse / Migration Action |
| --- | --- | --- | --- |
| `OSAppRegistry` (`lib/os/os_app_model.dart:164-173`) | `OSAppId.messages` routes to `/communication`, `hideInTeachMode: true`, description says `"Staff and student communication"`. | Staff-only copy: `"School notices, staff messages & shared PDFs"`. Keep `hideInTeachMode: true`. | **Fix copy before integration**. |
| `OSNotificationShade` (`lib/os/os_notification_shade.dart:222-251`) | Prints raw `alert.text`, double-counts notices, routes teachers to `/admin`. | Count each item once; redact bodies, filenames, and **all student attendance details**; deep-link to exact authorized tab/item. | **Refactor notification tile & routing** in Slice B1. |
| `CommunicationHubScreen` (`lib/screens/communication_hub_screen.dart`) | 4 flat channels (`admin-alerts`, `all-staff`, `teaching-team`, `shared-files`); client-side group creation. | Responsive Teacher Inbox (`School notices`, `Messages`, `Shared documents`, plus restricted `🔒 Attendance follow-ups` tab) inside InstructOS shell. | **Reuse shell framing**; retire client-side group creation & `shared-files` placeholder. |
| `AdminWorkspaceScreen` (`lib/screens/admin_workspace_screen.dart`) | Raw text alert into `admin-alerts`. | Dual-mode Admin composer: All-Staff/Dept Notice (ack off by default, whole-school/urgent confirm gate, publisher-only tally, secondary correction/withdraw) + Confidential 1:1 to individual teacher. | **Extend admin composer** behind publisher grant check in Slice B1. |
| `ClassSurface` (`lib/os/surfaces/class_surface.dart`) | 8 approved tool cards. | Preserve all 8 approved tool cards; add compact `Staff notes & shared documents` row for provisioned classes and connect the Class Attendance screen to the restricted Office follow-up trigger (Slice D). | **Additive, non-disruptive**. |
| `CommunicationService` + **PR #148** (`security/communication-access-20261116`) | Live `e952e72` blocked by `firestore.rules` containment; PR #148 provides `CommunicationAccess`, account-switch clearing, and emulator attack tests. | Reuse PR #148's `communicationAccess/{uid}` security foundation and extend with `notices`, `threads` (1:1, confidential admin, dept, class), `documents`, and a strictly separate `attendanceFollowUps` collection. | **Direct security core**. |

---

## 3. Identity, Authorization & Restricted Attendance Boundary

- **Trusted membership (`schools/{schoolId}/members/{uid}` / `communicationAccess/{uid}`):** Server-provisioned only (`role: 'admin' | 'dept_lead' | 'teacher' | 'attendance_office'`). Owning a private class ID under `/users/{uid}/classes/{id}` never grants shared staff access.
- **Account-switch safety:** Switching accounts or signing out immediately clears in-memory state, unsent drafts, and listeners.
- **Restricted Attendance Follow-Up Isolation:**
  - Stored in its own collection `schools/{schoolId}/attendanceFollowUps/{followUpId}` with deterministic link key `(classId, studentId, attendanceDate)` to prevent duplicates.
  - Readable/writable **only** by `teacherUid == request.auth.uid` or members holding `roles.contains('attendance_office')`.
  - Excluded from general staff threads, department spaces, Teach Mode projection surfaces, and generic OS notification previews (notifications show only `"Attendance follow-up update (7B)"`).
- **Offline writes & telemetry:** Prefer local drafts + explicit `Couldn't send → Retry` with client idempotency keys. Telemetry records only aggregate counts/latencies — zero message text, zero filenames, zero student identifiers.

---

## 4. Revised Sequenced Shipping Order & Minimum Proof

| Slice | Scope | Minimum Verification & Denial Proof |
| --- | --- | --- |
| **A. Everyday Review Prototype (This deliverable)** | Complete 4-journey fictional preview (Teacher 1:1 + provisioned picker, Science Dept resource + PDF, Admin All-Staff + Confidential 1:1, Class 7B Attendance → Office View) + secondary timetable v2 correction, unauthorized deep-link denial, Wi-Fi retry, Teach Mode, Light/Dark, EN/繁中. | Headless Chromium automated verification + screenshots across Desktop (`1440×900`), Tablet/Surface (`1280×800`), and Phone (`390×844`) tied to exact commit. |
| **B1. Admin Notices & Confidential 1:1** | Native `/communication` Notices + Admin composer (All-Staff/Dept + Confidential 1:1; ack opt-in only) + fixed `OSNotificationShade` redaction & routing, backed by PR #148 grants. | Two fictional accounts + unauthorized colleague (`Mr. Leo Wu`) denied confidential 1:1; ordinary notice shows no ack requirement; explicit ack & v2 correction persist across reload. |
| **B2. Provisioned 1:1 Colleague Messaging (Moved up)** | Teacher ↔ Teacher routine 1:1 conversations using strictly provisioned school directory, deterministic 2-member thread IDs, draft persistence, and idempotent retry. | Two provisioned teachers exchange replies; unprovisioned/cross-school accounts denied; zero student/parent accounts selectable. |
| **C. Department & Class Spaces + Shared PDFs** | Department spaces (e.g., Science Dept assessment instructions), compact Class 7B shortcut, canonical `documents/{docId}` PDF inspector & Storage audience rules. | Same canonical PDF opens from Dept thread, Notice, and Shared Docs; revoked PDF returns `Document unavailable`; non-7B teacher denied 7B space & PDFs. |
| **D. Restricted Attendance Follow-Up & Office View** | Class Attendance → minimal follow-up (reuses recorded attendance, duplicate lock) → dedicated Office View queue with reply & `Mark as handled` status sync. | Submitting teacher + Attendance Office see record; non-office teachers (`Mr. Leo Wu`, `Ms. Mei Lin`) denied; Teach Mode & notifications redact student details; duplicate send blocked. |
| **E. Private School Pilot** | Full independent-session rehearsal, account-switch clearing, zero regressions on approved Home/Planner/Classroom/Gradebook, documented containment rollback, separate production approval. | Full emulator + E2E rehearsal + signed-off school policy decisions. |

---

## 5. Browser Verification & Pass/Fail Evidence (Checkpoint A3 — Simplified Preview)

_Verified against `review-hub/communication-preview.html` in headless Chrome (DevTools Protocol, with local HTTP cross-origin `<base href>` simulation of `htmlpreview.github.io`) across Desktop `1440×900`, Tablet/Surface `1280×800`, and Phone `390×844` (Light & Dark themes, English & 繁體中文) — **14/14 focused end-to-end checks passed, 0 console/runtime errors**._

### Key Simplifications & Defect Fixes Completed (Steps 1–6)
1. **Default-collapsed Review controls:** Walkthrough/simulation harness and persona switcher are hidden by default behind a compact `Review controls` button in the top bar.
2. **Origin-safe navigation (`syncHashFromState`):** Resolves against `window.location.href.split('#')[0]` with `try/catch` fallback so `htmlpreview.github.io`'s cross-origin `<base href>` no longer triggers `SecurityError`.
3. **Compact header & single role-aware InstructOS navigation:** Removed duplicate top workspace switcher and tall gradient hero; OS dock is role-aware (Teacher: 4 items; Office/Admin: 3 items, zero dock scrollbar). Quieter private `🔒 Attendance follow-ups` entry linked from Class Attendance.
4. **Privacy, factual accuracy & keyboard accessibility:**
   - **Teach Mode:** Completely hides Class Attendance roster (zero names, `aria-label`s, IDs, seats, times, or statuses), Office View, and Admin View.
   - **Neutral `Mark as handled`:** Records a neutral factual status (`Status updated to Handled by Ms. Rachel Ho (Today · HH:MM).`) with zero invented parent contact or attendance log claims.
   - **Modal keyboard focus:** All modals focus inside on open, trap `Tab`/`Shift+Tab`, close on `Escape`, and restore focus to the triggering launcher button.
5. **Simplified everyday conversations & expanded PDF reader:** Moved `THR-*`/`DOC-*` IDs, raw `.pdf` filenames, provisioning labels, and repeated policy text into on-demand **Details** modals; kept one audience beside title and recipient beside Send; hid simulation-reply buttons unless Review controls is open; replaced the cramped 3rd column with an `840px` expanded PDF modal; stacked phone attachment cards vertically.
6. **Notice read-state, final publish review, mobile touch targets & 繁體中文:** Auto-displayed notices mark **Read** immediately while keeping confirmation separate; final publish confirmation modal shows notice title & body copy; mobile touch targets `>= 44px`; Traditional Chinese chrome localized consistently across dock, header, tabs, and controls.

| Check | Viewport | Result |
| --- | --- | --- |
| Collapsed harness, no duplicate switcher, origin-safe hash sync under `<base href>` sim, 0 overflow | Desktop `1440×900` | **PASS** |
| Notice read-state marks auto-displayed notice **Read** immediately (confirmation kept separate) | Desktop `1440×900` | **PASS** |
| J1: Clean 1:1 reply (`Sent`, sim buttons hidden) + `+ New 1:1` `Tab`/`Shift+Tab` trap & `Escape` launcher restore | Desktop `1440×900` | **PASS** |
| J2: Science Dept → Resources → `840px` expanded PDF modal (`Term 2 Practical Assessment Instructions`) → `Escape` focus restore | Desktop `1440×900` | **PASS** |
| J3: Final publish confirmation modal includes notice title & body copy | Desktop `1440×900` | **PASS** |
| J4: Office `Mark as handled` records strictly neutral factual status (zero invented claims) | Desktop `1440×900` | **PASS** |
| Teach Mode fully redacts Class Attendance roster (`aria-label`s/IDs/seats/times/statuses), Office View & Admin View | Desktop `1440×900` | **PASS** |
| Dark mode + Traditional Chinese (`繁體中文`) dock, header, tabs & controls localized | Desktop `1440×900` | **PASS** |
| Tablet layout: 0 overflow & all 8 approved Class 7B tool cards preserved | Tablet `1280×800` | **PASS** |
| Phone layout: first conversation (`y = 412–493`) fully above dock (`y = 782`), 0 dock/page overflow, touch targets `>= 44px`, stacked attachment card | Phone `390×844` | **PASS** |
| Zero console or uncaught runtime page errors | All viewports | **PASS (0 errors)** |

### Screenshots (`docs/design/mockups/communication-preview-20261202-v4/`)
- `01-desktop-notices-read-state.png` — Desktop `1440×900` Notices tab (immediate Read state)
- `02-desktop-expanded-pdf.png` — Desktop `1440×900` `840px` expanded PDF reader modal
- `03-desktop-office-neutral-handled.png` — Desktop `1440×900` Office View with neutral `Mark as handled`
- `04-desktop-dark-zh-tw.png` — Desktop `1440×900` Dark mode + Traditional Chinese (`繁體中文`)
- `05-tablet-1280x800-messages.png` — Tablet `1280×800` clean 2-pane conversation
- `06-phone-390x844-list.png` & `07-phone-390x844-thread.png` — Phone `390×844` list above dock (`44px` touch targets) & stacked attachment detail

### Honest Limits
- **Local commit only (not pushed/published):** Per Stuart's instruction, this checkpoint is committed locally on `preview/communication-review-antigravity-20261202` and has not been pushed to GitHub; the `htmlpreview.github.io` fix was verified via an exact local cross-origin `<base href>` HTTP simulation and should be spot-checked on the live URL once pushed.
- **Standalone fictional HTML prototype:** Does not prove Firebase Auth, Firestore/Storage security rules, cross-school isolation, real PDF rendering/download, or Flutter shell integration. The 8 Class 7B tool cards remain visual representations.
