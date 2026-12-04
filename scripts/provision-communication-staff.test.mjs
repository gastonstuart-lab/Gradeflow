import test from 'node:test';
import assert from 'node:assert/strict';
import {buildProvisioningPlan, normalizeStaffRecord, loadAdminSdk} from './provision-communication-staff.mjs';

const teacher = {uid: 'synthetic-teacher', schoolKey: 'synthetic-school', role: 'teacher', displayName: 'Synthetic Teacher'};

test('apply resolves Admin SDK package exports from the Functions dependency tree', () => {
  const {adminApp, adminFs} = loadAdminSdk();
  assert.equal(typeof adminApp.initializeApp, 'function');
  assert.equal(typeof adminFs.getFirestore, 'function');
});

test('provisions the same trusted message identity in access and directory', () => {
  const entry = normalizeStaffRecord(teacher);
  assert.equal(entry.accessDoc.displayName, 'Synthetic Teacher');
  assert.equal(entry.accessDoc.displayName, entry.directoryDoc.displayName);
  assert.deepEqual(entry.accessDoc.canPublishAudiences, []);
});

test('only explicitly approved audience memberships permit publishing', () => {
  const entry = normalizeStaffRecord({...teacher, audienceIds: ['school_all', 'attendance-office'], canPublishAudiences: ['school_all']});
  assert.deepEqual(entry.accessDoc.canPublishAudiences, ['school_all']);
  assert.ok(entry.accessDoc.audienceIds.includes('attendance-office'));
  assert.throws(() => normalizeStaffRecord({...teacher, canPublishAudiences: ['other-school']}), /within audienceIds/);
});

test('rejects missing trusted identity and ambiguous activation or permission values', () => {
  for (const displayName of ['', ' ', undefined]) {
    assert.throws(() => normalizeStaffRecord({...teacher, displayName}), /displayName/);
  }
  assert.throws(() => normalizeStaffRecord({...teacher, active: 'false'}), /boolean/);
  assert.throws(() => normalizeStaffRecord({...teacher, audienceIds: 'school_all'}), /array/);
  assert.throws(() => normalizeStaffRecord({...teacher, canPublishAudiences: 'school_all'}), /array/);
});

test('revocation remains explicit and removes previous publishing grants', () => {
  const entry = normalizeStaffRecord({...teacher, active: false});
  assert.equal(entry.accessDoc.active, false);
  assert.equal(entry.directoryDoc.active, false);
  assert.deepEqual(entry.accessDoc.canPublishAudiences, []);
});

test('rejects duplicate principals and cross-path identifiers before writes', () => {
  assert.throws(() => buildProvisioningPlan([teacher, teacher]), /Duplicate uid/);
  assert.throws(() => normalizeStaffRecord({...teacher, schoolKey: '../other'}), /Invalid schoolKey/);
});
