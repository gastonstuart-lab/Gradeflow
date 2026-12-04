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
    - `displayName` (non-empty string): trusted sender identity; must match the directory name. Messaging rules reject names absent from this grant.
    - `canPublishAudiences` (`string[]`): explicit notice-publishing permissions within `audienceIds`; defaults to empty. An admin role alone does not grant notice publication.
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

The CLI commits each staff grant and directory entry atomically. Supply boolean `active` values and a display name for revocation as well as activation. Use `attendance-office` audience membership for Office access; the supported roles remain `admin`, `deptLead`, and `teacher`. Review the actual staff UIDs, school boundary, memberships and publisher permissions with the owner before any live apply.

## 3. Selective Cloud Functions Deployment

- `functions/package.json` now targets `"engines": { "node": "22" }`. The four Stage 2 functions are already deployed on Node 22. Stage 3 needs only `getAuthorizedStaffDocumentPdf`; never use a blanket Functions deployment or redeploy `askInstructOS` (existing production Node 20 service).
- `functions/tsconfig.json` compiles to `commonjs` / `es2022`.
- Existing isolated PDF authorization, byte equality and revocation evidence is in `evidence/comm-rc-20261203/extended-browser-pass.txt`; reuse it. Verify the selective deployed PDF function on Node 22 with synthetic records before activation.
- Hosting + rules + functions cutover for live Communication features remains gated on owner Red/Black approval of `firestore.rules` / `storage.rules` deployment.

## Essential live activation gate

- Read-only production metadata check on 4 December 2026 confirmed the configured `gradeflow-20260113.firebasestorage.app` bucket and its Storage rules release do not exist. Only Functions source/upload and backup buckets exist; do not reuse those. Owner approval must include creating the Firebase default bucket in `asia-east1`, matching the existing Firestore location. The prepared REST request is `POST https://firebasestorage.googleapis.com/v1alpha/projects/gradeflow-20260113/defaultBucket` with `{"location":"ASIA-EAST1"}`. This is preparation, not an executed request. See [Firebase default-bucket API](https://firebase.google.com/docs/reference/rest/storage/rest/v1alpha/projects.defaultBucket/create).
- After bucket creation, immediately deploy the reviewed Storage rules, enable the documented [Storage-to-Firestore rules permissions](https://firebase.google.com/docs/storage/security/rules-conditions), and verify anonymous/cross-school/nonmember denial using synthetic objects before granting real staff access. Verify no public IAM grant or download token exposes those objects. The new bucket initially contains no school records; rollback closes its rules and removes synthetic objects, without deleting any real documents.
- The narrowly required cross-service grant is `roles/firebaserules.firestoreServiceAgent` for `service-851087972500@gcp-sa-firebasestorage.iam.gserviceaccount.com`; current project IAM has no grant for that service agent. Include this exact grant in owner approval. Firebase CLI skips its interactive cross-service permission setup under `--non-interactive`, so explicitly verify the grant before testing; do not assume rule deployment establishes it.
- Retain the approved recovery SHA `172bf1d` and Classroom V2 switch. Stage 2A must pass live adoption, rollover and historical Excel verification before Stage 2B participation is enabled.
- Use the existing `firestore.staging.rules` candidate, preserving both `/users/{uid}` ownership and the read-only grading vault. Keep legacy communicationChannels closed. Reuse the existing 13 security groups and 15 extended browser assertions; this is not a new audit.
- `storage.staging.rules` permits audience-scoped direct object reads for active staff at the exact metadata path and denies all client writes. The PDF callable separately verifies membership, metadata/path and the 6 MiB limit. Verify Storage-to-Firestore cross-service access on the actual bucket; capture prior Storage rules/version and restore it on failure. Bytes already delivered cannot be revoked.
- Require owner-approved staff manifest and explicit approval before production rules, Storage, PDF-function deployment or provisioning. Verify synthetic teacher/Office messaging, notice publisher permissions, account isolation and PDF revocation with independent sessions on the released app before introducing real communications.

## 4. Isolated Verification Commands

Run in isolated Firebase emulators (`auth`, `firestore`, `storage`, `functions`):

```powershell
node staging-tests/communication-unified-emulator.test.mjs
node staging-tests/timetable-sync-cloud-emulator.test.mjs
```
