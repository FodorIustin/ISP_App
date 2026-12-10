// World map, end to end in the Firebase Emulator Suite (Auth, Firestore, Realtime
// Database, Functions). Run with scripts/test-map-emulators.sh, never directly.
// Project "demo-ispapp": a demo project only exists in the emulators, so nothing
// here can reach the real project.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const admin = require('firebase-admin');
const mapStore = require('../map/store');
const { FieldValue } = require('firebase-admin/firestore');
const { normalisePrivacy } = require('../map/logic');

const PROJECT = process.env.GCLOUD_PROJECT || 'demo-ispapp';
const FS = process.env.FIRESTORE_EMULATOR_HOST;
const RTDB = process.env.FIREBASE_DATABASE_EMULATOR_HOST;
const NS = `${PROJECT}-default-rtdb`;
if (!FS || !RTDB) throw new Error('run me with scripts/test-map-emulators.sh');

admin.initializeApp({ projectId: PROJECT, databaseURL: `https://${NS}.firebaseio.com` });
const db = admin.firestore();
const rtdb = admin.database();

const CITY = { buc: '1159151263', cluj: '1159147889', pp: '1159151127' };
let privacy = normalisePrivacy(null);
const deps = {
  places: require('../map/places.json'),
  privacy: async () => privacy,
  timestamp: () => FieldValue.serverTimestamp(),
};

async function waitFor(what, fn, ms = 20000) {
  const end = Date.now() + ms;
  let last;
  while (Date.now() < end) {
    last = await fn();
    if (last) return last;
    await new Promise((r) => setTimeout(r, 200));
  }
  throw new Error(`timed out waiting for ${what} (last: ${JSON.stringify(last)})`);
}
const data = async (path) => {
  const s = await db.doc(path).get();
  if (!s.exists) return null;
  const { updatedAt, publicSig, ...rest } = s.data(); // eslint-disable-line no-unused-vars
  return rest;
};

// an unsigned ID token: the emulators accept it, real Firebase never would. An approved
// member's claims (accounts): the map's callable refuses anyone else.
function token(uid) {
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  return `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    iss: `https://securetoken.google.com/${PROJECT}`, aud: PROJECT, sub: uid, user_id: uid,
    iat: now, exp: now + 3600, auth_time: now, firebase: { sign_in_provider: 'custom', identities: {} },
    email_verified: true, status: 'approved', role: 'teacher', reviewer: false,
  })}.`;
}
const fsGet = (path, uid) => fetch(
  `http://${FS}/v1/projects/${PROJECT}/databases/(default)/documents/${path}`,
  { headers: uid ? { Authorization: `Bearer ${token(uid)}` } : {} },
).then((r) => r.status);
const rtdbReq = (method, path, uid, body) => fetch(
  `http://${RTDB}/${path}.json?ns=${NS}&auth=${token(uid)}`,
  { method, body: body === undefined ? undefined : JSON.stringify(body) },
).then((r) => r.status);

test.before(async () => {
  await fetch(`http://${FS}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
  await rtdb.ref().set(null);
  const users = {
    // Romania: 3 in Bucharest, 2 in Cluj, 1 without city, 1 with a city id that does
    // not exist (counts as no city)
    u1: { country: 'Romania', countryCode: 'RO', cityId: CITY.buc },
    u2: { country: 'Romania', countryCode: 'RO', cityId: CITY.buc },
    u3: { country: 'Romania', countryCode: 'RO', cityId: CITY.buc },
    u4: { country: 'Romania', countryCode: 'RO', cityId: CITY.cluj },
    u5: { country: 'Romania', countryCode: 'RO', cityId: CITY.cluj },
    u6: { country: 'Romania', countryCode: 'RO', cityId: null },
    u7: { country: 'Romania', countryCode: 'RO', cityId: 'made-up' },
    // Mongolia: 2, not backfilled (no countryCode): counted from the English name
    m1: { country: 'Mongolia' },
    m2: { country: 'Mongolia' },
    // Cambodia: 4 in Phnom Penh
    k1: { country: 'Cambodia', countryCode: 'KH', cityId: CITY.pp },
    k2: { country: 'Cambodia', countryCode: 'KH', cityId: CITY.pp },
    k3: { country: 'Cambodia', countryCode: 'KH', cityId: CITY.pp },
    k4: { country: 'Cambodia', countryCode: 'KH', cityId: CITY.pp },
  };
  const batch = db.batch();
  for (const [uid, u] of Object.entries(users)) batch.set(db.doc(`users/${uid}`), { name: uid, status: 'approved', ...u });
  batch.set(db.doc('config/translation'), { languages: [] });
  await batch.commit();
});

test.after(async () => {
  await rtdb.goOffline();
  await admin.app().delete();
});

test('hourly recount: every city with a teacher is listed (default minCityCount 1)', async () => {
  const r = await mapStore.recountTeachers(db, deps);
  assert.equal(r.users, 13);
  assert.deepEqual(await data('mapStats/RO'),
    { teachers: 7, online: 0, cities: { [CITY.buc]: 3, [CITY.cluj]: 2 }, otherCities: 2 });
  assert.deepEqual(await data('mapStats/KH'),
    { teachers: 4, online: 0, cities: { [CITY.pp]: 4 }, otherCities: 0 });
  assert.deepEqual(await data('mapStats/MN'),
    { teachers: 2, online: 0, cities: {}, otherCities: 2 });
  // private counters keep the raw numbers
  assert.deepEqual((await data('mapStatsPrivate/RO')).cities, { [CITY.buc]: 3, [CITY.cluj]: 2 });
  // second run: nothing changed, nothing written
  assert.equal((await mapStore.recountTeachers(db, deps)).changed, 0);
});

test('sensitive countries, and a higher city threshold (config/mapPrivacy trigger)', async () => {
  await db.doc('config/mapPrivacy').set({ sensitiveCountries: ['MN', 'KH'], minCityCount: 3 });
  // onMapPrivacyWritten runs in the Functions emulator and republishes everything
  const mn = await waitFor('MN republished', async () => {
    const d = await data('mapStats/MN');
    return d && d.teachersLabel ? d : null;
  });
  assert.deepEqual(mn, { teachersLabel: 'fewer_than_3' });
  assert.deepEqual(await data('mapStats/KH'), { teachers: 4 });
  // raised to 3 by ISP: Cluj (2) folds into otherCities, without an app update
  assert.deepEqual(await data('mapStats/RO'),
    { teachers: 7, online: 0, cities: { [CITY.buc]: 3 }, otherCities: 4 });
  // back to normal for the next tests
  await db.doc('config/mapPrivacy').set({ sensitiveCountries: [], minCityCount: 1 });
  await waitFor('KH public again', async () => ((await data('mapStats/KH')) || {}).online === 0);
});

test('one user on two devices: offline only when both are gone', async () => {
  const ts = admin.database.ServerValue.TIMESTAMP;
  const status = rtdb.ref('status/u1');
  const online = async () => ((await data('mapStatsPrivate/RO')) || {}).online;
  const processed = async (at) => waitFor('event processed', async () =>
    ((await data('presence/u1')) || {}).lastChanged >= at);

  await status.update({ 'connections/phone': true, lastChanged: ts });
  await waitFor('u1 online', async () => (await online()) === 1);
  assert.equal((await data('mapStats/RO')).online, 1);

  await status.update({ 'connections/tablet': true, lastChanged: ts });
  await processed((await status.child('lastChanged').get()).val());
  assert.equal(await online(), 1, 'a second device does not count twice');

  await status.update({ 'connections/phone': null, lastChanged: ts });
  await processed((await status.child('lastChanged').get()).val());
  assert.equal(await online(), 1, 'still online on the tablet');

  await status.update({ 'connections/tablet': null, lastChanged: ts });
  await waitFor('u1 offline', async () => (await online()) === 0);
  assert.equal((await data('mapStats/RO')).online, 0);
  assert.equal((await data('presence/u1')).online, false);
});

test('a country just marked sensitive stays hidden when someone comes online', async () => {
  // onPresenceChanged has already run (earlier tests), so a privacy list it kept in
  // memory would be the old one: it must use the list as it is now
  const ts = admin.database.ServerValue.TIMESTAMP;
  await db.doc('config/mapPrivacy').set({ sensitiveCountries: ['KH'], minCityCount: 1 });
  await waitFor('KH restricted', async () => {
    const d = await data('mapStats/KH');
    return d && d.online === undefined;
  });
  await rtdb.ref('status/k2').update({ 'connections/a': true, lastChanged: ts });
  await waitFor('k2 counted', async () => (await data('mapStatsPrivate/KH')).online === 1);
  assert.deepEqual(await data('mapStats/KH'), { teachers: 4 });
  // back to normal for the next tests
  await rtdb.ref('status/k2').update({ 'connections/a': null, lastChanged: ts });
  await waitFor('k2 gone', async () => (await data('mapStatsPrivate/KH')).online === 0);
  await db.doc('config/mapPrivacy').set({ sensitiveCountries: [], minCityCount: 1 });
  await waitFor('KH public again', async () => (await data('mapStats/KH')).online === 0);
});

test('out-of-order events are ignored', async () => {
  const apply = (s) => mapStore.applyPresenceEvent(db, 'u2', s, deps);
  assert.equal(await apply({ connections: { x: true }, lastChanged: 2000 }), 'online');
  // an older "offline" arriving late changes nothing
  assert.equal(await apply({ lastChanged: 1000 }), 'stale');
  assert.equal((await data('mapStatsPrivate/RO')).online, 1);
  // a newer "online" of another device: same state, only the time moves
  assert.equal(await apply({ connections: { x: true, y: true }, lastChanged: 3000 }), 'same');
  // an "offline" older than that one is stale too
  assert.equal(await apply({ lastChanged: 2500 }), 'stale');
  assert.equal(await apply({ lastChanged: 4000 }), 'offline');
  assert.equal((await data('mapStatsPrivate/RO')).online, 0);
});

test('nightly reconcile fixes a broken counter', async () => {
  await mapStore.applyPresenceEvent(db, 'k1', { connections: { a: true }, lastChanged: 5000 }, deps);
  // break things on purpose
  await db.doc('mapStatsPrivate/RO').set({ teachers: 1, online: 42, cities: {}, publicSig: 'x' });
  await db.doc('mapStats/RO').set({ teachers: 999 });
  await db.doc('mapStats/ZZ').set({ teachers: 5 }); // a country with nobody

  const r = await mapStore.reconcileAll(db, deps);
  assert.equal(r.users, 13);
  assert.deepEqual(await data('mapStats/RO'),
    { teachers: 7, online: 0, cities: { [CITY.buc]: 3, [CITY.cluj]: 2 }, otherCities: 2 });
  assert.equal((await data('mapStatsPrivate/RO')).online, 0);
  assert.equal((await data('mapStats/KH')).online, 1, 'online recomputed from presence');
  assert.equal(await data('mapStats/ZZ'), null, 'empty country removed');
});

test('Firestore rules: only mapStats is readable, and only when signed in', async () => {
  assert.equal(await fsGet('mapStats/RO', 'u1'), 200);
  assert.equal(await fsGet('mapStats/RO', null), 403);
  assert.equal(await fsGet('mapStatsPrivate/RO', 'u1'), 403);
  assert.equal(await fsGet('presence/u1', 'u1'), 403, 'not even your own presence');
  assert.equal(await fsGet('config/mapPrivacy', 'u1'), 403);
  assert.equal(await fsGet('config/translation', 'u1'), 200, 'other config still readable');
});

test('Realtime Database rules: only your own /status/{uid}', async () => {
  assert.equal(await rtdbReq('PUT', 'status/u9/connections/c1', 'u9', true), 200);
  assert.equal(await rtdbReq('GET', 'status/u9', 'u9'), 200);
  assert.equal(await rtdbReq('GET', 'status/u1', 'u9'), 401, 'cannot read someone else');
  assert.equal(await rtdbReq('PUT', 'status/u1/connections/c1', 'u9', true), 401, 'cannot write someone else');
  // a value the rules reject is reported as "permission denied" too
  assert.equal(await rtdbReq('PUT', 'status/u9/name', 'u9', 'x'), 401, 'no other fields');
  assert.equal(await rtdbReq('PUT', 'status/u9/lastChanged', 'u9', Date.now() + 3600e3), 401, 'no future times');
  assert.equal(await rtdbReq('PUT', 'status/u9/connections/c2', 'u9', 'yes'), 401, 'connections are true');
  assert.equal(await rtdbReq('PUT', 'status/u9/connections/c3', 'u9', false), 401, 'not even false');
  assert.equal(await rtdbReq('GET', 'status', 'u9'), 401, 'cannot list everyone');
});

// instant pins: the deployed callable, through the Functions emulator
const callRefresh = (uid, data = {}) => fetch(
  `http://127.0.0.1:5001/${PROJECT}/us-central1/refreshMapCountry`,
  { method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(uid ? { Authorization: `Bearer ${token(uid)}` } : {}) },
    body: JSON.stringify({ data }) },
).then(async (r) => ({ status: r.status, body: await r.json() }));

test('instant pins: a teacher moves city, the pin moves within the call', async () => {
  await db.doc('users/u6').update({ cityId: CITY.cluj });
  const r = await callRefresh('u6');
  assert.equal(r.status, 200, JSON.stringify(r.body));
  assert.deepEqual(r.body.result, { countries: ['RO'] });
  assert.deepEqual((await data('mapStats/RO')).cities, { [CITY.buc]: 3, [CITY.cluj]: 3 });

  // again within the minute: refused, nothing recounted
  const again = await callRefresh('u6');
  assert.equal(again.status, 429);
  assert.equal(again.body.error.status, 'RESOURCE_EXHAUSTED');

  // moving country: the country left is recounted too (server memory, not the app)
  await db.doc('users/k4').update({ country: 'Romania', countryCode: 'RO', cityId: CITY.buc });
  const moved = await callRefresh('k4', { previousCountryCode: 'KH' });
  assert.deepEqual(moved.body.result, { countries: ['RO', 'KH'] });
  assert.equal((await data('mapStats/RO')).teachers, 8);
  assert.equal((await data('mapStats/KH')).teachers, 3);

  // not signed in: refused; the app can't read the throttle records
  assert.equal((await callRefresh(null)).status, 401);
  assert.equal(await fsGet('mapRefresh/u6', 'u6'), 403);

  // put things back for anything after this
  await db.doc('users/u6').update({ cityId: null });
  await db.doc('users/k4').update({ country: 'Cambodia', countryCode: 'KH', cityId: CITY.pp });
  await mapStore.reconcileAll(db, deps);
});
