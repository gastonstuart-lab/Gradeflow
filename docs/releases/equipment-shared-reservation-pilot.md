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
owner approval. The backend test invokes the adapter directly. The integration draft also connects the Planner Equipment button to a synthetic booking view.

Day snapshot contract: authenticated action "day" with schoolKey and date returns
all eight shared availability counts, an explicit bookingOpen flag, and only the
requester's own dated reservations (including cancelled ones). The Firestore
query uses teacherId and date equality and a bounded result size. A production
index review and physical phone validation are still required.


## Running the teacher-screen pilot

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
