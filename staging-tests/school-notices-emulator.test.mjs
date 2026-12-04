import assert from 'node:assert/strict';

const PROJECT_ID = 'demo-gradeflow-v2-staging';
const SCHOOL_KEY = 'demo-academy';
const AUTH_BASE = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const FS_BASE = `http://127.0.0.1:8180/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const OWNER_HEADERS = {
  Authorization: 'Bearer owner',
  'Content-Type': 'application/json',
};

async function createAuthAccount(email, password) {
  const res = await fetch(`${AUTH_BASE}/accounts:signUp?key=demo-api-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const body = await res.json();
  if (!res.ok) throw new Error(`Auth signUp failed for ${email}: ${JSON.stringify(body)}`);
  return { uid: body.localId, idToken: body.idToken, email };
}

async function signInAuthAccount(email, password) {
  const res = await fetch(`${AUTH_BASE}/accounts:signInWithPassword?key=demo-api-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const body = await res.json();
  if (!res.ok) throw new Error(`Auth signIn failed for ${email}: ${JSON.stringify(body)}`);
  return { uid: body.localId, idToken: body.idToken, email };
}

function fsVal(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return { integerValue: String(v) };
  if (typeof v === 'string') return { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(fsVal) } };
  throw new Error(`Unsupported value: ${typeof v}`);
}

function toFields(obj) {
  const fields = {};
  for (const [k, v] of Object.entries(obj)) fields[k] = fsVal(v);
  return { fields };
}

async function fsWrite(docPath, data, idToken = null) {
  const headers = idToken
    ? { Authorization: `Bearer ${idToken}`, 'Content-Type': 'application/json' }
    : OWNER_HEADERS;
  const res = await fetch(`${FS_BASE}/${docPath}`, {
    method: 'PATCH',
    headers,
    body: JSON.stringify(toFields(data)),
  });
  return { ok: res.ok, status: res.status, body: await res.json() };
}

async function fsGet(docPath, idToken = null) {
  const headers = idToken
    ? { Authorization: `Bearer ${idToken}` }
    : OWNER_HEADERS;
  const res = await fetch(`${FS_BASE}/${docPath}`, { headers });
  return { ok: res.ok, status: res.status, body: await res.json() };
}

async function fsList(colPath, idToken = null) {
  const headers = idToken
    ? { Authorization: `Bearer ${idToken}` }
    : OWNER_HEADERS;
  const res = await fetch(`${FS_BASE}/${colPath}`, { headers });
  return { ok: res.ok, status: res.status, body: await res.json() };
}

// Clear Firestore emulator data first
await fetch(
  `http://127.0.0.1:8180/emulator/v1/projects/${PROJECT_ID}/databases/(default)/documents`,
  { method: 'DELETE' },
);

// 1. Create real authenticated fictional accounts in Auth Emulator
const grace = await createAuthAccount('grace.wu@demo.local', 'DemoPass123!');
const claire = await createAuthAccount('claire.lin@demo.local', 'DemoPass123!');
const leo = await createAuthAccount('leo.wu@demo.local', 'DemoPass123!');
const outsider = await createAuthAccount('outsider@demo.local', 'DemoPass123!');

// 2. Provision trusted server-side access grants (admin/owner bootstrap)
for (const [uid, grant] of [
  [grace.uid, {
    active: true,
    schoolKey: SCHOOL_KEY,
    displayName: 'Principal Grace Wu',
    role: 'admin',
    audienceIds: ['all-staff', 'science-team'],
    canPublishAudiences: ['all-staff', 'science-team'],
  }],
  [claire.uid, {
    active: true,
    schoolKey: SCHOOL_KEY,
    displayName: 'Ms. Claire Lin',
    role: 'teacher',
    audienceIds: ['all-staff', 'science-team'],
    canPublishAudiences: [],
  }],
  [leo.uid, {
    active: true,
    schoolKey: SCHOOL_KEY,
    displayName: 'Mr. Leo Wu',
    role: 'teacher',
    audienceIds: ['all-staff'],
    canPublishAudiences: [],
  }],
]) {
  const r = await fsWrite(`communicationAccess/${uid}`, grant, null);
  assert.equal(r.ok, true, `Failed to seed grant for ${uid}: ${JSON.stringify(r.body)}`);
}
console.log('PASS: Seeded 4 fictional Auth accounts & 3 server-provisioned grants');

// 3. Publisher (Principal Grace Wu) publishes science-team notice v1 (requiresAck: true)
const noticePath = `schools/${SCHOOL_KEY}/notices/ntc-sci-001`;
const pubRes = await fsWrite(noticePath, {
  noticeId: 'ntc-sci-001',
  schoolKey: SCHOOL_KEY,
  version: 1,
  status: 'active',
  audienceId: 'science-team',
  audienceLabel: 'Science Department staff',
  title: 'Term 2 wet-lab safety briefing',
  body: 'Review goggles & eyewash checklist before Period 3.',
  urgent: false,
  urgencyReason: '',
  requiresAck: true,
  publishedByUid: grace.uid,
  publishedByName: 'Principal Grace Wu',
  publishedAt: new Date().toISOString(),
  updatedAt: new Date().toISOString(),
  changeSummary: null,
}, grace.idToken);
assert.equal(pubRes.ok, true, `Publisher publish failed: ${JSON.stringify(pubRes.body)}`);
console.log('PASS: Publisher (Grace) published science-team notice v1');

// 4. Authorized recipient (Claire) reads notice, marks Read, then confirms v1
const claireReadNotice = await fsGet(noticePath, claire.idToken);
assert.equal(claireReadNotice.ok, true);
assert.equal(claireReadNotice.body.fields.title.stringValue, 'Term 2 wet-lab safety briefing');

const claireReceiptPath = `${noticePath}/receipts/${claire.uid}`;
const readWrite = await fsWrite(claireReceiptPath, {
  uid: claire.uid,
  readVersion: 1,
  readAt: new Date().toISOString(),
  ackedVersion: 0,
  priorAckVersions: [],
}, claire.idToken);
assert.equal(readWrite.ok, true, `Claire markRead failed: ${JSON.stringify(readWrite.body)}`);

const ackV1 = await fsWrite(claireReceiptPath, {
  uid: claire.uid,
  readVersion: 1,
  readAt: new Date().toISOString(),
  ackedVersion: 1,
  ackedAt: new Date().toISOString(),
  priorAckVersions: [],
}, claire.idToken);
assert.equal(ackV1.ok, true, `Claire confirm v1 failed: ${JSON.stringify(ackV1.body)}`);
console.log('PASS: Recipient (Claire) read & confirmed v1 notice');

// 5. Simulated refresh: fresh Auth sign-in for Claire proves durable persistence
const claireRefreshed = await signInAuthAccount('claire.lin@demo.local', 'DemoPass123!');
const persisted = await fsGet(claireReceiptPath, claireRefreshed.idToken);
assert.equal(persisted.ok, true);
assert.equal(persisted.body.fields.readVersion.integerValue, '1');
assert.equal(persisted.body.fields.ackedVersion.integerValue, '1');
console.log('PASS: Claire read + v1 confirmation persisted after fresh sign-in / refresh');

// 6. Substantive v2 correction by Grace -> Claire confirms v2 preserving priorAckVersions [1]
const corrRes = await fsWrite(noticePath, {
  noticeId: 'ntc-sci-001',
  schoolKey: SCHOOL_KEY,
  version: 2,
  status: 'active',
  audienceId: 'science-team',
  audienceLabel: 'Science Department staff',
  title: 'UPDATED: Term 2 wet-lab safety briefing (Lab C)',
  body: 'Moved from Lab B to Lab C for Period 3.',
  urgent: false,
  urgencyReason: '',
  requiresAck: true,
  publishedByUid: grace.uid,
  publishedByName: 'Principal Grace Wu',
  publishedAt: new Date().toISOString(),
  updatedAt: new Date().toISOString(),
  changeSummary: 'Room moved Lab B -> Lab C',
}, grace.idToken);
assert.equal(corrRes.ok, true, `v2 correction failed: ${JSON.stringify(corrRes.body)}`);

const ackV2 = await fsWrite(claireReceiptPath, {
  uid: claire.uid,
  readVersion: 2,
  readAt: new Date().toISOString(),
  ackedVersion: 2,
  ackedAt: new Date().toISOString(),
  priorAckVersions: [1],
}, claireRefreshed.idToken);
assert.equal(ackV2.ok, true);

const graceTally = await fsList(`${noticePath}/receipts`, grace.idToken);
assert.equal(graceTally.ok, true);
assert.equal(graceTally.body.documents.length, 1);
assert.equal(graceTally.body.documents[0].fields.ackedVersion.integerValue, '2');
console.log('PASS: v2 correction, v2 confirmation (with v1 history) & publisher-only tally verified');

// 7. Server-side DENIALS for unassigned second account (Mr. Leo Wu)
const leoReadSci = await fsGet(noticePath, leo.idToken);
assert.equal(leoReadSci.status, 403, `Expected 403 for Leo reading science-team notice, got ${leoReadSci.status}`);

const leoWriteReceipt = await fsWrite(`${noticePath}/receipts/${leo.uid}`, {
  uid: leo.uid,
  readVersion: 2,
  ackedVersion: 2,
}, leo.idToken);
assert.equal(leoWriteReceipt.status, 403, `Expected 403 for Leo writing receipt, got ${leoWriteReceipt.status}`);

const leoPublish = await fsWrite(`schools/${SCHOOL_KEY}/notices/ntc-forged`, {
  noticeId: 'ntc-forged',
  schoolKey: SCHOOL_KEY,
  version: 1,
  status: 'active',
  audienceId: 'all-staff',
  title: 'Forged',
  body: 'Must fail',
  publishedByUid: leo.uid,
}, leo.idToken);
assert.equal(leoPublish.status, 403, `Expected 403 for Leo publishing notice, got ${leoPublish.status}`);
console.log('PASS: Unassigned second account (Leo) denied science-team read, receipt write, and publish (HTTP 403)');

// 8. Teacher (Claire) denied publisher tally list & cross-user receipt write
const claireTally = await fsList(`${noticePath}/receipts`, claire.idToken);
assert.equal(claireTally.status, 403, `Expected 403 for Claire listing receipts, got ${claireTally.status}`);

const claireCrossReceipt = await fsWrite(`${noticePath}/receipts/${grace.uid}`, {
  uid: grace.uid,
  readVersion: 2,
  ackedVersion: 2,
}, claire.idToken);
assert.equal(claireCrossReceipt.status, 403, `Expected 403 for Claire writing Grace receipt, got ${claireCrossReceipt.status}`);
console.log('PASS: Teacher (Claire) denied publisher tally list and cross-user receipt write (HTTP 403)');

// 9. Unprovisioned outsider denied self-provisioning & reading notices
const outsiderSelfGrant = await fsWrite(`communicationAccess/${outsider.uid}`, {
  active: true,
  schoolKey: SCHOOL_KEY,
  displayName: 'Outsider',
  role: 'admin',
  audienceIds: ['all-staff'],
  canPublishAudiences: ['all-staff'],
}, outsider.idToken);
assert.equal(outsiderSelfGrant.status, 403);

const outsiderRead = await fsGet(noticePath, outsider.idToken);
assert.equal(outsiderRead.status, 403);
console.log('PASS: Unprovisioned outsider denied self-provisioning and notice reads (HTTP 403)');

// 10. Legacy communicationChannels containment remains closed
const legacyRead = await fsGet(`schools/${SCHOOL_KEY}/communicationChannels/all-staff`, grace.idToken);
assert.equal(legacyRead.status, 403);
console.log('PASS: Legacy communicationChannels containment preserved (HTTP 403)');

console.log('\nALL 10 LOCAL AUTH + FIRESTORE EMULATOR CHECKS PASSED');
