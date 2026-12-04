import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
const source = readFileSync('.github/workflows/publish-stage2a-grading-vault-20261204.yml', 'utf8');
const section = source.split('- name: Enforce manual main dispatch confirmation and pinned commit')[1].split('- uses: actions/checkout')[0];
const guard = section.split('run: |')[1].split('\n').map(l => l.replace(/^          /, '')).join('\n');
const sha = 'a'.repeat(40);
const valid = {GITHUB_EVENT_NAME:'workflow_dispatch', GITHUB_REF:'refs/heads/main', CONFIRMATION:'ACTIVATE_STAGE_2A', DATABASE_BACKUP_VERIFIED:'true', BACKEND_READY_VERIFIED:'true', EXPECTED_COMMIT:sha, GITHUB_SHA:sha};
for (const [name, overrides, accepted] of [
  ['accepts the approved exact main SHA', {}, true],
  ['rejects pull request publication', {GITHUB_EVENT_NAME:'pull_request'}, false],
  ['rejects branch publication', {GITHUB_REF:'refs/heads/release'}, false],
  ['rejects unconfirmed publication', {CONFIRMATION:'REPLACE'}, false],
  ['requires backup verification', {DATABASE_BACKUP_VERIFIED:'false'}, false],
  ['requires backend verification', {BACKEND_READY_VERIFIED:'false'}, false],
  ['rejects omitted SHA', {EXPECTED_COMMIT:''}, false],
  ['rejects moved SHA', {GITHUB_SHA:'b'.repeat(40)}, false],
]) test(name, () => {
  const r = spawnSync('bash', ['-c', guard], {env:{...process.env,...valid,...overrides}, encoding:'utf8'});
  assert.ifError(r.error);
  assert.equal(r.status === 0, accepted, r.stderr);
});
test('Hosting publication is gated and carries only Stage 2A flags', () => {
  assert.match(source, /environment: production/);
  assert.match(source, /needs: \[verify-candidate-package, verify-stage2a-rules\]/);
  assert.match(source, /--dart-define=GRADEFLOW_CLOUD_GRADING_PERIODS=true/);
  assert.match(source, /--dart-define=GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=false/);
  assert.match(source, /firebase deploy --only hosting --project gradeflow-20260113/);
  assert.doesNotMatch(source, /firebase deploy --only (functions|firestore|storage)/);
});
