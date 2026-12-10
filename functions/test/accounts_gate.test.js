// The callables only members may use refuse anyone who is not an approved member,
// before doing any work (functions/index.js approvedUid). Runs the real exported
// functions with hand-made requests; nothing reaches Firebase.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

process.env.GCLOUD_PROJECT = process.env.GCLOUD_PROJECT || 'demo-ispapp';
process.env.FIREBASE_CONFIG = process.env.FIREBASE_CONFIG
  || JSON.stringify({ projectId: 'demo-ispapp', databaseURL: 'https://demo-ispapp-default-rtdb.firebaseio.com' });
const fns = require('../index.js');

const GATED = ['requestTranslation', 'publishDocument', 'deleteDocument', 'refreshMapCountry'];
const req = (token) => ({ auth: { uid: 'u1', token: { uid: 'u1', ...token } }, data: {} });

const NOT_MEMBERS = {
  'no claims (signed up before accounts existed)': { email_verified: true },
  unverified: { status: 'unverified', role: 'teacher', email_verified: false },
  pending: { status: 'pending', role: 'teacher', email_verified: true },
  suspended: { status: 'suspended', role: 'teacher', email_verified: true },
  'approved claim but email not confirmed': { status: 'approved', role: 'teacher', email_verified: false },
};

for (const name of GATED) {
  for (const [who, token] of Object.entries(NOT_MEMBERS)) {
    test(`${name} refuses: ${who}`, async () => {
      await assert.rejects(fns[name].run(req(token)), (e) => e.code === 'permission-denied');
    });
  }

  test(`${name}: not signed in is still "unauthenticated"`, async () => {
    await assert.rejects(fns[name].run({ data: {} }), (e) => e.code === 'unauthenticated');
  });
}
