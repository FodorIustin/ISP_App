// What admins do in the app (Phase 4 screens): approve, decline, set role, reviewer
// flag, suspend / unsuspend, remove; edit the sensitive countries. And "delete my
// account" for everyone.
//
// Every action:
//   1. checks the caller's sign-in token says approved admin, AND re-reads their account
//      (a token can be up to an hour old: someone demoted a minute ago is refused);
//   2. checks the rules (logic.checkAdminAction) inside a transaction with the current
//      list of admins, so two admins acting at once can't remove the last admin;
//   3. writes the account, the public profile, the sign-in claims, the admin log;
//      recounts the map where someone appears or disappears from it.
// deps: as in store.js, plus deleteAccountData(uid), recountCountry(code),
//       placeOf(user), places, onApproved(uid) (optional, push notification Phase 5)
'use strict';

const L = require('./logic');
const { syncClaims, writeLog } = require('./store');
const { RequestError } = require('../translation/request');

const ACCOUNTS = 'accounts';
const asRequestError = (e) => (e && e.code && !(e instanceof RequestError)
  ? new RequestError(e.code, e.message) : e);

/** The caller, if their token says approved admin (re-checked against the account later). */
function adminUid(auth) {
  let uid;
  try {
    uid = L.memberUid(auth); // unauthenticated / permission-denied
  } catch (e) {
    throw asRequestError(e);
  }
  if (auth.token.role !== 'admin') throw new RequestError('permission-denied', 'Only admins can do this.');
  return uid;
}

const approvedAdminsQuery = (db) => db.collection(ACCOUNTS)
  .where('role', '==', 'admin').where('status', '==', L.STATUS.APPROVED);

function targetUidOf(data) {
  const uid = data && data.uid;
  if (typeof uid !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(uid)) {
    throw new RequestError('invalid-argument', 'Which account? (uid missing)');
  }
  return uid;
}

/**
 * One admin action. data: { uid, role? (set_role), reviewer? (set_reviewer) }.
 * → { uid, status } (status null when the account was deleted)
 */
async function adminAction(auth, action, data, deps) {
  const actorUid = adminUid(auth);
  const uid = targetUidOf(data);
  const value = action === 'set_role' ? data.role : action === 'set_reviewer' ? data.reviewer : undefined;
  const { db } = deps;

  let checked;
  try {
    checked = await db.runTransaction(async (tx) => {
      const actorSnap = await tx.get(db.doc(`${ACCOUNTS}/${actorUid}`));
      const actor = actorSnap.exists ? actorSnap.data() : null;
      if (!actor || actor.status !== L.STATUS.APPROVED || actor.role !== 'admin') {
        throw new RequestError('permission-denied', 'Only admins can do this.');
      }
      const targetSnap = await tx.get(db.doc(`${ACCOUNTS}/${uid}`));
      if (!targetSnap.exists) throw new RequestError('not-found', 'This account no longer exists.');
      const target = targetSnap.data();
      const admins = (await tx.get(approvedAdminsQuery(db))).docs.map((d) => d.id);
      const userRef = db.doc(`users/${uid}`);
      const userSnap = await tx.get(userRef); // all reads before any write

      L.checkAdminAction({ action, actorUid, target: { uid, ...target }, approvedAdminUids: admins, value });

      const accountRef = db.doc(`${ACCOUNTS}/${uid}`);
      const now = deps.timestamp();
      switch (action) {
        case 'approve':
          tx.update(accountRef, { status: L.STATUS.APPROVED, approvedAt: now, approvedBy: actorUid });
          tx.set(userRef, L.newPublicProfile(uid, target, now));
          break;
        case 'suspend':
        case 'unsuspend': {
          const status = L.statusAfter(action, target.status);
          tx.update(accountRef, { status, [`${action}edAt`]: now, [`${action}edBy`]: actorUid });
          if (userSnap.exists) tx.update(userRef, { status });
          else tx.set(userRef, { ...L.newPublicProfile(uid, target, now), status });
          break;
        }
        case 'set_role':
          tx.update(accountRef, { role: value });
          break;
        case 'set_reviewer':
          tx.update(accountRef, { reviewer: value });
          break;
        default: // decline, remove: deleted below, outside the transaction
      }
      return {
        target,
        actorName: L.displayNameOf(actor),
        user: userSnap.exists ? userSnap.data() : null,
      };
    });
  } catch (e) {
    throw asRequestError(e);
  }

  const { target } = checked;
  const name = L.displayNameOf(target);
  const details = action === 'set_role' ? { from: target.role, to: value }
    : action === 'set_reviewer' ? { reviewer: value } : {};

  if (action === 'decline' || action === 'remove') {
    await deps.deleteAccountData(uid);
  } else {
    await syncClaims(deps, uid);
  }
  await writeLog(deps, L.logEntry(action, { uid: actorUid, name: checked.actorName }, { uid, name }, details));

  // appears on / disappears from the map
  if (['approve', 'suspend', 'unsuspend'].includes(action)) {
    const code = deps.placeOf(checked.user || target.profile || null).countryCode;
    if (code) await deps.recountCountry(code);
  }
  if (action === 'approve' && deps.onApproved) await deps.onApproved(uid);
  deps.log(`accounts: ${action} ${uid} by ${actorUid}`);
  return { uid, status: L.statusAfter(action, target.status) };
}

/**
 * Delete my account. The app asks for the password first (Firebase re-sign-in), so
 * the token must be fresh: signed in within the last 5 minutes.
 */
const RECENT_SIGN_IN_S = 5 * 60;

async function deleteMyAccount(auth, deps) {
  if (!auth || !auth.uid) throw new RequestError('unauthenticated', 'Sign in first.');
  const nowS = Math.floor(deps.now() / 1000);
  if (!(auth.token && nowS - Number(auth.token.auth_time) <= RECENT_SIGN_IN_S)) {
    throw new RequestError('unauthenticated', 'Please enter your password again.');
  }
  const uid = auth.uid;
  const { db } = deps;
  let name;
  try {
    name = await db.runTransaction(async (tx) => {
      const snap = await tx.get(db.doc(`${ACCOUNTS}/${uid}`));
      const account = snap.exists ? snap.data() : null;
      const admins = (await tx.get(approvedAdminsQuery(db))).docs.map((d) => d.id);
      L.checkDeleteOwn({ account, uid, approvedAdminUids: admins });
      return L.displayNameOf(account);
    });
  } catch (e) {
    throw asRequestError(e);
  }
  await deps.deleteAccountData(uid);
  await writeLog(deps, L.logEntry('delete_own_account', { uid, name }, { uid, name }));
  return { deleted: true };
}

/**
 * Sensitive countries (config/mapPrivacy.sensitiveCountries): the map then shows only
 * their totals. data: { countries: ['MN', …] } (ISO codes of map countries).
 * The existing map trigger (onMapPrivacyWritten) republishes the map.
 */
async function setSensitiveCountries(auth, data, deps) {
  const actorUid = adminUid(auth);
  const list = data && data.countries;
  if (!Array.isArray(list) || list.length > 300) {
    throw new RequestError('invalid-argument', 'countries must be a list of country codes.');
  }
  const codes = [...new Set(list.map((c) => (typeof c === 'string' ? c.toUpperCase() : '')))].sort();
  if (codes.some((c) => !deps.places.countries[c])) {
    throw new RequestError('invalid-argument', 'Unknown country code in the list.');
  }
  const actor = await deps.db.doc(`${ACCOUNTS}/${actorUid}`).get();
  if (!actor.exists || actor.data().status !== L.STATUS.APPROVED || actor.data().role !== 'admin') {
    throw new RequestError('permission-denied', 'Only admins can do this.');
  }
  await deps.db.doc('config/mapPrivacy').set({ sensitiveCountries: codes }, { merge: true });
  await writeLog(deps, L.logEntry('set_sensitive_countries',
    { uid: actorUid, name: L.displayNameOf(actor.data()) }, null, { countries: codes }));
  return { countries: codes };
}

module.exports = { adminAction, deleteMyAccount, setSensitiveCountries, RECENT_SIGN_IN_S };
