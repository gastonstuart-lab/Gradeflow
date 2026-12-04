# Communication Centre Production Provisioning & Verification Runbook

This runbook documents the Red/Black-gated steps required before activating school-wide Communication Centre data in a live Firebase project. **Do not run live writes without explicit founder approval and a verified database backup.**

## 1. Access & Provisioning Model

Live access is fail-closed under `firestore.staging.rules` and `storage.staging.rules`:

- **`/communicationAccess/{uid}`**: server/admin-provisioned only (`allow write: if false` for clients).
  - Required fields:
    - `active` (`boolean`): `true` enables access; setting `false` immediately revokes reads, writes, and `getAuthorizedStaffDocumentPdf` downloads.
    - `schoolKey` (`string`): school boundary key (e.g., `demo-school`).
    - `role` (`'admin' | 'deptLead' | 'teacher'`)
    - `audienceIds` (`string[]`): must include `'school_all'` for school-wide notices plus any scoped channel/audience IDs (e.g., `'dept_math'`, `'staff_notice'`).
- **`/schools/{schoolKey}/staffDirectory/{uid}`**: non-sensitive staff directory metadata (`uid`, `schoolKey`, `role`, `active`, `displayName`, optional `email`, `department`).

## 2. Safe Staff Provisioning CLI

Use [`scripts/provision-communication-staff.mjs`](../../scripts/provision-communication-staff.mjs):

1. Prepare a staff JSON manifest (non-secret UIDs, roles, and audiences only).
2. Run a **dry-run** first (default behavior — performs zero writes):

```powershell
node scripts/provision-communication-staff.mjs --manifest path/to/staff.json --project <project-id>
```

3. Only after owner sign-off and verified backup, apply with explicit matching `--project` and `--confirm`:

```powershell
node scripts/provision-communication-staff.mjs --manifest path/to/staff.json --project <project-id> --confirm <project-id> --apply
```

## 3. Node 20 Cloud Functions Compatibility

- `functions/package.json` targets `"engines": { "node": "20" }`, `typescript ^5.7.3`, `firebase-admin ^12.7.0`, and `firebase-functions ^6.6.0`.
- `functions/tsconfig.json` compiles to `commonjs` / `es2022`.
- All exported functions (`recordClassroomParticipation`, `ensureClassroomParticipationPeriod`, `rolloverGradingPeriod`, `updateActiveGradingPeriod`, `getAuthorizedStaffDocumentPdf`, `askInstructOS`) have been audited and contain zero Node 22/24-only runtime APIs.
- Hosting + rules + functions cutover for live Communication features remains gated on owner Red/Black approval of `firestore.rules` / `storage.rules` deployment.

## 4. Isolated Verification Commands

Run in isolated Firebase emulators (`auth`, `firestore`, `storage`, `functions`):

```powershell
node staging-tests/communication-unified-emulator.test.mjs
node staging-tests/timetable-sync-cloud-emulator.test.mjs
```
