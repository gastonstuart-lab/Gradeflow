# Isolated shared equipment reservation pilot
Implementation approval: owner continuation after issue #237 approval request.
Depends on PR #236. No production routes, existing rules, deployed functions,
staff grants, real school records or live data changed.
The adapter refuses any Firebase project or emulator host except the dedicated
local demo project and uses verified Auth-emulator tokens. It is not exported by
the Functions entrypoint. All shared documents are denied to direct clients.
Inventory, eight period boundaries and pilot grants are server-seeded synthetic
fixtures. A bounded school-configured booking window and explicit closed dates
are now enforced for new reservations. Actual inventory verification, calendar
imports, rolling local-time booking horizons, admin provisioning and physical
custody/return/overdue operations are not yet implemented. Teacher timetable is scheduling context only.
Reservations and cancellations use one Firestore transaction including all
affected slots, with owner-scoped operation receipts and append-only events.
Do not promote this adapter into a production callable without a separate security
review, school calendar and verified inventory configuration, custody contract and
owner approval. No UI integration yet; pilot test invokes the adapter directly.

Day snapshot contract: authenticated action "day" with schoolKey and date returns
all eight shared availability counts, an explicit bookingOpen flag, and only the
requester's own dated reservations (including cancelled ones). The Firestore
query uses teacherId and date equality and a bounded result size. A production
index review, UI connection and end-to-end phone validation are still required.
