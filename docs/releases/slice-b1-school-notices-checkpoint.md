# Slice B1 — Isolated Local Development Checkpoint (School Notices)

- **Status:** Isolated local development checkpoint only (NOT pushed, NOT merged, NOT deployed, NOT production-approved).
- **Worktree:** `C:\Users\stuar\.gemini\antigravity\scratch\Gradeflow-slice-b1`
- **Branch:** `feat/comm-slice-b1-notices` (branched from authoritative baseline `commercial-basic/teacher-journey-parity` @ `e952e723e8c092d046bc9e6fd4070b6ace739a17`).
- **Preserved untouched:**
  - HTML preview branch `preview/communication-review-antigravity-20261202` @ `1798b712af6dc6ab508bbabd3553e0e8c6fb5d8e` (untouched)
  - Checked-in production `firestore.rules` and `firebase.json` (untouched; legacy `schools/{schoolKey}/communicationChannels` remains closed)
  - Approved Home, Planner, Classroom, Teaching Studio, all 8 Class Workspace tools, and TaiLearn (untouched)

---

## 1. What Is Implemented vs. Simulated / Deferred

| Area | Status | Notes |
| --- | --- | --- |
| **Access grant model (`NoticeAccessGrant`)** | **Implemented & tested** | Server-provisioned `communicationAccess/{uid}` (`active`, `schoolKey`, `role`, `audienceIds`, `canPublishAudiences`). Fails closed on missing/inactive/malformed grants. Never inferred from email or `/users/{uid}`. |
| **Firestore School Notices repository & service** | **Implemented & tested** | `SchoolNoticeRepository` / `FirestoreSchoolNoticeRepository` + `SchoolNoticeService` (account-switch state clearing with generation token, deduplicated attention count, immediate Read on load, separate idempotent version-specific confirmation, deterministic `clientNoticeId` single-publish, substantive v1→v2 correction, publisher-only tally). |
| **Local Firebase Auth + Firestore emulator rules** | **Implemented & tested** | Isolated under `test/emulator/notices/firebase.json` + `firestore.notices.rules` (Auth `127.0.0.1:9099`, Firestore `127.0.0.1:8180`, project `demo-gradeflow-v2-staging`). |
| **Flutter UI & Shell integration** | **Implemented & tested** | `SchoolNoticesWorkspace` mounted inside `CommunicationHubScreen` (`/communication?tab=notices&noticeId=...`), `OSAppRegistry` copy fixed to staff-only, `OSNotificationShade` refactored to deduplicate notices, redact titles/bodies in Teach Mode, and deep-link to `/communication?tab=notices&noticeId=...` instead of `/admin`. |
| **Staff Messages (1:1 / Dept / Class), Shared PDFs, Restricted Attendance & Office View** | **Deferred** | Intentionally deferred to Slices B2, C, and D per approved sequence. |
| **Live Firebase / Production Hosting** | **Not touched** | Zero live Auth, Firestore rules, Functions, Storage, or Hosting changes. |

---

## 2. Verification Evidence (Two+ Fictional Authenticated Accounts)

### A. Real Local Firebase Auth + Firestore Emulator Suite (`staging-tests/school-notices-emulator.test.mjs`)
Executed via:
```powershell
firebase emulators:exec --only 'firestore,auth' --project demo-gradeflow-v2-staging --config test/emulator/notices/firebase.json "node staging-tests/school-notices-emulator.test.mjs"
```
**10/10 passed** against real Auth Emulator JWT tokens (`grace.wu@demo.local`, `claire.lin@demo.local`, `leo.wu@demo.local`, `outsider@demo.local`) and real Firestore Emulator rules:
1. Publisher (`Principal Grace Wu`) publishes `science-team` notice `v1` (`requiresAck: true`).
2. Authorized recipient (`Ms. Claire Lin`) reads notice, records `readVersion: 1`, then confirms `ackedVersion: 1`.
3. **Persistence after refresh:** Fresh Auth sign-in for `Ms. Claire Lin` reads back `readVersion: 1` and `ackedVersion: 1`.
4. **Version-specific correction:** Publisher updates notice to `v2`; Claire confirms `v2` preserving `priorAckVersions: [1]`; Publisher reads aggregate tally (`confirmedCount: 1`).
5. **Server-side denial for unassigned second account (`Mr. Leo Wu`, `all-staff` only):** Denied (`HTTP 403`) reading `science-team` notice, writing receipt, and publishing notices.
6. **Teacher non-publisher containment (`Ms. Claire Lin`):** Denied (`HTTP 403`) listing receipts (publisher tally) and writing another user's receipt.
7. **Unprovisioned outsider (`outsider@demo.local`):** Denied (`HTTP 403`) self-provisioning `communicationAccess/{uid}` and reading notices.
8. **Legacy containment preserved:** `schools/demo-academy/communicationChannels/all-staff` remains denied (`HTTP 403`).

### B. Flutter Unit & Widget Tests (`test/school_notices_slice_b1_test.dart`, `test/os_app_registry_test.dart`)
Executed via `flutter test --no-pub test/school_notices_slice_b1_test.dart test/os_app_registry_test.dart` — **7/7 passed**:
- `NoticeAccessGrant` fail-closed validation
- `OSAppRegistry` staff-only description & `hideInTeachMode: true`
- Full `SchoolNoticeService` lifecycle (idempotent single-publish, account-switch state clearing, deduplicated attention count, Read vs Confirm separation, v1→v2 correction with `priorAckVersions: [1]`)
- `SchoolNoticesWorkspace` widget tests (auto-Read on load, explicit `Confirm I've read this` → `Confirmed (v1)`, publisher button hidden from teachers, `Access unavailable` for unprovisioned user)

---

## 3. Runnable Local Opening Instructions

1. **Re-run the automated local emulator proof:**
   ```powershell
   cd C:\Users\stuar\.gemini\antigravity\scratch\Gradeflow-slice-b1
   firebase emulators:exec --only 'firestore,auth' --project demo-gradeflow-v2-staging --config test/emulator/notices/firebase.json "node staging-tests/school-notices-emulator.test.mjs"
   ```
2. **Run the Slice B1 Flutter unit & widget tests:**
   ```powershell
   cd C:\Users\stuar\.gemini\antigravity\scratch\Gradeflow-slice-b1
   flutter test --no-pub test/school_notices_slice_b1_test.dart test/os_app_registry_test.dart
   ```
3. **Start local emulators interactively (optional, for manual Flutter web testing on loopback):**
   ```powershell
   firebase emulators:start --only 'firestore,auth' --project demo-gradeflow-v2-staging --config test/emulator/notices/firebase.json
   ```

---

## 4. Known Limitations
- **SDK / `google_fonts 6.2.1` mismatch on this PC:** The newer Flutter SDK installed on this machine rejects a pre-existing `const` `FontWeight` map in `google_fonts 6.2.1` (locked in `pubspec.lock`), which blocks running older widget tests that transitively import `theme.dart` (such as `communication_layout_test.dart`) without upgrading `google_fonts` or pinning the repo's CI Flutter SDK version. We did not modify `pubspec.yaml` or `pubspec.lock` to keep baseline dependencies untouched.
- **No browser E2E against Flutter web yet:** Emulator persistence and security rules are proven directly against real Auth + Firestore emulators, and Flutter UI state is proven via widget tests; full Flutter-web-in-Chrome against local emulators requires resolving the `google_fonts 6.2.1` / Flutter SDK version alignment first.
- **Emulator-only rules:** `test/emulator/notices/firestore.notices.rules` is strictly for local emulator development; production `firestore.rules` remains closed until separate owner review & production approval.

---

## 5. Rollback & Next Priority
- **Rollback:** Zero production or baseline impact. To discard this slice completely, simply remove the isolated worktree (`git worktree remove C:\Users\stuar\.gemini\antigravity\scratch\Gradeflow-slice-b1`) and delete local branch `feat/comm-slice-b1-notices`. Production `firestore.rules`, `commercial-basic/teacher-journey-parity` (`e952e72`), and preview A3 (`1798b71`) are completely untouched.
- **Next Priority:**
  1. Align local Flutter SDK / `google_fonts` compatibility so full Flutter-web-in-Chrome interactive testing against the local Auth + Firestore emulators runs cleanly for Stuart.
  2. Once Slice B1 is reviewed and approved, proceed to **Slice B2 (Provisioned 1:1 Colleague Messaging)** on the same isolated emulator-backed architecture.
