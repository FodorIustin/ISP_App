// Push notifications (accounts/push.js): who gets which notification, devices, and
// forgetting devices that are gone. Pure + an in-memory database; FCM is a stand-in
// that records the messages. The same flow runs in the emulators in
// test-emulator/push.emulator.test.js.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const push = require('../accounts/push');

// in-memory Firestore: documents, equality queries, set / delete
function db(initial = {}) {
  const data = structuredClone(initial);
  const snap = (path) => ({
    id: path.split('/').pop(),
    exists: path in data,
    data: () => structuredClone(data[path]),
    get: (f) => (data[path] || {})[f],
  });
  const ref = (path) => ({
    path,
    get: async () => snap(path),
    set: async (v) => { data[path] = structuredClone(v); },
    delete: async () => { delete data[path]; },
  });
  const query = (col, filters) => ({
    where: (f, op, v) => query(col, [...filters, [f, v]]),
    get: async () => {
      const docs = Object.keys(data)
        .filter((p) => p.startsWith(`${col}/`) && p.split('/').length === 2)
        .filter((p) => filters.every(([f, v]) => data[p][f] === v))
        .map(snap);
      return { docs, size: docs.length, empty: !docs.length };
    },
  });
  return { data, doc: ref, collection: (col) => query(col, []) };
}

function fcm() {
  const sent = [];
  return {
    sent,
    sendEachForMulticast: async (m) => {
      sent.push(m);
      const responses = m.tokens.map((t) => (t.startsWith('gone-')
        ? { success: false, error: { code: 'messaging/registration-token-not-registered' } }
        : { success: true }));
      return { responses, successCount: responses.filter((r) => r.success).length };
    },
  };
}

const deps = (initial) => ({ db: db(initial), messaging: fcm(), timestamp: () => 'TS', log: () => {} });
const acc = (status, role = 'teacher', name = 'Ana Pop', country = 'Romania') =>
  ({ status, role, profile: { name, country } });
const device = (uid, token) => ({ [`pushTokens/${push.tokenId(token)}`]: { uid, token, platform: 'ios' } });

// ── who gets which notification ────────────────────────────────────────────

test('email confirmed (→ pending): "New request" to the admins', () => {
  const n = push.notificationsFor('u1', acc('unverified'), acc('pending'));
  assert.deepEqual(n.map((x) => [x.audience, x.type]), [['admins', 'new_request']]);
  assert.equal(n[0].title, 'New request');
  assert.equal(n[0].body, 'Ana Pop (Romania) asked to join ISP.');
  assert.deepEqual(n[0].data, { type: 'new_request', uid: 'u1' });
});

test('approved: "You\'re approved" to the person, calm words', () => {
  const n = push.notificationsFor('u1', acc('pending'), acc('approved'));
  assert.deepEqual(n.map((x) => [x.audience, x.type]), [['person', 'approved']]);
  assert.equal(n[0].title, 'You\'re approved');
  assert.ok(!/!/.test(n[0].title + n[0].body), 'no exclamation marks');
  // a starter admin from config/adminEmails is approved straight away: told too
  assert.equal(push.notificationsFor('u1', acc('unverified'), acc('approved', 'admin')).length, 1);
});

test('nothing for anything else', () => {
  const none = [
    [null, acc('unverified')], // sign-up
    [acc('approved'), acc('suspended')], // suspended: they see the screen
    [acc('suspended'), acc('approved')], // back from a suspension: not "approved" again
    [acc('approved'), acc('approved', 'leader')], // role change
    [acc('pending'), null], // declined / deleted
    [acc('approved'), null],
  ];
  for (const [before, after] of none) assert.deepEqual(push.notificationsFor('u1', before, after), [], JSON.stringify([before, after]));
  assert.equal(push.notificationsFor('u1', acc('unverified'), acc('pending', 'teacher', '  ', ''))[0].body,
    'Someone asked to join ISP.');
});

// ── sending ────────────────────────────────────────────────────────────────

test('a new request reaches every device of every approved admin, and nobody else', async () => {
  const d = deps({
    'accounts/a1': acc('approved', 'admin'), 'accounts/a2': acc('approved', 'admin'),
    'accounts/a3': acc('suspended', 'admin'), 'accounts/t1': acc('approved', 'teacher'),
    'accounts/l1': acc('approved', 'leader'),
    ...device('a1', 'tok-a1-phone'), ...device('a1', 'tok-a1-tablet'), ...device('a2', 'tok-a2'),
    ...device('a3', 'tok-a3'), ...device('t1', 'tok-t1'), ...device('l1', 'tok-l1'), ...device('u1', 'tok-u1'),
  });
  const report = await push.sendForAccountChange(d, 'u1', acc('unverified'), acc('pending'));
  assert.deepEqual(report, [{ type: 'new_request', devices: 3, sent: 3 }]);
  assert.equal(d.messaging.sent.length, 1);
  assert.deepEqual(d.messaging.sent[0].tokens.sort(), ['tok-a1-phone', 'tok-a1-tablet', 'tok-a2']);
  assert.deepEqual(d.messaging.sent[0].notification, { title: 'New request', body: 'Ana Pop (Romania) asked to join ISP.' });
  assert.equal(d.messaging.sent[0].apns.payload.aps.sound, 'default');
});

test('approved: only the person\'s own devices', async () => {
  const d = deps({ 'accounts/a1': acc('approved', 'admin'), ...device('a1', 'tok-a1'),
    ...device('u1', 'tok-u1'), ...device('u2', 'tok-u2') });
  await push.sendForAccountChange(d, 'u1', acc('pending'), acc('approved'));
  assert.deepEqual(d.messaging.sent.map((m) => m.tokens), [['tok-u1']]);
});

test('no devices: nothing sent, no error', async () => {
  const d = deps({ 'accounts/a1': acc('approved', 'admin') });
  assert.deepEqual(await push.sendForAccountChange(d, 'u1', acc('unverified'), acc('pending')),
    [{ type: 'new_request', devices: 0, sent: 0 }]);
  assert.equal(d.messaging.sent.length, 0);
});

test('a device whose app was deleted is forgotten; the others stay', async () => {
  const d = deps({ ...device('u1', 'gone-old-phone'), ...device('u1', 'tok-new-phone') });
  const report = await push.sendForAccountChange(d, 'u1', acc('pending'), acc('approved'));
  assert.deepEqual(report, [{ type: 'approved', devices: 2, sent: 1 }]);
  assert.equal(d.db.data[`pushTokens/${push.tokenId('gone-old-phone')}`], undefined);
  assert.ok(d.db.data[`pushTokens/${push.tokenId('tok-new-phone')}`]);
});

// ── devices ────────────────────────────────────────────────────────────────

const signedIn = (uid) => ({ uid, token: {} });

test('register: anyone with an account (also while waiting); one document per device', async () => {
  const d = deps({ 'accounts/u1': acc('pending'), 'accounts/u2': acc('approved') });
  await push.registerPushToken(signedIn('u1'), { token: 'tok-phone-123', platform: 'ios' }, d);
  const path = `pushTokens/${push.tokenId('tok-phone-123')}`;
  assert.deepEqual(d.db.data[path], { uid: 'u1', token: 'tok-phone-123', platform: 'ios', updatedAt: 'TS' });
  // someone else signs in on the same phone: the device is now theirs
  await push.registerPushToken(signedIn('u2'), { token: 'tok-phone-123', platform: 'ios' }, d);
  assert.equal(d.db.data[path].uid, 'u2');
  assert.equal(Object.keys(d.db.data).filter((p) => p.startsWith('pushTokens/')).length, 1);
});

test('register: refused without sign-in, without an account, or without a token', async () => {
  const d = deps({ 'accounts/u1': acc('pending') });
  const code = (p) => p.then(() => 'ok', (e) => e.code);
  assert.equal(await code(push.registerPushToken(null, { token: 'tok-phone-123' }, d)), 'unauthenticated');
  assert.equal(await code(push.registerPushToken(signedIn('nobody'), { token: 'tok-phone-123' }, d)), 'failed-precondition');
  assert.equal(await code(push.registerPushToken(signedIn('u1'), { token: '' }, d)), 'invalid-argument');
  assert.equal(await code(push.registerPushToken(signedIn('u1'), { token: 42 }, d)), 'invalid-argument');
});

test('unregister (sign out): only one\'s own device', async () => {
  const d = deps({ ...device('u1', 'tok-u1-phone') });
  await push.unregisterPushToken(signedIn('u2'), { token: 'tok-u1-phone' }, d);
  assert.ok(d.db.data[`pushTokens/${push.tokenId('tok-u1-phone')}`], 'not u2\'s to remove');
  await push.unregisterPushToken(signedIn('u1'), { token: 'tok-u1-phone' }, d);
  assert.equal(d.db.data[`pushTokens/${push.tokenId('tok-u1-phone')}`], undefined);
});
