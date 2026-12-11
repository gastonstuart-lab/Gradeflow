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
physical-device acceptance are not yet complete. Teacher timetable is scheduling context only.
Reservations and cancellations use one Firestore transaction including all
affected slots, with owner-scoped operation receipts and append-only events.
Do not promote this adapter into a production callable without a separate security
review, school calendar and verified inventory configuration, custody contract and
owner approval. The backend test invokes the adapter directly. The integration draft also connects the Planner Equipment button to a synthetic booking view.

Day snapshot contract: authenticated action "day" with schoolKey and date returns
all eight shared availability counts, an explicit bookingOpen flag, and only the
requester's own dated reservations (including cancelled ones). The Firestore
query uses teacherId and date equality and a bounded result size. A production
index review and physical phone validation are still required.


## Running the teacher-screen pilot

### Custody safety continuation · 11 December 2026

Continues PR #243 from `d63a389`, preserving its UI, browser keyboard fix and
Planner integration. Earlier local work from #238 is stashed for reference and
is not a competing implementation or release candidate.

Pickup now checks current class ownership, active class, school-local booking
date and a reserved open period. Assignment reads the teacher-owned
`users/{uid}/classes/{classId}/students/{studentId}` roster and rejects removed,
archived or mismatched students. Returns remain possible for the owning teacher
after class archival, with explicit slot and good/damaged/locked condition;
missing devices cannot be marked returned. Locked/damaged returns quarantine.

Physical custody reduces capacity outside its own reservation without counting
it twice inside a multi-period reservation. Held equipment is conservatively
excluded from every other slot until verified return, including future dates;
existing reservations are retained rather than silently cancelled. Pickup races
serialize on the same per-device custody record. Repeat scans do not duplicate
custody events. Partial returns retain outstanding holds. Separate contiguous
period groups get separate collection episodes and deadlines, preserving prior
episodes; a returned device cannot be collected again within the same group.

Commit timestamps are server transforms in receipts, events, custody records and
the private booking's `custodyTimes` map. Due dates use the trusted server clock
and configured school time zone; clients cannot submit a clock. Only the dedicated
test/server harness injects the fixed 10 December 08:15 UTC lesson clock required
by the existing synthetic screen fixture. All actual commit timestamps remain
Firestore server timestamps. UTC fixtures are verified; DST-transition school
calendars still require separate release verification.

The dialog now requires explicit selection from the booked class's server-scoped
roster. Archived/deleted students are excluded from that private snapshot and
rechecked in the assignment transaction. Empty rosters still permit return.

Remaining: physical phone/camera acceptance, configurable inventory and
separately granted admin repair workflow. No production callable, rules, grants,
database or deployment changes are authorized by this checkpoint.

Use Flutter 3.38.9, Node 22, Java 21 and Chrome. From the repository root run:

```sh
flutter pub get
flutter test test/shared_equipment_booking_gateway_test.dart test/equipment_workflow_test.dart
npm ci --ignore-scripts
npm --prefix functions ci --ignore-scripts
npm --prefix functions run build
flutter build web --no-wasm-dry-run --no-web-resources-cdn -t lib/main_equipment_pilot.dart --dart-define=EQUIPMENT_PILOT=true --dart-define=GRADEFLOW_EXISTING_PROJECT_PREVIEW=true --dart-define=GRADEFLOW_SYNTHETIC_REVIEW_ONLY=true --dart-define=GRADEFLOW_EXISTING_PROJECT_PREVIEW_CHANNEL=classroom-experience-review
```

Serve the compiled build with `python3 -m http.server 7357 --bind 127.0.0.1 --directory build/web`.
In a second terminal start the bridge with fresh, empty local emulators:

```sh
npx --yes firebase-tools@14.27.0 emulators:exec --only firestore,auth --project demo-gradeflow-equipment --config firebase.equipment-pilot-test.json "node functions/test/equipment_pilot_server.mjs"
```

Open http://127.0.0.1:7357, enter the demo workspace, open Planner, choose
10 December 2026, then Equipment. Each browser session can sign in as one of
the fictional teachers. Each has a class in all eight Thursday periods.
The fixture has one available iPad and one laptop. December 17 is closed.
Run `node scripts/check-equipment-pilot.mjs` against a fresh fixture for the
desktop and phone-sized browser exercise. Screenshots appear in
`equipment-evidence/`. The workflow uploads these for review, including
the last visible screen if the test fails.
