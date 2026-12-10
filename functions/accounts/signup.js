// Sign-up, as the app does it (Phase 2):
//   1. the app creates the email + password user in Firebase Auth (password policy:
//      at least 8 characters with a number, enforced by Firebase; the letter rule by
//      the app) and sends the confirmation email
//   2. completeSignUp: the answers from the sign-up form → accounts/{uid}, status
//      "unverified"; consent time from the server's clock, never from the app
//   3. the person clicks the link in the email
//   4. syncMyAccount: the server asks Firebase Auth itself whether the email is
//      confirmed (the app's word is not enough) → "pending" (a request for the admins),
//      or an approved admin straight away if the email is in config/adminEmails
// deps: as in store.js, plus places (functions/map/places.json: countries and cities).
'use strict';

const L = require('./logic');
const { syncClaims, promoteToAdmin } = require('./store');
const { isAdminEmail, VIA } = require('./admin_emails');
const { RequestError } = require('../translation/request');

const SIGNUP = Object.freeze({
  // must equal policyVersion in lib/config/policy.dart (test/signup.test.js checks it).
  // Change both when the privacy policy changes.
  policyVersion: '2026-12-draft',
  nameMax: 80,
  languageMax: 40,
});

const bad = (message) => new RequestError('invalid-argument', message);

/**
 * The sign-up form's answers → { profile } with clean values, or a RequestError.
 * data: { name, country, countryCode, cityId, language, consent, policyVersion }
 */
function validateSignUp(data, places) {
  const d = data || {};
  const name = typeof d.name === 'string' ? d.name.trim().replace(/\s+/g, ' ') : '';
  if (!name) throw bad('Please enter your name.');
  if (name.length > SIGNUP.nameMax) throw bad(`Your name can have at most ${SIGNUP.nameMax} characters.`);

  const code = typeof d.countryCode === 'string' ? d.countryCode.toUpperCase() : '';
  if (!places.countries[code]) throw bad('Please choose your country.');
  const country = typeof d.country === 'string' ? d.country.trim() : '';
  if (places.names[country.toLowerCase()] !== code) throw bad('The country name does not match.');

  let cityId = null;
  if (d.cityId !== null && d.cityId !== undefined) {
    if (typeof d.cityId !== 'string' || !places.countries[code].includes(d.cityId)) {
      throw bad('Please choose a city from the list.');
    }
    cityId = d.cityId;
  }

  const language = typeof d.language === 'string' ? d.language.trim() : '';
  if (!language || language.length > SIGNUP.languageMax) throw bad('Please choose your language.');

  if (d.consent !== true) throw bad('Please accept the privacy terms.');
  if (d.policyVersion !== SIGNUP.policyVersion) {
    throw new RequestError('failed-precondition', 'The privacy policy has changed. Please update the app.');
  }
  return { profile: { name, country, countryCode: code, cityId, language } };
}

/**
 * auth: the callable's request.auth. Creates accounts/{uid} once; calling again
 * changes nothing (so consent, once given, is never rewritten by the app).
 * → { status, created }
 */
async function completeSignUp(auth, data, deps) {
  if (!auth || !auth.uid) throw new RequestError('unauthenticated', 'Sign in first.');
  const email = L.normaliseEmail(auth.token && auth.token.email);
  if (!email) throw new RequestError('failed-precondition', 'Accounts need an email address.');
  const { profile } = validateSignUp(data, deps.places);

  const ref = deps.db.doc(`accounts/${auth.uid}`);
  const existing = await deps.db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (snap.exists) return snap.data();
    tx.set(ref, {
      email,
      status: L.STATUS.UNVERIFIED,
      role: 'teacher',
      reviewer: false,
      profile,
      consentAt: deps.timestamp(),
      policyVersion: SIGNUP.policyVersion,
      createdAt: deps.timestamp(),
      claimsVersion: 0,
    });
    return null;
  });
  if (existing) return { status: existing.status, created: false };

  await syncClaims(deps, auth.uid);
  deps.log(`accounts: ${auth.uid} signed up (unverified)`);
  return { status: L.STATUS.UNVERIFIED, created: true };
}

/**
 * The app calls this after the person says they confirmed their email, and at start.
 * Moves "unverified" → "pending" once Firebase Auth says the email is confirmed.
 * Anyone with a confirmed email on config/adminEmails becomes an approved admin
 * (also an emergency admin who was suspended or demoted).
 * deps.onNewRequest(uid, name): optional, told about each new pending request (push
 * notifications to admins, Phase 5).
 * → { status } (null when there is no account: the app shows the rest of sign-up)
 */
async function syncMyAccount(auth, deps) {
  if (!auth || !auth.uid) throw new RequestError('unauthenticated', 'Sign in first.');
  const uid = auth.uid;
  const ref = deps.db.doc(`accounts/${uid}`);
  const snap = await ref.get();
  if (!snap.exists) return { status: null };
  const account = snap.data();

  const user = await deps.auth.getUser(uid);
  if (!user || !user.emailVerified) return { status: account.status };

  const isAdmin = account.status === L.STATUS.APPROVED && account.role === 'admin';
  if (!isAdmin && await isAdminEmail(deps, user.email)) {
    await promoteToAdmin(deps, uid, VIA);
    return { status: L.STATUS.APPROVED };
  }

  if (account.status !== L.STATUS.UNVERIFIED) return { status: account.status };
  const moved = await deps.db.runTransaction(async (tx) => {
    const now = await tx.get(ref);
    if (!now.exists || !L.canTransition(now.data().status, L.STATUS.PENDING)) return false;
    tx.update(ref, { status: L.STATUS.PENDING, verifiedAt: deps.timestamp() });
    return true;
  });
  if (moved) {
    await syncClaims(deps, uid);
    deps.log(`accounts: ${uid} confirmed their email (pending)`);
    if (deps.onNewRequest) await deps.onNewRequest(uid, L.displayNameOf(account));
  }
  return { status: L.STATUS.PENDING };
}

module.exports = { SIGNUP, validateSignUp, completeSignUp, syncMyAccount };
