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

module.exports = {
  STATUS, STATUSES, ROLES, TRANSITIONS, LOG_ACTIONS, SETTINGS,
  canTransition, claimsFor, isApprovedToken, isAdminToken, memberUid, normaliseEmail, adminEmailsOf,
  newPublicProfile, displayNameOf, logEntry,
};
