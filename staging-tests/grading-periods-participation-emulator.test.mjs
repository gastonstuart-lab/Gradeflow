// Firebase Auth + Firestore Rules + Cloud Functions Emulator integration test
// verifying G01-G06 and P01-P07 against firestore.staging.rules with
// gradingPeriodBooks/** kept `allow write: if false` for clients.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { participationEmulatorConfig } from './participation-emulator-guard.mjs';

const config = participationEmulatorConfig();
const PROJECT_ID = config.project;
const AUTH_HOST = config.auth;
const FS_HOST = config.firestore;
const FN_HOST = config.functions;
const FS_BASE = `${FS_HOST}/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const OWNER_HEADERS = {
  Authorization: 'Bearer owner',
  'Content-Type': 'application/json',
};

// Drain even status-only denial responses so undici does not retain their
// sockets after the final assertion. Bound local requests to fail promptly.
async function fetch(url, options = {}) {
  const response = await globalThis.fetch(url, {
    ...options, signal: AbortSignal.timeout(30_000),
  });
  const body = await response.arrayBuffer();
  return new Response([204, 205, 304].includes(response.status) ? null : body, {
    status: response.status, headers: response.headers,
  });
}

function str(v) { return { stringValue: String(v) }; }
function bool(v) { return { booleanValue: Boolean(v) }; }
function num(v) { return { doubleValue: Number(v) }; }
function nullVal() { return { nullValue: null }; }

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
  assert.equal(res.status, 200, `Auth signUp failed: ${JSON.stringify(data)}`);
  return { uid: data.localId, token: data.idToken };
}

async function adminSetDoc(docPath, fields) {
  const res = await fetch(`${FS_BASE}/${docPath}`, {
    method: 'PATCH',
    headers: OWNER_HEADERS,
    body: JSON.stringify({ fields }),
  });
  assert.equal(res.status, 200, `adminSetDoc ${docPath} failed: ${res.status}`);
}

async function adminGet(docPath) {
  return fetch(`${FS_BASE}/${docPath}`, { method: 'GET', headers: OWNER_HEADERS });
}

async function adminList(colPath) {
  const docs = [];
  let pageToken = '';
  do {
    const sep = colPath.includes('?') ? '&' : '?';
    const url = pageToken
      ? `${FS_BASE}/${colPath}${sep}pageSize=300&pageToken=${encodeURIComponent(pageToken)}`
      : `${FS_BASE}/${colPath}${sep}pageSize=300`;
    const res = await fetch(url, { method: 'GET', headers: OWNER_HEADERS });
    assert.equal(res.status, 200, `adminList ${colPath} failed: ${res.status}`);
    const body = await res.json();
    if (Array.isArray(body.documents)) docs.push(...body.documents);
    pageToken = body.nextPageToken || '';
  } while (pageToken);
  return docs;
}

async function adminDelete(docPath) {
  return fetch(`${FS_BASE}/${docPath}`, { method: 'DELETE', headers: OWNER_HEADERS });
}

async function fsGet(docPath, token) {
  return fetch(`${FS_BASE}/${docPath}`, {
    method: 'GET',
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  });
}

async function fsList(colPath, token) {
  return fetch(`${FS_BASE}/${colPath}`, {
    method: 'GET',
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  });
}

async function fsPatch(docPath, fields, token) {
  return fetch(`${FS_BASE}/${docPath}`, {
    method: 'PATCH',
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ fields }),
  });
}

async function fsDelete(docPath, token) {
  return fetch(`${FS_BASE}/${docPath}`, {
    method: 'DELETE',
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  });
}

async function callFn(name, payload, token) {
  const res = await fetch(`${FN_HOST}/${PROJECT_ID}/us-central1/${name}`, {
    method: 'POST',
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ data: payload }),
  });
  const body = await res.json();
  return { status: res.status, body };
}

const fixturePaths = [];
async function runRegression() {
const now = new Date().toISOString();
const stamp = Date.now();
const teacherA = await createAuthUser(`gp-teacher-a.${stamp}@example.invalid`);
const teacherB = await createAuthUser(`gp-teacher-b.${stamp}@example.invalid`);
const classId = `cls-${stamp}`;
fixturePaths.push(`users/${teacherA.uid}/classes/${classId}`,
  `gradingPeriodBooks/${teacherA.uid}/classes/${classId}`);

// Seed Teacher A's live-shaped class, roster, custom weights, assessments, scores, and exam.
await adminSetDoc(`users/${teacherA.uid}/classes/${classId}`, {
  classId: str(classId),
  className: str('Synthetic Biology 8A'),
  subject: str('Biology'),
  schoolYear: str('2026-2027'),
  term: str('Fall'),
  teacherId: str(teacherA.uid),
  isArchived: bool(false),
  courseworkWeightPercent: num(50),
  createdAt: str(now),
  updatedAt: str(now),
});

for (const [sid, first, last] of [['s1', 'Alex', 'Lin'], ['s2', 'Maya', 'Chen']]) {
  await adminSetDoc(`users/${teacherA.uid}/classes/${classId}/students/${sid}`, {
    studentId: str(sid),
    classId: str(classId),
    chineseName: str('測試'),
    englishFirstName: str(first),
    englishLastName: str(last),
    createdAt: str(now),
    updatedAt: str(now),
  });
}

const catWeights = [
  ['c-quiz', 'Quiz', 35],
  ['c-cw', 'Classwork', 25],
  ['c-hw', 'Homework', 20],
  ['c-part', 'Participation', 20],
];
for (const [cid, name, weight] of catWeights) {
  await adminSetDoc(`users/${teacherA.uid}/classes/${classId}/categories/${cid}`, {
    categoryId: str(cid),
    classId: str(classId),
    name: str(name),
    weightPercent: num(weight),
    aggregationMethod: str('average'),
    aggregationParam: nullVal(),
    isActive: bool(true),
    createdAt: str(now),
    updatedAt: str(now),
  });
  await adminSetDoc(`users/${teacherA.uid}/classes/${classId}/gradeItems/${cid}-1`, {
    gradeItemId: str(`${cid}-1`),
    classId: str(classId),
    categoryId: str(cid),
    name: str(`${name} 1`),
    maxScore: num(100),
    isActive: bool(true),
    createdAt: str(now),
    updatedAt: str(now),
  });
  await adminSetDoc(`users/${teacherA.uid}/classes/${classId}/gradeItems/${cid}-1/scores/s1`, {
    studentId: str('s1'),
    gradeItemId: str(`${cid}-1`),
    score: num(80),
    createdAt: str(now),
    updatedAt: str(now),
  });
}
await adminSetDoc(`users/${teacherA.uid}/classes/${classId}/exams/s1`, {
  studentId: str('s1'),
  examScore: num(90),
  createdAt: str(now),
  updatedAt: str(now),
});

// 1. Cross-teacher bootstrap must fail closed.
const unauthEnsure = await callFn('ensureClassroomParticipationPeriod', { classId }, null);
assert.equal(unauthEnsure.status, 401);
const crossEnsure = await callFn('ensureClassroomParticipationPeriod', { classId }, teacherB.token);
assert.equal(crossEnsure.status, 403);
console.log('PASS 1: unauthenticated and cross-teacher period bootstrap denied');

// 2. Owner bootstrap adopts existing class snapshot verbatim and is idempotent.
const ensure1 = await callFn('ensureClassroomParticipationPeriod', { classId, at: now }, teacherA.token);
assert.equal(ensure1.status, 200, JSON.stringify(ensure1.body));
assert.equal(ensure1.body.result.created, true);
assert.equal(ensure1.body.result.book.revision, 0);
assert.equal(ensure1.body.result.book.activePeriodId, 'period-initial');
assert.equal(ensure1.body.result.book.periods[0].dataset.scores.length, 4);
assert.equal(ensure1.body.result.book.periods[0].dataset.courseworkWeightPercent, 50);

const ensure2 = await callFn('ensureClassroomParticipationPeriod', { classId, at: now }, teacherA.token);
assert.equal(ensure2.status, 200);
assert.equal(ensure2.body.result.created, false);
assert.equal(ensure2.body.result.book.revision, 0);
console.log('PASS 2: owner bootstrap adopts legacy records verbatim and stays idempotent');

// 3. Minimal Firestore rules: owner allow get, deny list/write; other teacher denied all.
assert.equal((await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}`, teacherA.token)).status, 200);
assert.equal((await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/period-initial`, teacherA.token)).status, 200);
assert.equal((await fsList(`gradingPeriodBooks/${teacherA.uid}/classes`, teacherA.token)).status, 403);
assert.equal((await fsList(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods`, teacherA.token)).status, 403);
assert.equal((await fsPatch(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}`, { revision: { integerValue: '99' } }, teacherA.token)).status, 403);
assert.equal((await fsPatch(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/period-initial`, { label: str('Tampered') }, teacherA.token)).status, 403);
assert.equal((await fsDelete(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}`, teacherA.token)).status, 403);
assert.equal((await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}`, teacherB.token)).status, 403);
assert.equal((await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}`, null)).status, 403);
assert.equal((await fsGet(`schools/demo/communicationChannels/general`, teacherA.token)).status, 403);
console.log('PASS 3: gradingPeriodBooks read-only owner rules and isolation enforced');

// 4. Server rollover seals Current period with exact server calculation, creates 2/6/6/6 Term 2, and replays safely.
const rollReq = {
  ownerId: teacherA.uid,
  classId,
  sourcePeriodId: 'period-initial',
  nextPeriodId: 'term-2',
  label: 'Term 2',
  operationId: 'op-roll-1',
  expectedRevision: 0,
  at: new Date().toISOString(),
  weights: null,
};
const roll1 = await callFn('rolloverGradingPeriod', rollReq, teacherA.token);
assert.equal(roll1.status, 200, JSON.stringify(roll1.body));
assert.equal(roll1.body.result.replayed, false);
assert.equal(roll1.body.result.book.revision, 1);
assert.equal(roll1.body.result.book.activePeriodId, 'term-2');

const sealed = roll1.body.result.book.periods.find((p) => p.periodId === 'period-initial');
const nextPeriod = roll1.body.result.book.periods.find((p) => p.periodId === 'term-2');
assert.ok(sealed.sealedAt);
// s1 had 80 in all 4 categories and 90 exam at 50/50 split => 85.0 final. s2 had blanks => null.
assert.equal(sealed.results.s1.finalGrade, 85);
assert.equal(sealed.results.s2.finalGrade, null);
assert.equal(nextPeriod.dataset.assessments.length, 20);
assert.equal(nextPeriod.dataset.scores.length, 0);
assert.equal(nextPeriod.dataset.exams.length, 0);
assert.equal(nextPeriod.dataset.categories.find((c) => c.categoryId === 'term-2:quiz').weightPercent, 35);

// Exact replay succeeds without duplicate period; mismatched intent or stale revision rejected.
const rollReplay = await callFn('rolloverGradingPeriod', rollReq, teacherA.token);
assert.equal(rollReplay.status, 200);
assert.equal(rollReplay.body.result.replayed, true);
assert.equal(rollReplay.body.result.book.periods.length, 2);

const rollMismatch = await callFn('rolloverGradingPeriod', { ...rollReq, label: 'Tampered' }, teacherA.token);
assert.equal(rollMismatch.status, 409);
const rollStale = await callFn('rolloverGradingPeriod', { ...rollReq, operationId: 'op-roll-2', nextPeriodId: 'term-3' }, teacherA.token);
assert.equal(rollStale.status, 409);
console.log('PASS 4: server rollover vaults legacy results, seeds 20 defaults, and handles replay/stale CAS');

// 5. Active period editing via updateActiveGradingPeriod; sealed period writes denied.
const editedDataset = {
  ...nextPeriod.dataset,
  scores: [{ studentId: 's1', gradeItemId: 'term-2:quiz:1', score: 92, createdAt: now, updatedAt: now }],
};
const upd1 = await callFn('updateActiveGradingPeriod', {
  classId,
  periodId: 'term-2',
  expectedRevision: 1,
  datasetJson: JSON.stringify(editedDataset),
}, teacherA.token);
assert.equal(upd1.status, 200, JSON.stringify(upd1.body));
assert.equal(upd1.body.result.revision, 2);

const updSealed = await callFn('updateActiveGradingPeriod', {
  classId,
  periodId: 'period-initial',
  expectedRevision: 2,
  datasetJson: JSON.stringify(sealed.dataset),
}, teacherA.token);
assert.equal(updSealed.status, 409);
console.log('PASS 5: active period saves cleanly while archived period remains immutable');

// 6. Participation Cloud Function records start/deduct/undo, projects score, and survives active-period edits.
const startRequest = {
  kind: 'start',
  classId,
  periodId: 'term-2',
  lessonId: 'lesson-1',
  startsAt: '2026-12-03T02:00:00.000Z',
  at: '2026-12-03T02:00:00.000Z',
  expectedRevision: 2,
  operationId: 'part-start-1',
};
const startRes = await callFn('recordClassroomParticipation', startRequest, teacherA.token);
assert.equal(startRes.status, 200, JSON.stringify(startRes.body));
assert.equal(startRes.body.result.replayed, false);
assert.equal(startRes.body.result.receipt.operationId, 'part-start-1');
assert.equal(startRes.body.result.receipt.revision, 3);
const receiptId = createHash('sha256').update(JSON.stringify('part-start-1')).digest('hex');
const startReceipt = await (await adminGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/participationReceipts/${receiptId}`)).json();
assert.equal(startReceipt.fields.operationId.stringValue, 'part-start-1');
const startReplay = await callFn('recordClassroomParticipation', startRequest, teacherA.token);
assert.equal(startReplay.status, 200, JSON.stringify(startReplay.body));
assert.equal(startReplay.body.result.replayed, true);
assert.deepEqual(startReplay.body.result.receipt, startRes.body.result.receipt);

async function readParticipation(expectedScore, expectedEvents) {
  const response = await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/term-2`, teacherA.token);
  assert.equal(response.status, 200);
  const doc = await response.json();
  const ds = JSON.parse(doc.fields.datasetJson.stringValue);
  const participation = JSON.parse(ds.participationJson);
  const ledger = JSON.parse(participation.lessons[0]);
  assert.equal(ledger.scope.occurrence, 'lesson-1');
  assert.equal(ledger.events.length, expectedEvents);
  const binding = participation.bindings[0];
  assert.equal(binding.scores.s1, expectedScore);
  assert.equal(binding.scores.s2, 100);
  assert.equal(ds.scores.find((s) => s.gradeItemId === binding.assessment && s.studentId === 's1')?.score, expectedScore);
  assert.equal(ds.scores.find((s) => s.gradeItemId === 'term-2:quiz:1' && s.studentId === 's1')?.score, 92);
  return ds;
}
// Starting a lesson is an operation receipt, not a behaviour incident.
await readParticipation(100, 0);

const deductRequest = {
  kind: 'deduct',
  classId,
  periodId: 'term-2',
  lessonId: 'lesson-1',
  startsAt: '2026-12-03T02:00:00.000Z',
  at: '2026-12-03T02:05:00.000Z',
  expectedRevision: 3,
  operationId: 'part-ded-1',
  studentId: 's1',
  reason: 'eating',
};
const deductRes = await callFn('recordClassroomParticipation', deductRequest, teacherA.token);
assert.equal(deductRes.status, 200, JSON.stringify(deductRes.body));
await readParticipation(90, 1);
// A fresh sign-in and repository GET must recover the committed mark.
const signIn = await fetch(`${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-api-key`, {
  method: 'POST', headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ email: `gp-teacher-a.${stamp}@example.invalid`, password: 'SyntheticTestPassword!1', returnSecureToken: true }),
});
assert.equal(signIn.status, 200);
teacherA.token = (await signIn.json()).idToken;
await readParticipation(90, 1);
const deductReplay = await callFn('recordClassroomParticipation', deductRequest, teacherA.token);
assert.equal(deductReplay.status, 200);
assert.equal(deductReplay.body.result.replayed, true);
assert.deepEqual(deductReplay.body.result.receipt, deductRes.body.result.receipt);
assert.equal((await callFn('recordClassroomParticipation', { ...deductRequest, reason: 'sleeping' }, teacherA.token)).status, 409);
assert.equal((await callFn('recordClassroomParticipation', { ...deductRequest, operationId: 'stale-deduction' }, teacherA.token)).status, 409);
assert.equal((await callFn('recordClassroomParticipation', deductRequest, teacherB.token)).status, 403);
assert.equal((await callFn('recordClassroomParticipation', deductRequest, null)).status, 401);
await readParticipation(90, 1);

const undoRes = await callFn('recordClassroomParticipation', {
  kind: 'undo',
  classId,
  periodId: 'term-2',
  lessonId: 'lesson-1',
  startsAt: '2026-12-03T02:00:00.000Z',
  at: '2026-12-03T02:06:00.000Z',
  expectedRevision: 4,
  operationId: 'part-undo-1',
  studentId: 's1',
  targetOperationId: 'part-ded-1',
}, teacherA.token);
assert.equal(undoRes.status, 200, JSON.stringify(undoRes.body));
await readParticipation(100, 2);
const archiveAfterParticipation = await (await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/period-initial`, teacherA.token)).json();
assert.deepEqual(JSON.parse(archiveAfterParticipation.fields.datasetJson.stringValue), sealed.dataset);
assert.equal(JSON.parse(archiveAfterParticipation.fields.resultsJson.stringValue).s1.finalGrade, 85);
assert.equal(JSON.parse(archiveAfterParticipation.fields.resultsJson.stringValue).s2.finalGrade, null);
console.log('PASS 6a: start receipt/replay, empty incident history, 100 → 90 → fresh sign-in → undo 100; quiz and sealed vault unchanged');

// Client updateActiveGradingPeriod attempting to drop participationJson must preserve server history.
const stripAttempt = await callFn('updateActiveGradingPeriod', {
  classId,
  periodId: 'term-2',
  expectedRevision: 5,
  datasetJson: JSON.stringify(editedDataset),
}, teacherA.token);
assert.equal(stripAttempt.status, 200);
const periodDoc = await (await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/term-2`, teacherA.token)).json();
const savedDs = JSON.parse(periodDoc.fields.datasetJson.stringValue);
assert.equal(savedDs.schemaVersion, 2);
assert.ok(typeof savedDs.participationJson === 'string' && savedDs.participationJson.includes('part-undo-1'));
console.log('PASS 6: server participation start/deduct/undo and server-owned ledger preservation verified');

// 6b. Lesson 7+ overflow on term-2 (lessons 2..7 start dynamically and deduct score cleanly).
let rev = 6;
for (let i = 2; i <= 7; i += 1) {
  const res = await callFn('recordClassroomParticipation', {
    kind: 'start',
    classId,
    periodId: 'term-2',
    lessonId: `lesson-${i}`,
    startsAt: `2026-12-03T0${i}:00:00.000Z`,
    at: `2026-12-03T0${i}:00:00.000Z`,
    expectedRevision: rev,
    operationId: `part-start-${i}`,
  }, teacherA.token);
  assert.equal(res.status, 200, `lesson-${i} start failed: ${JSON.stringify(res.body)}`);
  rev += 1;
}
const ded7 = await callFn('recordClassroomParticipation', {
  kind: 'deduct',
  classId,
  periodId: 'term-2',
  lessonId: 'lesson-7',
  startsAt: '2026-12-03T07:00:00.000Z',
  at: '2026-12-03T07:05:00.000Z',
  expectedRevision: rev,
  operationId: 'part-ded-7',
  studentId: 's1',
  reason: 'sleeping',
}, teacherA.token);
assert.equal(ded7.status, 200, JSON.stringify(ded7.body));
rev += 1;
const term2AfterL7 = await (await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/term-2`, teacherA.token)).json();
const dsL7 = JSON.parse(term2AfterL7.fields.datasetJson.stringValue);
assert.ok(dsL7.assessments.some((a) => a.gradeItemId === 'participation:lesson-7'));
const scoreL7 = dsL7.scores.find((s) => s.gradeItemId === 'participation:lesson-7' && s.studentId === 's1');
assert.equal(scoreL7?.score, 90);
console.log('PASS 6b: lesson 7+ overflow creates participation:lesson-7 and projects score 90');

// 6c. Isolated backup -> wipe -> restore -> parity & idempotent replay drill (G06).
const backup = {
  rootClassDoc: await (await adminGet(`users/${teacherA.uid}/classes/${classId}`)).json(),
  bookDoc: await (await adminGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}`)).json(),
  periods: await adminList(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods`),
  operations: await adminList(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/operations`),
  participationReceipts: await adminList(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/participationReceipts`),
};
assert.equal(backup.periods.length, 2);
assert.ok(backup.operations.length >= 2);
assert.equal(backup.participationReceipts.length, 10);
const docRelPath = (fullName) => fullName.split('/documents/')[1];
for (const d of backup.participationReceipts) {
  assert.equal((await adminDelete(docRelPath(d.name))).status, 200);
}
assert.equal((await adminGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/participationReceipts/${receiptId}`)).status, 404);
for (const d of backup.operations) {
  assert.equal((await adminDelete(docRelPath(d.name))).status, 200);
}
for (const d of backup.periods) {
  assert.equal((await adminDelete(docRelPath(d.name))).status, 200);
}
assert.equal((await adminDelete(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}`)).status, 200);
assert.equal((await adminDelete(`users/${teacherA.uid}/classes/${classId}`)).status, 200);
assert.equal((await adminGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/term-2`)).status, 404);

await adminSetDoc(`users/${teacherA.uid}/classes/${classId}`, backup.rootClassDoc.fields);
await adminSetDoc(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}`, backup.bookDoc.fields);
for (const d of backup.periods) {
  await adminSetDoc(docRelPath(d.name), d.fields);
}
for (const d of backup.operations) {
  await adminSetDoc(docRelPath(d.name), d.fields);
}
for (const d of backup.participationReceipts) {
  await adminSetDoc(docRelPath(d.name), d.fields);
}

const restoredInitial = await (await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/period-initial`, teacherA.token)).json();
assert.deepEqual(restoredInitial.fields, backup.periods.find((p) => p.name.endsWith('/period-initial')).fields);
const restoredTerm2 = await (await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/term-2`, teacherA.token)).json();
assert.deepEqual(restoredTerm2.fields, backup.periods.find((p) => p.name.endsWith('/term-2')).fields);
const replayAfterRestore = await callFn('rolloverGradingPeriod', rollReq, teacherA.token);
assert.equal(replayAfterRestore.status, 200);
assert.equal(replayAfterRestore.body.result.replayed, true);
const participationReplayAfterRestore = await callFn('recordClassroomParticipation', deductRequest, teacherA.token);
assert.equal(participationReplayAfterRestore.status, 200);
assert.equal(participationReplayAfterRestore.body.result.replayed, true);
assert.deepEqual(participationReplayAfterRestore.body.result.receipt, deductRes.body.result.receipt);
const afterReplay = await (await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/term-2`, teacherA.token)).json();
assert.deepEqual(afterReplay.fields, restoredTerm2.fields);
console.log('PASS 6c: backup/wipe/restore preserves 100% period, participation, and op replay parity');

// 7. Deleting the live class doc does NOT delete sealed archives; teacher retains read access.
assert.equal((await fsDelete(`users/${teacherA.uid}/classes/${classId}`, teacherA.token)).status, 200);
assert.equal((await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/period-initial`, teacherA.token)).status, 200);
console.log('PASS 7: archived grading period survives class deletion');
}

// Always clean the isolated project, even when an assertion fails mid-command.
try {
  await runRegression();
} finally {
  const responses = await Promise.all([
    fetch(`${FS_HOST}/emulator/v1/projects/${PROJECT_ID}/databases/(default)/documents`, { method: 'DELETE' }),
    fetch(`${AUTH_HOST}/emulator/v1/projects/${PROJECT_ID}/accounts`, { method: 'DELETE' }),
  ]);
  for (const response of responses) assert.equal(response.status, 200, 'Isolated emulator cleanup failed');
  const accounts = await (await fetch(`${AUTH_HOST}/emulator/v1/projects/${PROJECT_ID}/accounts`)).json();
  assert.equal((accounts.users || []).length, 0);
  assert.equal((await adminList('users')).length, 0);
  assert.equal((await adminList('gradingPeriodBooks')).length, 0);
  for (const path of fixturePaths) {
    assert.equal((await adminGet(path)).status, 404);
    for (const collection of ['periods', 'operations', 'participationReceipts', 'students', 'gradeItems', 'categories', 'exams']) {
      assert.equal((await adminList(`${path}/${collection}`)).length, 0);
    }
  }
  console.log('CLEANUP PASS: isolated emulator documents and Auth users removed');
}
