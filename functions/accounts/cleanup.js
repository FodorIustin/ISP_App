// Nightly account clean-up, run inside the existing reconcileMapStats job (no extra
// Cloud Scheduler job), before the map is recounted:
//   1. accounts still "unverified" 7 days after sign-up are deleted;
//   2. sign-ins that never finished sign-up (no account), unconfirmed, 7 days old: deleted;
//   3. accounts whose sign-in is gone (a deletion that stopped half-way): finished;
//   4. presence records of people who no longer exist: deleted.
// deps: { db, auth (admin Auth), deleteAccountData(uid), now(), log }
'use strict';

const L = require('./logic');

const DAY_MS = 24 * 60 * 60 * 1000;
const millisOf = (t) => (t && typeof t.toMillis === 'function' ? t.toMillis() : Number(t) || 0);

async function cleanupAccounts(deps) {
  const { db } = deps;
  const cutoff = deps.now() - L.SETTINGS.unverifiedDays * DAY_MS;
  const out = { unverified: 0, unfinished: 0, orphans: 0, presence: 0 };

  // 1. unconfirmed for too long
  const unverified = await db.collection('accounts').where('status', '==', L.STATUS.UNVERIFIED).get();
  for (const d of unverified.docs) {
    const created = millisOf(d.get('createdAt'));
    if (created && created < cutoff) {
      await deps.deleteAccountData(d.id);
      out.unverified += 1;
    }
  }

  // 2 + 3: every sign-in against every account
  const accountIds = new Set((await db.collection('accounts').select().get()).docs.map((d) => d.id));
  const authIds = new Set();
  let pageToken;
  do {
    const page = await deps.auth.listUsers(1000, pageToken);
    for (const u of page.users) {
      authIds.add(u.uid);
      const created = Date.parse(u.metadata.creationTime) || 0;
      if (!accountIds.has(u.uid) && !u.emailVerified && created && created < cutoff) {
        await deps.auth.deleteUser(u.uid);
        out.unfinished += 1;
      }
    }
    pageToken = page.pageToken;
  } while (pageToken);
  // never on an empty list of sign-ins: that would mean something is wrong, not that
  // every account lost its sign-in
  for (const uid of authIds.size ? accountIds : []) {
    if (!authIds.has(uid)) {
      await deps.deleteAccountData(uid);
      out.orphans += 1;
    }
  }

  // 4. presence of people who are gone
  const userIds = new Set((await db.collection('users').select().get()).docs.map((d) => d.id));
  for (const d of (await db.collection('presence').select().get()).docs) {
    if (!userIds.has(d.id)) {
      await d.ref.delete();
      out.presence += 1;
    }
  }

  deps.log('cleanupAccounts', JSON.stringify(out));
  return out;
}

module.exports = { cleanupAccounts };
