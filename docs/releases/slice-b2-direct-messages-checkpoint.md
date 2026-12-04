# Communication Centre Slice B2 — Acceptance Evidence Bundle

**Date:** 2 December 2026  
**Isolated Branch:** `feat/comm-slice-b2-direct-messages` (worktree `C:\Users\stuar\.gemini\antigravity\scratch\Gradeflow-slice-b2`)  
**Base Commit:** `4a114761c6833b2ebb06b1e63c3082abfb9cb746` (`feat/comm-slice-b1-notices`, branched from `commercial-basic/teacher-journey-parity` @ `e952e723e8c092d046bc9e6fd4070b6ace739a17`)  
**Implementation Commit:** `c247515135c9f86e80b16191e2f731331d796f1a` (local, unpushed)  
**Shared Handover Commit:** `07fe6f6` (`origin/docs/shared-handover`)  
**Production Safety:** No merges, no deployments, no live Firebase Auth/Firestore/Functions/Storage/Hosting changes. Checked-in `firestore.rules` and `firebase.json` are untouched.

## Scope Delivered (Preserving Approved A3 Communication Centre Design)
- **Provisioned 1:1 Colleague Messaging:**
  - `lib/models/direct_message_models.dart` — `StaffDirectoryMember`, `DirectMessageThread`, `DirectMessageItem`, `DirectThreadReadState`, `PendingDirectMessage`, deterministic `canonicalDirectThreadId(uidA, uidB)`.
  - `lib/repositories/direct_message_repository.dart` — `FirestoreDirectMessageRepository` (writes messages at `directThreads/{threadId}/messages/{clientMessageId}` for idempotent reconnect delivery without duplicates) + `InMemoryDirectMessageRepository`.
  - `lib/services/direct_message_service.dart` — school-scoped 1:1 messaging, immediate state clearing on sign-out/account switch, unread counts, mark-read, outbox retry.
  - `lib/components/direct_messages_workspace.dart` — scoped colleague picker modal, single `Private 1:1 · Staff only` badge beside title, `Send to <Colleague>` button, unread dots, Teach Mode redaction, unprovisioned fail-closed.
  - Wired into `lib/providers/app_providers.dart`, `lib/screens/communication_hub_screen.dart` (live `Messages` tab with unread badge alongside `School notices`), and `lib/nav.dart` (`?tab=messages&threadId=...`).
- **Isolated Emulator Rules & Tests:**
  - `test/emulator/communication_b2/firebase.json` & `test/emulator/communication_b2/firestore.b2.rules`
  - `staging-tests/direct-messages-b2-emulator.test.mjs`
  - `test/direct_messages_slice_b2_test.dart`

## Verified Test Evidence
1. **Slice B2 Local Firebase Auth (`127.0.0.1:9099`) + Firestore (`127.0.0.1:8180`) Emulator Security & Persistence (`staging-tests/direct-messages-b2-emulator.test.mjs`):** **9/9 PASSED**
   - `[1]` Provisioned teacher (Claire) reads School A staff directory; unassigned (Leo) & wrong-school (Kai) DENIED (`403`).
   - `[2]` Claire creates deterministic 1:1 thread `dm__claire__mei` and sends message 1 (`client_msg_001`).
   - `[3]` Mei reads thread & message 1 (persistence verified), marks read, and replies with message 2.
   - `[4]` Duplicate prevention & immutability: re-creating `client_msg_001`, editing, or deleting is DENIED.
   - `[5]` Same-school 3rd teacher (Sam) DENIED (`403`) from reading/posting in Claire↔Mei 1:1 thread or reading readStates.
   - `[6]` Unassigned (Leo) and wrong-school (Kai) DENIED (`403`) from reading/creating threads in School A.
   - `[7]` Spoofing (`senderUid` mismatch, unprovisioned recipient Leo, mutating `participantUids`) DENIED (`403`).
   - `[8]` **Mid-conversation membership revocation:** Setting `communicationAccess/{mei}.active = false` mid-conversation immediately blocked Mei at the Firestore backend (`403`) from reading the thread, reading messages, sending new messages, or updating readStates, while Claire retained read access.
   - `[9]` Legacy `communicationChannels` remains DENIED (`403`).
2. **Slice B1 School Notices Emulator Regression (`staging-tests/school-notices-emulator.test.mjs` on Slice B2 branch):** **10/10 PASSED** (verified zero regression to Slice B1 Notices).
3. **Flutter `3.38.0` Static Analysis (`flutter analyze --no-pub`):** **0 issues** across all 8 Slice B2 Dart files.
4. **Flutter `3.38.0` Unit & Widget Tests (`flutter test --no-pub`):** **14/14 PASSED**
   - `test/direct_messages_slice_b2_test.dart` (3/3: deterministic thread IDs, unread increment/clear, reconnect retry duplicate prevention, A3 guardrails, Teach Mode redaction, unprovisioned fail-closed).
   - Existing regressions (11/11): `test/school_notices_slice_b1_test.dart`, `test/communication_layout_test.dart`, `test/communication_service_test.dart`, `test/os_app_registry_test.dart`.

## Known Limits / Not Yet Run
- Compiled Flutter Web UI E2E against live local emulators for Slice B2 has not been executed yet (Dart unit/widget + real REST/Auth/Firestore emulator rules tests are both green).
- Production `firestore.rules` consolidation (combining B1 Notices + B2 Direct Messages) is intentionally deferred until owner review and approval.
