// Firebase Auth + Firestore Rules Emulator test for UserTimetableCloudStore
// verifying email signup isolation and private /users/{uid}/teacherTimetableSync/current
// persistence + cross-teacher denial against firestore.staging.rules.
import assert from 'node:assert/strict';

const withHttp = (v) => (v.startsWith('http://') || v.startsWith('https://') ? v : `http://${v}`);
const PROJECT_ID = process.env.GRADEFLOW_EMULATOR_PROJECT || 'demo-gradeflow-v2-staging';
const AUTH_HOST = withHttp(process.env.FIREBASE_AUTH_EMULATOR_HOST || process.env.AUTH_EMULATOR_HOST || '127.0.0.1:19099');
const FS_HOST = withHttp(process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:18180');
const FS_BASE = `${FS_HOST}/v1/projects/${PROJECT_ID}/databases/(default)/documents`;

const str = (v) => ({ stringValue: String(v) });
const intVal = (v) => ({ integerValue: String(v) });
const boolVal = (v) => ({ booleanValue: Boolean(v) });
const arrVal = (items) => ({ arrayValue: { values: items } });
const mapVal = (fields) => ({ mapValue: { fields } });

async function signUpTeacher(email, displayName) {
  const res = await fetch(
    `${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-api-key`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email,
        password: 'SyntheticPassword!2026',
        displayName,
        returnSecureToken: true,
      }),
    },
  );
  const body = await res.json();
  assert.equal(res.status, 200, `Email signup failed for ${email}: ${JSON.stringify(body)}`);
  assert.ok(body.localId && body.idToken, 'Expected localId and idToken from email signup');
  return { uid: body.localId, token: body.idToken, email: body.email };
}

async function signInTeacher(email) {
  const res = await fetch(
    `${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-api-key`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email,
        password: 'SyntheticPassword!2026',
        returnSecureToken: true,
      }),
    },
  );
  const body = await res.json();
  assert.equal(res.status, 200, `Email sign-in failed for ${email}: ${JSON.stringify(body)}`);
  return { uid: body.localId, token: body.idToken };
}

const docUrl = (uid) => `${FS_BASE}/users/${uid}/teacherTimetableSync/current`;

const stamp = Date.now();
const teacherA = await signUpTeacher(`teacher-a-${stamp}@example.test`, 'Teacher A');
const teacherB = await signUpTeacher(`teacher-b-${stamp}@example.test`, 'Teacher B');
console.log('PASS 1: Email signup issues isolated teacher UIDs and tokens');

const payloadFields = {
  schemaVersion: intVal(1),
  ownerId: str(teacherA.uid),
  selectedId: str('v1-fall'),
  updatedAt: str('2026-12-03T09:00:00.000Z'),
  versions: arrVal([
    mapVal({
      id: str('v1-fall'),
      name: str('Fall Term Schedule'),
      uploadedAt: str('2026-12-03T08:50:00.000Z'),
      selected: boolVal(true),
      lessons: arrVal([
        mapVal({
          id: str('slot-mon-1'),
          dayOfWeek: intVal(1),
          startMinutes: intVal(510),
          endMinutes: intVal(560),
          classTitle: str('8A Math'),
          room: str('Room 302'),
        }),
        mapVal({
          id: str('slot-mon-2'),
          dayOfWeek: intVal(1),
          startMinutes: intVal(570),
          endMinutes: intVal(620),
          classTitle: str('8B Math'),
          room: str('Room 304'),
        }),
      ]),
    }),
  ]),
};

// Unauthenticated write & read must be rejected.
const unauthWrite = await fetch(docUrl(teacherA.uid), {
  method: 'PATCH',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ fields: payloadFields }),
});
assert.equal(unauthWrite.status, 403);

// Teacher A saves confirmed weekly timetable sync payload.
const ownerWrite = await fetch(docUrl(teacherA.uid), {
  method: 'PATCH',
  headers: {
    Authorization: `Bearer ${teacherA.token}`,
    'Content-Type': 'application/json',
  },
  body: JSON.stringify({ fields: payloadFields }),
});
assert.equal(ownerWrite.status, 200, `Owner timetable write failed: ${ownerWrite.status}`);

// Teacher B cannot read or overwrite Teacher A's timetable sync doc.
const otherRead = await fetch(docUrl(teacherA.uid), {
  method: 'GET',
  headers: { Authorization: `Bearer ${teacherB.token}` },
});
assert.equal(otherRead.status, 403);
const otherWrite = await fetch(docUrl(teacherA.uid), {
  method: 'PATCH',
  headers: {
    Authorization: `Bearer ${teacherB.token}`,
    'Content-Type': 'application/json',
  },
  body: JSON.stringify({ fields: payloadFields }),
});
assert.equal(otherWrite.status, 403);
console.log('PASS 2: teacherTimetableSync/current blocks unauthenticated and cross-teacher access');

// Simulate fresh session login for Teacher A and verify exact minimized schedule reload.
const freshA = await signInTeacher(teacherA.email);
assert.equal(freshA.uid, teacherA.uid);
const freshRead = await fetch(docUrl(teacherA.uid), {
  method: 'GET',
  headers: { Authorization: `Bearer ${freshA.token}` },
});
assert.equal(freshRead.status, 200);
const saved = await freshRead.json();
assert.equal(saved.fields.selectedId.stringValue, 'v1-fall');
assert.equal(saved.fields.ownerId.stringValue, teacherA.uid);
const savedVersions = saved.fields.versions.arrayValue.values;
assert.equal(savedVersions.length, 1);
assert.equal(savedVersions[0].mapValue.fields.lessons.arrayValue.values.length, 2);
assert.equal(savedVersions[0].mapValue.fields.base64, undefined);
console.log('PASS 3: confirmed timetable sync reloads identically across fresh email sign-in');
