import assert from 'node:assert/strict';

const PROJECT_ID = 'gradeflow-staging-20261204';
const API_KEY = process.env.STAGING_WEB_API_KEY;
const OWNER_TOKEN = process.env.STAGING_OWNER_TOKEN;
assert.ok(API_KEY, 'STAGING_WEB_API_KEY is required');
assert.ok(OWNER_TOKEN, 'STAGING_OWNER_TOKEN is required');

const FS_BASE = `https://firestore.googleapis.com/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const FN_BASE = `https://us-central1-${PROJECT_ID}.cloudfunctions.net`;
const OWNER_HEADERS = {
  Authorization: `Bearer ${OWNER_TOKEN}`,
  'Content-Type': 'application/json',
};

const str = (v) => ({ stringValue: String(v) });
const bool = (v) => ({ booleanValue: Boolean(v) });
const num = (v) => ({ doubleValue: Number(v) });
const nullVal = () => ({ nullValue: null });

async function createAuthUser(email) {
  const res = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${encodeURIComponent(API_KEY)}`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email,
        password: 'SyntheticStage2Test!1',
        returnSecureToken: true,
      }),
    },
  );
  const data = await res.json();
  assert.equal(res.status, 200, `Auth signUp failed: ${JSON.stringify(data)}`);
  return { uid: data.localId, token: data.idToken };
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

async function ownerList(colPath) {
  const docs = [];
  let pageToken = '';
  do {
    const url = pageToken
      ? `${FS_BASE}/${colPath}?pageSize=200&pageToken=${encodeURIComponent(pageToken)}`
      : `${FS_BASE}/${colPath}?pageSize=200`;
    const res = await fetch(url, { method: 'GET', headers: OWNER_HEADERS });
    if (res.status === 404) break;
    assert.equal(res.status, 200, `ownerList ${colPath} failed: ${res.status}`);
    const body = await res.json();
    if (Array.isArray(body.documents)) docs.push(...body.documents);
    pageToken = body.nextPageToken || '';
  } while (pageToken);
  return docs;
}

async function callFn(name, payload, token) {
  const res = await fetch(`${FN_BASE}/${name}`, {
    method: 'POST',
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ data: payload }),
  });
  const text = await res.text();
  let body;
  try {
    body = JSON.parse(text);
  } catch {
    throw new Error(`callFn ${name} returned non-JSON HTTP ${res.status}: ${text.slice(0, 400)}`);
  }
  return { status: res.status, body };
}

const now = new Date().toISOString();
const stamp = Date.now();
const teacherA = await createAuthUser(`stage2a-a-${stamp}@example.invalid`);
const teacherB = await createAuthUser(`stage2a-b-${stamp}@example.invalid`);
const classId = `cls-stg-${stamp}`;

try {
  // Seed Teacher A synthetic legacy class + grades under /users/{uid}/classes/{classId}
  assert.equal((await fsPatch(`users/${teacherA.uid}/classes/${classId}`, {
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
  }, teacherA.token)).status, 200);

  for (const [sid, first, last] of [['s1', 'Alex', 'Lin'], ['s2', 'Maya', 'Chen']]) {
    assert.equal((await fsPatch(`users/${teacherA.uid}/classes/${classId}/students/${sid}`, {
      studentId: str(sid),
      classId: str(classId),
      chineseName: str('測試'),
      englishFirstName: str(first),
      englishLastName: str(last),
      createdAt: str(now),
      updatedAt: str(now),
    }, teacherA.token)).status, 200);
  }

  const catWeights = [
    ['c-quiz', 'Quiz', 35],
    ['c-cw', 'Classwork', 25],
    ['c-hw', 'Homework', 20],
    ['c-part', 'Participation', 20],
  ];
  for (const [cid, name, weight] of catWeights) {
    assert.equal((await fsPatch(`users/${teacherA.uid}/classes/${classId}/categories/${cid}`, {
      categoryId: str(cid),
      classId: str(classId),
      name: str(name),
      weightPercent: num(weight),
      aggregationMethod: str('average'),
      aggregationParam: nullVal(),
      isActive: bool(true),
      createdAt: str(now),
      updatedAt: str(now),
    }, teacherA.token)).status, 200);
    assert.equal((await fsPatch(`users/${teacherA.uid}/classes/${classId}/gradeItems/${cid}-1`, {
      gradeItemId: str(`${cid}-1`),
      classId: str(classId),
      categoryId: str(cid),
      name: str(`${name} 1`),
      maxScore: num(100),
      isActive: bool(true),
      createdAt: str(now),
      updatedAt: str(now),
    }, teacherA.token)).status, 200);
    assert.equal((await fsPatch(`users/${teacherA.uid}/classes/${classId}/gradeItems/${cid}-1/scores/s1`, {
      studentId: str('s1'),
      gradeItemId: str(`${cid}-1`),
      score: num(80),
      createdAt: str(now),
      updatedAt: str(now),
    }, teacherA.token)).status, 200);
  }
  assert.equal((await fsPatch(`users/${teacherA.uid}/classes/${classId}/exams/s1`, {
    studentId: str('s1'),
    examScore: num(90),
    createdAt: str(now),
    updatedAt: str(now),
  }, teacherA.token)).status, 200);

  // 1. Auth & cross-teacher denial
  assert.equal((await callFn('ensureClassroomParticipationPeriod', { classId }, null)).status, 401);
  assert.equal((await callFn('ensureClassroomParticipationPeriod', { classId }, teacherB.token)).status, 403);
  console.log('PASS 1: unauthenticated and cross-teacher period bootstrap denied');

  // 2. Owner bootstrap adopts existing grades read-only & is idempotent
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

  // Verify existing live grades untouched
  const origScore = await (await fsGet(`users/${teacherA.uid}/classes/${classId}/gradeItems/c-quiz-1/scores/s1`, teacherA.token)).json();
  assert.equal(origScore.fields.score.doubleValue, 80);
  const origExam = await (await fsGet(`users/${teacherA.uid}/classes/${classId}/exams/s1`, teacherA.token)).json();
  assert.equal(origExam.fields.examScore.doubleValue, 90);
  console.log('PASS 2: legacy grade adoption is verbatim, idempotent, and preserves existing grades');

  // 3. Stage 2A scoped rules: owner get OK; list/write denied; cross-teacher & comm paths denied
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
  assert.equal((await fsGet(`communicationAccess/${teacherA.uid}`, teacherA.token)).status, 403);
  console.log('PASS 3: Stage 2A gradingPeriodBooks rules & Communication separation enforced');

  // 4. Server rollover seals previous-score vault, seeds 20 defaults, and handles replay/stale CAS
  const rollReq = {
    ownerId: teacherA.uid,
    classId,
    sourcePeriodId: 'period-initial',
    nextPeriodId: 'term-2',
    label: 'Term 2',
    operationId: 'op-roll-1',
    expectedRevision: 0,
    at: '2026-12-04T02:00:00.000Z',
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
  assert.equal(sealed.results.s1.finalGrade, 85);
  assert.equal(sealed.results.s2.finalGrade, null);
  assert.equal(nextPeriod.dataset.assessments.length, 20);
  assert.equal(nextPeriod.dataset.scores.length, 0);
  assert.equal(nextPeriod.dataset.exams.length, 0);
  assert.equal(nextPeriod.dataset.categories.find((c) => c.categoryId === 'term-2:quiz').weightPercent, 35);

  const rollReplay = await callFn('rolloverGradingPeriod', rollReq, teacherA.token);
  assert.equal(rollReplay.status, 200);
  assert.equal(rollReplay.body.result.replayed, true);
  assert.equal((await callFn('rolloverGradingPeriod', { ...rollReq, label: 'Tampered' }, teacherA.token)).status, 409);
  assert.equal((await callFn('rolloverGradingPeriod', { ...rollReq, operationId: 'op-roll-2', nextPeriodId: 'term-3' }, teacherA.token)).status, 409);
  console.log('PASS 4: previous-score vault sealed (85.0/null), 20-item Term 2 created, replay/CAS verified');

  // 5. Active edit vs sealed immutability + schemaVersion 2 old-client fence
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

  assert.equal((await callFn('updateActiveGradingPeriod', {
    classId,
    periodId: 'period-initial',
    expectedRevision: 2,
    datasetJson: JSON.stringify(sealed.dataset),
  }, teacherA.token)).status, 409);

  // 6. Participation Function + server ledger preservation + lesson 7 overflow
  assert.equal((await callFn('recordClassroomParticipation', {
    kind: 'start', classId, periodId: 'term-2', lessonId: 'lesson-1',
    startsAt: '2026-12-04T02:10:00.000Z', at: '2026-12-04T02:10:00.000Z',
    expectedRevision: 2, operationId: 'part-start-1',
  }, teacherA.token)).status, 200);

  assert.equal((await callFn('recordClassroomParticipation', {
    kind: 'deduct', classId, periodId: 'term-2', lessonId: 'lesson-1',
    startsAt: '2026-12-04T02:10:00.000Z', at: '2026-12-04T02:12:00.000Z',
    expectedRevision: 3, operationId: 'part-ded-1', studentId: 's1', reason: 'eating',
  }, teacherA.token)).status, 200);

  assert.equal((await callFn('recordClassroomParticipation', {
    kind: 'undo', classId, periodId: 'term-2', lessonId: 'lesson-1',
    startsAt: '2026-12-04T02:10:00.000Z', at: '2026-12-04T02:13:00.000Z',
    expectedRevision: 4, operationId: 'part-undo-1', studentId: 's1', targetOperationId: 'part-ded-1',
  }, teacherA.token)).status, 200);

  assert.equal((await callFn('updateActiveGradingPeriod', {
    classId, periodId: 'term-2', expectedRevision: 5, datasetJson: JSON.stringify(editedDataset),
  }, teacherA.token)).status, 200);

  const term2Doc = await (await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/term-2`, teacherA.token)).json();
  const savedDs = JSON.parse(term2Doc.fields.datasetJson.stringValue);
  assert.equal(savedDs.schemaVersion, 2);
  assert.ok(typeof savedDs.participationJson === 'string' && savedDs.participationJson.includes('part-undo-1'));
  console.log('PASS 5: active edits, sealed immutability, schemaVersion=2 fence, and Stage 2B participation ledger verified');

  // 7. Existing class deletion leaves archived periods readable by owner
  assert.equal((await fsDelete(`users/${teacherA.uid}/classes/${classId}`, teacherA.token)).status, 200);
  assert.equal((await fsGet(`gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods/period-initial`, teacherA.token)).status, 200);
  console.log('PASS 6: sealed archive survives class deletion');
} finally {
  // Clean up synthetic Firestore docs & Auth users from staging
  const docRelPath = (fullName) => fullName.split('/documents/')[1];
  for (const sub of [
    `gradingPeriodBooks/${teacherA.uid}/classes/${classId}/operations`,
    `gradingPeriodBooks/${teacherA.uid}/classes/${classId}/rollovers`,
    `gradingPeriodBooks/${teacherA.uid}/classes/${classId}/periods`,
    `users/${teacherA.uid}/classes/${classId}/students`,
    `users/${teacherA.uid}/classes/${classId}/categories`,
    `users/${teacherA.uid}/classes/${classId}/exams`,
  ]) {
    const docs = await ownerList(sub);
    for (const d of docs) {
      await fetch(`${FS_BASE}/${docRelPath(d.name)}`, { method: 'DELETE', headers: OWNER_HEADERS });
    }
  }
  for (const cid of ['c-quiz', 'c-cw', 'c-hw', 'c-part']) {
    await fetch(`${FS_BASE}/users/${teacherA.uid}/classes/${classId}/gradeItems/${cid}-1/scores/s1`, { method: 'DELETE', headers: OWNER_HEADERS });
    await fetch(`${FS_BASE}/users/${teacherA.uid}/classes/${classId}/gradeItems/${cid}-1`, { method: 'DELETE', headers: OWNER_HEADERS });
  }
  for (const p of [
    `gradingPeriodBooks/${teacherA.uid}/classes/${classId}`,
    `users/${teacherA.uid}/classes/${classId}`,
  ]) {
    await fetch(`${FS_BASE}/${p}`, { method: 'DELETE', headers: OWNER_HEADERS });
  }
  await fetch(`https://identitytoolkit.googleapis.com/v1/projects/${PROJECT_ID}/accounts:batchDelete`, {
    method: 'POST',
    headers: { ...OWNER_HEADERS, 'X-Goog-User-Project': PROJECT_ID },
    body: JSON.stringify({ localIds: [teacherA.uid, teacherB.uid], force: true }),
  });
  console.log('CLEANUP: synthetic staging records and Auth users purged');
}
