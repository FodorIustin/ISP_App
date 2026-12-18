// Accounts, Phase 1: statuses and roles, sign-in claims, the admin log and the starter /
// emergency admins (config/adminEmails). On fakes (test/fake_accounts.js).
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const L = require('../accounts/logic');
const store = require('../accounts/store');
const { applyAdminEmails, isAdminEmail } = require('../accounts/admin_emails');
const { TS, deps, logOf, account } = require('./fake_accounts');

// ── the rules ───────────────────────────────────────────────────────────────

test('statuses move only along the agreed paths', () => {
  assert.ok(L.canTransition('unverified', 'pending'));
  assert.ok(L.canTransition('pending', 'approved'));
  assert.ok(L.canTransition('approved', 'suspended'));
  assert.ok(L.canTransition('suspended', 'approved'));
  // no skipping the email check, no going back, no unknown states
  assert.ok(!L.canTransition('unverified', 'approved'));
  assert.ok(!L.canTransition('pending', 'suspended'));
  assert.ok(!L.canTransition('approved', 'pending'));
  assert.ok(!L.canTransition('approved', 'declined'));
  assert.ok(!L.canTransition('nonsense', 'approved'));
});

test('claims: status, role, reviewer; odd values fall back safely', () => {
  assert.deepEqual(L.claimsFor(account({ status: 'approved', role: 'leader', reviewer: true })),
    { status: 'approved', role: 'leader', reviewer: true });
  assert.deepEqual(L.claimsFor(account({ role: 'superuser', reviewer: 'yes' })),
    { status: 'pending', role: 'teacher', reviewer: false });
  assert.deepEqual(L.claimsFor(account({ status: 'declined' })), {}, 'unknown status: no claims');
  assert.deepEqual(L.claimsFor(null), {});
});

test('approved = approved claim AND a confirmed email', () => {
  assert.ok(L.isApprovedToken({ status: 'approved', email_verified: true }));
  assert.ok(!L.isApprovedToken({ status: 'approved', email_verified: false }));
  assert.ok(!L.isApprovedToken({ status: 'approved' }));
  assert.ok(!L.isApprovedToken({ status: 'pending', email_verified: true }));
  assert.ok(!L.isApprovedToken({ status: 'suspended', email_verified: true }));
  assert.ok(!L.isApprovedToken(undefined));
  assert.ok(L.isAdminToken({ status: 'approved', email_verified: true, role: 'admin' }));
  assert.ok(!L.isAdminToken({ status: 'suspended', email_verified: true, role: 'admin' }));
});

test('memberUid: only approved members get their uid back', () => {
  const ok = { uid: 'u1', token: { status: 'approved', email_verified: true } };
  assert.equal(L.memberUid(ok), 'u1');
  assert.throws(() => L.memberUid(null), (e) => e.code === 'unauthenticated');
  assert.throws(() => L.memberUid({ uid: 'u1', token: { status: 'pending', email_verified: true } }),
    (e) => e.code === 'permission-denied');
});

test('admin email list: trimmed, lower-case, junk ignored', () => {
  const set = L.adminEmailsOf({ emails: [' Ana@Example.COM ', 'not-an-email', 42, '', 'b@x.org'] });
  assert.deepEqual([...set], ['ana@example.com', 'b@x.org']);
  assert.equal(L.adminEmailsOf(null).size, 0);
  assert.equal(L.adminEmailsOf({ emails: 'a@b.c' }).size, 0, 'must be a list');
});

test('log entries: only known actions, nothing personal beyond uid and name', () => {
  const e = L.logEntry('approve', { uid: 'adm', name: 'Admin' }, { uid: 'u1', name: 'Ana' }, {});
  assert.deepEqual(Object.keys(e).sort(),
    ['action', 'actorName', 'actorUid', 'details', 'targetName', 'targetUid']);
  assert.equal(L.logEntry('make_admin', null, { uid: 'u1', name: 'Ana' }).actorName, 'system');
  assert.throws(() => L.logEntry('aprove', null, null), /unknown log action/);
});

test('public profile made on approval: the fields the app always had, status copy', () => {
  const p = L.newPublicProfile('u1', account(), TS);
  assert.deepEqual(p, {
    uid: 'u1', name: 'Ana Pop', country: 'Romania', countryCode: 'RO', cityId: null,
    language: 'Romanian', photoUrl: null, points: 0, status: 'approved', createdAt: TS,
  });
  assert.ok(!('email' in p) && !('consentAt' in p), 'private fields never go public');
});

// ── claims ──────────────────────────────────────────────────────────────────

test('syncClaims sets the claims first, then bumps claimsVersion', async () => {
  const d = deps({ 'accounts/u1': account({ status: 'approved', claimsVersion: 4 }) });
  let versionWhenClaimsSet = null;
  const set = d.auth.setCustomUserClaims;
  d.auth.setCustomUserClaims = async (uid, c) => {
    versionWhenClaimsSet = d.db.data['accounts/u1'].claimsVersion;
    return set(uid, c);
  };
  const claims = await store.syncClaims(d, 'u1');
  assert.deepEqual(claims, { status: 'approved', role: 'teacher', reviewer: false });
  assert.deepEqual(d.auth.claims.u1, claims);
  assert.equal(versionWhenClaimsSet, 4, 'the app must not be told before the claims exist');
  assert.equal(d.db.data['accounts/u1'].claimsVersion, 5);
});

test('syncClaims on a deleted account does nothing', async () => {
  const d = deps();
  assert.equal(await store.syncClaims(d, 'gone'), null);
  assert.deepEqual(d.auth.calls, []);
});

test('the admin log gets the server time', async () => {
  const d = deps();
  await store.writeLog(d, L.logEntry('suspend', { uid: 'a', name: 'A' }, { uid: 'b', name: 'B' }));
  assert.deepEqual(logOf(d), [{
    action: 'suspend', actorUid: 'a', actorName: 'A', targetUid: 'b', targetName: 'B',
    details: {}, at: TS,
  }]);
});

// ── starter / emergency admins ──────────────────────────────────────────────

test('adminEmails: a pending person becomes an approved admin with a public profile', async () => {
  const d = deps(
    { 'accounts/u1': account() },
    { u1: { email: 'ana@example.com', emailVerified: true } },
  );
  const out = await applyAdminEmails(d, { emails: ['ANA@example.com'] });
  assert.deepEqual(out, [{ email: 'ana@example.com', outcome: 'promoted' }]);

  const acc = d.db.data['accounts/u1'];
  assert.equal(acc.status, 'approved');
  assert.equal(acc.role, 'admin');
  assert.equal(acc.approvedBy, 'config/adminEmails');
  assert.equal(acc.claimsVersion, 1, 'the app is told to refresh');
  assert.deepEqual(d.auth.claims.u1, { status: 'approved', role: 'admin', reviewer: false });
  assert.equal(d.db.data['users/u1'].status, 'approved');
  assert.equal(d.db.data['users/u1'].name, 'Ana Pop');

  const [entry] = logOf(d);
  assert.equal(entry.action, 'make_admin');
  assert.equal(entry.actorUid, null);
  assert.equal(entry.targetUid, 'u1');
  assert.equal(entry.targetName, 'Ana Pop');
  assert.ok(!JSON.stringify(entry).includes('@'), 'no email in the log');
});

test('adminEmails: a suspended emergency admin gets back in; their profile is kept', async () => {
  const d = deps(
    {
      'accounts/u1': account({ status: 'suspended', role: 'admin', approvedAt: 'earlier' }),
      'users/u1': { uid: 'u1', name: 'Ana Pop', points: 120, status: 'suspended', photoUrl: 'x' },
    },
    { u1: { email: 'ana@example.com', emailVerified: true } },
  );
  assert.equal((await applyAdminEmails(d, { emails: ['ana@example.com'] }))[0].outcome, 'promoted');
  assert.equal(d.db.data['accounts/u1'].status, 'approved');
  assert.equal(d.db.data['accounts/u1'].approvedAt, 'earlier', 'first approval date kept');
  assert.equal(d.db.data['users/u1'].points, 120, 'existing profile not replaced');
  assert.equal(d.db.data['users/u1'].photoUrl, 'x');
  assert.equal(d.db.data['users/u1'].status, 'approved');
});

test('adminEmails: who is NOT promoted now, and why', async () => {
  const d = deps(
    {
      'accounts/adm': account({ email: 'adm@example.com', status: 'approved', role: 'admin', claimsVersion: 3 }),
      'accounts/unv': account({ email: 'unv@example.com', status: 'unverified' }),
    },
    {
      adm: { email: 'adm@example.com', emailVerified: true },
      unv: { email: 'unv@example.com', emailVerified: false },
      nos: { email: 'nos@example.com', emailVerified: true }, // in Auth, never signed up
    },
  );
  const out = await applyAdminEmails(d, {
    emails: ['adm@example.com', 'unv@example.com', 'nos@example.com', 'nobody@example.com'],
  });
  assert.deepEqual(out.map((r) => r.outcome),
    ['already-admin', 'not-verified', 'no-sign-up', 'no-account']);
  assert.equal(d.db.data['accounts/unv'].status, 'unverified', 'never approved before the email check');
  assert.equal(d.db.data['accounts/adm'].claimsVersion, 3, 'nothing rewritten for an admin');
  assert.ok(!('users/nos' in d.db.data));
  assert.deepEqual(d.auth.calls, []);
  assert.deepEqual(logOf(d), []);
});

test('adminEmails: running twice changes nothing the second time', async () => {
  const d = deps({ 'accounts/u1': account() }, { u1: { email: 'ana@example.com', emailVerified: true } });
  await applyAdminEmails(d, { emails: ['ana@example.com'] });
  const after = structuredClone(d.db.data);
  assert.equal((await applyAdminEmails(d, { emails: ['ana@example.com'] }))[0].outcome, 'already-admin');
  assert.deepEqual(d.db.data, after);
});

test('isAdminEmail reads the list as it is now', async () => {
  const d = deps({ 'config/adminEmails': { emails: ['Ana@example.com'] } });
  assert.equal(await isAdminEmail(d, ' ana@EXAMPLE.com'), true);
  assert.equal(await isAdminEmail(d, 'bob@example.com'), false);
  assert.equal(await isAdminEmail(d, ''), false);
  assert.equal(await isAdminEmail(deps(), 'ana@example.com'), false, 'no list: nobody');
});

test('config/adminEmails: a promoted suspended person is recounted on the map; an approved one is not', async () => {
  const recounted = [];
  const extra = {
    placeOf: (u) => ({ countryCode: (u && u.countryCode) || null, cityId: null }),
    recountCountry: async (code) => { recounted.push(code); },
  };
  const d = {
    ...deps({
      'accounts/u1': account({ status: 'suspended' }),
      'users/u1': { uid: 'u1', status: 'suspended', countryCode: 'PT' },
      'accounts/u2': account({ email: 'bo@example.com', status: 'approved', role: 'teacher' }),
      'users/u2': { uid: 'u2', status: 'approved', countryCode: 'RO' },
    }, {
      u1: { uid: 'u1', email: 'ana@example.com', emailVerified: true },
      u2: { uid: 'u2', email: 'bo@example.com', emailVerified: true },
    }),
    ...extra,
  };
  await applyAdminEmails(d, { emails: ['ana@example.com', 'bo@example.com'] });
  assert.deepEqual(recounted, ['PT'], 'only the one who was not approved before');
});
