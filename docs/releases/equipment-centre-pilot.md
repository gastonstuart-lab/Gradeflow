# Equipment Centre: approved pilot scope

Design checkpoint: 8 December 2026. Equipment remains demo-only in production builds.
The first implementation is not a live equipment service.

## Screens retained

- Teacher desktop: Planner lesson entry, Reserve devices, Booking details, My bookings.
- Teacher phone/in class: Collect, Assign in class, Return, Report a problem.
- Equipment admin: Overview, Booking calendar, Inventory, Device history and labels,
  Exceptions, Setup and usage reports.

Pickup is scan-only. A successful scan transfers custody to the teacher; no student
selection or roster lookup may be a condition for checkout. In class, a teacher can
assign or change one lead student per collected device from that booking's class.
Return remains possible after incomplete assignment. Keep the QR code hardware-only.

## First implementation

- Preview: collect into teacher custody and show a separate in-class assignment step.
- Pure server-side reservation rules: one school/date/period capacity pool, both
  equipment types accepted as a unit, stable retry IDs and cancellation by the
  booking owner. These rules are not exposed as a Firebase callable.
- Planner: a demo-only link is tied to the linked class, selected date, and an
  exact configured period. A grouped lesson offers individual period choices.
- Preserve the existing demo URL and fail-closed live guard.

## Before a school pilot

1. Derive the authenticated school / role / teacher, and validate lesson and class on
   the server. Store capacity and booking updates in a single trusted transaction.
   Prove concurrent last-device requests, booking changes, retry after a lost
   response, and role isolation with independent accounts in isolated staging.
2. Add physical camera scanning and a manual fallback. Implement separate checkout,
   assignment and verified slot return; protect calls from repeat scans and refuse
   cross-booking or cross-school devices. Handle offline state without claiming an
   unconfirmed checkout or return is complete.
3. Build the six admin views against the same model. Require a reason for overrides,
   retain an audit trail, and quarantine locked/damaged units until released by IT.
   Keep student lookup scoped and student identifiers off devices, labels, and general
   fleet reports. Resolve partial returns and overdue custody explicitly.
4. Verify the approved 14-screen flow in real desktop Chrome and on a phone, including
   camera denied, wrong slot, mixed equipment, two teachers in one period, no-shows
   and partial return. Only then request separate rules/Functions, school access
   provisioning and production Hosting approvals; never activate by demo flag alone.
## Consolidation checkpoint — 10 December 2026

Reconciles the separate UI and pilot branches against the verified main
checkpoint. Retains cart photos, quick booking, multi-period selection, QR
label preview/print, fleet KPIs, and Planner lesson linking. Collection never
requires a student; return shortcut opens slot/condition confirmation instead
of silently checking a device in. Teacher-scoped local custody and cancellation
are enforced; the local demo preflights all selected periods.

These are synthetic/local semantics, not cross-account enforcement. Physical
camera scanning, transaction-backed server operations, membership/class/roster
authorization, school-scoped inventory provisioning and audit persistence remain
unimplemented. Do not enable the production gate. Dedicated equipment widget
tests run in the Vercel review build; Functions pure reservation tests run in CI.
