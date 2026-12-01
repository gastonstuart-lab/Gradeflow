// Compose the existing staging and grading-period rules for the local browser
// fixture. Keep both source rule sets and all deployable configs independent.
import { mkdtemp, readFile, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

async function matches(file) {
  const source = await readFile(file, 'utf8');
  const result = source.match(
    /rules_version = '2';\s*service cloud\.firestore\s*\{\s*match \/databases\/\{database\}\/documents\s*\{([\s\S]*)\}\s*\}\s*$/,
  );
  if (!result) throw new Error(`Unexpected Firestore rules structure in ${file}`);
  return result[1];
}

const staging = await matches('firestore.staging.rules');
const periods = await matches('test/emulator/firestore.rules');
const stagingConfig = JSON.parse(await readFile('firebase.staging.json', 'utf8'));
const directory = await mkdtemp(join(tmpdir(), 'gradeflow-classroom-emulator-'));
await writeFile(
  join(directory, 'firestore.rules'),
  `rules_version = '2';\nservice cloud.firestore {\n  match /databases/{database}/documents {${staging}${periods}\n  }\n}\n`,
);
const config = join(directory, 'firebase.json');
await writeFile(config, JSON.stringify({
  firestore: { rules: 'firestore.rules' },
  emulators: stagingConfig.emulators,
}));
console.log(config);
