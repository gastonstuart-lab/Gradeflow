# Equipment Centre: remaining live-release gates

This continues the isolated #236/#238/#242/#243 work. It is an implementation and
release plan, not permission to merge, deploy, provision accounts or touch live data.

## Current boundary

The real shared reservation/custody transport accepts only the dedicated local
Auth and Firestore emulator project. It is not an exported production callable.
A hosted UI preview therefore does not demonstrate shared live school bookings.
The protected Home, Studio and academic release remains separate.

## Isolated administrator and configurable resource checkpoints

The isolated transport now has a separately granted administrator inventory read,
add-item, mark-unavailable and verified repair-release command. It retains the
existing iPad/laptop quantity contract and limits, rejects changes to held devices,
checks future ledgers before reducing capacity, and appends server-side operation
receipts and audit events. All three workflows passed at backend checkpoint
`f65cccd8` (48736417368, 48736417324, 48736417303). No production callable,
rules or grants were changed.

The subsequent isolated administrator panel connects the existing authenticated pilot
entry and adapter to inventory read/add, maintenance/quarantine and repair release,
with hardware-only QR preview and explicit manual condition/slot confirmation.
The browser fixture exercises adding inventory and releasing a repaired item from a
phone-sized administrator context, observing updated counts from a separate teacher.
All three workflows passed at UI checkpoint `45d64057` (48737454716,
48737454745, 48737454827). Existing production/demo QR printing is unchanged.

A following isolated candidate generalizes category IDs, quantity maps and custody
while retaining default iPad/laptop categories for existing records. The admin UI
supports creating and renaming stable categories; teachers see category counts and
can select quantities from the shared catalogue. The synthetic limit is 24 types
and 200 individually labelled items; these are not approved production limits.
Category deletion, retyping, slot reassignment and consumable quantity tracking
are not implemented. New tests include configurable supplies, booking and custody.
The next label-printing increment uses a freshly authorized inventory read for single,
category and whole-inventory A4 PDF batches, with hardware-only QR payloads. Actual
printer output, camera decoding and label placement remain owner physical acceptance.
The PDF unit test and label scope browser checks must pass at the exact candidate SHA.
Removal, retyping and slot reassignment remain unsupported rather than unsafe. The
existing teacher booking and local demo repair/label paths are preserved.

## Administrator custody and history increment (browser correction pending checks)

A separately authorized read-only item-history command exposes current teacher custody,
class/lesson date and periods, collected/due timestamps and overdue status, plus the latest
25 item-level custody and maintenance events. Explicit projection excludes student identities
and rosters. Reasons are administrator notes, not student records; UI prompts not to include
student details. Older append-only events remain intact. Timestamps in this pilot history
view are explicitly UTC. Named staging must validate the query indexes for each school-scoped
`equipmentPilotEvents` and `equipmentPilotAdminEvents` collection (deviceId equality, at
descending); no production index/rules changes here. Actual staff display names and localized
school-time rendering remain part of consolidated live UI review.
The initial history checkpoint `823c0164` passed adapter, analyzer/appearance and
backend emulator checks; its mobile browser failed to locate the fifth inventory
item outside the viewport. Add a real inventory search by ID, slot and category,
and exercise the same history assertions through that control. Keep the complete
inventory and batch-print scopes independent of the search. Include the prepared
lesson and calendar increment in this correction cycle to avoid duplicate builds.

## Verified lesson context (candidate)

The shared day response now projects only the authenticated teacher's active,
unambiguously linked timetable classes for each exact school period. Reservations
revalidate the same mapping. The Planner class hint is forwarded and checked;
choosing mixed-class periods cannot submit a reservation. No fabricated class ID,
no student roster in the lesson list, no unscheduled booking expansion. The browser
fixture includes a second class for teacher B. New tests require exact-head CI.
The live Auth/session adapter and production route remain deliberately disabled.
A separate fictional Asia/Taipei school fixture rehearses date rollover, exact lesson
start and due time, holiday/horizon denial, two-teacher contention and overdue return.
A DST clock mapping is tested using a separate timezone; neither fixture establishes
the school's actual lesson schedule or readiness of a hosted staging project.

## Consolidation before staging

PR #243 is stacked on #242 and #236, not directly on main. #238 is source history,
not a second implementation to restore or merge independently. Read-only compare
of main `ca4c72df` and Equipment checkpoint `c17dc397` on 11 December found
14 main-only commits from common ancestor `4815be8a`, with no overlapping changed
file paths. This is not a mergeability or runtime acceptance claim. Re-read both
heads before consolidation and verify the exact combined candidate preserves
Home, appearance, Planner, Classroom, Gradebook and embedded Teaching Studio.
The subsequent read-only comparison of main `43f7d1af` (35 main-only commits)
against the lesson-context candidate found one overlapping file,
`scripts/build-classroom-static-review.sh`. Its independent changes are the main
Activities review build/copy and the Equipment widget test invocation. Retain both
when rehearsing the consolidated candidate, and recheck any newer main changes.
No actual merge, ref move to main or preview publication without explicit owner approval.

## Next bounded implementation

1. Add an isolated administrator inventory screen using verified hardware IDs,
   resource types and unique charging slots. Keep teachers read-only on inventory.
   Reject removing, retyping or quarantining equipment in custody without a
   separately audited resolution; show existing future reservations affected by
   a capacity reduction. Never silently cancel them or mark missing hardware returned.
2. Use an explicit server-owned equipment-admin grant, distinct from teacher
   booking access. No email prefixes, demo IDs or client role labels confer authority.
   Test teacher denial, inactive/revoked admin denial and cross-school denial with
   independent synthetic identities. Repair release must require actual condition
   and slot verification and append an immutable audit event.
3. Exercise camera/file capture with real printed hardware QR labels on the owner's
   phone, including cancellation, denial, duplicate scans and manual fallback.
   Keep QR payloads hardware-only. Browser phone-sized screenshots are not this test.

## Production backend approval packet

Before introducing a production transport, approve one exact implementation scope:

- A school-scoped equipment namespace containing inventory/configuration, dated
  eight-period ledgers, private owner bookings, per-device custody, operation
  receipts and append-only events. Preserve teacher-owned class/student paths.
- Named callable operations for owner day/availability, reservation/cancellation,
  pickup/assignment/verified return, and separately authorized admin inventory/repair.
  Derive UID from verified Auth; read active school membership and equipment grant
  on every transaction. Revalidate class ownership and roster on custody changes.
- Deny direct client writes to every equipment ledger, custody and audit document.
  Return counts for school-wide availability and only the owner's booking/roster
  data. No live staff grants, imports or data migration as a side effect of deployment.
- Configure the actual school time zone, eight lesson boundaries, closed dates and
  booking horizon. Test school-day/DST boundaries and the intended collection window
  before publication. Keep all production registration off until that scope is approved.
- Rehearse on a named isolated staging project with fictional teachers/classes and
  verified inventory labels; prove independent-device synchronization, race/retry,
  revocation, overdue/partial return and quarantine behavior there.

## Publication sequence

1. Save the exact candidate SHA, passing checks and recoverable rollback version.
2. Owner reviews the consolidated Equipment design (#236) and integrated teacher/admin
   staging flow; complete real-phone acceptance.
3. Obtain explicit approval for the exact production backend/permission scope and
   separately for merge/publication. Existing #241 routine-development delegation
   does not authorize production permission expansion or activation.
4. Provision only approved school grants/inventory, publish through the protected
   release process, then verify a scoped synthetic live booking/return and the
   Home/Planner/Classroom/Gradebook/Studio entry points before calling the release live.

Rollback disables the equipment entry and production transport while retaining
bookings, outstanding custody, receipts and audit history for recovery. It must
never pretend outstanding devices have been returned or delete live school data.
