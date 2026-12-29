// Zero-dependency Node 22 multi-office Firestore rules test (local emulator only).
import test from 'node:test';
import assert from 'node:assert/strict';
import { normalizeStaffRecord } from '../scripts/provision-communication-staff.mjs';

const PROJECT_ID = 'demo-gradeflow-v2-staging';
const AUTH_HOST = 'http://127.0.0.1:9099';
const FS_BASE = `http://127.0.0.1:8180/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const SCHOOL = 'demo-school-m4';

const val = (v) => {
  if (v === null || v === undefined) return { nullValue: null };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(val) } };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === 'object') return { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, val(x)])) } };
  return { stringValue: String(v) };
};

async function createUserToken(email, password) {
  const res = await fetch(`${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-api-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const data = await res.json();
  if (!res.ok) throw new Error(`Auth signUp failed: ${JSON.stringify(data)}`);
  return { uid: data.localId, token: data.idToken };
}

async function patchDoc(path, obj, token) {
  return fetch(`${FS_BASE}/${path}`, {
    method: 'PATCH',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      fields: Object.fromEntries(Object.entries(obj).map(([k, v]) => [k, val(v)])),
    }),
  });
}

test('provision-communication-staff validates officeScopes and departments cleanly', () => {
  const entry = normalizeStaffRecord({
    uid: 'u-equip-1',
    schoolKey: SCHOOL,
    role: 'admin',
    displayName: 'Pat Lin',
    audienceIds: ['all-staff'],
    officeScopes: ['equipment_admin', 'general_affairs'],
    departments: ['it-ops'],
  });
  assert.deepEqual(entry.accessDoc.officeScopes, ['equipment_admin', 'general_affairs']);
  assert.deepEqual(entry.accessDoc.departments, ['it-ops']);

  assert.throws(
    () =>
      normalizeStaffRecord({
        uid: 'u-bad',
        schoolKey: SCHOOL,
        role: 'admin',
        displayName: 'Bad Scope',
        officeScopes: ['super_root'],
      }),
    /Invalid officeScope/,
  );
});

test('multi-office Firestore rules enforce officeScopes on publishedTimetable & publishedCalendar', async () => {
  const equip = await createUserToken(`m4-equip-${Date.now()}@example.invalid`, 'FakePass-M4!');
  const acad = await createUserToken(`m4-acad-${Date.now()}@example.invalid`, 'FakePass-M4!');
  const leader = await createUserToken(`m4-lead-${Date.now()}@example.invalid`, 'FakePass-M4!');

  await patchDoc(`communicationAccess/${equip.uid}`, {
    active: true,
    schoolKey: SCHOOL,
    role: 'admin',
    displayName: 'Pat Equip',
    audienceIds: ['all-staff'],
    officeScopes: ['equipment_admin'],
  }, 'owner');
  await patchDoc(`communicationAccess/${acad.uid}`, {
    active: true,
    schoolKey: SCHOOL,
    role: 'admin',
    displayName: 'Alex Academic',
    audienceIds: ['all-staff'],
    officeScopes: ['academic_affairs'],
  }, 'owner');
  await patchDoc(`communicationAccess/${leader.uid}`, {
    active: true,
    schoolKey: SCHOOL,
    role: 'admin',
    displayName: 'Principal Wu',
    audienceIds: ['all-staff'],
    officeScopes: ['leadership'],
  }, 'owner');

  const equipWrite = await patchDoc(
    `schools/${SCHOOL}/publishedTimetable/current`,
    {
      schoolKey: SCHOOL,
      publishedByName: 'Pat Equip',
      semesterLabel: 'Fall 2026',
      sourceFileName: 'bad.xlsx',
      teachers: [],
      lessons: [],
    },
    equip.token,
  );
  assert.equal(equipWrite.status, 403, 'equipment_admin must NOT overwrite publishedTimetable/current');

  const acadWrite = await patchDoc(
    `schools/${SCHOOL}/publishedTimetable/current`,
    {
      schoolKey: SCHOOL,
      publishedByName: 'Alex Academic',
      semesterLabel: 'Fall 2026',
      sourceFileName: 'master.xlsx',
      teachers: ['Claire Lin'],
      lessons: [],
    },
    acad.token,
  );
  assert.equal(acadWrite.status, 200, 'academic_affairs admin must be able to publish timetable');

  const leaderWrite = await patchDoc(
    `schools/${SCHOOL}/publishedCalendar/current`,
    {
      schoolKey: SCHOOL,
      publishedByName: 'Principal Wu',
      sourceFileName: 'calendar.xlsx',
      events: [],
    },
    leader.token,
  );
  assert.equal(leaderWrite.status, 200, 'leadership scope must be able to publish calendar');
});
