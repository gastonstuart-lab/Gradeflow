import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
const source = readFileSync('.github/workflows/publish-stage2a-grading-vault-20261204.yml', 'utf8');
const section = source.split('- name: Enforce manual main dispatch confirmation and pinned commit')[1].split('- uses: actions/checkout')[0];
const guard = section.split('run: |')[1].split('\n').map(l => l.replace(/^          /, '')).join('\n');
const sha = 'a'.repeat(40);
const valid = {GITHUB_EVENT_NAME:'workflow_dispatch', GITHUB_REF:'refs/heads/main', CONFIRMATION:'ACTIVATE_STAGE_2A', DATABASE_BACKUP_VERIFIED:'true', BACKEND_READY_VERIFIED:'true', PARTICIPATION_ENABLED:'false', GRADING_ACCEPTANCE_VERIFIED:'false', EXPECTED_COMMIT:sha, GITHUB_SHA:sha};
for (const [name, overrides, accepted] of [
  ['accepts the approved exact main SHA', {}, true],
  ['rejects pull request publication', {GITHUB_EVENT_NAME:'pull_request'}, false],
  ['rejects branch publication', {GITHUB_REF:'refs/heads/release'}, false],
  ['rejects unconfirmed publication', {CONFIRMATION:'REPLACE'}, false],
  ['requires backup verification', {DATABASE_BACKUP_VERIFIED:'false'}, false],
  ['requires backend verification', {BACKEND_READY_VERIFIED:'false'}, false],
  ['rejects omitted SHA', {EXPECTED_COMMIT:''}, false],
  ['accepts separately confirmed Stage 2B after live grading verification', {PARTICIPATION_ENABLED:'true', GRADING_ACCEPTANCE_VERIFIED:'true', CONFIRMATION:'ACTIVATE_STAGE_2B'}, true],
  ['rejects Stage 2B without live grading verification', {PARTICIPATION_ENABLED:'true', CONFIRMATION:'ACTIVATE_STAGE_2B'}, false],
  ['rejects Stage 2B under Stage 2A confirmation', {PARTICIPATION_ENABLED:'true', GRADING_ACCEPTANCE_VERIFIED:'true'}, false],
  ['rejects ambiguous participation flag', {PARTICIPATION_ENABLED:'yes'}, false],
  ['rejects moved SHA', {GITHUB_SHA:'b'.repeat(40)}, false],
]) test(name, () => {
  const r = spawnSync('bash', ['-c', guard], {env:{...process.env,...valid,...overrides}, encoding:'utf8'});
  assert.ifError(r.error);
  assert.equal(r.status === 0, accepted, r.stderr);
});
test('Hosting publication is gated and binds participation to the approved input', () => {
  assert.match(source, /environment: production/);
  assert.match(source, /needs: \[verify-candidate-package, verify-stage2a-rules\]/);
  assert.match(source, /--dart-define=GRADEFLOW_CLOUD_GRADING_PERIODS=true/);
  assert.ok(source.includes('--dart-define=GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION="$PARTICIPATION_ENABLED"'));
  assert.ok(source.includes("'cloudClassroomParticipation': os.environ['PARTICIPATION_ENABLED'] == 'true'"));
  assert.match(source, /firebase deploy --only hosting --project gradeflow-20260113/);
  assert.doesNotMatch(source, /firebase deploy --only (functions|firestore|storage)/);
});

test('both live publication workflows preserve approved Classroom V2', () => {
  for (const file of ['publish-instructos-live-candidate-20261203.yml', 'publish-stage2a-grading-vault-20261204.yml']) {
    const workflow = readFileSync('.github/workflows/' + file, 'utf8');
    const build = workflow.split('\n').find(line => line.trim().startsWith('flutter build web'));
    assert.ok(build?.includes('--dart-define=GRADEFLOW_LIVE_CLASSROOM_V2=true'), file);
    assert.match(workflow, /test\/live_classroom_release_mode_test.dart/);
    assert.match(workflow, /assert m\['liveClassroomV2'\] is True/);
  }
});

test('publish-instructos-live-candidate cannot silently omit grading periods or participation flags', () => {
  const workflow = readFileSync('.github/workflows/publish-instructos-live-candidate-20261203.yml', 'utf8');
  const build = workflow.split('\n').find(line => line.trim().startsWith('flutter build web'));
  assert.ok(build?.includes('--dart-define=GRADEFLOW_LIVE_CLASSROOM_V2=true'), 'Missing GRADEFLOW_LIVE_CLASSROOM_V2=true');
  assert.ok(build?.includes('--dart-define=GRADEFLOW_CLOUD_GRADING_PERIODS=true'), 'Missing GRADEFLOW_CLOUD_GRADING_PERIODS=true');
  assert.ok(build?.includes('--dart-define=GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true'), 'Missing GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true');
  assert.match(workflow, /scripts\/stage2a-release-guards\.test\.mjs/);
  assert.match(workflow, /test\/live_stage2_release_flags_test\.dart/);
  assert.ok(workflow.includes("'features': {'cloudGradingPeriods': True, 'cloudClassroomParticipation': True}"));
  assert.ok(workflow.includes("assert m['features'] == {'cloudGradingPeriods': True, 'cloudClassroomParticipation': True}"));
});
