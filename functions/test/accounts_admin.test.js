// Accounts, Phase 3: who may do what (logic.checkAdminAction / checkDeleteOwn), and the
// small helpers of the deletion. Pure: no Firebase.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const L = require('../accounts/logic');
const { storagePathOf, isGroupChat } = require('../accounts/delete');

const T = (status, role = 'teacher', uid = 't') => ({ uid, status, role });
const ok = (args) => assert.doesNotThrow(() => L.checkAdminAction({ actorUid: 'adm', approvedAdminUids: ['adm'], ...args }));
const no = (args, code, why) => assert.throws(
  () => L.checkAdminAction({ actorUid: 'adm', approvedAdminUids: ['adm'], ...args }),
  (e) => e.code === code, why,
);

test('approve / decline: only requests (pending; decline also unconfirmed)', () => {
  ok({ action: 'approve', target: T('pending') });
  no({ action: 'approve', target: T('unverified') }, 'failed-precondition', 'email not confirmed yet');
  no({ action: 'approve', target: T('approved') }, 'failed-precondition');
  ok({ action: 'decline', target: T('pending') });
  ok({ action: 'decline', target: T('unverified') });
  no({ action: 'decline', target: T('approved') }, 'failed-precondition', 'members are removed, not declined');
});

test('roles: known roles only, members only, no change for nothing', () => {
  ok({ action: 'set_role', target: T('approved'), value: 'leader' });
  ok({ action: 'set_role', target: T('suspended'), value: 'admin' });
  no({ action: 'set_role', target: T('approved'), value: 'owner' }, 'invalid-argument');
  no({ action: 'set_role', target: T('pending'), value: 'leader' }, 'failed-precondition');
  no({ action: 'set_role', target: T('approved', 'leader'), value: 'leader' }, 'failed-precondition');
});

test('reviewer flag: true or false, members only', () => {
  ok({ action: 'set_reviewer', target: T('approved'), value: true });
  ok({ action: 'set_reviewer', target: T('suspended'), value: false });
  no({ action: 'set_reviewer', target: T('approved'), value: 'yes' }, 'invalid-argument');
  no({ action: 'set_reviewer', target: T('pending'), value: true }, 'failed-precondition');
});

test('suspend / unsuspend', () => {
  ok({ action: 'suspend', target: T('approved') });
  no({ action: 'suspend', target: T('suspended') }, 'failed-precondition');
  no({ action: 'suspend', target: T('approved', 'admin', 'adm') }, 'failed-precondition', 'not yourself');
  ok({ action: 'unsuspend', target: T('suspended') });
  no({ action: 'unsuspend', target: T('approved') }, 'failed-precondition');
});

test('the last admin can never be demoted, suspended or removed, not even by themselves', () => {
  const me = T('approved', 'admin', 'adm');
  no({ action: 'set_role', target: me, value: 'leader' }, 'failed-precondition', 'last admin demoting self');
  // with a second admin, demoting yourself is fine
  ok({ action: 'set_role', target: me, value: 'leader', approvedAdminUids: ['adm', 'adm2'] });
  // another admin may be demoted, suspended, removed while one stays
  const other = T('approved', 'admin', 'adm2');
  ok({ action: 'set_role', target: other, value: 'teacher', approvedAdminUids: ['adm', 'adm2'] });
  ok({ action: 'suspend', target: other, approvedAdminUids: ['adm', 'adm2'] });
  ok({ action: 'remove', target: other, approvedAdminUids: ['adm', 'adm2'] });
  // an admin who is the only approved one (the caller's token is stale, say)
  no({ action: 'remove', target: other, approvedAdminUids: ['adm2'] }, 'failed-precondition');
  // a suspended admin is not an approved one: no guard needed
  ok({ action: 'set_role', target: T('suspended', 'admin', 'adm3'), value: 'teacher' });
});

test('remove: anyone but yourself (that is "Delete my account")', () => {
  ok({ action: 'remove', target: T('approved') });
  ok({ action: 'remove', target: T('pending') });
  no({ action: 'remove', target: T('approved', 'admin', 'adm'), approvedAdminUids: ['adm', 'x'] },
    'failed-precondition');
  no({ action: 'promote', target: T('approved') }, 'invalid-argument');
});

test('delete my account: refused only for the last approved admin', () => {
  const admin = { status: 'approved', role: 'admin' };
  assert.throws(() => L.checkDeleteOwn({ account: admin, uid: 'a', approvedAdminUids: ['a'] }),
    (e) => e.code === 'failed-precondition');
  assert.doesNotThrow(() => L.checkDeleteOwn({ account: admin, uid: 'a', approvedAdminUids: ['a', 'b'] }));
  for (const account of [{ status: 'pending', role: 'teacher' }, { status: 'approved', role: 'leader' }, null]) {
    assert.doesNotThrow(() => L.checkDeleteOwn({ account, uid: 'a', approvedAdminUids: [] }));
  }
});

test('status after an action', () => {
  assert.equal(L.statusAfter('approve', 'pending'), 'approved');
  assert.equal(L.statusAfter('suspend', 'approved'), 'suspended');
  assert.equal(L.statusAfter('unsuspend', 'suspended'), 'approved');
  assert.equal(L.statusAfter('decline', 'pending'), null);
  assert.equal(L.statusAfter('set_role', 'suspended'), 'suspended');
});

test('deletion helpers: photo paths from download links; group vs one-to-one chats', () => {
  assert.equal(storagePathOf('https://firebasestorage.googleapis.com/v0/b/x.app/o/chat_images%2Fglobal%2Fu1%2F17.jpg?alt=media&token=t'),
    'chat_images/global/u1/17.jpg');
  assert.equal(storagePathOf('http://127.0.0.1:9199/v0/b/demo/o/chat_images%2Fa_b%2F1.jpg?alt=media'),
    'chat_images/a_b/1.jpg');
  assert.equal(storagePathOf('https://example.org/photo.jpg'), '');
  assert.equal(storagePathOf(undefined), '');
  assert.equal(storagePathOf('https://x/o/%E0%A4%A?'), '', 'broken encoding');
  assert.ok(isGroupChat('global'));
  assert.ok(isGroupChat('country_north_macedonia'));
  assert.ok(!isGroupChat('uidA_uidB'));
});
