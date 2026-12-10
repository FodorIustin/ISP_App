// Push notifications (Firebase Cloud Messaging) for accounts:
//   "New request"     → every approved admin, when someone confirms their email
//                        (their account becomes pending)
//   "You're approved" → the person, when their account becomes approved
//
// Devices: pushTokens/{sha256 of the token} = { uid, token, platform, updatedAt }, one
// document per device (signing in as someone else on the same phone moves it). Written
// only here (registerPushToken / unregisterPushToken); the app can't read or write them
// (firestore.rules). Deleting an account deletes its devices (accounts/delete.js).
//
// deps: { db, messaging: { sendEachForMulticast(message) } (real FCM, or the emulator's
//         stand-in), timestamp(), log }
'use strict';

const crypto = require('node:crypto');
const { STATUS } = require('./logic');
const { RequestError } = require('../translation/request');

const TOKENS = 'pushTokens';
const PLATFORMS = ['ios', 'android'];

const tokenId = (token) => crypto.createHash('sha256').update(token).digest('hex');

/**
 * Which notifications a change of accounts/{uid} sends (pure).
 * → [{ audience: 'admins' | 'person', type, title, body, data }]
 */
function notificationsFor(uid, before, after) {
  const was = before ? before.status : null;
  const now = after ? after.status : null;
  if (!after || was === now) return [];
  const profile = after.profile || {};
  const name = (profile.name || '').trim() || 'Someone';
  const out = [];
  if (now === STATUS.PENDING) {
    const from = profile.country ? ` (${profile.country})` : '';
    out.push({
      audience: 'admins',
      type: 'new_request',
      title: 'New request',
      body: `${name}${from} asked to join ISP.`,
      data: { type: 'new_request', uid },
    });
  }
  // approved for the first time (not back from a suspension)
  if (now === STATUS.APPROVED && was !== STATUS.SUSPENDED) {
    out.push({
      audience: 'person',
      type: 'approved',
      title: 'You\'re approved',
      body: 'Welcome to ISP. Open the app to get started.',
      data: { type: 'approved' },
    });
  }
  return out;
}

/** The people a notification goes to. */
async function recipientsOf(deps, uid, notification) {
  if (notification.audience === 'person') return [uid];
  const admins = await deps.db.collection('accounts')
    .where('role', '==', 'admin').where('status', '==', STATUS.APPROVED).get();
  return admins.docs.map((d) => d.id).filter((u) => u !== uid);
}

async function tokensOf(deps, uids) {
  const out = [];
  for (const u of uids) {
    const snap = await deps.db.collection(TOKENS).where('uid', '==', u).get();
    for (const d of snap.docs) out.push({ id: d.id, token: d.get('token') });
  }
  return out;
}

// FCM's answers that mean "this device will never receive again"
const GONE = new Set(['messaging/registration-token-not-registered', 'messaging/invalid-registration-token']);

/** Sends what a change of accounts/{uid} calls for. → [{ type, devices, sent }] */
async function sendForAccountChange(deps, uid, before, after) {
  const report = [];
  for (const n of notificationsFor(uid, before, after)) {
    const devices = await tokensOf(deps, await recipientsOf(deps, uid, n));
    if (!devices.length) {
      report.push({ type: n.type, devices: 0, sent: 0 });
      continue;
    }
    const res = await deps.messaging.sendEachForMulticast({
      tokens: devices.map((d) => d.token),
      notification: { title: n.title, body: n.body },
      data: n.data,
      apns: { payload: { aps: { sound: 'default' } } },
      android: { priority: 'high', notification: { sound: 'default' } },
    });
    // forget devices that are gone (app deleted, token replaced)
    for (let i = 0; i < res.responses.length; i += 1) {
      const r = res.responses[i];
      if (!r.success && r.error && GONE.has(r.error.code)) {
        await deps.db.doc(`${TOKENS}/${devices[i].id}`).delete();
      }
    }
    report.push({ type: n.type, devices: devices.length, sent: res.successCount });
  }
  if (report.length) deps.log(`push for ${uid}`, JSON.stringify(report));
  return report;
}

function tokenOf(data) {
  const token = data && data.token;
  if (typeof token !== 'string' || token.length < 10 || token.length > 4096) {
    throw new RequestError('invalid-argument', 'A device token is needed.');
  }
  return token;
}

/**
 * This device receives the signed-in person's notifications. Anyone with an account
 * (also while waiting for approval: that is when "You're approved" matters).
 * data: { token, platform: 'ios' | 'android' }
 */
async function registerPushToken(auth, data, deps) {
  if (!auth || !auth.uid) throw new RequestError('unauthenticated', 'Sign in first.');
  const token = tokenOf(data);
  const platform = PLATFORMS.includes(data.platform) ? data.platform : 'unknown';
  const account = await deps.db.doc(`accounts/${auth.uid}`).get();
  if (!account.exists) throw new RequestError('failed-precondition', 'Finish signing up first.');
  await deps.db.doc(`${TOKENS}/${tokenId(token)}`).set({
    uid: auth.uid, token, platform, updatedAt: deps.timestamp(),
  });
  return { registered: true };
}

/** Signing out: this device stops receiving the person's notifications. */
async function unregisterPushToken(auth, data, deps) {
  if (!auth || !auth.uid) throw new RequestError('unauthenticated', 'Sign in first.');
  const ref = deps.db.doc(`${TOKENS}/${tokenId(tokenOf(data))}`);
  const snap = await ref.get();
  // only one's own device (someone else may have signed in on it since)
  if (snap.exists && snap.get('uid') === auth.uid) await ref.delete();
  return { unregistered: true };
}

module.exports = {
  TOKENS, tokenId, notificationsFor, sendForAccountChange, registerPushToken, unregisterPushToken,
};
