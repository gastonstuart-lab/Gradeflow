# GradeFlow Communication — Route Audit & Design Review

- **Status:** Design review only (stopped before integration).
- **Source baseline inspected:** `commercial-basic/teacher-journey-parity` at `e952e723e8c092d046bc9e6fd4070b6ace739a17` (left untouched).
- **Isolated preview branch:** `preview/communication-design-review-20261202`
- **Clickable preview file:** `review-hub/communication-preview.html` (zero dependencies, fictional data only, zero Firebase calls).
- **Preserved screens:** Approved Home, Planner, Classroom, Teaching Studio, and Class Workspace are untouched. Live Firebase and `firestore.rules` containment remain untouched.

## 1. Verified Current & Legacy Routes (`e952e72`)

| Surface / Capability | Current / Legacy Route | Backing Code | Verified State & Gaps |
| --- | --- | --- | --- |
| Messages / Communication Hub | `/communication` (`AppRoutes.communication`) | `lib/screens/communication_hub_screen.dart`, `lib/services/communication_service.dart`, `lib/repositories/firestore_communication_repository.dart` | Reached from OS Launcher (`OSAppId.messages`), Home mini-app, OS Notification Shade, OS Widget Host, and Global System Shell. In cloud mode, `firestore.rules` intentionally denies `/schools/{schoolKey}/communicationChannels/{document=**}` (`allow read, write: if false`), so the screen shows `"Messages are not ready"` (`PERMISSION_DENIED`). Has 4 default text channels (`admin-alerts`, `all-staff`, `teaching-team`, `shared-files`), no colleague DM picker, no class-scoped channels, no real file reopening, and no per-item visibility badges. `OSAppRegistry` (`lib/os/os_app_model.dart:169`) still says `"Staff and student communication"`, which conflicts with the staff-only design. |
| Announcements / Admin Broadcasts | `/admin` (`AppRoutes.admin`) + `admin-alerts` channel | `lib/screens/admin_workspace_screen.dart` (`_showAdminAlertComposer`) | Posts into `admin-alerts` and surfaces alerts in the notification shade. No teacher-side filter for urgency/unconfirmed notices and no explicit read-acknowledgement workflow in Messages. |
| Legacy Dashboard Communication Rail | `/dashboard` (redirects to `/os/planner`) | `lib/screens/teacher_dashboard/dashboard_redesign_sections.dart`, `dashboard_system_overlays.dart`, `lib/services/communication_workspace_service.dart` | Redirects to `/os/planner` in `lib/nav.dart:114-118`. Legacy right-rail communication preview cards are no longer mounted on the primary OS Home/Planner flow. |
| Document Sharing & Inbox | `/os/inbox` (`AppRoutes.osInbox`, `"Knowledge Hub"`), `OSAppId.files` (`route: null`), `shared-files` channel | `lib/screens/school_data_inbox_screen.dart`, `lib/os/os_app_model.dart:203-211` | `/os/inbox` is a **private teacher ingestion inbox** (rosters, timetables, exams, calendars, Drive imports), not shared staff documents. `OSAppId.files` has `route: null` and is not surfaced in `ClassSurface`. The `shared-files` channel is a text-only placeholder (`"once attachments are connected"`). |
| Class Workspace Shortcut | `/os/class/:classId` (legacy `/class/:classId/*` redirects here) | `lib/os/surfaces/class_surface.dart` | Shows 8 approved class tool cards (Classroom, Gradebook, Students, Class plan, Exams, Results, Reports & export, Grading settings) with **no shortcut** to class-linked staff notes or class-shared documents. `/communication` does not yet accept class/tab query parameters (e.g. `?classId=...&tab=docs`). |

## 2. What the Clickable Preview Demonstrates

Open `review-hub/communication-preview.html` in any desktop or mobile browser (Light & Dark mode toggle using `InstructOSDesign` tokens `#173b63`, `#187f79`, `#82d5cc`, `#f0f5fa`, `#07131f`, `#102332`):

1. **Find & confirm a school notice:** Dedicated read-only `School Notices` tab with instant search, `Needs confirmation` / `Urgent` filters, explicit audience pill, and live `"Confirm I've read this"` receipt state.
2. **Reply to a colleague:** Direct 1:1 threads (`Ms. Mei Lin`, `Mr. David Chen`), `Science Department`, and class-linked `Grade 7 Science · 7B` staff notes with quick-reply chips, live reply posting, and an inline audience guardrail directly above `Send reply`.
3. **Reopen a class-shared document:** Dedicated `Shared Docs` tab (and inline document chips inside threads) filterable by class, with one-click `"Reopen document"` modal showing fictional content, `Last opened` updates, and a `"Who can see this document"` privacy boundary card.
4. **Visible audience on every item:** Clickable visibility pills (`All Demo Academy staff (28)`, `Science Department staff (7)`, `7B Science staff (3)`, `Direct · 2 staff`) open an Audience Inspector stating who can view/post and confirming `Students: Never`, `Parents: Never`, and `Private gradebooks/seating: Isolated`.
5. **Shortcut from the relevant class:** Switch to `Class Workspace: 7B Science` (approved 8 tool cards preserved) to test the proposed staff-only `7B Science Staff Notes & Shared Documents` shortcut strip jumping directly into the 7B thread or 7B shared docs, with a persistent `← Return to Grade 7 Science · 7B` chip.

## 3. Owner Design Review Decisions Before Integration

1. **Scope confirmation:** Confirm v1 Communication stays **staff-only** (fix `"Staff and student communication"` copy in `lib/os/os_app_model.dart:169`) and never exposes student/parent messaging or private `/users/{uid}` records.
2. **Class shortcut placement:** Approve whether the proposed class-level shortcut strip in `ClassSurface` (above the 8 tool cards) feels calm and useful, or if a single 9th card (`Staff notes & docs`) is preferred.
3. **Document storage & security (Red gate):** Approve the school-membership model, Firestore rules for `/schools/{schoolId}/...`, and Firebase Storage / Drive link policy before lifting containment in `firestore.rules`.
4. **No integration yet:** Implementation stays stopped at design review until owner approval.
