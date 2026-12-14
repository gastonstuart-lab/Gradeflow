import assert from 'node:assert/strict';
import test from 'node:test';
import {
  equipmentSlotKey, remainingEquipment, reserveEquipmentInSlot, cancelEquipmentInSlot,
} from '../lib/equipment_reservations.js';
import {
  EQUIPMENT_LIVE_PROJECT, equipmentLivePermitted,
} from '../lib/equipment_pilot_transactions.js';

const one = {schoolId: 'demo', id: 'teacher-a'};
const two = {schoolId: 'demo', id: 'teacher-b'};
const slot = {schoolId: 'demo', date: '2026-12-09', period: 3};
const state = (capacity = {ipad: 48, laptop: 15}) => ({slot, capacity, bookings: {}});
const request = (id, ipad, laptop, classId = 'sample-10a') =>
  ({id, classId, quantities: {ipad, laptop}});
const rejectsWith = (code) => (e) => e.code === code;

test('school date and period make a capacity key, not class identity', () => {
  assert.equal(equipmentSlotKey(slot), 'demo/2026-12-09-p3');
  assert.notEqual(equipmentSlotKey(slot), equipmentSlotKey({...slot, period: 4}));
  for (const date of ['2026-02-29', '2026-12-32', '2026-2-01']) {
    assert.throws(() => equipmentSlotKey({...slot, date}), rejectsWith('invalid'));
  }
  assert.throws(() => equipmentSlotKey({...slot, period: 9}), rejectsWith('invalid'));
});

test('another teacher cannot take capacity already confirmed in the same period', () => {
  const first = reserveEquipmentInSlot(state(), one, request('a', 40, 13));
  assert.deepEqual(remainingEquipment(first.state), {ipad: 8, laptop: 2});
  assert.throws(() => reserveEquipmentInSlot(
    first.state, two, request('b', 9, 0, 'sample-11b')), rejectsWith('capacity'));
});

test('mixed booking succeeds as a unit, or neither quantity is booked', () => {
  const before = state({ipad: 8, laptop: 2});
  assert.throws(() => reserveEquipmentInSlot(before, one, request('a', 8, 3)),
    rejectsWith('capacity'));
  assert.deepEqual(before.bookings, {});
  const after = reserveEquipmentInSlot(before, one, request('a', 8, 2)).state;
  assert.deepEqual(remainingEquipment(after), {ipad: 0, laptop: 0});
});

test('same operation is replay-safe and conflicting key reuse is rejected', () => {
  const payload = request('a', 8, 2);
  const first = reserveEquipmentInSlot(state(), one, payload);
  const retry = reserveEquipmentInSlot(first.state, one, payload);
  assert.equal(retry.state, first.state);
  assert.equal(retry.booking, first.booking);
  assert.throws(() => reserveEquipmentInSlot(first.state, one, request('a', 9, 2)),
    rejectsWith('conflict'));
  assert.throws(() => reserveEquipmentInSlot(first.state, two, payload),
    rejectsWith('conflict'));
});

test('only the owner can cancel, capacity returns once, and retry cannot reopen', () => {
  const payload = request('a', 8, 2);
  const first = reserveEquipmentInSlot(state(), one, payload);
  assert.throws(() => cancelEquipmentInSlot(first.state, two, 'a'), rejectsWith('denied'));
  const cancelled = cancelEquipmentInSlot(first.state, one, 'a');
  assert.deepEqual(remainingEquipment(cancelled), {ipad: 48, laptop: 15});
  assert.equal(cancelEquipmentInSlot(cancelled, one, 'a'), cancelled);
  assert.equal(reserveEquipmentInSlot(cancelled, one, payload).booking.status, 'cancelled');
});

test('input validation rejects another school, non-integers, and empty reservations', () => {
  assert.throws(() => reserveEquipmentInSlot(state(), {...one, schoolId: 'other'},
    request('a', 1, 0)), rejectsWith('denied'));
  for (const payload of [request('a', -1, 0), request('a', 1.5, 0),
    request('a', 0, 0), request('__proto__', 1, 0)]) {
    assert.throws(() => reserveEquipmentInSlot(state(), one, payload), rejectsWith('invalid'));
  }
});
test('configurable categories retain independent capacity and legacy bookings', () => {
  const initial=state({ipad:2,laptop:1,pencil_set:3});
  const first=reserveEquipmentInSlot(initial,one,request('legacy',1,0)).state;
  assert.deepEqual(remainingEquipment(first),{ipad:1,laptop:1,pencil_set:3});
  const payload={id:'supplies',classId:'sample-11b',quantities:{pencil_set:3,laptop:1}};
  const booked=reserveEquipmentInSlot(first,two,payload).state;
  assert.deepEqual(remainingEquipment(booked),{ipad:1,laptop:0,pencil_set:0});
  assert.throws(()=>reserveEquipmentInSlot(booked,one,{id:'bad',classId:'sample',quantities:{unknown:1}}),rejectsWith('capacity'));
  assert.deepEqual(remainingEquipment(cancelEquipmentInSlot(booked,two,'supplies')),{ipad:1,laptop:1,pencil_set:3});
});

test('equipmentLivePermitted fails closed outside production project or when flag/emulator mismatch', () => {
  const validEnv = {
    GCLOUD_PROJECT: EQUIPMENT_LIVE_PROJECT,
    GOOGLE_CLOUD_PROJECT: EQUIPMENT_LIVE_PROJECT,
    GRADEFLOW_EQUIPMENT_LIVE_ENABLED: 'true',
  };
  assert.equal(equipmentLivePermitted(EQUIPMENT_LIVE_PROJECT, validEnv), true);
  assert.equal(equipmentLivePermitted('gradeflow-staging-20261204', validEnv), false);
  assert.equal(equipmentLivePermitted(EQUIPMENT_LIVE_PROJECT, {...validEnv, GRADEFLOW_EQUIPMENT_LIVE_ENABLED: 'false'}), false);
  assert.equal(equipmentLivePermitted(EQUIPMENT_LIVE_PROJECT, {...validEnv, GCLOUD_PROJECT: 'gradeflow-staging-20261204'}), false);
  assert.equal(equipmentLivePermitted(EQUIPMENT_LIVE_PROJECT, {...validEnv, FIRESTORE_EMULATOR_HOST: '127.0.0.1:8080'}), false);
  assert.equal(equipmentLivePermitted(EQUIPMENT_LIVE_PROJECT, {...validEnv, FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099'}), false);
  assert.equal(equipmentLivePermitted(EQUIPMENT_LIVE_PROJECT, {...validEnv, FUNCTIONS_EMULATOR: 'true'}), false);
});
