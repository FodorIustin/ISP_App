// What functions/index.js tells the deploy, for settings that only fail in production.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

process.env.GCLOUD_PROJECT = process.env.GCLOUD_PROJECT || 'demo-ispapp';
process.env.FIREBASE_CONFIG = process.env.FIREBASE_CONFIG
  || JSON.stringify({ projectId: 'demo-ispapp', databaseURL: 'https://demo-ispapp-default-rtdb.firebaseio.com' });
const fns = require('../index.js');

const MAP_FUNCTIONS = ['onPresenceChanged', 'recountMapTeachers', 'reconcileMapStats',
  'onMapPrivacyWritten', 'refreshMapCountry'];

test('scheduled functions use a full service account address (Cloud Scheduler refuses "name@")', () => {
  const scheduled = Object.entries(fns).filter(([, f]) => f.__endpoint && f.__endpoint.scheduleTrigger);
  assert.deepEqual(scheduled.map(([n]) => n).sort(), ['reconcileMapStats', 'recountMapTeachers']);
  for (const [name, f] of scheduled) {
    assert.match(f.__endpoint.serviceAccountEmail, /^[a-z0-9-]+@[a-z0-9-]+\.iam\.gserviceaccount\.com$/, name);
  }
});

test('every map function runs as isp-functions', () => {
  for (const name of MAP_FUNCTIONS) {
    assert.equal(fns[name].__endpoint.serviceAccountEmail,
      'isp-functions@ispapp-9f09d.iam.gserviceaccount.com', name);
  }
});

test('the accounts trigger runs as isp-functions (full address)', () => {
  assert.equal(fns.onAdminEmailsWritten.__endpoint.serviceAccountEmail,
    'isp-functions@ispapp-9f09d.iam.gserviceaccount.com');
});
