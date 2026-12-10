// Accounts, end to end in the Firebase Emulator Suite: writing config/adminEmails makes
// the listed people approved admins, with real custom claims in the Auth emulator.
// Run with scripts/test-map-emulators.sh (it runs every test-emulator/*.test.js),
// never directly. Project "demo-ispapp" exists only in the emulators.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const admin = require('firebase-admin');
const { FieldValue } = require('firebase-admin/firestore');

const PROJECT = process.env.GCLOUD_PROJECT || 'demo-ispapp';
const FS = process.env.FIRESTORE_EMULATOR_HOST;
if (!FS || !process.env.FIREBASE_AUTH_EMULATOR_HOST) {
  throw new Error('run me with scripts/test-map-emulators.sh');
}

const app = admin.apps.length ? admin.app() : admin.initializeApp({ projectId: PROJECT });
const db = app.firestore();
const auth = app.auth();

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

const signUp = (name, email, verified) => ({
  email,
  status: verified ? 'pending' : 'unverified',
  role: 'teacher',
  reviewer: false,
  profile: { name, country: 'Romania', countryCode: 'RO', cityId: null, language: 'English' },
  consentAt: FieldValue.serverTimestamp(),
  policyVersion: 'test',
  claimsVersion: 0,
});

test.before(async () => {
  await fetch(`http://${FS}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
  await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/accounts`,
    { method: 'DELETE' });
});

test('config/adminEmails: a confirmed person becomes an approved admin; others wait', async () => {
  const ana = await auth.createUser({ email: 'ana@example.com', emailVerified: true, password: 'emulator1' });
  const bob = await auth.createUser({ email: 'bob@example.com', emailVerified: false, password: 'emulator1' });
  await db.doc(`accounts/${ana.uid}`).set(signUp('Ana Pop', 'ana@example.com', true));
  await db.doc(`accounts/${bob.uid}`).set(signUp('Bob Ionescu', 'bob@example.com', false));

  await db.doc('config/adminEmails').set({ emails: ['ANA@example.com ', 'bob@example.com'] });

  // the trigger runs in the Functions emulator
  const claims = await waitFor('Ana\'s claims',
    async () => (await auth.getUser(ana.uid)).customClaims?.role === 'admin' && (await auth.getUser(ana.uid)).customClaims);
  assert.deepEqual(claims, { status: 'approved', role: 'admin', reviewer: false });

  const acc = (await db.doc(`accounts/${ana.uid}`).get()).data();
  assert.equal(acc.status, 'approved');
  assert.equal(acc.claimsVersion, 1);
  const pub = (await db.doc(`users/${ana.uid}`).get()).data();
  assert.equal(pub.name, 'Ana Pop');
  assert.equal(pub.status, 'approved');
  assert.ok(!('email' in pub));

  const log = (await db.collection('adminLog').get()).docs.map((d) => d.data());
  assert.equal(log.length, 1);
  assert.equal(log[0].action, 'make_admin');
  assert.equal(log[0].targetUid, ana.uid);
  assert.ok(log[0].at, 'server time');

  // Bob has not confirmed his email: nothing changes for him yet
  assert.equal((await db.doc(`accounts/${bob.uid}`).get()).data().status, 'unverified');
  assert.equal((await auth.getUser(bob.uid)).customClaims, undefined);
  assert.equal((await db.doc(`users/${bob.uid}`).get()).exists, false);
});
