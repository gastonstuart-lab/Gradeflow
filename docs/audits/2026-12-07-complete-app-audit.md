# InstructOS / GradeFlow — Connected Academic Flow & Full Application Audit (Sanitized)

Branch baseline: `preview/teacher-pilot-combined` (`ad5c54f`, PR `#216` combining `#213`–`#215` + `#217`)

---

## 1. Connected 4-Block Academic Flow Implemented

1. **Configurable 4-Period Academic Year**
   - `lib/models/academic_calendar.dart`, `lib/services/academic_calendar_service.dart`, `lib/components/academic_calendar_dialog.dart`:
   - Models the four independent academic cycles (`Semester 1 — Midterm`, `Semester 1 — Final`, `Semester 2 — Midterm`, `Semester 2 — Final`) with configurable start/end dates per user, synced via `DashboardPreferencesService` and `/users/{uid}/preferences/academicCalendar`.
   - Wired into `lib/os/surfaces/planner_surface.dart`, `lib/os/surfaces/classroom_surface.dart`, `lib/screens/period_gradebook_workspace.dart`, `lib/screens/native_gradebook_screen.dart`, and `lib/screens/school_data_inbox_screen.dart`.

2. **Connected Timetable → Classroom → Auto-Bound Participation → Gradebook**
   - `lib/services/classroom_lesson_context.dart` resolves the active academic cycle, live scheduled timetable slot (`Teaching now · HH:mm–HH:mm`), Cloud-Function-safe lesson occurrence ID (`sched-yyyy-MM-dd-HHmm`), and review attention cues.
   - `lib/components/period_participation_dialog.dart` automatically binds and initializes a scheduled lesson inside `_loadInitialSnapshot()` without requiring a manual `Start lesson` click.
   - `lib/screens/class_list_screen.dart` skips seeding legacy `/categories` docs when `EmulatorClassroomParticipation.periodsAvailable` is true, so newly created/imported classes receive a native 6/6/6/2 grading period on first open instead of being misclassified as legacy-adopted.
   - `lib/components/classroom/classroom_seat_panel.dart` exposes period badge context, scheduled time metadata, and optional `enablePeriodQuickGrade` wiring to `PeriodGradebookAdapter`.
   - `lib/screens/gradebook_screen.dart` guards empty-category item auto-creation behind `_initialLoadComplete`, sorts assessments deterministically, and keeps `_GradebookFlatSurface` wrapped in a structurally constant `Stack` so clicking into a `Score` box never unmounts `EditableTextState`.

3. **Archive & Rollover Preservation**
   - Rolling over `Semester 1 — Final` to `Semester 2 — Midterm` seals the prior period read-only with its academic scores (`Quiz 1 = 88.00`) and classroom participation scores (`100.00` / `90.00`) preserved and independently exportable via `Export historical Excel` alongside active `Export Excel`.

---

## 2. Full Application, Route & Surface Audit

| Area | Canonical Route / App ID | Status | Findings & Notes |
| --- | --- | --- | --- |
| Teacher Home & Dock | `/os/home` (`gradeflow.home`), `/` | Preserved | `/` maps to `HomeSurface` inside `GradeFlowOSShell`; `#213` adaptive column/dock spacing preserved. |
| Planner & Timetable | `/os/planner` (`gradeflow.planner`) | Connected | `#215` compact default + dated cover handover preserved; `Academic calendar` button (`planner-academic-calendar-btn`) added. |
| Classes & Creation | `/os/classes` (`gradeflow.classes`), `/classes`, `/classes/trash` | Fixed & Preserved | `/classes` redirects cleanly to `/os/classes`; fixed new-class category seed trap so native classes get 6/6/6/2 periods automatically. |
| Class Workspace Cards | `/os/class/:classId` (`gradeflow.gradebook`, etc.) | Repaired | When native `GradingPeriodBook` is active, `Exams`, `Results`, `Reports & export`, and `Grading settings` cards in `lib/os/surfaces/class_surface.dart` route into the unified active-period Gradebook instead of disconnected legacy silos. |
| Classroom | `/os/class/:classId/classroom`, `/os/class/:classId/seating` (`gradeflow.seating`) | Connected | `/seating` remains an explicit route pointing to Classroom; displays `Teaching now`, active cycle, `Switch class`, and `to review` attention summary. |
| Gradebook | `/os/class/:classId/gradebook`, `/os/class/:classId/exams`, `/categories`, `/results`, `/export` | Fixed & Unified | `#208`/`#214` unified active-period routing + `_GradebookFlatSurface` focus stability fix + deterministic item sort + 4-cycle rollover modal. |
| Legacy `/class/*` Routes | `/class/:classId/*` | Preserved for compatibility | Intentional compatibility surface (`test/legacy_surface_routing_test.dart` passes). |
| Teaching Studio & Whiteboard | `/os/teach` (`gradeflow.teach`), `/whiteboard`, `/teaching-studio/` | Preserved & Verified | PDF upload, ink annotation, and annotated PDF download (`pilot-worksheet-annotated.pdf`) verified in Chrome. |
| School Knowledge Hub | `/os/inbox` (`gradeflow.schoolDataInbox`) | Repaired | Enabled previously dead `Learn more` button (`knowledge-hub-learn-more-btn` -> `'School shared folders & privacy'` dialog) and added `'Grading cycle dates'` (`knowledge-hub-calendar-btn`). |
| Communication & Admin | `/communication` (`gradeflow.messages`), `/admin` | Verified unprovisioned | Unprovisioned accounts receive explicit `'Access unavailable'` / school-provisioning explanation without errors. |
| Connected Destinations | `ConnectedDestinations.all` (`ied-studio`, `ied-science-hub`, `science-lessons`) | Preserved | External shortcut destinations verified in `test/connected_destinations_test.dart`. |
| Unimplemented App Placeholders | `gradeflow.attendance`, `gradeflow.files`, `gradeflow.reports`, `gradeflow.connected`, `gradeflow.assistant`, `gradeflow.settings` | Documented | Registered in `OSAppRegistry`; attendance sheet `showLessonAttendanceSheet` & Knowledge Hub drawer are active today; full standalone screens for `Files`/`Reports` remain future enhancements rather than blockers and are excluded from the Phase 1 Quick Navigator. |

---

## 3. Emulator + Chrome End-to-End Evidence Summary

- End-to-end 8-step verification ran against local Firebase Emulators (`auth, firestore, functions`) and headless Chrome with fictional accounts/students (no live user or school data).
- Screenshots are stored in local session review artifacts (not committed as binary blobs here):
  1. `03-academic-calendar`: 4-block academic calendar modal (`Semester 1 — Midterm/Final`, `Semester 2 — Midterm/Final`).
  2. `04b-auto-participation-90`: Classroom `Teaching now` + auto-started `Private participation` (`100 -> 90 -> Undo 100 -> 90`).
  3. `05a-period-gradebook-s1final`: Gradebook `Quiz 1` score `88` saved and persisted across page reload.
  4. `05c-period-historical-export`: Archived `Semester 1 — Final` read-only summary preserving both `Quiz 1 = 88.00` and `Participation = 100.00 / 90.00` with historical `.xlsx` export alongside active `Semester 2 — Midterm` `.xlsx` export.
  5. `06-knowledge-hub`: Knowledge Hub `'School shared folders & privacy'` dialog and `'Grading cycle dates'` button.
