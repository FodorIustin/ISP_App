// Accounts: reading and writing Firestore and Firebase Auth. The rules are in logic.js.
// Firebase is passed in (deps), so the tests run on fakes:
//   deps.db         Firestore (admin): doc(path), collection(name).add(v), runTransaction(fn)
//   deps.auth       { getUser(uid), getUserByEmail(email) → user | null,
//                     setCustomUserClaims(uid, claims) }
//   deps.timestamp  a server timestamp value
//   deps.log        logging
'use strict';

const L = require('./logic');

const ACCOUNTS = 'accounts';
const USERS = 'users';
const LOG = 'adminLog';

const accountRef = (deps, uid) => deps.db.doc(`${ACCOUNTS}/${uid}`);
const userRef = (deps, uid) => deps.db.doc(`${USERS}/${uid}`);

/**
 * Puts the account's status, role and reviewer flag into the person's sign-in token,
 * then increases accounts/{uid}.claimsVersion. The app watches that number and fetches
 * a fresh token when it changes, so the order matters: claims first, then the number
 * (the other way round the app could refresh too early and get the old claims).
 * Always reads the account as it is now, so two quick changes end with the newest.
 * → the claims set, or null when the account no longer exists.
 */
async function syncClaims(deps, uid) {
  const snap = await accountRef(deps, uid).get();
  if (!snap.exists) return null;
  const claims = L.claimsFor(snap.data());
  await deps.auth.setCustomUserClaims(uid, claims);
  await deps.db.runTransaction(async (tx) => {
    const now = await tx.get(accountRef(deps, uid));
    if (!now.exists) return; // deleted in between: nothing left to tell
    tx.update(accountRef(deps, uid), { claimsVersion: (Number(now.data().claimsVersion) || 0) + 1 });
  });
  return claims;
}

/** Adds one entry to the admin log (logic.logEntry builds it), with the server's time. */
async function writeLog(deps, entry) {
  await deps.db.collection(LOG).add({ ...entry, at: deps.timestamp() });
}

/**
 * Makes an account an approved admin (config/adminEmails). The caller has already
 * checked in Firebase Auth that the email is confirmed. Works from any status, so an
 * emergency admin who was suspended gets back in.
 * Creates the public profile if the person was never approved before.
 * Someone who was not approved before appears on the map at once: their country is
 * recounted, as when an admin approves someone (deps.recountCountry, deps.placeOf).
 * → 'promoted' | 'already-admin' | 'no-sign-up' (no account: they never finished
 *   signing up in the app, so there is no profile and no consent to build on)
 */
async function promoteToAdmin(deps, uid, via) {
  const result = await deps.db.runTransaction(async (tx) => {
    const snap = await tx.get(accountRef(deps, uid));
    if (!snap.exists) return { outcome: 'no-sign-up' };
    const account = snap.data();
    const name = L.displayNameOf(account);
    if (account.status === L.STATUS.APPROVED && account.role === 'admin') {
      return { outcome: 'already-admin', name };
    }
    const user = await tx.get(userRef(deps, uid)); // all reads before any write

    const change = { status: L.STATUS.APPROVED, role: 'admin', approvedBy: via };
    if (!account.verifiedAt) change.verifiedAt = deps.timestamp();
    if (!account.approvedAt) change.approvedAt = deps.timestamp();
    tx.update(accountRef(deps, uid), change);

    let place;
    if (user.exists) {
      tx.update(userRef(deps, uid), { status: L.STATUS.APPROVED });
      place = user.data();
    } else {
      place = L.newPublicProfile(uid, account, deps.timestamp());
      tx.set(userRef(deps, uid), place);
    }
    return { outcome: 'promoted', name, from: account.status, place };
  });

  if (result.outcome === 'promoted') {
    await syncClaims(deps, uid);
    await writeLog(deps, L.logEntry('make_admin', null, { uid, name: result.name },
      { via, from: result.from }));
    deps.log(`accounts: ${uid} is now an approved admin (${via}, was ${result.from})`);
    // newly approved → on the map now, not at the next hourly recount
    if (result.from !== L.STATUS.APPROVED && deps.recountCountry && deps.placeOf) {
      const code = deps.placeOf(result.place).countryCode;
      try {
        if (code) await deps.recountCountry(code);
      } catch (e) {
        deps.log(`accounts: map recount for ${uid} failed (the hourly one will do it)`, e);
      }
    }
  }
  return result.outcome;
}

module.exports = { ACCOUNTS, USERS, LOG, syncClaims, writeLog, promoteToAdmin };
