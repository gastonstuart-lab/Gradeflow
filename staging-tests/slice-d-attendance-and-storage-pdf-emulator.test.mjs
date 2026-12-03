// Local Firebase Auth + Firestore + Storage Emulator Verification for:
//   1. Slice D: Restricted Attendance Follow-Up, automatic Office View, and private teacher note isolation
//   2. Dave's File-Level PDF Permission requirement: actual PDF bytes in Storage Emulator (127.0.0.1:9199)
import assert from 'node:assert/strict';
import {createWithServerTime} from './server-timestamp-write.mjs';

const PROJECT_ID = 'demo-gradeflow-v2-staging';
const BUCKET = `${PROJECT_ID}.appspot.com`;
const AUTH_HOST = 'http://127.0.0.1:9099';
const FS_HOST = 'http://127.0.0.1:8180';
const ST_HOST = 'http://127.0.0.1:9199';
const FS_BASE = `${FS_HOST}/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const OWNER_HEADERS = { Authorization: 'Bearer owner', 'Content-Type': 'application/json' };

async function createAuthUser(email, password) {
  const res = await fetch(`${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-api-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const data = await res.json();
  if (!res.ok) throw new Error(`Auth signUp failed for ${email}: ${JSON.stringify(data)}`);
  return { uid: data.localId, token: data.idToken };
}

async function adminSetDoc(docPath, fields) {
  const res = await fetch(`${FS_BASE}/${docPath}`, {
    method: 'PATCH',
    headers: OWNER_HEADERS,
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) throw new Error(`adminSetDoc ${docPath} failed: ${await res.text()}`);
}

async function adminUploadStorageObject(objectPath, bytesText) {
  const url = `${ST_HOST}/v0/b/${BUCKET}/o?uploadType=media&name=${encodeURIComponent(objectPath)}`;
  const res = await fetch(url, {
    method: 'POST',
    headers: { Authorization: 'Bearer owner', 'Content-Type': 'application/pdf' },
    body: bytesText,
  });
  if (!res.ok) throw new Error(`adminUploadStorageObject failed: ${res.status} ${await res.text()}`);
}

function userDownloadStorageObject(objectPath, token) {
  const url = `${ST_HOST}/v0/b/${BUCKET}/o/${encodeURIComponent(objectPath)}?alt=media`;
  return fetch(url, { headers: { Authorization: `Bearer ${token}` } });
}

const userGet = (docPath, token) =>
  fetch(`${FS_BASE}/${docPath}`, { headers: { Authorization: `Bearer ${token}` } });

const userCreate = (colPath, docId, fields, token) =>
  fields.createdAt?.timestampValue ? createWithServerTime(FS_BASE, `${colPath}/${docId}`, fields, token) :
  fetch(`${FS_BASE}/${colPath}?documentId=${encodeURIComponent(docId)}`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ fields }),
  });

const userPatch = (docPath, fields, token, updateMask = null) => {
  const qs = updateMask
    ? '?' + updateMask.map((f) => `updateMask.fieldPaths=${encodeURIComponent(f)}`).join('&')
    : '';
  return fetch(`${FS_BASE}/${docPath}${qs}`, {
    method: 'PATCH',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ fields }),
  });
};

const s = (v) => ({ stringValue: v });
const b = (v) => ({ booleanValue: v });
const n = (v) => ({ integerValue: String(v) });
const arr = (vals) => ({ arrayValue: { values: vals.map(s) } });
const ts = (iso) => ({ timestampValue: iso });

let passed = 0;
async function check(name, fn) {
  await fn();
  passed++;
  console.log(`PASS [${passed}] ${name}`);
}

const claire = await createAuthUser('claire.d@school-a.test', 'TestPass123!'); // Science teacher
const grace = await createAuthUser('grace.office@school-a.test', 'TestPass123!'); // Attendance Office
const sam = await createAuthUser('sam.math@school-a.test', 'TestPass123!'); // Math-only teacher
const leo = await createAuthUser('leo.unassigned@school-a.test', 'TestPass123!'); // Unassigned
const kai = await createAuthUser('kai.schoolb@school-b.test', 'TestPass123!'); // Wrong school

await adminSetDoc(`communicationAccess/${claire.uid}`, {
  active: b(true), schoolKey: s('school-a'), displayName: s('Claire Lin'), role: s('teacher'),
  audienceIds: arr(['all-staff', 'science-dept', 'class-7b']), canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${grace.uid}`, {
  active: b(true), schoolKey: s('school-a'), displayName: s('Grace Office'), role: s('teacher'),
  audienceIds: arr(['all-staff', 'attendance-office']), canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${sam.uid}`, {
  active: b(true), schoolKey: s('school-a'), displayName: s('Sam Wu'), role: s('teacher'),
  audienceIds: arr(['all-staff', 'math-dept']), canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${kai.uid}`, {
  active: b(true), schoolKey: s('school-b'), displayName: s('Kai Sato'), role: s('admin'),
  audienceIds: arr(['all-staff', 'science-dept', 'attendance-office']), canPublishAudiences: arr([]),
});

const nowIso = new Date().toISOString();
const recordKey = '7b-sci__2026-12-02__P2__STU07';

await check('1. Teacher (Claire) logs 7B attendance (late) + separate private teacher note under /users/{uid}', async () => {
  const r = await userCreate(`schools/school-a/attendanceRecords`, recordKey, {
    schoolKey: s('school-a'), classId: s('7b-sci'), className: s('7B Science'),
    dateIso: s('2026-12-02'), period: s('P2'), studentCode: s('STU07'),
    studentDisplayName: s('Maya Lin'), status: s('late'),
    reportedByUid: s(claire.uid), reportedByName: s('Claire Lin'),
    revision: n(1), followUpStatus: s('open'), updatedAt: ts(nowIso),
  }, claire.token);
  assert.equal(r.status, 200, await r.clone().text());

  const note = await userPatch(`users/${claire.uid}/privateAttendanceNotes/${recordKey}`, {
    ownerUid: s(claire.uid), recordKey: s(recordKey),
    note: s('Private teacher context: arrived flustered, check in gently.'),
    updatedAt: ts(nowIso),
  }, claire.token);
  assert.equal(note.status, 200);
});

await check('2. Office staff (Grace) automatically sees operational attendance and marks handled, but is DENIED Claire private note', async () => {
  const readRec = await userGet(`schools/school-a/attendanceRecords/${recordKey}`, grace.token);
  assert.equal(readRec.status, 200);

  const handle = await userPatch(`schools/school-a/attendanceRecords/${recordKey}`, {
    followUpStatus: s('handled'),
    handledByUid: s(grace.uid),
    handledByName: s('Grace Office'),
    handledAt: ts(new Date().toISOString()),
    updatedAt: ts(new Date().toISOString()),
  }, grace.token, ['followUpStatus', 'handledByUid', 'handledByName', 'handledAt', 'updatedAt']);
  assert.equal(handle.status, 200, await handle.clone().text());

  // Office MUST NEVER read Claire's private teacher note!
  const privNote = await userGet(`users/${claire.uid}/privateAttendanceNotes/${recordKey}`, grace.token);
  assert.equal(privNote.status, 403);
});

await check('2b. Teacher (Claire) & Office (Grace) exchange immutable attendance follow-up replies; Sam/Leo/Kai DENIED (403)', async () => {
  const teacherReply = await userCreate(
    `schools/school-a/attendanceRecords/${recordKey}/messages`,
    'attmsg_claire_1',
    {
      senderUid: s(claire.uid),
      senderName: s('Claire Lin'),
      senderRoleLabel: s('Class Teacher'),
      body: s('Arrived 12 minutes late to Period 2 Science.'),
      clientMessageId: s('attmsg_claire_1'),
      createdAt: ts(new Date().toISOString()),
    },
    claire.token,
  );
  assert.equal(teacherReply.status, 200, await teacherReply.clone().text());

  const officeReply = await userCreate(
    `schools/school-a/attendanceRecords/${recordKey}/messages`,
    'attmsg_grace_1',
    {
      senderUid: s(grace.uid),
      senderName: s('Grace Office'),
      senderRoleLabel: s('Attendance Office'),
      body: s('Received by Attendance Office.'),
      clientMessageId: s('attmsg_grace_1'),
      createdAt: ts(new Date().toISOString()),
    },
    grace.token,
  );
  assert.equal(officeReply.status, 200, await officeReply.clone().text());

  // Claire reads Grace's reply; Sam, Leo, Kai are DENIED (403).
  assert.equal((await userGet(`schools/school-a/attendanceRecords/${recordKey}/messages/attmsg_grace_1`, claire.token)).status, 200);
  assert.equal((await userGet(`schools/school-a/attendanceRecords/${recordKey}/messages/attmsg_grace_1`, sam.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/attendanceRecords/${recordKey}/messages/attmsg_grace_1`, leo.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/attendanceRecords/${recordKey}/messages/attmsg_grace_1`, kai.token)).status, 403);

  // Immutable: editing an existing follow-up reply is DENIED (403).
  const editAttempt = await userPatch(
    `schools/school-a/attendanceRecords/${recordKey}/messages/attmsg_claire_1`,
    { body: s('Tampered text') },
    claire.token,
    ['body'],
  );
  assert.equal(editAttempt.status, 403);
});

await check('3. Another teacher (Sam), unassigned (Leo), and wrong-school admin (Kai) are DENIED from attendance record & private notes', async () => {
  assert.equal((await userGet(`schools/school-a/attendanceRecords/${recordKey}`, sam.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/attendanceRecords/${recordKey}`, leo.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/attendanceRecords/${recordKey}`, kai.token)).status, 403);
  assert.equal((await userGet(`users/${claire.uid}/privateAttendanceNotes/${recordKey}`, sam.token)).status, 403);
});

// Upload actual PDF bytes to Firebase Storage Emulator + Firestore metadata
const pdfPath = 'schools/school-a/sharedDocuments/doc_lab3_rubric_v2/7B_Lab3_Safety_and_Rubric_v2.pdf';
await adminSetDoc(`schools/school-a/sharedDocuments/doc_lab3_rubric_v2`, {
  schoolKey: s('school-a'), displayTitle: s('Lab 3 Safety & Rubric (v2)'),
  rawFileName: s('7B_Lab3_Safety_and_Rubric_v2.pdf'),
  storagePath: s(pdfPath),
  audienceIds: arr(['science-dept', 'class-7b']),
});
await adminUploadStorageObject(pdfPath, '%PDF-1.4\n% Synthetic Lab 3 Safety & Rubric PDF bytes\n%%EOF\n');

await check('4. FILE-LEVEL PDF STORAGE PERMISSIONS: Science teacher (Claire) downloads actual PDF bytes (200); Math (Sam), unassigned (Leo), wrong-school (Kai) DENIED (403)', async () => {
  const okPdf = await userDownloadStorageObject(pdfPath, claire.token);
  assert.equal(okPdf.status, 200, await okPdf.clone().text());
  const bytes = await okPdf.text();
  assert.ok(bytes.includes('Synthetic Lab 3 Safety & Rubric PDF bytes'));

  assert.equal((await userDownloadStorageObject(pdfPath, sam.token)).status, 403);
  assert.equal((await userDownloadStorageObject(pdfPath, leo.token)).status, 403);
  assert.equal((await userDownloadStorageObject(pdfPath, kai.token)).status, 403);
});

await check('5. FILE-LEVEL PDF REVOCATION: revoking Claire immediately blocks actual PDF file byte downloads (403)', async () => {
  await adminSetDoc(`communicationAccess/${claire.uid}`, {
    active: b(false), schoolKey: s('school-a'), displayName: s('Claire Lin'), role: s('teacher'),
    audienceIds: arr(['all-staff', 'science-dept', 'class-7b']), canPublishAudiences: arr([]),
  });
  assert.equal((await userDownloadStorageObject(pdfPath, claire.token)).status, 403);
});

console.log(`\nALL ${passed}/${passed} SLICE D + STORAGE FILE-LEVEL PDF EMULATOR CHECKS PASSED!`);
