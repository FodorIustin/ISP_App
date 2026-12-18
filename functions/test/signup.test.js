// Accounts, Phase 2: completeSignUp and syncMyAccount (functions/accounts/signup.js),
// on fakes (test/fake_accounts.js).
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { SIGNUP, validateSignUp, completeSignUp, syncMyAccount } = require('../accounts/signup');
const { TS, deps: baseDeps, logOf, account } = require('./fake_accounts');

const places = {
  countries: { RO: ['buc', 'cluj'], MD: ['chis'] },
  names: { romania: 'RO', moldova: 'MD', 'republic of moldova': 'MD' },
};
const deps = (db, users) => ({ ...baseDeps(db, users), places });
const auth = (uid, email = `${uid}@example.com`) => ({ uid, token: { email, email_verified: false } });
const form = (over = {}) => ({
  name: '  Ana   Pop ', country: 'Romania', countryCode: 'ro', cityId: 'cluj', language: 'Romanian',
  consent: true, policyVersion: SIGNUP.policyVersion, ...over,
});

test('the app and the server agree on the privacy policy version', () => {
  const dart = fs.readFileSync(path.join(__dirname, '..', '..', 'lib', 'config', 'policy.dart'), 'utf8');
  const m = /const String policyVersion = '([^']+)';/.exec(dart);
  assert.ok(m, 'policyVersion not found in lib/config/policy.dart');
  assert.equal(m[1], SIGNUP.policyVersion);
});

test('sign-up form: clean values', () => {
  assert.deepEqual(validateSignUp(form(), places).profile, {
    name: 'Ana Pop', country: 'Romania', countryCode: 'RO', cityId: 'cluj', language: 'Romanian',
  });
  assert.equal(validateSignUp(form({ cityId: null }), places).profile.cityId, null, 'no city is fine');
});

test('sign-up form: what is refused', () => {
  const refused = {
    'no name': { name: '   ' },
    'name too long': { name: 'x'.repeat(81) },
    'unknown country': { countryCode: 'ZZ', country: 'Nowhere' },
    'name and code disagree': { country: 'Moldova' },
    'city of another country': { cityId: 'chis' },
    'made-up city': { cityId: 'atlantis' },
    'no language': { language: '' },
    'no consent': { consent: false },
    'consent not exactly true': { consent: 'yes' },
  };
  for (const [why, over] of Object.entries(refused)) {
    assert.throws(() => validateSignUp(form(over), places), (e) => e.code === 'invalid-argument', why);
  }
  assert.throws(() => validateSignUp(form({ policyVersion: 'old' }), places),
    (e) => e.code === 'failed-precondition', 'an old app must update first');
  assert.throws(() => validateSignUp(null, places), (e) => e.code === 'invalid-argument');
});

test('completeSignUp: creates the private account, unverified, consent time from the server', async () => {
  const d = deps();
  const out = await completeSignUp(auth('u1', 'Ana@Example.com'), form(), d);
  assert.deepEqual(out, { status: 'unverified', created: true });
  const acc = d.db.data['accounts/u1'];
  assert.equal(acc.email, 'ana@example.com');
  assert.equal(acc.status, 'unverified');
  assert.equal(acc.role, 'teacher');
  assert.equal(acc.reviewer, false);
  assert.deepEqual(acc.consentAt, TS, 'server time, not the app\'s');
  assert.equal(acc.policyVersion, SIGNUP.policyVersion);
  assert.equal(acc.profile.name, 'Ana Pop');
  assert.equal(acc.claimsVersion, 1);
  assert.deepEqual(d.auth.claims.u1, { status: 'unverified', role: 'teacher', reviewer: false });
  assert.ok(!('users/u1' in d.db.data), 'no public profile before approval');
});

test('completeSignUp: a second call changes nothing (no rewriting consent or status)', async () => {
  const d = deps({ 'accounts/u1': account({ status: 'approved', role: 'admin', consentAt: 'then' }) });
  const out = await completeSignUp(auth('u1'), form({ name: 'Someone Else' }), d);
  assert.deepEqual(out, { status: 'approved', created: false });
  assert.equal(d.db.data['accounts/u1'].profile.name, 'Ana Pop');
  assert.equal(d.db.data['accounts/u1'].consentAt, 'then');
  assert.deepEqual(d.auth.calls, []);
});

test('completeSignUp: not signed in, or no email', async () => {
  await assert.rejects(completeSignUp(null, form(), deps()), (e) => e.code === 'unauthenticated');
  await assert.rejects(completeSignUp({ uid: 'u1', token: {} }, form(), deps()),
    (e) => e.code === 'failed-precondition');
});

test('syncMyAccount: email not confirmed yet → still unverified', async () => {
  const d = deps({ 'accounts/u1': account({ status: 'unverified' }) },
    { u1: { email: 'ana@example.com', emailVerified: false } });
  assert.deepEqual(await syncMyAccount(auth('u1'), d), { status: 'unverified' });
  assert.equal(d.db.data['accounts/u1'].status, 'unverified');
});

test('syncMyAccount: the server checks the email itself, then the request is pending', async () => {
  const requests = [];
  const d = deps({ 'accounts/u1': account({ status: 'unverified' }) },
    { u1: { email: 'ana@example.com', emailVerified: true } });
  d.onNewRequest = async (uid, name) => requests.push([uid, name]);
  // the app's token still says "not verified": the server does not rely on it
  assert.deepEqual(await syncMyAccount(auth('u1'), d), { status: 'pending' });
  const acc = d.db.data['accounts/u1'];
  assert.equal(acc.status, 'pending');
  assert.deepEqual(acc.verifiedAt, TS);
  assert.deepEqual(d.auth.claims.u1, { status: 'pending', role: 'teacher', reviewer: false });
  assert.deepEqual(requests, [['u1', 'Ana Pop']], 'admins are told once');

  // again: nothing new, admins not told twice
  assert.deepEqual(await syncMyAccount(auth('u1'), d), { status: 'pending' });
  assert.equal(requests.length, 1);
});

test('syncMyAccount: an email on config/adminEmails → approved admin at once', async () => {
  const d = deps({
    'accounts/u1': account({ status: 'unverified' }),
    'config/adminEmails': { emails: ['ana@example.com'] },
  }, { u1: { email: 'ana@example.com', emailVerified: true } });
  assert.deepEqual(await syncMyAccount(auth('u1'), d), { status: 'approved' });
  assert.equal(d.db.data['accounts/u1'].role, 'admin');
  assert.equal(d.db.data['users/u1'].status, 'approved');
  assert.equal(logOf(d)[0].action, 'make_admin');
});

test('syncMyAccount: an admin from config/adminEmails is on the map at once', async () => {
  const recounted = [];
  const d = {
    ...deps({
      'accounts/u1': account({ status: 'unverified' }),
      'config/adminEmails': { emails: ['ana@example.com'] },
    }, { u1: { email: 'ana@example.com', emailVerified: true } }),
    placeOf: (u) => ({ countryCode: (u && u.countryCode) || null, cityId: null }),
    recountCountry: async (code) => { recounted.push(code); },
  };
  await syncMyAccount(auth('u1'), d);
  assert.deepEqual(recounted, ['RO'], 'their country, from the new public profile');

  // already an admin: nothing changes on the map
  await syncMyAccount(auth('u1'), d);
  assert.deepEqual(recounted, ['RO']);
});

test('syncMyAccount: a failed map recount does not undo the promotion', async () => {
  const d = {
    ...deps({
      'accounts/u1': account({ status: 'unverified' }),
      'config/adminEmails': { emails: ['ana@example.com'] },
    }, { u1: { email: 'ana@example.com', emailVerified: true } }),
    placeOf: () => ({ countryCode: 'RO', cityId: null }),
    recountCountry: async () => { throw new Error('boom'); },
  };
  assert.deepEqual(await syncMyAccount(auth('u1'), d), { status: 'approved' });
  assert.equal(d.db.data['accounts/u1'].role, 'admin');
});

test('syncMyAccount: an emergency admin who was suspended gets back in', async () => {
  const d = deps({
    'accounts/u1': account({ status: 'suspended', role: 'leader' }),
    'users/u1': { uid: 'u1', name: 'Ana Pop', status: 'suspended' },
    'config/adminEmails': { emails: ['ana@example.com'] },
  }, { u1: { email: 'ana@example.com', emailVerified: true } });
  assert.deepEqual(await syncMyAccount(auth('u1'), d), { status: 'approved' });
  assert.equal(d.db.data['accounts/u1'].role, 'admin');
});

test('syncMyAccount: others just get their status; no account → null', async () => {
  const d = deps({ 'accounts/u1': account({ status: 'suspended' }) },
    { u1: { email: 'ana@example.com', emailVerified: true }, u2: { email: 'b@example.com', emailVerified: true } });
  assert.deepEqual(await syncMyAccount(auth('u1'), d), { status: 'suspended' });
  assert.deepEqual(await syncMyAccount(auth('u2'), d), { status: null });
  await assert.rejects(syncMyAccount(null, d), (e) => e.code === 'unauthenticated');
  assert.deepEqual(d.auth.calls, []);
});
