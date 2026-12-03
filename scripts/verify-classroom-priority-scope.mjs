// Read-only release reconciliation. Never initializes Firebase or deploys.
import {execFileSync} from 'node:child_process';
import assert from 'node:assert/strict';
const live = '9cf91518a5523f6f445d87a4d0397d8c8b7da62a';
const main = '5ebcaa9521980516197a5639a6e5078b1d37786f';
const reviewed = 'a5f927fdb26558955d8512805101488d3dd2849a';
const git = (...args) => execFileSync('git', args, {encoding: 'utf8'}).trim();
const safe = [
  'lib/components/home/approved_teacher_home.dart',
  'lib/components/home/home_teaching_class_context.dart',
  'lib/components/home/teacher_home_integration_panel.dart',
  'lib/os/surfaces/home_surface.dart',
  'lib/os/surfaces/planner_surface.dart',
  'lib/services/home_weekly_timetable_service.dart',
  'lib/theme.dart',
];
const changed = git('diff', '--name-only', live, '--', 'lib').split('\n').filter(Boolean);
assert.deepEqual(changed.sort(), [...safe].sort());
for (const path of safe) {
  assert.equal(git('hash-object', path), git('rev-parse', `${reviewed}:${path}`), path);
}
assert.equal(git('diff', '--name-only', live, '--',
  'assets', 'web', 'teacher-tools-preview', 'pubspec.yaml', 'pubspec.lock',
  'firebase.live.json'), '', 'Live assets, dependencies and Hosting config must match');
assert.equal(git('diff', '--name-only', main, '--',
  '.github', '.firebaserc', 'firebase.json', 'firestore.rules',
  'firestore.indexes.json', 'functions'), '', 'Main containment and release controls must match');
for (const path of git('ls-tree', '-r', '--name-only', main, '--', 'scripts').split('\n').filter(Boolean)) {
  assert.equal(git('diff', '--name-only', main, '--', path), '', path);
}
console.log('PASS: seven reviewed application blobs; all other application code matches live.');
console.log('PASS: academic writers, participation boundary, assets, dependencies and Studio match live.');
console.log('PASS: main communication containment, Functions and release controls retained exactly.');
