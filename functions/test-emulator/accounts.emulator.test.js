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

// ── sign-up, the way the app does it ────────────────────────────────────────
const AUTH_API = `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1`;
const FN = `http://127.0.0.1:5001/${PROJECT}/us-central1`;
const post = async (url, body, token) => {
  const r = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: JSON.stringify(body),
  });
  return r.json();
};
const callFn = (name, data, token) => post(`${FN}/${name}`, { data }, token);
const claimsOf = (idToken) => JSON.parse(Buffer.from(idToken.split('.')[1], 'base64url'));
async function freshToken(refreshToken) {
  const r = await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/securetoken.googleapis.com/v1/token?key=fake`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: `grant_type=refresh_token&refresh_token=${refreshToken}`,
  });
  return (await r.json()).id_token;
}

test('sign-up: unverified → email link → pending, with fresh claims', async () => {
  const email = 'new.person@example.com';
  const user = await post(`${AUTH_API}/accounts:signUp?key=fake`, { email, password: 'newpass12', returnSecureToken: true });

  const form = {
    name: 'New Person', country: 'Romania', countryCode: 'RO', cityId: null, language: 'English',
    consent: true, policyVersion: require('../accounts/signup').SIGNUP.policyVersion,
  };
  assert.deepEqual((await callFn('completeSignUp', form, user.idToken)).result,
    { status: 'unverified', created: true });
  assert.equal((await callFn('completeSignUp', { ...form, name: 'Someone Else' }, user.idToken)).result.created,
    false, 'a second call changes nothing');
  assert.equal((await callFn('requestTranslation', { documentId: 'x', lang: 'ro' }, user.idToken)).error.status,
    'PERMISSION_DENIED', 'not a member yet');

  await post(`${AUTH_API}/accounts:sendOobCode?key=fake`, { requestType: 'VERIFY_EMAIL', idToken: user.idToken });
  assert.deepEqual((await callFn('syncMyAccount', {}, user.idToken)).result, { status: 'unverified' },
    'link not clicked yet');

  // "click" the link in the email
  const codes = (await (await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/oobCodes`)).json()).oobCodes;
  const link = codes.filter((c) => c.email === email && c.requestType === 'VERIFY_EMAIL').pop().oobLink;
  assert.equal((await fetch(link)).status, 200);

  assert.deepEqual((await callFn('syncMyAccount', {}, user.idToken)).result, { status: 'pending' });
  const claims = claimsOf(await freshToken(user.refreshToken));
  assert.equal(claims.status, 'pending');
  assert.equal(claims.email_verified, true);
  const acc = (await db.doc(`accounts/${user.localId}`).get()).data();
  assert.equal(acc.status, 'pending');
  assert.ok(acc.consentAt && acc.verifiedAt);
  assert.equal((await db.doc(`users/${user.localId}`).get()).exists, false, 'public only once approved');
});
