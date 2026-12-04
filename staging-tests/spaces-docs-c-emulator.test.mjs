// Local Firebase Auth + Firestore Emulator Verification for Communication Centre Slice C
// (Department/Class Staff Spaces + Shared Canonical PDFs)
import assert from 'node:assert/strict';
import {createWithServerTime} from './server-timestamp-write.mjs';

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
  fields.createdAt?.timestampValue ? createWithServerTime(FS_BASE, `${colPath}/${docId}`, fields, token) :
  fetch(`${FS_BASE}/${colPath}?documentId=${encodeURIComponent(docId)}`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ fields }),
  });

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

const claire = await createAuthUser('claire.c@school-a.test', 'TestPass123!'); // Science Dept + Class 7B
const sam = await createAuthUser('sam.c@school-a.test', 'TestPass123!'); // Math-only in School A
const leo = await createAuthUser('leo.c@school-a.test', 'TestPass123!'); // Unassigned
const kai = await createAuthUser('kai.c@school-b.test', 'TestPass123!'); // Wrong school

await adminSetDoc(`communicationAccess/${claire.uid}`, {
  active: b(true), schoolKey: s('school-a'), displayName: s('Claire Lin'), role: s('teacher'),
  audienceIds: arr(['all-staff', 'science-dept', 'class-7b']), canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${sam.uid}`, {
  active: b(true), schoolKey: s('school-a'), displayName: s('Sam Wu'), role: s('teacher'),
  audienceIds: arr(['all-staff', 'math-dept']), canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${kai.uid}`, {
  active: b(true), schoolKey: s('school-b'), displayName: s('Kai Sato'), role: s('teacher'),
  audienceIds: arr(['all-staff', 'science-dept']), canPublishAudiences: arr([]),
});

const nowIso = new Date().toISOString();
await adminSetDoc(`schools/school-a/staffSpaces/science-dept`, {
  schoolKey: s('school-a'), kind: s('department'), name: s('Science Department'),
  audienceId: s('science-dept'), description: s('Lab planning & rubrics'),
  lastMessagePreview: s(''), lastMessageAt: ts(nowIso), lastSenderUid: s(''),
});
await adminSetDoc(`schools/school-a/staffSpaces/class-7b`, {
  schoolKey: s('school-a'), kind: s('classSpace'), name: s('Grade 7 Science · 7B Staff'),
  audienceId: s('class-7b'), classId: s('7b-sci'), description: s('7B teaching team'),
  lastMessagePreview: s(''), lastMessageAt: ts(nowIso), lastSenderUid: s(''),
});
await adminSetDoc(`schools/school-a/sharedDocuments/doc_lab3_rubric_v2`, {
  schoolKey: s('school-a'), displayTitle: s('Lab 3 Safety & Rubric (v2)'),
  rawFileName: s('7B_Lab3_Safety_and_Rubric_v2.pdf'), versionLabel: s('v2'),
  pageCount: n(4), audienceIds: arr(['science-dept', 'class-7b']),
  spaceIds: arr(['science-dept', 'class-7b']), classIds: arr(['7b-sci']),
  uploadedByName: s('Mei Chen'), updatedAt: ts(nowIso),
  summaryText: s('Updated safety goggles checklist and grading rubric.'),
});

await check('1. Provisioned Science teacher (Claire) reads Science Dept space, Class 7B space, and canonical PDF', async () => {
  assert.equal((await userGet(`schools/school-a/staffSpaces/science-dept`, claire.token)).status, 200);
  assert.equal((await userGet(`schools/school-a/staffSpaces/class-7b`, claire.token)).status, 200);
  const docRes = await userGet(`schools/school-a/sharedDocuments/doc_lab3_rubric_v2`, claire.token);
  assert.equal(docRes.status, 200);
  const docJson = await docRes.json();
  assert.equal(docJson.fields.rawFileName.stringValue, '7B_Lab3_Safety_and_Rubric_v2.pdf');
});

await check('2. Claire posts idempotent message in Science Dept space; duplicate clientMessageId is DENIED', async () => {
  const m1 = await userCreate(`schools/school-a/staffSpaces/science-dept/messages`, 'smsg_001', {
    senderUid: s(claire.uid), senderName: s('Claire Lin'),
    body: s('Lab 3 goggles checked for 7B.'), clientMessageId: s('smsg_001'), createdAt: ts(nowIso),
  }, claire.token);
  assert.equal(m1.status, 200);

  const dup = await userCreate(`schools/school-a/staffSpaces/science-dept/messages`, 'smsg_001', {
    senderUid: s(claire.uid), senderName: s('Claire Lin'),
    body: s('Duplicate'), clientMessageId: s('smsg_001'), createdAt: ts(nowIso),
  }, claire.token);
  assert.ok(dup.status === 403 || dup.status === 409);
});

await check('3. Same-school Math-only teacher (Sam) is DENIED from Science Dept space, Class 7B space, and Science PDF', async () => {
  assert.equal((await userGet(`schools/school-a/staffSpaces/science-dept`, sam.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/staffSpaces/class-7b`, sam.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/sharedDocuments/doc_lab3_rubric_v2`, sam.token)).status, 403);
  assert.equal((await userCreate(`schools/school-a/staffSpaces/science-dept/messages`, 'sam_bad', {
    senderUid: s(sam.uid), senderName: s('Sam Wu'), body: s('Hi'), clientMessageId: s('sam_bad'), createdAt: ts(nowIso),
  }, sam.token)).status, 403);
});

await check('4. Unassigned (Leo) and wrong-school (Kai, even with science-dept!) are DENIED from School A spaces & docs', async () => {
  assert.equal((await userGet(`schools/school-a/staffSpaces/science-dept`, leo.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/sharedDocuments/doc_lab3_rubric_v2`, leo.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/staffSpaces/science-dept`, kai.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/sharedDocuments/doc_lab3_rubric_v2`, kai.token)).status, 403);
});

await check('5. MID-CONVERSATION REVOCATION: revoking Claire immediately blocks space reads, posts, and canonical PDF reads', async () => {
  await adminSetDoc(`communicationAccess/${claire.uid}`, {
    active: b(false), schoolKey: s('school-a'), displayName: s('Claire Lin'), role: s('teacher'),
    audienceIds: arr(['all-staff', 'science-dept', 'class-7b']), canPublishAudiences: arr([]),
  });
  assert.equal((await userGet(`schools/school-a/staffSpaces/science-dept`, claire.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/sharedDocuments/doc_lab3_rubric_v2`, claire.token)).status, 403);
  assert.equal((await userCreate(`schools/school-a/staffSpaces/science-dept/messages`, 'smsg_after_revoke', {
    senderUid: s(claire.uid), senderName: s('Claire Lin'), body: s('Blocked'), clientMessageId: s('smsg_after_revoke'), createdAt: ts(nowIso),
  }, claire.token)).status, 403);
});

await check('6. Legacy communicationChannels remain strictly DENIED', async () => {
  assert.equal((await userGet(`schools/school-a/communicationChannels/shared-files`, sam.token)).status, 403);
});

console.log(`\nALL ${passed}/${passed} SLICE C EMULATOR SECURITY & CANONICAL DOC CHECKS PASSED!`);
