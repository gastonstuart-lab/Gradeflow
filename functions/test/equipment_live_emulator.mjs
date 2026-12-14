import assert from 'node:assert/strict';
import { initializeApp, deleteApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import {
  isolatedEquipmentPilot,
  PILOT_PROJECT,
} from '../lib/equipment_pilot_transactions.js';

const app = initializeApp({ projectId: PILOT_PROJECT }, 'live-fallback-test');
const db = getFirestore(app);
const auth = getAuth(app);
const run = isolatedEquipmentPilot(app, () => new Date('2026-12-10T08:15:00Z'));
const rejects = (code) => (e) => e?.code === code;

async function tokenFor(uid) {
  await auth.createUser({
    uid,
    email: `${uid}@example.invalid`,
    password: 'SyntheticOnly123!',
  });
  const res = await fetch(
    'http://127.0.0.1:19096/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake',
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: `${uid}@example.invalid`,
        password: 'SyntheticOnly123!',
        returnSecureToken: true,
      }),
    },
  );
  return (await res.json()).idToken;
}

try {
  const uid = 'teacher-no-tt';
  const schoolKey = 'no-tt-school';
  const token = await tokenFor(uid);
  const root = db.collection('schools').doc(schoolKey);
  await root.collection('equipmentPilot').doc('config').set({
    schemaVersion: 1,
    enabled: true,
    timeZone: 'Asia/Taipei',
    bookingStart: '2026-12-01',
    bookingEnd: '2027-06-30',
    closedDates: [],
    periods: Array.from({ length: 8 }, (_, i) => ({
      period: i + 1,
      start: i * 180,
      end: (i + 1) * 180,
    })),
    categories: [
      { id: 'ipad', label: 'iPad' },
      { id: 'laptop', label: 'Laptop' },
    ],
    inventory: [],
  });
  await db.collection('communicationAccess').doc(uid).set({
    active: true,
    role: 'admin',
    schoolKey,
  });
  await root.collection('equipmentPilotGrants').doc(uid).set({
    active: true,
    teacherId: uid,
  });
  await root.collection('equipmentPilotAdminGrants').doc(uid).set({
    active: true,
    adminId: uid,
  });
  await db.doc(`users/${uid}/classes/class-own`).set({
    teacherId: uid,
    classId: 'class-own',
    className: '7A',
    subject: 'Computing',
    isArchived: false,
  });
  await db.doc('users/other-teacher/classes/class-other').set({
    teacherId: 'other-teacher',
    classId: 'class-other',
    className: '7B',
    subject: 'Math',
    isArchived: false,
  });

  // 1. Verify zero-device initial inventory loads cleanly before Admin adds any item.
  const emptyDay = await run(token, {
    action: 'day',
    schoolKey,
    date: '2026-12-10',
  });
  assert.deepEqual(emptyDay.slots[0].remaining, { ipad: 0, laptop: 0 });
  assert.deepEqual(emptyDay.lessons, []);
  assert.deepEqual(emptyDay.ownClasses, [
    { classId: 'class-own', label: '7A · Computing' },
  ]);

  // 2. Owner adds first real item via Admin without any fictional seed data.
  const added = await run(token, {
    action: 'adminAddItem',
    schoolKey,
    operationId: 'live-add-first',
    deviceId: 'IPAD-01',
    type: 'ipad',
    slot: 'A01',
    condition: 'good',
    reason: 'Initial real label setup',
  });
  assert.equal(added.inventory.length, 1);

  // 3. Intentionally no users/{uid}/teacherTimetableSync/current document.
  const dayView = await run(token, {
    action: 'day',
    schoolKey,
    date: '2026-12-10',
  });
  assert.deepEqual(dayView.lessons, []);
  assert.deepEqual(dayView.ownClasses, [
    { classId: 'class-own', label: '7A · Computing' },
  ]);

  const booked = await run(token, {
    action: 'reserve',
    schoolKey,
    operationId: 'live-fallback-reserve',
    date: '2026-12-10',
    periods: [1],
    classId: 'class-own',
    quantities: { ipad: 1, laptop: 0 },
  });
  assert.equal(booked.booking.status, 'reserved');

  await assert.rejects(
    run(token, {
      action: 'reserve',
      schoolKey,
      operationId: 'live-fallback-peer-class',
      date: '2026-12-10',
      periods: [1],
      classId: 'class-other',
      quantities: { ipad: 1 },
    }),
    rejects('denied'),
  );

  await db.doc(`users/${uid}/classes/class-own`).update({ isArchived: true });
  await assert.rejects(
    run(token, {
      action: 'reserve',
      schoolKey,
      operationId: 'live-fallback-archived',
      date: '2026-12-10',
      periods: [2],
      classId: 'class-own',
      quantities: { ipad: 1 },
    }),
    rejects('denied'),
  );

  console.log('PASS: missing timetable falls back to ownClasses and still enforces class ownership');
} finally {
  await deleteApp(app);
}
