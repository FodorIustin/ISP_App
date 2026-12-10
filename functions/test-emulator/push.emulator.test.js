// Push notifications end to end in the emulators: the real trigger (onAccountStatusChanged)
// and callables (registerPushToken, unregisterPushToken, approveAccount, deleteMyAccount).
// The Functions emulator has no FCM: functions/index.js records each message in
// _pushOutbox instead, and that is what is checked here. The real delivery to an iPhone
// is tested after deployment (switch-over checklist).
// Run with scripts/test-map-emulators.sh (it runs every test-emulator/*.test.js).
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const admin = require('firebase-admin');
const { Timestamp } = require('firebase-admin/firestore');
const { tokenId } = require('../accounts/push');

const PROJECT = process.env.GCLOUD_PROJECT || 'demo-ispapp';
const FS = process.env.FIRESTORE_EMULATOR_HOST;
if (!FS || !process.env.FIREBASE_AUTH_EMULATOR_HOST) throw new Error('run me with scripts/test-map-emulators.sh');

const app = admin.initializeApp({ projectId: PROJECT, storageBucket: `${PROJECT}.appspot.com`,
  databaseURL: `https://${PROJECT}.firebaseio.com` }, 'push-test');
const db = app.firestore();
const auth = app.auth();
const RUN = Date.now().toString(36);
const id = (n) => `${n}${RUN}`;

function token(uid, claims) {
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  return `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    iss: `https://securetoken.google.com/${PROJECT}`, aud: PROJECT, sub: uid, user_id: uid,
    iat: now, exp: now + 3600, auth_time: now, firebase: { sign_in_provider: 'password', identities: {} },
    email: `${uid}@example.com`, email_verified: true, ...claims,
  })}.`;
}
async function call(name, uid, data, claims) {
  const r = await fetch(`http://127.0.0.1:5001/${PROJECT}/us-central1/${name}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token(uid, claims)}` },
    body: JSON.stringify({ data }),
  });
  const body = await r.json();
  return { status: r.status, result: body.result, error: body.error && body.error.status };
}
const ADMIN = { status: 'approved', role: 'admin', reviewer: false };
const PENDING = { status: 'pending', role: 'teacher', reviewer: false };

async function person(key, status, role = 'teacher', name = key) {
  const uid = id(key);
  await auth.createUser({ uid, email: `${uid}@example.com`, emailVerified: status !== 'unverified', password: 'emulator1' });
  await db.doc(`accounts/${uid}`).set({ email: `${uid}@example.com`, status, role, reviewer: false,
    profile: { name, country: 'Moldova', countryCode: 'MD', cityId: null, language: 'English' },
    consentAt: Timestamp.now(), createdAt: Timestamp.now(), claimsVersion: 0 });
  if (status === 'approved') {
    await db.doc(`users/${uid}`).set({ uid, name, country: 'Moldova', countryCode: 'MD', status });
    await auth.setCustomUserClaims(uid, { status, role, reviewer: false });
  }
  return uid;
}

async function waitFor(what, fn, ms = 20000) {
  const end = Date.now() + ms;
  let last;
  while (Date.now() < end) {
    last = await fn();
    if (last) return last;
    await new Promise((r) => setTimeout(r, 200));
  }
  throw new Error(`timed out waiting for ${what} (last: ${JSON.stringify(last)})`);
}
const outboxFor = async (tok) => (await db.collection('_pushOutbox').get()).docs
  .map((d) => d.data()).filter((m) => m.tokens.includes(tok));
const device = async (tok) => (await db.doc(`pushTokens/${tokenId(tok)}`).get());

let admin1;
let admin2;
test.before(async () => {
  admin1 = await person('adm1', 'approved', 'admin', 'Test Admin');
  admin2 = await person('adm2', 'approved', 'admin', 'Second Admin');
  assert.equal((await call('registerPushToken', admin1, { token: `tok-${admin1}-phone`, platform: 'ios' }, ADMIN)).status, 200);
  assert.equal((await call('registerPushToken', admin2, { token: `tok-${admin2}-phone`, platform: 'android' }, ADMIN)).status, 200);
  // an admin's old phone whose app was deleted
  assert.equal((await call('registerPushToken', admin2, { token: `gone-${admin2}-old`, platform: 'ios' }, ADMIN)).status, 200);
});

test.after(async () => {
  await app.delete();
});

test('a confirmed email: every admin\'s phone gets "New request"; a dead phone is forgotten', async () => {
  const pia = await person('pia', 'unverified', 'teacher', 'Pia Push');
  const teacher = await person('tea', 'approved');
  await call('registerPushToken', teacher, { token: `tok-${teacher}`, platform: 'ios' }, { ...ADMIN, role: 'teacher' });

  await db.doc(`accounts/${pia}`).update({ status: 'pending' }); // what syncMyAccount does
  const [m] = await waitFor('the admins\' message', () => outboxFor(`tok-${admin1}-phone`).then((l) => l.length && l));
  assert.deepEqual(m.notification, { title: 'New request', body: 'Pia Push (Moldova) asked to join ISP.' });
  assert.deepEqual(m.data, { type: 'new_request', uid: pia });
  assert.ok(m.tokens.includes(`tok-${admin2}-phone`));
  assert.ok(!m.tokens.includes(`tok-${teacher}`), 'teachers are not told');
  await waitFor('the dead phone forgotten', async () => !(await device(`gone-${admin2}-old`)).exists);
  assert.ok((await device(`tok-${admin2}-phone`)).exists);
});

test('approved by an admin: the person\'s phone gets "You\'re approved"', async () => {
  const pia = await person('pia2', 'pending', 'teacher', 'Pia Two');
  // waiting for approval: the app registers the phone already
  assert.equal((await call('registerPushToken', pia, { token: `tok-${pia}`, platform: 'ios' }, PENDING)).status, 200);
  assert.equal((await call('approveAccount', admin1, { uid: pia }, ADMIN)).status, 200);
  const [m] = await waitFor('Pia\'s message', () => outboxFor(`tok-${pia}`).then((l) => l.length && l));
  assert.deepEqual(m.tokens, [`tok-${pia}`]);
  assert.deepEqual(m.notification, { title: 'You\'re approved', body: 'Welcome to ISP. Open the app to get started.' });
  assert.deepEqual(m.data, { type: 'approved' });
});

test('suspension and role changes send nothing', async () => {
  const sam = await person('sam', 'approved');
  await call('registerPushToken', sam, { token: `tok-${sam}`, platform: 'ios' }, { ...ADMIN, role: 'teacher' });
  assert.equal((await call('suspendAccount', admin1, { uid: sam }, ADMIN)).status, 200);
  assert.equal((await call('unsuspendAccount', admin1, { uid: sam }, ADMIN)).status, 200);
  assert.equal((await call('setAccountRole', admin1, { uid: sam, role: 'leader' }, ADMIN)).status, 200);
  await new Promise((r) => setTimeout(r, 2000)); // give the trigger time to (not) send
  assert.deepEqual(await outboxFor(`tok-${sam}`), []);
});

test('signing out: the phone stops receiving; deleting the account removes its phones', async () => {
  const una = await person('una', 'pending');
  await call('registerPushToken', una, { token: `tok-${una}-a`, platform: 'ios' }, PENDING);
  await call('registerPushToken', una, { token: `tok-${una}-b`, platform: 'android' }, PENDING);
  assert.equal((await call('unregisterPushToken', una, { token: `tok-${una}-a` }, PENDING)).status, 200);
  assert.equal((await device(`tok-${una}-a`)).exists, false);
  assert.equal((await device(`tok-${una}-b`)).exists, true);
  assert.equal((await call('deleteMyAccount', una, {}, PENDING)).status, 200);
  assert.equal((await device(`tok-${una}-b`)).exists, false);
  // someone without an account can't register a phone
  assert.equal((await call('registerPushToken', id('ghost'), { token: 'tok-ghost-1234' }, PENDING)).error,
    'FAILED_PRECONDITION');
});
