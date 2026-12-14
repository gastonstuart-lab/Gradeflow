import assert from "node:assert/strict";
import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { isolatedEquipmentPilot } from "../lib/equipment_pilot_transactions.js";

const app = initializeApp({ projectId: "demo-gradeflow-equipment" });
const auth = getAuth(app);
const db = getFirestore(app);
// Fixed school clock on Monday 2026-12-14 10:15 (within P5 600..645 for pickup test).
let now = new Date("2026-12-14T10:15:00+08:00");
const protocol = isolatedEquipmentPilot(app, () => now);

async function makeUser(uid, role, { teacherGrant = false, adminGrant = false } = {}) {
  await auth.createUser({ uid, email: `${uid}@example.invalid`, password: "SyntheticOnly123!" });
  const token = await auth.createCustomToken(uid);
  const res = await fetch(
    "http://127.0.0.1:19096/identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=fake",
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token, returnSecureToken: true }),
    },
  );
  const { idToken } = await res.json();
  await db.collection("communicationAccess").doc(uid).set({
    active: true,
    schoolKey: "staging-school",
    role,
  });
  if (teacherGrant) {
    await db.collection("schools").doc("staging-school").collection("equipmentPilotGrants").doc(uid).set({
      active: true,
      teacherId: uid,
    });
  }
  if (adminGrant) {
    await db.collection("schools").doc("staging-school").collection("equipmentPilotAdminGrants").doc(uid).set({
      active: true,
      adminId: uid,
    });
  }
  return idToken;
}

await db.collection("schools").doc("staging-school").collection("equipmentPilot").doc("config").set({
  enabled: true,
  schemaVersion: 1,
  timeZone: "Asia/Taipei",
  bookingStart: "2026-12-14",
  bookingEnd: "2026-12-20",
  closedDates: [],
  categories: [
    { id: "ipad", label: "iPad" },
    { id: "laptop", label: "Laptop" },
  ],
  periods: [
    { period: 1, start: 480, end: 525 },
    { period: 2, start: 530, end: 575 },
    { period: 3, start: 585, end: 630 },
    { period: 4, start: 635, end: 680 },
    { period: 5, start: 600, end: 645 }, // includes 10:15 for pickup test
    { period: 6, start: 650, end: 695 },
    { period: 7, start: 700, end: 745 },
    { period: 8, start: 750, end: 795 },
  ],
  inventory: [],
});

const adminToken = await makeUser("fictional-admin", "admin", { adminGrant: true });
const noClassTeacherToken = await makeUser("fictional-noclass", "teacher", { teacherGrant: true });
const multiClassTeacherToken = await makeUser("fictional-multi", "teacher", { teacherGrant: true });

// Give fictional-multi two classes and a synced timetable with slight 5-min offset on P5 and exact on P6.
for (const [cid, name] of [["cls-5", "7A"], ["cls-6", "9B"]]) {
  await db.collection("users").doc("fictional-multi").collection("classes").doc(cid).set({
    teacherId: "fictional-multi",
    classId: cid,
    className: name,
    subject: cid === "cls-5" ? "Math" : "Science",
    isArchived: false,
    isDeleted: false,
  });
}
await db.collection("users").doc("fictional-multi").collection("teacherTimetableSync").doc("current").set({
  schemaVersion: 1,
  ownerId: "fictional-multi",
  selectedId: "tt-1",
  versions: [
    {
      id: "tt-1",
      name: "Weekly.xlsx",
      lessons: [
        { day: 0, start: 605, end: 640, classId: "cls-5", title: "7A Math" }, // 5-min offset inside P5 (600-645)
        { day: 0, start: 650, end: 695, classId: "cls-6", title: "9B Science" },
      ],
    },
  ],
});

// 1. Admin adds 48 iPads in one operation without slots; retry produces zero duplicates.
const batch1 = await protocol(adminToken, {
  action: "adminAddBatch",
  schoolKey: "staging-school",
  operationId: "batch-48-op",
  type: "ipad",
  quantity: 48,
});
assert.equal(batch1.addedIds.length, 48);
assert.equal(new Set(batch1.addedIds).size, 48);
assert.equal(batch1.inventory.length, 48);
assert.equal(batch1.replayed, false);

const batchRetry = await protocol(adminToken, {
  action: "adminAddBatch",
  schoolKey: "staging-school",
  operationId: "batch-48-op",
  type: "ipad",
  quantity: 48,
});
assert.equal(batchRetry.replayed, true);
assert.equal(batchRetry.inventory.length, 48);
assert.deepEqual(batchRetry.addedIds, batch1.addedIds);

// 2. Teacher with NO classes books one of those slot-less iPads, picks it up, and returns it without a slot.
const noClassBooking = await protocol(noClassTeacherToken, {
  action: "reserve",
  schoolKey: "staging-school",
  operationId: "noclass-reserve-1",
  date: "2026-12-14",
  periods: [5],
  quantities: { ipad: 1 },
});
assert.equal(noClassBooking.booking.status, "reserved");
assert.equal(noClassBooking.booking.classId, "no-class");

const picked = await protocol(noClassTeacherToken, {
  action: "pickup",
  schoolKey: "staging-school",
  operationId: "noclass-pickup-1",
  bookingId: noClassBooking.booking.id,
  deviceId: batch1.addedIds[0],
});
assert.equal(picked.booking.status, "collected");

const returned = await protocol(noClassTeacherToken, {
  action: "return",
  schoolKey: "staging-school",
  operationId: "noclass-return-1",
  bookingId: noClassBooking.booking.id,
  deviceId: batch1.addedIds[0],
  condition: "good",
});
assert.equal(returned.booking.status, "completed");

// 3. Teacher with P5 (5-min offset) and P6 (different class) resolves both and reserves both in one action.
const day = await protocol(multiClassTeacherToken, {
  action: "day",
  schoolKey: "staging-school",
  date: "2026-12-14",
});
assert.equal(day.lessons.find((l) => l.period === 5)?.classId, "cls-5");
assert.equal(day.lessons.find((l) => l.period === 6)?.classId, "cls-6");

const multiBooking = await protocol(multiClassTeacherToken, {
  action: "reserve",
  schoolKey: "staging-school",
  operationId: "multi-reserve-1",
  date: "2026-12-14",
  periods: [5, 6],
  periodClasses: { "5": "cls-5", "6": "cls-6" },
  quantities: { ipad: 1 },
});
assert.equal(multiBooking.booking.status, "reserved");
assert.equal(multiBooking.booking.classId, "cls-5");
assert.deepEqual(multiBooking.booking.periods, [5, 6]);
assert.deepEqual(multiBooking.booking.periodClasses, { "5": "cls-5", "6": "cls-6" });

// 4. Backward compatibility: day bookings always include a valid non-empty classId for older web clients.
const dayAfterNoClass = await protocol(noClassTeacherToken, {
  action: "day",
  schoolKey: "staging-school",
  date: "2026-12-14",
});
const dayAfterMulti = await protocol(multiClassTeacherToken, {
  action: "day",
  schoolKey: "staging-school",
  date: "2026-12-14",
});
assert.equal(dayAfterNoClass.bookings.length, 1);
assert.equal(dayAfterMulti.bookings.length, 1);
for (const booking of [...dayAfterNoClass.bookings, ...dayAfterMulti.bookings]) {
  assert.equal(typeof booking.classId, "string");
  assert.match(booking.classId, /^[A-Za-z0-9_-]{1,100}$/);
}

// 5. Period windows, openPeriod, outside-window pickup denial, and 10-device batch pickup + idempotent retry.
assert.equal(dayAfterMulti.openPeriod, 3);
assert.equal(dayAfterMulti.schoolTimeZone, "Asia/Taipei");
const p3Slot = dayAfterMulti.slots.find((s) => s.period === 3);
assert.equal(typeof p3Slot?.startMinute, "number");
assert.equal(typeof p3Slot?.endMinute, "number");

// Outside-window booking (P6 only while clock is 10:15 -> P3 open) rejects with exact reserved window.
const p6Only = await protocol(noClassTeacherToken, {
  action: "reserve",
  schoolKey: "staging-school",
  operationId: "p6-window-test",
  date: "2026-12-14",
  periods: [6],
  quantities: { ipad: 1 },
});
await assert.rejects(
  protocol(noClassTeacherToken, {
    action: "pickup",
    schoolKey: "staging-school",
    operationId: "p6-early-pickup",
    bookingId: p6Only.booking.id,
    deviceId: batch1.addedIds[1],
  }),
  (e) => e?.code === "denied" && /Reserved window: P6 \(/.test(e.message),
);

// Batch pickup of 10 iPads: ineligible device rejects atomically without partial custody; valid 10 succeed & replay safely.
const batch10Booking = await protocol(noClassTeacherToken, {
  action: "reserve",
  schoolKey: "staging-school",
  operationId: "batch10-reserve",
  date: "2026-12-14",
  periods: [3],
  quantities: { ipad: 10 },
});
const tenIds = batch1.addedIds.slice(1, 11);
await assert.rejects(
  protocol(noClassTeacherToken, {
    action: "pickup",
    schoolKey: "staging-school",
    operationId: "batch10-bad",
    bookingId: batch10Booking.booking.id,
    deviceIds: [...tenIds.slice(0, 9), "IPAD-MISSING-999"],
  }),
  (e) => e?.code === "conflict" && e.message.includes("IPAD-MISSING-999"),
);
const batch10Picked = await protocol(noClassTeacherToken, {
  action: "pickup",
  schoolKey: "staging-school",
  operationId: "batch10-pickup-1",
  bookingId: batch10Booking.booking.id,
  deviceIds: tenIds,
});
assert.equal(batch10Picked.booking.status, "collected");
assert.equal(batch10Picked.booking.items.length, 10);
const batch10Retry = await protocol(noClassTeacherToken, {
  action: "pickup",
  schoolKey: "staging-school",
  operationId: "batch10-pickup-1",
  bookingId: batch10Booking.booking.id,
  deviceIds: tenIds,
});
assert.equal(batch10Retry.replayed, true);
assert.equal(batch10Retry.booking.items.length, 10);

console.log("PASS: no-class booking, P5+P6 multi-class booking, 48 iPad batch + idempotent retry, 10-device batch pickup, and slot-less pickup/return all succeeded.");
