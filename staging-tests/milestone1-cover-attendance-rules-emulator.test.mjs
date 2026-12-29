// Local Firebase Auth + Firestore Emulator Security & Workflow Verification for Milestone 1:
// 1. Cover -> Original Class Teacher attendance handback (with spoofing denial & private-note isolation)
// 2. coverRequests strict per-role update boundaries (Office / Requester / Assigned Cover)
// 3. publishedTimetable & publishedCalendar docId=='current' and office-only write checks
import assert from 'node:assert/strict';
import { createWithServerTime } from './server-timestamp-write.mjs';

const PROJECT_ID = 'demo-gradeflow-v2-staging';
const AUTH_HOST = 'http://127.0.0.1:9099';
const FS_HOST = 'http://127.0.0.1:8180';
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

const userGet = (docPath, token) =>
  fetch(`${FS_BASE}/${docPath}`, { headers: { Authorization: `Bearer ${token}` } });

const userCreate = (colPath, docId, fields, token) =>
  fields.createdAt?.timestampValue
    ? createWithServerTime(FS_BASE, `${colPath}/${docId}`, fields, token)
    : fetch(`${FS_BASE}/${colPath}?documentId=${encodeURIComponent(docId)}`, {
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
  console.log(`PASS [M1-${passed}] ${name}`);
}

const school = `m1-school-${Date.now()}`;
const otherSchool = `m1-school-b-${Date.now()}`;
const nowIso = new Date().toISOString();

const teacherA = await createAuthUser(`m1.ta.${Date.now()}@school-a.invalid`, 'TestPass123!');
const coverB = await createAuthUser(`m1.cb.${Date.now()}@school-a.invalid`, 'TestPass123!');
const office = await createAuthUser(`m1.office.${Date.now()}@school-a.invalid`, 'TestPass123!');
const teacherC = await createAuthUser(`m1.tc.${Date.now()}@school-a.invalid`, 'TestPass123!');
const schoolBAdmin = await createAuthUser(`m1.sb.${Date.now()}@school-b.invalid`, 'TestPass123!');

await adminSetDoc(`communicationAccess/${teacherA.uid}`, {
  active: b(true), schoolKey: s(school), displayName: s('Teacher A'), role: s('teacher'),
  audienceIds: arr(['all-staff', 'class-j2a']), canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${coverB.uid}`, {
  active: b(true), schoolKey: s(school), displayName: s('Colleague B'), role: s('teacher'),
  audienceIds: arr(['all-staff']), canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${office.uid}`, {
  active: b(true), schoolKey: s(school), displayName: s('Alex Office'), role: s('admin'),
  audienceIds: arr(['all-staff', 'attendance-office']), canPublishAudiences: arr(['all-staff']),
});
await adminSetDoc(`communicationAccess/${teacherC.uid}`, {
  active: b(true), schoolKey: s(school), displayName: s('Teacher C'), role: s('teacher'),
  audienceIds: arr(['all-staff']), canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${schoolBAdmin.uid}`, {
  active: b(true), schoolKey: s(otherSchool), displayName: s('School B Admin'), role: s('admin'),
  audienceIds: arr(['all-staff', 'attendance-office']), canPublishAudiences: arr(['all-staff']),
});

const coverKey = 'j2a-sci__2026-12-30__P7';

await check('Teacher A creates cover request assigning active Colleague B (200)', async () => {
  const r = await userCreate(`schools/${school}/coverRequests`, coverKey, {
    schoolKey: s(school),
    classId: s('j2a-sci'),
    className: s('J2A Science'),
    dateIso: s('2026-12-30'),
    period: s('P7'),
    requestedByUid: s(teacherA.uid),
    requestedByName: s('Teacher A'),
    reason: s('Conference'),
    handoverSummary: s('Ch. 4 review'),
    lessonGoal: s('Complete Ch. 4 review questions'),
    status: s('assigned'),
    revision: n(1),
    assignedCoverUid: s(coverB.uid),
    assignedCoverName: s('Colleague B'),
    assignedByUid: s(teacherA.uid),
    assignedByName: s('Teacher A'),
    assignedByRoleLabel: s('Class Teacher'),
    createdAt: ts(nowIso),
    updatedAt: ts(nowIso),
  }, teacherA.token);
  assert.equal(r.status, 200, await r.clone().text());
});

await check('Requester Teacher A CANNOT forge colleague confirmation or handback note (403)', async () => {
  const forgeConfirm = await userPatch(
    `schools/${school}/coverRequests/${coverKey}`,
    { status: s('confirmed'), confirmedAt: ts(nowIso), updatedAt: ts(nowIso), revision: n(2) },
    teacherA.token,
    ['status', 'confirmedAt', 'updatedAt', 'revision'],
  );
  assert.equal(forgeConfirm.status, 403);

  const forgeHandback = await userPatch(
    `schools/${school}/coverRequests/${coverKey}`,
    { handbackNote: s('Fake handback'), handbackByUid: s(teacherA.uid), handbackByName: s('Teacher A'), handbackAt: ts(nowIso), updatedAt: ts(nowIso), revision: n(2) },
    teacherA.token,
    ['handbackNote', 'handbackByUid', 'handbackByName', 'handbackAt', 'updatedAt', 'revision'],
  );
  assert.equal(forgeHandback.status, 403);
});

await check('Assigned Colleague B CAN accept cover (200) and submit handback (200), but CANNOT cancel/reassign/mutate goal/flip officialAttendanceSubmitted (403)', async () => {
  const accept = await userPatch(
    `schools/${school}/coverRequests/${coverKey}`,
    { status: s('confirmed'), confirmedAt: ts(nowIso), updatedAt: ts(nowIso), revision: n(2) },
    coverB.token,
    ['status', 'confirmedAt', 'updatedAt', 'revision'],
  );
  assert.equal(accept.status, 200, await accept.clone().text());

  const handback = await userPatch(
    `schools/${school}/coverRequests/${coverKey}`,
    {
      handbackNote: s('Completed questions 1–6; smooth class.'),
      handbackByUid: s(coverB.uid),
      handbackByName: s('Colleague B'),
      handbackAt: ts(nowIso),
      updatedAt: ts(nowIso),
      revision: n(3),
    },
    coverB.token,
    ['handbackNote', 'handbackByUid', 'handbackByName', 'handbackAt', 'updatedAt', 'revision'],
  );
  assert.equal(handback.status, 200, await handback.clone().text());

  const cancelAttempt = await userPatch(
    `schools/${school}/coverRequests/${coverKey}`,
    { status: s('cancelled'), updatedAt: ts(nowIso), revision: n(4) },
    coverB.token,
    ['status', 'updatedAt', 'revision'],
  );
  assert.equal(cancelAttempt.status, 403);

  const mutateGoal = await userPatch(
    `schools/${school}/coverRequests/${coverKey}`,
    { lessonGoal: s('Hacked'), updatedAt: ts(nowIso), revision: n(4) },
    coverB.token,
    ['lessonGoal', 'updatedAt', 'revision'],
  );
  assert.equal(mutateGoal.status, 403);

  const officialAttempt = await userPatch(
    `schools/${school}/coverRequests/${coverKey}`,
    { officialAttendanceSubmitted: b(true), updatedAt: ts(nowIso), revision: n(4) },
    coverB.token,
    ['officialAttendanceSubmitted', 'updatedAt', 'revision'],
  );
  assert.equal(officialAttempt.status, 403);

  const reassignAttempt = await userPatch(
    `schools/${school}/coverRequests/${coverKey}`,
    { assignedCoverUid: s(teacherC.uid), assignedCoverName: s('Teacher C'), assignedByUid: s(coverB.uid), updatedAt: ts(nowIso), revision: n(4) },
    coverB.token,
    ['assignedCoverUid', 'assignedCoverName', 'assignedByUid', 'updatedAt', 'revision'],
  );
  assert.equal(reassignAttempt.status, 403);
});

await check('Office assigns office owner (200) while unauthorized Teacher C and School B are DENIED (403)', async () => {
  const assignOwner = await userPatch(
    `schools/${school}/coverRequests/${coverKey}`,
    { officeOwnerUid: s(office.uid), officeOwnerName: s('Alex Office'), updatedAt: ts(nowIso), revision: n(4) },
    office.token,
    ['officeOwnerUid', 'officeOwnerName', 'updatedAt', 'revision'],
  );
  assert.equal(assignOwner.status, 200, await assignOwner.clone().text());

  assert.equal((await userGet(`schools/${school}/coverRequests/${coverKey}`, teacherC.token)).status, 403);
  assert.equal((await userGet(`schools/${school}/coverRequests/${coverKey}`, schoolBAdmin.token)).status, 403);
});

const coverAttKey = 'j2a-sci__2026-12-30__P7__STU01';

await check('Cover teacher B logs attendance with classTeacherUid + coverRequestKey -> Office AND Teacher A can read & reply (200); Teacher C & School B DENIED (403)', async () => {
  const log = await userCreate(`schools/${school}/attendanceRecords`, coverAttKey, {
    schoolKey: s(school),
    classId: s('j2a-sci'),
    className: s('J2A Science'),
    dateIso: s('2026-12-30'),
    period: s('P7'),
    studentCode: s('STU01'),
    studentDisplayName: s('Fictional Student'),
    status: s('late'),
    reportedByUid: s(coverB.uid),
    reportedByName: s('Colleague B'),
    classTeacherUid: s(teacherA.uid),
    coverRequestKey: s(coverKey),
    revision: n(1),
    followUpStatus: s('open'),
    updatedAt: ts(nowIso),
  }, coverB.token);
  assert.equal(log.status, 200, await log.clone().text());

  assert.equal((await userGet(`schools/${school}/attendanceRecords/${coverAttKey}`, teacherA.token)).status, 200);
  assert.equal((await userGet(`schools/${school}/attendanceRecords/${coverAttKey}`, office.token)).status, 200);
  assert.equal((await userGet(`schools/${school}/attendanceRecords/${coverAttKey}`, teacherC.token)).status, 403);
  assert.equal((await userGet(`schools/${school}/attendanceRecords/${coverAttKey}`, schoolBAdmin.token)).status, 403);

  // Original Teacher A can post a reply on their covered lesson's attendance record
  const reply = await userCreate(
    `schools/${school}/attendanceRecords/${coverAttKey}/messages`,
    'attmsg_ta_1',
    {
      senderUid: s(teacherA.uid),
      senderName: s('Teacher A'),
      senderRoleLabel: s('Class Teacher'),
      body: s('Thanks, I will follow up next lesson.'),
      clientMessageId: s('attmsg_ta_1'),
      createdAt: ts(nowIso),
    },
    teacherA.token,
  );
  assert.equal(reply.status, 200, await reply.clone().text());
});

await check('Unauthorized Teacher C CANNOT spoof classTeacherUid referencing another cover request (403)', async () => {
  const spoof = await userCreate(`schools/${school}/attendanceRecords`, 'spoof__2026-12-30__P7__STU99', {
    schoolKey: s(school),
    classId: s('j2a-sci'),
    className: s('J2A Science'),
    dateIso: s('2026-12-30'),
    period: s('P7'),
    studentCode: s('STU99'),
    studentDisplayName: s('Spoofed'),
    status: s('absent'),
    reportedByUid: s(teacherC.uid),
    reportedByName: s('Teacher C'),
    classTeacherUid: s(teacherA.uid),
    coverRequestKey: s(coverKey),
    revision: n(1),
    followUpStatus: s('open'),
    updatedAt: ts(nowIso),
  }, teacherC.token);
  assert.equal(spoof.status, 403);
});

await check('publishedTimetable & publishedCalendar allow current doc for Office (200), deny non-current docIds & teacher writes (403)', async () => {
  const okTt = await userPatch(
    `schools/${school}/publishedTimetable/current`,
    { schoolKey: s(school), publishedByName: s('Alex Office'), semesterLabel: s('2026-27 S1') },
    office.token,
  );
  assert.equal(okTt.status, 200, await okTt.clone().text());

  const badDocId = await userPatch(
    `schools/${school}/publishedTimetable/rogue-doc`,
    { schoolKey: s(school), publishedByName: s('Alex Office') },
    office.token,
  );
  assert.equal(badDocId.status, 403);

  const teacherWrite = await userPatch(
    `schools/${school}/publishedCalendar/current`,
    { schoolKey: s(school), publishedByName: s('Teacher A') },
    teacherA.token,
  );
  assert.equal(teacherWrite.status, 403);
});

console.log(`ALL ${passed} MILESTONE 1 EMULATOR SECURITY CHECKS PASSED.`);
