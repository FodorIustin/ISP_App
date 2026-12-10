// Starter / emergency admins: config/adminEmails { emails: ["someone@…", …] }.
// Edited only in the Firebase console (the app can't read or write it at all).
//
//  - When the list is written, every listed person who already has a confirmed email
//    becomes an approved admin (applyAdminEmails, from the trigger in index.js).
//  - Someone listed who has not confirmed their email yet becomes an admin the moment
//    they do (syncMyAccount asks isAdminEmail, Phase 2).
//  - Taking an email OFF the list changes nothing: that person stays an admin until
//    another admin changes their role in the app.
'use strict';

const L = require('./logic');
const { promoteToAdmin } = require('./store');

const VIA = 'config/adminEmails';

/** Whether an email is on the list right now (read fresh, never cached). */
async function isAdminEmail(deps, email) {
  const e = L.normaliseEmail(email);
  if (!e) return false;
  const snap = await deps.db.doc('config/adminEmails').get();
  return L.adminEmailsOf(snap.exists ? snap.data() : null).has(e);
}

/**
 * The list changed: promote everyone on it who can be promoted now.
 * → [{ email, outcome }] with outcome 'promoted' | 'already-admin' | 'no-sign-up' |
 *   'no-account' | 'not-verified' (the last ones are picked up later, see above)
 */
async function applyAdminEmails(deps, raw) {
  const out = [];
  for (const email of L.adminEmailsOf(raw)) {
    const user = await deps.auth.getUserByEmail(email);
    let outcome;
    if (!user) outcome = 'no-account';
    else if (!user.emailVerified) outcome = 'not-verified';
    else outcome = await promoteToAdmin(deps, user.uid, VIA);
    out.push({ email, outcome });
  }
  return out;
}

module.exports = { VIA, isAdminEmail, applyAdminEmails };
