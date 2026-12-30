#!/usr/bin/env node
/**
 * Safe, auditable staff communication provisioning CLI for InstructOS / GradeFlow.
 *
 * Defaults to DRY-RUN mode (prints planned Firestore writes and exits 0).
 * Live writes require ALL of:
 *   --apply
 *   --project <firebase-project-id>
 *   --confirm <firebase-project-id>
 *
 * Usage (dry-run):
 *   node scripts/provision-communication-staff.mjs --manifest staff.json --project demo-gradeflow-v2-staging
 *
 * Usage (apply with explicit confirmation):
 *   node scripts/provision-communication-staff.mjs --manifest staff.json --project my-project --confirm my-project --apply
 */

import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';

const ALLOWED_ROLES = new Set(['admin', 'deptLead', 'teacher']);
const ALLOWED_OFFICE_SCOPES = new Set([
  'academic_affairs',
  'attendance_office',
  'general_affairs',
  'student_affairs',
  'equipment_admin',
  'leadership',
]);

export function parseArgs(argv) {
  const args = { apply: false, manifest: '', project: '', confirm: '' };
  for (let i = 0; i < argv.length; i += 1) {
    const token = argv[i];
    if (token === '--apply') args.apply = true;
    else if (token === '--manifest') args.manifest = argv[++i] ?? '';
    else if (token === '--project') args.project = argv[++i] ?? '';
    else if (token === '--confirm') args.confirm = argv[++i] ?? '';
    else throw new Error(`Unknown option: ${token}`);
  }
  return args;
}

function assertSafeSegment(value, field) {
  const s = typeof value === 'string' ? value.trim() : '';
  if (!s || s.length > 160 || s.includes('/') || s.includes('\\') || s === '.' || s === '..') {
    throw new Error(`Invalid ${field}: "${value}"`);
  }
  return s;
}

export function normalizeStaffRecord(raw) {
  if (!raw || typeof raw !== 'object') {
    throw new Error('Staff entry must be a JSON object.');
  }
  const uid = assertSafeSegment(raw.uid, 'uid');
  const schoolKey = assertSafeSegment(raw.schoolKey, 'schoolKey');
  const role = typeof raw.role === 'string' ? raw.role.trim() : '';
  if (!ALLOWED_ROLES.has(role)) {
    throw new Error(`Invalid role "${role}" for ${uid}; expected admin, deptLead, or teacher.`);
  }
  if (raw.active !== undefined && typeof raw.active !== 'boolean') {
    throw new Error(`active must be a boolean for ${uid}.`);
  }
  const active = raw.active !== false;
  if (raw.audienceIds !== undefined && !Array.isArray(raw.audienceIds)) {
    throw new Error(`audienceIds must be an array for ${uid}.`);
  }
  const rawAudiences = Array.isArray(raw.audienceIds)
    ? raw.audienceIds.map((v) => assertSafeSegment(v, 'audienceId'))
    : ['school_all'];
  const audienceSet = new Set(rawAudiences);
  if (active) audienceSet.add('school_all');

  const displayName = typeof raw.displayName === 'string' ? raw.displayName.trim() : '';
  if (!displayName || displayName.length > 160) {
    throw new Error(`A displayName of 1–160 characters is required for ${uid}.`);
  }
  if (raw.canPublishAudiences !== undefined && !Array.isArray(raw.canPublishAudiences)) {
    throw new Error(`canPublishAudiences must be an array for ${uid}.`);
  }
  const canPublishAudiences = [...new Set((raw.canPublishAudiences ?? [])
    .map((v) => assertSafeSegment(v, 'canPublishAudience')))];
  if (canPublishAudiences.some((audience) => !audienceSet.has(audience))) {
    throw new Error(`Publishing permissions must be within audienceIds for ${uid}.`);
  }
  const email = typeof raw.email === 'string' ? raw.email.trim() : '';
  const department = typeof raw.department === 'string' ? raw.department.trim() : '';
  if (raw.officeScopes !== undefined && !Array.isArray(raw.officeScopes)) {
    throw new Error(`officeScopes must be an array for ${uid}.`);
  }
  const officeScopes = [...new Set((raw.officeScopes ?? []).map((v) => {
    const scope = assertSafeSegment(v, 'officeScope');
    if (!ALLOWED_OFFICE_SCOPES.has(scope)) {
      throw new Error(`Invalid officeScope "${scope}" for ${uid}.`);
    }
    return scope;
  }))];
  if (raw.departments !== undefined && !Array.isArray(raw.departments)) {
    throw new Error(`departments must be an array for ${uid}.`);
  }
  const departments = [...new Set((raw.departments ?? [])
    .map((v) => assertSafeSegment(v, 'department')))];

  const accessDoc = {
    active,
    schoolKey,
    role,
    displayName,
    audienceIds: Array.from(audienceSet),
    canPublishAudiences,
    ...(officeScopes.length > 0 ? { officeScopes } : {}),
    ...(departments.length > 0 ? { departments } : {}),
  };
  const directoryDoc = displayName
    ? {
        uid,
        schoolKey,
        role,
        active,
        displayName,
        ...(email ? { email } : {}),
        ...(department ? { department } : {}),
        ...(officeScopes.length > 0 ? { officeScopes } : {}),
        ...(departments.length > 0 ? { departments } : {}),
      }
    : null;

  return {
    uid,
    schoolKey,
    accessPath: `communicationAccess/${uid}`,
    accessDoc,
    directoryPath: directoryDoc ? `schools/${schoolKey}/staffDirectory/${uid}` : null,
    directoryDoc,
  };
}

export function buildProvisioningPlan(records) {
  if (!Array.isArray(records) || records.length === 0) {
    throw new Error('Manifest must contain a non-empty JSON array of staff entries.');
  }
  const seenUids = new Set();
  const plan = [];
  for (const raw of records) {
    const entry = normalizeStaffRecord(raw);
    if (seenUids.has(entry.uid)) {
      throw new Error(`Duplicate uid in manifest: ${entry.uid}`);
    }
    seenUids.add(entry.uid);
    plan.push(entry);
  }
  return plan;
}

export function loadAdminSdk() {
  const require = createRequire(path.resolve('functions/package.json'));
  return {adminApp: require('firebase-admin/app'), adminFs: require('firebase-admin/firestore')};
}

async function applyPlan(plan, projectId) {
  const {adminApp, adminFs} = loadAdminSdk();
  if (adminApp.getApps().length === 0) {
    adminApp.initializeApp({ projectId });
  }
  const db = adminFs.getFirestore();
  for (const item of plan) {
    const batch = db.batch();
    batch.set(db.doc(item.accessPath),
      { ...item.accessDoc, updatedAt: adminFs.FieldValue.serverTimestamp() },
      { merge: true },
    );
    if (item.directoryPath && item.directoryDoc) {
      batch.set(db.doc(item.directoryPath),
        { ...item.directoryDoc, updatedAt: adminFs.FieldValue.serverTimestamp() },
        { merge: true },
      );
    }
    await batch.commit();
  }
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  if (!args.manifest) {
    console.error('Error: --manifest <path-to-json> is required.');
    process.exit(1);
  }
  const rawText = fs.readFileSync(args.manifest, 'utf8').replace(/^\uFEFF/, '');
  const rawJson = JSON.parse(rawText);
  const plan = buildProvisioningPlan(rawJson);
  console.log(
    JSON.stringify(
      {
        mode: args.apply ? 'apply' : 'dry-run',
        project: args.project || '(unspecified)',
        count: plan.length,
        operations: plan,
      },
      null,
      2,
    ),
  );
  if (!args.apply) {
    console.log('Dry-run complete. Re-run with --apply --project <id> --confirm <id> to write.');
    return;
  }
  if (!args.project || args.confirm !== args.project) {
    console.error('Refusing to apply: --project <id> and matching --confirm <id> are required.');
    process.exit(2);
  }
  await applyPlan(plan, args.project);
  console.log(`Applied ${plan.length} staff provisioning records to ${args.project}.`);
}

if (import.meta.url === `file://${path.resolve(process.argv[1] || '')}` || process.argv[1]?.endsWith('provision-communication-staff.mjs')) {
  main().catch((err) => {
    console.error(err?.stack || String(err));
    process.exit(1);
  });
}
