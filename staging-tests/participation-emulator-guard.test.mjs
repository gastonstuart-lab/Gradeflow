import assert from 'node:assert/strict';
import test from 'node:test';
import { participationEmulatorConfig } from './participation-emulator-guard.mjs';

test('participation fixture permits only its demo project and loopback HTTP', () => {
  assert.equal(participationEmulatorConfig({}).project, 'demo-gradeflow-v2-staging');
  assert.equal(participationEmulatorConfig({ FIRESTORE_EMULATOR_HOST: '127.0.0.1:8180' }).firestore,
    'http://127.0.0.1:8180');
  assert.throws(() => participationEmulatorConfig({ GRADEFLOW_EMULATOR_PROJECT: 'gradeflow-20260113' }));
  for (const key of ['FIREBASE_AUTH_EMULATOR_HOST', 'AUTH_EMULATOR_HOST', 'FIRESTORE_EMULATOR_HOST', 'FUNCTIONS_EMULATOR_HOST']) {
    for (const value of ['https://127.0.0.1:8180', 'example.com:8180', '127.0.0.1:8180/path',
      'user:password@127.0.0.1:8180', '127.0.0.1:8180?redirect=live']) {
      assert.throws(() => participationEmulatorConfig({ [key]: value }), `${key}=${value}`);
    }
  }
});
