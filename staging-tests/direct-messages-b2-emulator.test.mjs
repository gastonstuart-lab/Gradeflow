// Local Firebase Auth + Firestore Emulator Verification for Communication Centre Slice B2
// Run via:
//   firebase emulators:exec --only 'firestore,auth' --project demo-gradeflow-v2-staging --config test/emulator/communication_b2/firebase.json "node staging-tests/direct-messages-b2-emulator.test.mjs"

import assert from 'node:assert/strict';
import {createWithServerTime} from './server-timestamp-write.mjs';

const PROJECT_ID = 'demo-gradeflow-v2-staging';
const AUTH_HOST = 'http://127.0.0.1:9099';
const FS_HOST = 'http://127.0.0.1:8180';
const FS_BASE = `${FS_HOST}/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const OWNER_HEADERS = { Authorization: 'Bearer owner', 'Content-Type': 'application/json' };

async function createAuthUser(email, password) {
  const res = await fetch(`${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-api-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const data = await res.json();
  if (!res.ok) throw new Error(`Auth signUp failed for ${email}: ${JSON.stringify(data)}`);
  return { uid: data.localId, token: data.idToken, email };
}

async function adminSetDoc(docPath, fields) {
  const res = await fetch(`${FS_BASE}/${docPath}`, {
    method: 'PATCH',
    headers: OWNER_HEADERS,
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) throw new Error(`adminSetDoc ${docPath} failed: ${await res.text()}`);
}

async function userGet(docPath, token) {
  return fetch(`${FS_BASE}/${docPath}`, {
    headers: { Authorization: `Bearer ${token}` },
  });
}

async function userCreate(collectionPath, docId, fields, token) {
  if (fields.createdAt?.timestampValue) {
    return createWithServerTime(FS_BASE, `${collectionPath}/${docId}`, fields, token);
  }
  return fetch(`${FS_BASE}/${collectionPath}?documentId=${encodeURIComponent(docId)}`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ fields }),
  });
}

async function userPatch(docPath, fields, token, updateMask = null) {
  const qs = updateMask
    ? '?' + updateMask.map((f) => `updateMask.fieldPaths=${encodeURIComponent(f)}`).join('&')
    : '';
  return fetch(`${FS_BASE}/${docPath}${qs}`, {
    method: 'PATCH',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ fields }),
  });
}

async function userDelete(docPath, token) {
  return fetch(`${FS_BASE}/${docPath}`, {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${token}` },
  });
}

const s = (v) => ({ stringValue: v });
const b = (v) => ({ booleanValue: v });
const arr = (vals) => ({ arrayValue: { values: vals.map(s) } });
const ts = (iso) => ({ timestampValue: iso });

let passed = 0;
async function check(name, fn) {
  await fn();
  passed++;
  console.log(`PASS [${passed}] ${name}`);
}

// Create synthetic accounts
const claire = await createAuthUser('claire.b2@school-a.test', 'TestPass123!');
const mei = await createAuthUser('mei.b2@school-a.test', 'TestPass123!');
const sam = await createAuthUser('sam.b2@school-a.test', 'TestPass123!'); // 3rd teacher in School A
const leo = await createAuthUser('leo.unassigned@school-a.test', 'TestPass123!'); // unprovisioned
const kai = await createAuthUser('kai.b2@school-b.test', 'TestPass123!'); // wrong school

// Provision server-side grants + staff directory (never client-writable)
await adminSetDoc(`communicationAccess/${claire.uid}`, {
  active: b(true), schoolKey: s('school-a'), displayName: s('Claire Lin'), role: s('teacher'),
  audienceIds: arr(['all-staff']), canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${mei.uid}`, {
  active: b(true), schoolKey: s('school-a'), displayName: s('Mei Chen'), role: s('teacher'),
  audienceIds: arr(['all-staff']), canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${sam.uid}`, {
  active: b(true), schoolKey: s('school-a'), displayName: s('Sam Wu'), role: s('teacher'),
  audienceIds: arr(['all-staff']), canPublishAudiences: arr([]),
});
await adminSetDoc(`communicationAccess/${kai.uid}`, {
  active: b(true), schoolKey: s('school-b'), displayName: s('Kai Sato'), role: s('teacher'),
  audienceIds: arr(['all-staff']), canPublishAudiences: arr([]),
});

await adminSetDoc(`schools/school-a/staffDirectory/${claire.uid}`, {
  active: b(true), schoolKey: s('school-a'), displayName: s('Claire Lin'), roleLabel: s('Teacher'), department: s('Science'),
});
await adminSetDoc(`schools/school-a/staffDirectory/${mei.uid}`, {
  active: b(true), schoolKey: s('school-a'), displayName: s('Mei Chen'), roleLabel: s('Teacher'), department: s('Science'),
});
await adminSetDoc(`schools/school-a/staffDirectory/${sam.uid}`, {
  active: b(true), schoolKey: s('school-a'), displayName: s('Sam Wu'), roleLabel: s('Teacher'), department: s('Math'),
});

const participants = [claire.uid, mei.uid].sort();
const threadId = `dm__${participants[0]}__${participants[1]}`;
const nowIso = new Date().toISOString();

await check('1. Provisioned teacher (Claire) reads School A staff directory; unassigned (Leo) and wrong-school (Kai) are DENIED', async () => {
  const ok = await userGet(`schools/school-a/staffDirectory/${mei.uid}`, claire.token);
  assert.equal(ok.status, 200);
  const leoRes = await userGet(`schools/school-a/staffDirectory/${mei.uid}`, leo.token);
  assert.equal(leoRes.status, 403);
  const kaiRes = await userGet(`schools/school-a/staffDirectory/${mei.uid}`, kai.token);
  assert.equal(kaiRes.status, 403);
});

await check('2. Claire creates deterministic 1:1 thread with Mei and sends message 1 (with clientMessageId)', async () => {
  const tRes = await userCreate(`schools/school-a/directThreads`, threadId, {
    schoolKey: s('school-a'),
    participantUids: arr(participants),
    lastMessagePreview: s(''),
    lastMessageAt: ts(nowIso),
    lastSenderUid: s(''),
    createdAt: ts(nowIso),
    updatedAt: ts(nowIso),
  }, claire.token);
  assert.equal(tRes.status, 200, await tRes.clone().text());

  const m1 = await userCreate(`schools/school-a/directThreads/${threadId}/messages`, 'client_msg_001', {
    senderUid: s(claire.uid),
    senderName: s('Claire Lin'),
    body: s('Hi Mei, can we swap Lab 3 period tomorrow?'),
    clientMessageId: s('client_msg_001'),
    createdAt: ts(nowIso),
  }, claire.token);
  assert.equal(m1.status, 200, await m1.clone().text());

  const uRes = await userPatch(`schools/school-a/directThreads/${threadId}`, {
    lastMessagePreview: s('Hi Mei, can we swap Lab 3 period tomorrow?'),
    lastMessageAt: ts(nowIso),
    lastSenderUid: s(claire.uid),
    updatedAt: ts(nowIso),
  }, claire.token, ['lastMessagePreview', 'lastMessageAt', 'lastSenderUid', 'updatedAt']);
  assert.equal(uRes.status, 200);
});

await check('3. Mei reads thread & message 1 (persistence verified), marks read, and replies with message 2', async () => {
  const readThread = await userGet(`schools/school-a/directThreads/${threadId}`, mei.token);
  assert.equal(readThread.status, 200);
  const readMsg1 = await userGet(`schools/school-a/directThreads/${threadId}/messages/client_msg_001`, mei.token);
  assert.equal(readMsg1.status, 200);
  const msg1Json = await readMsg1.json();
  assert.equal(msg1Json.fields.body.stringValue, 'Hi Mei, can we swap Lab 3 period tomorrow?');

  const markRead = await userPatch(`schools/school-a/directThreads/${threadId}/readStates/${mei.uid}`, {
    uid: s(mei.uid),
    lastReadAt: ts(new Date().toISOString()),
    lastReadMessageId: s('client_msg_001'),
    updatedAt: ts(new Date().toISOString()),
  }, mei.token);
  assert.equal(markRead.status, 200);

  const m2 = await userCreate(`schools/school-a/directThreads/${threadId}/messages`, 'client_msg_002', {
    senderUid: s(mei.uid),
    senderName: s('Mei Chen'),
    body: s('Yes, Period 4 works great!'),
    clientMessageId: s('client_msg_002'),
    createdAt: ts(new Date().toISOString()),
  }, mei.token);
  assert.equal(m2.status, 200);
});

await check('4. Duplicate prevention & immutability: re-creating client_msg_001, editing, or deleting is DENIED', async () => {
  const dup = await userCreate(`schools/school-a/directThreads/${threadId}/messages`, 'client_msg_001', {
    senderUid: s(claire.uid),
    senderName: s('Claire Lin'),
    body: s('Duplicate retry attempt'),
    clientMessageId: s('client_msg_001'),
    createdAt: ts(new Date().toISOString()),
  }, claire.token);
  assert.ok(dup.status === 403 || dup.status === 409, `Expected 403/409, got ${dup.status}`);

  const edit = await userPatch(`schools/school-a/directThreads/${threadId}/messages/client_msg_001`, {
    body: s('Tampered text'),
  }, claire.token, ['body']);
  assert.equal(edit.status, 403);

  const del = await userDelete(`schools/school-a/directThreads/${threadId}/messages/client_msg_001`, claire.token);
  assert.equal(del.status, 403);
});

await check('5. Same-school 3rd teacher (Sam) is DENIED from reading or posting in Claire<->Mei 1:1 thread', async () => {
  assert.equal((await userGet(`schools/school-a/directThreads/${threadId}`, sam.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/directThreads/${threadId}/messages/client_msg_001`, sam.token)).status, 403);
  assert.equal((await userCreate(`schools/school-a/directThreads/${threadId}/messages`, 'sam_intrude', {
    senderUid: s(sam.uid), senderName: s('Sam Wu'), body: s('Hello?'), clientMessageId: s('sam_intrude'), createdAt: ts(nowIso),
  }, sam.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/directThreads/${threadId}/readStates/${mei.uid}`, sam.token)).status, 403);
});

await check('6. Unassigned (Leo) and wrong-school (Kai) are DENIED from reading/creating threads in School A', async () => {
  assert.equal((await userGet(`schools/school-a/directThreads/${threadId}`, leo.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/directThreads/${threadId}`, kai.token)).status, 403);
  const crossThread = await userCreate(`schools/school-a/directThreads`, `dm__${claire.uid}__${kai.uid}`, {
    schoolKey: s('school-a'),
    participantUids: arr([claire.uid, kai.uid].sort()),
    createdAt: ts(nowIso), updatedAt: ts(nowIso), lastMessageAt: ts(nowIso),
    lastMessagePreview: s(''), lastSenderUid: s(''),
  }, claire.token);
  assert.equal(crossThread.status, 403);
});

await check('7. Spoofing & unprovisioned recipient creation are DENIED', async () => {
  const spoofMsg = await userCreate(`schools/school-a/directThreads/${threadId}/messages`, 'spoof_001', {
    senderUid: s(mei.uid), senderName: s('Mei Chen'), body: s('Spoofed'), clientMessageId: s('spoof_001'), createdAt: ts(nowIso),
  }, claire.token);
  assert.equal(spoofMsg.status, 403);

  const unprovThread = await userCreate(`schools/school-a/directThreads`, `dm__${claire.uid}__${leo.uid}`, {
    schoolKey: s('school-a'),
    participantUids: arr([claire.uid, leo.uid].sort()),
    createdAt: ts(nowIso), updatedAt: ts(nowIso), lastMessageAt: ts(nowIso),
    lastMessagePreview: s(''), lastSenderUid: s(''),
  }, claire.token);
  assert.equal(unprovThread.status, 403);

  const mutateParticipants = await userPatch(`schools/school-a/directThreads/${threadId}`, {
    participantUids: arr([claire.uid, sam.uid].sort()),
  }, claire.token, ['participantUids']);
  assert.equal(mutateParticipants.status, 403);
});

await check('8. MID-CONVERSATION REVOCATION: revoking Mei school membership immediately blocks backend read, send, and readState updates', async () => {
  // Admin revokes Mei's active school membership mid-conversation
  await adminSetDoc(`communicationAccess/${mei.uid}`, {
    active: b(false), schoolKey: s('school-a'), displayName: s('Mei Chen'), role: s('teacher'),
    audienceIds: arr(['all-staff']), canPublishAudiences: arr([]),
  });

  // Backend Firestore rules MUST block all further reads, sends, and readState writes for Mei!
  assert.equal((await userGet(`schools/school-a/directThreads/${threadId}`, mei.token)).status, 403);
  assert.equal((await userGet(`schools/school-a/directThreads/${threadId}/messages/client_msg_001`, mei.token)).status, 403);
  assert.equal((await userCreate(`schools/school-a/directThreads/${threadId}/messages`, 'client_msg_after_revoke', {
    senderUid: s(mei.uid),
    senderName: s('Mei Chen'),
    body: s('Should be blocked after revocation'),
    clientMessageId: s('client_msg_after_revoke'),
    createdAt: ts(new Date().toISOString()),
  }, mei.token)).status, 403);
  assert.equal((await userPatch(`schools/school-a/directThreads/${threadId}/readStates/${mei.uid}`, {
    uid: s(mei.uid),
    lastReadAt: ts(new Date().toISOString()),
  }, mei.token)).status, 403);

  // Claire (still active) can still read her own conversation history.
  assert.equal((await userGet(`schools/school-a/directThreads/${threadId}/messages/client_msg_001`, claire.token)).status, 200);
});

await check('9. Legacy communicationChannels remain strictly DENIED', async () => {
  assert.equal((await userGet(`schools/school-a/communicationChannels/all-staff`, claire.token)).status, 403);
});

console.log(`\nALL ${passed}/${passed} SLICE B2 EMULATOR SECURITY & PERSISTENCE CHECKS PASSED!`);
