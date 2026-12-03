// Consolidated Firebase Auth + Firestore + Storage + Functions Emulator test
// verifying ALL staging security rules (firestore.staging.rules + storage.staging.rules)
// plus live getAuthorizedStaffDocumentPdf byte streaming and instant permission revocation.
import assert from 'node:assert/strict';
import {createWithServerTime} from './server-timestamp-write.mjs';
import { execFileSync } from 'node:child_process';

const withHttp = (v) => (v.startsWith('http://') || v.startsWith('https://') ? v : `http://${v}`);
const PROJECT_ID = process.env.GRADEFLOW_EMULATOR_PROJECT || 'demo-gradeflow-v2-staging';
const BUCKET = `${PROJECT_ID}.appspot.com`;
const AUTH_HOST = withHttp(process.env.FIREBASE_AUTH_EMULATOR_HOST || process.env.AUTH_EMULATOR_HOST || '127.0.0.1:9099');
const FS_HOST = withHttp(process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8180');
const ST_HOST = withHttp(process.env.FIREBASE_STORAGE_EMULATOR_HOST || process.env.STORAGE_EMULATOR_HOST || '127.0.0.1:9199');
const FN_HOST = withHttp(process.env.FUNCTIONS_EMULATOR_HOST || '127.0.0.1:5001');
const FN_URL = `${FN_HOST}/${PROJECT_ID}/us-central1/getAuthorizedStaffDocumentPdf`;
const FS_BASE = `${FS_HOST}/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const OWNER_HEADERS = {
  Authorization: 'Bearer owner',
  'Content-Type': 'application/json',
};

function str(v) {
  return { stringValue: String(v) };
}
function bool(v) {
  return { booleanValue: Boolean(v) };
}
function int(v) {
  return { integerValue: String(v) };
}
function arr(list) {
  return { arrayValue: { values: list.map(str) } };
}
function nullVal() {
  return { nullValue: null };
}

async function createAuthUser(email) {
  const res = await fetch(
    `${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-api-key`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email,
        password: 'SyntheticTestPassword!1',
        returnSecureToken: true,
      }),
    },
  );
  const data = await res.json();
  if (!res.ok) {
    throw new Error(`Auth signUp failed for ${email}: ${JSON.stringify(data)}`);
  }
  return { uid: data.localId, token: data.idToken };
}

async function adminSetDoc(docPath, fields) {
  const res = await fetch(`${FS_BASE}/${docPath}`, {
    method: 'PATCH',
    headers: OWNER_HEADERS,
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) {
    throw new Error(`adminSetDoc ${docPath} failed: ${res.status} ${await res.text()}`);
  }
}

async function adminUploadStorageObject(objectPath, bytesText) {
  const url = `${ST_HOST}/v0/b/${BUCKET}/o?uploadType=media&name=${encodeURIComponent(objectPath)}`;
  const res = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: 'Bearer owner',
      'Content-Type': 'application/pdf',
    },
    body: bytesText,
  });
  if (!res.ok) {
    throw new Error(`adminUploadStorageObject failed: ${res.status} ${await res.text()}`);
  }
}

function userHeaders(token) {
  return token
    ? { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }
    : { 'Content-Type': 'application/json' };
}

async function fsGet(docPath, token) {
  return fetch(`${FS_BASE}/${docPath}`, {
    method: 'GET',
    headers: userHeaders(token),
  });
}

async function fsList(collectionPath, token) {
  return fetch(`${FS_BASE}/${collectionPath}`, {
    method: 'GET',
    headers: userHeaders(token),
  });
}

async function fsSet(docPath, fields, token, updateMask = null) {
  if (fields.createdAt?.serverTimestamp === true) {
    return createWithServerTime(FS_BASE, docPath, fields, token);
  }
  const maskQuery = updateMask
    ? `?${updateMask.map((f) => `updateMask.fieldPaths=${encodeURIComponent(f)}`).join('&')}`
    : '';
  return fetch(`${FS_BASE}/${docPath}${maskQuery}`, {
    method: 'PATCH',
    headers: userHeaders(token),
    body: JSON.stringify({ fields }),
  });
}

async function storageGet(objectPath, token) {
  const url = `${ST_HOST}/v0/b/${BUCKET}/o/${encodeURIComponent(objectPath)}?alt=media`;
  return fetch(url, {
    method: 'GET',
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  });
}

async function storagePut(objectPath, body, token) {
  const url = `${ST_HOST}/v0/b/${BUCKET}/o?uploadType=media&name=${encodeURIComponent(objectPath)}`;
  return fetch(url, {
    method: 'POST',
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      'Content-Type': 'application/pdf',
    },
    body,
  });
}

async function callPdfFunction(token, data) {
  const res = await fetch(FN_URL, {
    method: 'POST',
    headers: userHeaders(token),
    body: JSON.stringify({ data }),
  });
  const json = await res.json();
  return { status: res.status, json };
}

let passedChecks = 0;
function check(label) {
  passedChecks += 1;
  process.stdout.write(`  ✓ [${passedChecks}] ${label}\n`);
}

// 1. Verify merged grading-period rule compatibility cleanly.
execFileSync('node', ['staging-tests/classroom-participation-emulator.mjs'], {
  stdio: 'pipe',
});
check('classroom-participation-emulator rule merge syntax compatible');

const runId = Date.now();
const claire = await createAuthUser(`claire.u.${runId}@demo.academy`);
const alex = await createAuthUser(`alex.u.${runId}@demo.academy`);
const grace = await createAuthUser(`grace.u.${runId}@demo.academy`);
const revoked = await createAuthUser(`revoked.u.${runId}@demo.academy`);
const other = await createAuthUser(`other.u.${runId}@other.academy`);

const school = `demo-academy-${runId}`;
const otherSchool = `other-academy-${runId}`;
const syntheticPdf = '%PDF-1.4\n1 0 obj << /Type /Catalog >> endobj\n%%EOF\n';
const labPath = `schools/${school}/sharedDocuments/doc-lab/lab-safety-checklist.pdf`;

// Seed provisioned access grants & shared resources via owner privileges.
await adminSetDoc(`communicationAccess/${claire.uid}`, {
  active: bool(true),
  schoolKey: str(school),
  role: str('teacher'),
  displayName: str('Claire Bennett'),
  audienceIds: arr(['all-staff', 'science-dept', 'class-7b']),
  canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${alex.uid}`, {
  active: bool(true),
  schoolKey: str(school),
  role: str('teacher'),
  displayName: str('Alex Rivera'),
  audienceIds: arr(['all-staff', 'math-dept']),
  canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${grace.uid}`, {
  active: bool(true),
  schoolKey: str(school),
  role: str('admin'),
  displayName: str('Grace Lin'),
  audienceIds: arr(['all-staff', 'attendance-office', 'science-dept', 'class-7b']),
  canPublishAudiences: arr(['all-staff', 'science-dept']),
});
await adminSetDoc(`communicationAccess/${revoked.uid}`, {
  active: bool(false),
  schoolKey: str(school),
  role: str('teacher'),
  displayName: str('Former Teacher'),
  audienceIds: arr(['all-staff', 'science-dept']),
  canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${other.uid}`, {
  active: bool(true),
  schoolKey: str(otherSchool),
  role: str('admin'),
  displayName: str('Sam External'),
  audienceIds: arr(['all-staff', 'science-dept', 'attendance-office']),
  canPublishAudiences: arr(['all-staff']),
});

await adminSetDoc(`schools/${school}/staffDirectory/${grace.uid}`, {
  uid: str(grace.uid),
  displayName: str('Grace Lin'),
  roleLabel: str('Administration Office'),
  active: bool(true),
});
await adminSetDoc(`schools/${school}/staffSpaces/science-dept-space`, {
  schoolKey: str(school),
  audienceId: str('science-dept'),
  kind: str('department'),
  name: str('Science Department'),
});
await adminSetDoc(`schools/${school}/staffSpaces/class-7b-space`, {
  schoolKey: str(school),
  audienceId: str('class-7b'),
  classId: str('class-7b'),
  kind: str('class'),
  name: str('Class 7B Teaching Team'),
});
await adminSetDoc(`schools/${school}/sharedDocuments/doc-lab`, {
  schoolKey: str(school),
  title: str('Lab Safety Checklist'),
  fileName: str('lab-safety-checklist.pdf'),
  storagePath: str(labPath),
  audienceIds: arr(['science-dept']),
  versionLabel: str('v2.1'),
});
await adminSetDoc(`schools/${otherSchool}/notices/ext-notice`, {
  schoolKey: str(otherSchool),
  audienceId: str('all-staff'),
  publishedByUid: str(other.uid),
  version: int(1),
  status: str('active'),
  title: str('External Notice'),
  body: str('Synthetic external school notice'),
});
await adminUploadStorageObject(labPath, syntheticPdf);

// 2. Legacy workspace isolation (matching staging-tests/rules.test.mjs core assertions) + fail-closed channels.
assert.equal((await fsSet(`users/${claire.uid}/classes/science`, { name: str('Synthetic Science') }, claire.token)).status, 200);
assert.equal((await fsGet(`users/${claire.uid}/classes/science`, claire.token)).status, 200);
assert.equal((await fsGet(`users/${claire.uid}/classes/science`, alex.token)).status, 403);
assert.equal((await fsSet(`users/${claire.uid}/classes/science`, { name: str('Tampered') }, alex.token)).status, 403);
assert.equal((await fsGet(`users/${claire.uid}/classes/science`, null)).status, 403);
assert.equal((await fsGet('schools/school-one/communicationChannels/class-news', claire.token)).status, 403);
assert.equal((await fsSet('schools/school-one/communicationChannels/class-news', { body: str('bad') }, claire.token)).status, 403);
check('Teacher /users/{uid} boundary & legacy communicationChannels fail-closed');

// 3. communicationAccess get-only (no list/write).
assert.equal((await fsGet(`communicationAccess/${claire.uid}`, claire.token)).status, 200);
assert.equal((await fsList('communicationAccess', claire.token)).status, 403);
assert.equal((await fsGet(`communicationAccess/${alex.uid}`, claire.token)).status, 403);
assert.equal((await fsSet(`communicationAccess/${claire.uid}`, { role: str('admin') }, claire.token)).status, 403);
check('communicationAccess allow get only (no collection list, peer read, or client write)');

// 4. B1 Notices + receipts + cross-school isolation.
assert.equal(
  (await fsSet(`schools/${school}/notices/n1`, {
    schoolKey: str(school),
    audienceId: str('all-staff'),
    publishedByUid: str(claire.uid),
    version: int(1),
    status: str('active'),
    title: str('Unauthorized'),
    body: str('Nope'),
  }, claire.token)).status,
  403,
);
assert.equal(
  (await fsSet(`schools/${school}/notices/n1`, {
    schoolKey: str(school),
    audienceId: str('all-staff'),
    publishedByUid: str(grace.uid),
    version: int(1),
    status: str('active'),
    title: str('Fire drill Friday'),
    body: str('Synthetic drill notice'),
  }, grace.token)).status,
  200,
);
assert.equal((await fsGet(`schools/${school}/notices/n1`, claire.token)).status, 200);
assert.equal((await fsGet(`schools/${school}/notices/n1`, revoked.token)).status, 403);
assert.equal((await fsGet(`schools/${school}/notices/n1`, other.token)).status, 403);
assert.equal((await fsGet(`schools/${otherSchool}/notices/ext-notice`, claire.token)).status, 403);
assert.equal(
  (await fsSet(`schools/${school}/notices/n1/receipts/${claire.uid}`, {
    uid: str(claire.uid),
    readVersion: int(1),
    ackedVersion: int(1),
  }, claire.token)).status,
  200,
);
assert.equal((await fsList(`schools/${school}/notices/n1/receipts`, claire.token)).status, 403);
assert.equal((await fsList(`schools/${school}/notices/n1/receipts`, grace.token)).status, 200);
check('B1 notices publisher gating, audience/revocation, receipts privacy & cross-school isolation');

// 5. B2 Direct messages + confidentiality.
const dmId = `dm_${claire.uid}_${grace.uid}`;
assert.equal((await fsGet(`schools/${school}/directThreads/${dmId}`, claire.token)).status, 404);
assert.equal((await fsGet(`schools/${school}/directThreads/${dmId}`, null)).status, 403);
assert.equal((await fsGet(`schools/${school}/staffDirectory/${grace.uid}`, claire.token)).status, 200);
assert.equal((await fsGet(`schools/${school}/staffDirectory/${grace.uid}`, other.token)).status, 403);
assert.equal(
  (await fsSet(`schools/${school}/directThreads/${dmId}`, {
    schoolKey: str(school),
    participantUids: arr([claire.uid, grace.uid]),
    lastMessagePreview: str(''),
    lastMessageAt: str('2026-12-03T08:00:00Z'),
    lastSenderUid: str(claire.uid),
    updatedAt: str('2026-12-03T08:00:00Z'),
  }, claire.token)).status,
  200,
);
assert.equal(
  (await fsSet(`schools/${school}/directThreads/${dmId}/messages/m1`, {
    senderUid: str(claire.uid),
    clientMessageId: str('m1'),
    senderName: str('Claire Bennett'), createdAt: {serverTimestamp: true},
    body: str('Synthetic confidential parent call follow-up'),
  }, claire.token)).status,
  200,
);
assert.equal((await fsGet(`schools/${school}/directThreads/${dmId}/messages/m1`, grace.token)).status, 200);
assert.equal((await fsGet(`schools/${school}/directThreads/${dmId}/messages/m1`, alex.token)).status, 403);
assert.equal((await fsGet(`schools/${school}/directThreads/${dmId}`, other.token)).status, 403);
assert.equal(
  (await fsSet(`schools/${school}/directThreads/${dmId}/messages/m1`, { body: str('Edited') }, claire.token, ['body'])).status,
  403,
);
assert.equal(
  (await fsSet(`schools/${school}/directThreads/${dmId}/readStates/${alex.uid}`, { read: bool(true) }, alex.token)).status,
  403,
);
check('B2 staffDirectory, 1:1 thread isolation, message immutability & readStates');

// 6. C Department/Class Spaces + sharedDocuments metadata.
assert.equal((await fsGet(`schools/${school}/staffSpaces/science-dept-space`, claire.token)).status, 200);
assert.equal((await fsGet(`schools/${school}/staffSpaces/science-dept-space`, alex.token)).status, 403);
assert.equal(
  (await fsSet(`schools/${school}/staffSpaces/class-7b-space/messages/sm1`, {
    senderUid: str(claire.uid),
    clientMessageId: str('sm1'),
    senderName: str('Claire Bennett'), createdAt: {serverTimestamp: true},
    body: str('Synthetic Class 7B planning note'),
  }, claire.token)).status,
  200,
);
assert.equal(
  (await fsSet(`schools/${school}/staffSpaces/class-7b-space/messages/sm2`, {
    senderUid: str(alex.uid),
    clientMessageId: str('sm2'),
    body: str('Unauthorized post'),
  }, alex.token)).status,
  403,
);
assert.equal((await fsGet(`schools/${school}/sharedDocuments/doc-lab`, claire.token)).status, 200);
assert.equal((await fsGet(`schools/${school}/sharedDocuments/doc-lab`, alex.token)).status, 403);
assert.equal((await fsSet(`schools/${school}/sharedDocuments/doc-tamper`, { title: str('Tamper') }, grace.token)).status, 403);
check('C staffSpaces audience enforcement, immutable space messages & sharedDocuments metadata');

// 7. D Attendance -> Office View, Teacher <-> Office replies & privateAttendanceNotes isolation.
const recordKey = 'class-7b_2026-12-03_P2_S04';
assert.equal((await fsGet(`schools/${school}/attendanceRecords/${recordKey}`, claire.token)).status, 404);
assert.equal((await fsGet(`schools/${school}/attendanceRecords/${recordKey}`, null)).status, 403);
assert.equal(
  (await fsSet(`schools/${school}/attendanceRecords/${recordKey}`, {
    schoolKey: str(school),
    classId: str('class-7b'),
    reportedByUid: str(claire.uid),
    status: str('absent'),
    followUpStatus: str('open'),
    updatedAt: str('2026-12-03T08:30:00Z'),
  }, claire.token)).status,
  200,
);
assert.equal(
  (await fsSet(`schools/${school}/attendanceRecords/${recordKey}`, {
    followUpStatus: str('handled'),
  }, claire.token, ['followUpStatus'])).status,
  403,
);
assert.equal(
  (await fsSet(`schools/${school}/attendanceRecords/${recordKey}`, {
    status: str('late'),
    followUpStatus: str('open'),
    updatedAt: str('2026-12-03T08:32:00Z'),
  }, claire.token, ['status', 'followUpStatus', 'updatedAt'])).status,
  200,
);
assert.equal((await fsGet(`schools/${school}/attendanceRecords/${recordKey}`, alex.token)).status, 403);
assert.equal((await fsGet(`schools/${school}/attendanceRecords/${recordKey}`, grace.token)).status, 200);
assert.equal(
  (await fsSet(`schools/${school}/attendanceRecords/${recordKey}`, {
    followUpStatus: str('handled'),
    handledByUid: str(grace.uid),
    handledByName: str('Grace Lin'),
    handledAt: str('2026-12-03T08:40:00Z'),
    updatedAt: str('2026-12-03T08:40:00Z'),
  }, grace.token, ['followUpStatus', 'handledByUid', 'handledByName', 'handledAt', 'updatedAt'])).status,
  200,
);
assert.equal(
  (await fsSet(`schools/${school}/attendanceRecords/${recordKey}/messages/am1`, {
    senderUid: str(grace.uid),
    clientMessageId: str('am1'),
    senderName: str('Grace Lin'), senderRoleLabel: str('Attendance Office'), createdAt: {serverTimestamp: true},
    body: str('Synthetic parent called office; excused late pass issued.'),
  }, grace.token)).status,
  200,
);
assert.equal(
  (await fsSet(`schools/${school}/attendanceRecords/${recordKey}/messages/am2`, {
    senderUid: str(claire.uid),
    clientMessageId: str('am2'),
    senderName: str('Claire Bennett'), senderRoleLabel: str('Class Teacher'), createdAt: {serverTimestamp: true},
    body: str('Received late pass in Science Lab 304.'),
  }, claire.token)).status,
  200,
);
assert.equal((await fsGet(`schools/${school}/attendanceRecords/${recordKey}/messages/am1`, alex.token)).status, 403);
assert.equal(
  (await fsSet(`users/${claire.uid}/privateAttendanceNotes/${recordKey}`, {
    note: str('Synthetic private teacher observation — never visible to Office'),
  }, claire.token)).status,
  200,
);
assert.equal((await fsGet(`users/${claire.uid}/privateAttendanceNotes/${recordKey}`, grace.token)).status, 403);
assert.equal((await fsGet(`users/${claire.uid}/privateAttendanceNotes/${recordKey}`, alex.token)).status, 403);
assert.equal((await fsGet(`users/${claire.uid}/privateAttendanceNotes/${recordKey}`, null)).status, 403);
check('D attendance records, Office handling, Teacher<->Office replies & strict private notes isolation');

// Real-client first reads, field injection, immutable identity and correction.
const attendancePath = `schools/${school}/attendanceRecords/${recordKey}`;
for (const field of ['privateTeacherNote', 'note', 'classId', 'studentCode', 'handledByUid']) {
  assert.equal((await fsSet(attendancePath, { [field]: str('forged') }, claire.token, [field])).status, 403, field);
}
assert.equal((await fsSet(`schools/${school}/attendanceRecords/injected`, {
  schoolKey: str(school), reportedByUid: str(claire.uid), classId: str('class-7b'),
  status: str('absent'), followUpStatus: str('open'), privateTeacherNote: str('never shared'),
}, claire.token)).status, 403);
// Replace the operational record, exactly as the repository transaction does.
assert.equal((await fsSet(attendancePath, {
  schoolKey: str(school), reportedByUid: str(claire.uid), classId: str('class-7b'),
  status: str('present'), followUpStatus: str('open'), revision: int(2),
  updatedAt: str('2026-12-03T08:45:00Z'),
}, claire.token)).status, 200);
const corrected = await (await fsGet(attendancePath, grace.token)).json();
assert.equal(corrected.fields.status.stringValue, 'present');
assert.equal(corrected.fields.handledByUid, undefined);
assert.equal((await fsGet(`${attendancePath}/messages/am1`, claire.token)).status, 200);
assert.equal((await fsGet(`users/${claire.uid}/privateAttendanceNotes/${recordKey}`, claire.token)).status, 200);
check('First-create reads work; shared note injection, identity edits and forged handling denied; correction preserves replies/private note');

// User-visible identity and authoritative time must come from provisioning
// and the server, not merely a valid sender UID alongside forged metadata.
for (const parent of [`directThreads/${dmId}`, 'staffSpaces/class-7b-space', `attendanceRecords/${recordKey}`]) {
  const prefix = `schools/${school}/${parent}/messages`;
  const common = {
    senderUid: str(claire.uid), senderName: str('Claire Bennett'),
    senderRoleLabel: str('Class Teacher'), body: str('Synthetic metadata boundary'),
  };
  assert.equal((await fsSet(`${prefix}/fake-name`, {
    ...common, senderName: str('Principal Impersonation'),
    clientMessageId: str('fake-name'), createdAt: {serverTimestamp: true},
  }, claire.token)).status, 403);
  assert.equal((await fsSet(`${prefix}/fake-time`, {
    ...common, clientMessageId: str('fake-time'), createdAt: {timestampValue: '2099-01-01T00:00:00Z'},
  }, claire.token)).status, 403);
  assert.equal((await fsSet(`${prefix}/invalid-time`, {
    ...common, clientMessageId: str('invalid-time'), createdAt: str('invalid'),
  }, claire.token)).status, 403);
}
assert.equal((await fsSet(`schools/${school}/attendanceRecords/${recordKey}/messages/fake-role`, {
  senderUid: str(claire.uid), senderName: str('Claire Bennett'),
  senderRoleLabel: str('Attendance Office'), body: str('Synthetic fake Office role'),
  clientMessageId: str('fake-role'), createdAt: {serverTimestamp: true},
}, claire.token)).status, 403);
check('DM, staff-space and Office replies reject forged names, client clocks, invalid timestamps and forged Office role');

// 8. Storage staging rules enforce file-level audience gating & deny writes.
assert.equal((await storageGet(labPath, alex.token)).status, 403);
assert.equal((await storageGet(labPath, revoked.token)).status, 403);
assert.equal((await storageGet(labPath, other.token)).status, 403);
assert.equal((await storageGet(labPath, null)).status, 403);
assert.equal((await storagePut(labPath, syntheticPdf, grace.token)).status, 403);
check('storage.staging.rules blocks unauthorized Storage reads and all client writes');

assert.equal((await storageGet(labPath, claire.token)).status, 200);
const siblingPath = `schools/${school}/sharedDocuments/doc-lab/unlisted.pdf`;
await adminUploadStorageObject(siblingPath, syntheticPdf);
assert.equal((await storageGet(siblingPath, claire.token)).status, 403);
await adminSetDoc(`communicationAccess/${revoked.uid}`, {
  active: bool(true), schoolKey: str(school), role: str('student'), audienceIds: arr(['science-dept']),
});
assert.equal((await storageGet(labPath, revoked.token)).status, 403);
check('Storage permits exact canonical object only and rejects non-staff roles');

// 9. Cloud Function getAuthorizedStaffDocumentPdf: live authorized PDF bytes + instant revocation.
const anonFn = await callPdfFunction(null, { schoolKey: school, docId: 'doc-lab' });
assert.equal(anonFn.status, 401);

const alexFn = await callPdfFunction(alex.token, { schoolKey: school, docId: 'doc-lab' });
assert.equal(alexFn.status, 403);

const otherFn = await callPdfFunction(other.token, { schoolKey: school, docId: 'doc-lab' });
assert.equal(otherFn.status, 403);

const revokedFn = await callPdfFunction(revoked.token, { schoolKey: school, docId: 'doc-lab' });
assert.equal(revokedFn.status, 403);

const claireFn = await callPdfFunction(claire.token, { schoolKey: school, docId: 'doc-lab' });
assert.equal(claireFn.status, 200, `Expected 200 for Claire PDF call, got ${JSON.stringify(claireFn)}`);
const decodedPdf = Buffer.from(claireFn.json.result.base64Bytes, 'base64').toString('utf8');
assert.equal(decodedPdf, syntheticPdf);
assert.equal(claireFn.json.result.contentType, 'application/pdf');
check('getAuthorizedStaffDocumentPdf delivers exact Storage PDF bytes to authorized member');

// Flip active -> false on Claire and confirm IMMEDIATE denial on next invocation (0s stale URL risk).
await adminSetDoc(`communicationAccess/${claire.uid}`, {
  active: bool(false),
  schoolKey: str(school),
  role: str('teacher'),
  displayName: str('Claire Bennett'),
  audienceIds: arr(['all-staff', 'science-dept', 'class-7b']),
  canPublishAudiences: arr([]),
});
const claireAfterRevoke = await callPdfFunction(claire.token, { schoolKey: school, docId: 'doc-lab' });
assert.equal(claireAfterRevoke.status, 403);
assert.equal(decodedPdf, syntheticPdf); // Previously delivered bytes still exist.
check('PDF next invocation denied after grant revocation; already delivered bytes remain readable');

process.stdout.write(
  `\nALL UNIFIED EMULATOR VERIFICATION CHECKS PASSED (${passedChecks} checks/groups).\n`,
);
