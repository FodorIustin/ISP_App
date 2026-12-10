// Accounts: pure rules (no Firebase), so the tests run without anything else.
//
// Where an account lives (docs/accounts.md):
//   accounts/{uid}       PRIVATE. The person reads their own, admins read all, only Cloud
//                        Functions write. { email, status, role, reviewer, profile,
//                        consentAt, policyVersion, createdAt, verifiedAt, approvedAt,
//                        approvedBy, claimsVersion }
//   users/{uid}          PUBLIC profile, created by the server only when the person is
//                        approved (so lists of members never show anyone else).
//                        `status` here is a server-only copy ('approved' | 'suspended').
//   adminLog/{id}        who did what to whom, and when. Admins read it; only the server
//                        writes it.
//   config/adminEmails   { emails: [...] } starter / emergency admins. No app access at
//                        all; edited only in the Firebase console.
//
// The same status, role and reviewer flag are also in the person's sign-in token
// (custom claims). Security rules trust only the token, never a document the app could
// have written.
'use strict';

const STATUS = Object.freeze({
  UNVERIFIED: 'unverified', // signed up, email link not clicked yet
  PENDING: 'pending',       // email confirmed, waiting for an admin
  APPROVED: 'approved',
  SUSPENDED: 'suspended',
  // "declined" is not a status: a declined person is deleted
});
const STATUSES = Object.freeze(Object.values(STATUS));

const ROLES = Object.freeze(['teacher', 'leader', 'admin']); // lowest to highest

// The only moves between statuses. Anything else is refused.
const TRANSITIONS = Object.freeze({
  unverified: ['pending'],
  pending: ['approved'],
  approved: ['suspended'],
  suspended: ['approved'],
});

// What the admin log may record. Nothing personal goes in `details` (after a deletion
// the log keeps only uid, display name, action and date).
const LOG_ACTIONS = Object.freeze([
  'approve', 'decline', 'set_role', 'set_reviewer', 'suspend', 'unsuspend', 'remove',
  'make_admin', 'set_sensitive_countries', 'delete_own_account',
]);

const SETTINGS = Object.freeze({
  unverifiedDays: 7, // accounts whose email is not confirmed by then are deleted
});

function canTransition(from, to) {
  return (TRANSITIONS[from] || []).includes(to);
}

/** The custom claims for an account (they replace any claims the user had). */
function claimsFor(account) {
  if (!account || !STATUSES.includes(account.status)) return {};
  return {
    status: account.status,
    role: ROLES.includes(account.role) ? account.role : 'teacher',
    reviewer: account.reviewer === true,
  };
}

/**
 * Whether a decoded sign-in token belongs to an approved member: approved status in
 * the claims AND a confirmed email (a claim alone is not enough).
 */
function isApprovedToken(token) {
  return !!token && token.status === STATUS.APPROVED && token.email_verified === true;
}

function isAdminToken(token) {
  return isApprovedToken(token) && token.role === 'admin';
}

/**
 * The uid of an approved member from a callable's `request.auth`, or an error with a
 * callable error code: 'unauthenticated' (not signed in) or 'permission-denied'.
 */
function memberUid(auth) {
  const fail = (code, message) => Object.assign(new Error(message), { code });
  if (!auth || !auth.uid) throw fail('unauthenticated', 'Sign in first.');
  if (!isApprovedToken(auth.token)) throw fail('permission-denied', 'Your account is not approved.');
  return auth.uid;
}

/** Emails are compared trimmed and lower-case. '' for anything that is not an email. */
function normaliseEmail(email) {
  if (typeof email !== 'string') return '';
  const e = email.trim().toLowerCase();
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e) ? e : '';
}

/** config/adminEmails data → Set of normalised emails (bad entries are ignored). */
function adminEmailsOf(raw) {
  const list = raw && Array.isArray(raw.emails) ? raw.emails : [];
  return new Set(list.map(normaliseEmail).filter(Boolean));
}

/**
 * The public users/{uid} document made from an account when it is first approved.
 * Same fields the app wrote before accounts existed, plus the server-only status copy.
 */
function newPublicProfile(uid, account, createdAt) {
  const p = account.profile || {};
  return {
    uid,
    name: p.name || '',
    country: p.country || '',
    countryCode: p.countryCode || null,
    cityId: p.cityId || null,
    language: p.language || 'English',
    photoUrl: null,
    points: 0,
    status: STATUS.APPROVED,
    createdAt,
  };
}

/** A display name for the log, never empty. */
function displayNameOf(account) {
  const name = account && account.profile && account.profile.name;
  return typeof name === 'string' && name.trim() ? name.trim() : '(no name)';
}

/**
 * One admin log entry. actor/target: { uid, name } (actor null = the system, e.g.
 * config/adminEmails). Throws on an unknown action, so a typo can't reach the log.
 */
function logEntry(action, actor, target, details = {}) {
  if (!LOG_ACTIONS.includes(action)) throw new Error(`unknown log action: ${action}`);
  return {
    action,
    actorUid: actor ? actor.uid : null,
    actorName: actor ? actor.name : 'system',
    targetUid: target ? target.uid : null,
    targetName: target ? target.name : null,
    details,
  };
}

// ── admin actions ───────────────────────────────────────────────────────────

const ADMIN_ACTIONS = Object.freeze(['approve', 'decline', 'set_role', 'set_reviewer', 'suspend',
  'unsuspend', 'remove']);

const refuse = (code, message) => Object.assign(new Error(message), { code });

/**
 * Whether an admin may do [action] to [target] now. Throws an error with a callable
 * error code, or returns nothing.
 *   actorUid          the admin doing it (already checked to be an approved admin)
 *   target            { uid, status, role } of the account acted on
 *   approvedAdminUids every approved admin right now (read in the same transaction)
 *   value             set_role: the new role; set_reviewer: true / false
 * The last approved admin can never be removed, suspended or demoted, not even by
 * themselves: there must always be someone who can approve people.
 */
function checkAdminAction({ action, actorUid, target, approvedAdminUids, value }) {
  if (!ADMIN_ACTIONS.includes(action)) throw refuse('invalid-argument', 'Unknown action.');
  const self = target.uid === actorUid;
  const isApprovedAdmin = target.status === STATUS.APPROVED && target.role === 'admin';
  const othersLeft = approvedAdminUids.filter((u) => u !== target.uid).length;
  const lastAdminGuard = () => {
    if (isApprovedAdmin && othersLeft === 0) {
      throw refuse('failed-precondition', 'This is the last admin. Make someone else an admin first.');
    }
  };
  const needStatus = (...allowed) => {
    if (!allowed.includes(target.status)) {
      throw refuse('failed-precondition', `Not possible for an account that is ${target.status}.`);
    }
  };

  switch (action) {
    case 'approve':
      needStatus(STATUS.PENDING);
      return;
    case 'decline':
      needStatus(STATUS.PENDING, STATUS.UNVERIFIED);
      return;
    case 'set_role':
      needStatus(STATUS.APPROVED, STATUS.SUSPENDED);
      if (!ROLES.includes(value)) throw refuse('invalid-argument', 'Unknown role.');
      if (value === target.role) throw refuse('failed-precondition', 'They already have this role.');
      if (target.role === 'admin') lastAdminGuard();
      return;
    case 'set_reviewer':
      needStatus(STATUS.APPROVED, STATUS.SUSPENDED);
      if (typeof value !== 'boolean') throw refuse('invalid-argument', 'reviewer must be true or false.');
      return;
    case 'suspend':
      if (self) throw refuse('failed-precondition', "You can't suspend yourself.");
      needStatus(STATUS.APPROVED);
      lastAdminGuard();
      return;
    case 'unsuspend':
      needStatus(STATUS.SUSPENDED);
      return;
    case 'remove':
      if (self) throw refuse('failed-precondition', 'To delete your own account, use Delete my account.');
      lastAdminGuard();
      return;
    default:
      throw refuse('invalid-argument', 'Unknown action.');
  }
}

/** Delete my account: refused only for the last approved admin. */
function checkDeleteOwn({ account, uid, approvedAdminUids }) {
  if (account && account.status === STATUS.APPROVED && account.role === 'admin'
      && approvedAdminUids.filter((u) => u !== uid).length === 0) {
    throw refuse('failed-precondition',
      'You are the last admin. Make someone else an admin before deleting your account.');
  }
}

/** The status an admin action leaves the account in (null = the account is deleted). */
function statusAfter(action, before) {
  const after = {
    approve: STATUS.APPROVED, unsuspend: STATUS.APPROVED, suspend: STATUS.SUSPENDED,
    decline: null, remove: null,
  };
  return action in after ? after[action] : before; // (`??` would turn null back into before)
}

module.exports = {
  STATUS, STATUSES, ROLES, TRANSITIONS, LOG_ACTIONS, SETTINGS,
  canTransition, claimsFor, isApprovedToken, isAdminToken, memberUid, normaliseEmail, adminEmailsOf,
  newPublicProfile, displayNameOf, logEntry,
  ADMIN_ACTIONS, checkAdminAction, checkDeleteOwn, statusAfter,
};
