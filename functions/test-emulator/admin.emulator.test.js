// Accounts, Phase 3, end to end in the emulators: the admin callables (approve, roles,
// reviewer, suspend, remove, decline), "delete my account", everything a deletion
// removes (and keeps), and the nightly clean-up.
// Run with scripts/test-map-emulators.sh (it runs every test-emulator/*.test.js).
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const admin = require('firebase-admin');
const { FieldValue, Timestamp } = require('firebase-admin/firestore');
const { cleanupAccounts } = require('../accounts/cleanup');
const { deleteAccountData } = require('../accounts/delete');
const mapStore = require('../map/store');
const mapLogic = require('../map/logic');

const PROJECT = process.env.GCLOUD_PROJECT || 'demo-ispapp';
const FS = process.env.FIRESTORE_EMULATOR_HOST;
const RTDB = process.env.FIREBASE_DATABASE_EMULATOR_HOST;
// the namespace the Functions emulator's admin.database() uses (FIREBASE_CONFIG.databaseURL
// there is ?ns=<project>); in production both are the one default database
const NS = PROJECT;
const BUCKET = `${PROJECT}.appspot.com`;
if (!FS || !RTDB || !process.env.FIREBASE_STORAGE_EMULATOR_HOST) {
  throw new Error('run me with scripts/test-map-emulators.sh');
}

const app = admin.initializeApp({ projectId: PROJECT, databaseURL: `https://${NS}.firebaseio.com`,
  storageBucket: BUCKET }, 'admin-test');
const db = app.firestore();
const auth = app.auth();
const rtdb = app.database();
const bucket = app.storage().bucket();
const places = require('../map/places.json');

const RUN = Date.now().toString(36);
const id = (n) => `${n}${RUN}`;
const BUC = '1159151263';

// ── people ─────────────────────────────────────────────────────────────────
// Tokens like the Auth emulator's, unsigned (the Functions emulator accepts them), so a
// test can say exactly what the token claims and when the person signed in.
function token(uid, claims, authTime = Math.floor(Date.now() / 1000)) {
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  return `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    iss: `https://securetoken.google.com/${PROJECT}`, aud: PROJECT, sub: uid, user_id: uid,
    iat: now, exp: now + 3600, auth_time: authTime, firebase: { sign_in_provider: 'password', identities: {} },
    email: `${uid}@example.com`, email_verified: true, ...claims,
  })}.`;
}
const ADMIN_CLAIMS = { status: 'approved', role: 'admin', reviewer: false };
const TEACHER_CLAIMS = { status: 'approved', role: 'teacher', reviewer: false };

async function call(name, uid, data = {}, claims = ADMIN_CLAIMS, authTime) {
  const r = await fetch(`http://127.0.0.1:5001/${PROJECT}/us-central1/${name}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json',
      ...(uid ? { Authorization: `Bearer ${token(uid, claims, authTime)}` } : {}) },
    body: JSON.stringify({ data }),
  });
  const body = await r.json();
  return { status: r.status, result: body.result, error: body.error && body.error.status };
}

async function person(key, { status = 'approved', role = 'teacher', name, cityId = null, verified = true,
  createdAt = Timestamp.now() } = {}) {
  const uid = id(key);
  await auth.createUser({ uid, email: `${uid}@example.com`, emailVerified: verified, password: 'emulator1' });
  const profile = { name: name || key, country: 'Romania', countryCode: 'RO', cityId, language: 'English' };
  await db.doc(`accounts/${uid}`).set({ email: `${uid}@example.com`, status, role, reviewer: false, profile,
    consentAt: createdAt, policyVersion: 'test', createdAt, claimsVersion: 0 });
  if (status === 'approved' || status === 'suspended') {
    await db.doc(`users/${uid}`).set({ uid, name: profile.name, country: 'Romania', countryCode: 'RO',
      cityId, status, points: 0 });
    await auth.setCustomUserClaims(uid, { status, role, reviewer: false });
  }
  return uid;
}

const exists = async (path) => (await db.doc(path).get()).exists;
const fileExists = async (path) => (await bucket.file(path).exists())[0];
const authExists = (uid) => auth.getUser(uid).then(() => true, () => false);
const claimsOf = async (uid) => (await auth.getUser(uid)).customClaims;
const logFor = async (uid) => (await db.collection('adminLog').where('targetUid', '==', uid).get())
  .docs.map((d) => d.data()).sort((a, b) => a.at.toMillis() - b.at.toMillis());
const roTeachers = async () => {
  const s = await db.doc('mapStats/RO').get();
  return s.exists ? s.data().teachers : 0;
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

let ADMIN;
test.before(async () => {
  await fetch(`http://${FS}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
  await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/accounts`,
    { method: 'DELETE' });
  await db.doc('config/mapPrivacy').set({ sensitiveCountries: [], minCityCount: 1 });
  ADMIN = await person('admin', { role: 'admin', name: 'Test Admin' });
});

test.after(async () => {
  await rtdb.goOffline();
  await app.delete();
});

// ── who may call ───────────────────────────────────────────────────────────

test('admin callables: only approved admins (token AND account as it is now)', async () => {
  const pia = await person('pia1', { status: 'pending' });
  const ana = await person('ana1');
  assert.equal((await call('approveAccount', null, { uid: pia })).error, 'UNAUTHENTICATED');
  assert.equal((await call('approveAccount', ana, { uid: pia }, TEACHER_CLAIMS)).error, 'PERMISSION_DENIED');
  assert.equal((await call('approveAccount', pia, { uid: pia }, { status: 'pending', role: 'admin' })).error,
    'PERMISSION_DENIED');
  // a token that still says admin, but the account was demoted a minute ago
  assert.equal((await call('approveAccount', ana, { uid: pia }, ADMIN_CLAIMS)).error, 'PERMISSION_DENIED');
  assert.equal((await call('setSensitiveCountries', ana, { countries: [] }, TEACHER_CLAIMS)).error, 'PERMISSION_DENIED');
  assert.equal((await call('approveAccount', ADMIN, {})).error, 'INVALID_ARGUMENT');
  assert.equal((await call('approveAccount', ADMIN, { uid: id('nobody') })).error, 'NOT_FOUND');
  assert.equal((await db.doc(`accounts/${pia}`).get()).data().status, 'pending', 'nothing changed');
});

// ── approve, roles, reviewer, suspend ──────────────────────────────────────

test('approve: the person appears on the map at once, with claims, a public profile and a log entry', async () => {
  await mapStore.recountCountry(db, 'RO', mapDeps());
  const before = await roTeachers();
  const pia = await person('pia2', { status: 'pending', name: 'Pia Pending', cityId: BUC });
  const r = await call('approveAccount', ADMIN, { uid: pia });
  assert.deepEqual(r.result, { uid: pia, status: 'approved' });

  const acc = (await db.doc(`accounts/${pia}`).get()).data();
  assert.equal(acc.status, 'approved');
  assert.equal(acc.approvedBy, ADMIN);
  assert.ok(acc.approvedAt);
  assert.deepEqual(await claimsOf(pia), { status: 'approved', role: 'teacher', reviewer: false });
  const pub = (await db.doc(`users/${pia}`).get()).data();
  assert.equal(pub.name, 'Pia Pending');
  assert.equal(pub.status, 'approved');
  assert.ok(!('email' in pub), 'the email stays private');
  assert.equal(await roTeachers(), before + 1);
  const [log] = await logFor(pia);
  assert.equal(log.action, 'approve');
  assert.equal(log.actorName, 'Test Admin');
  assert.equal(log.targetName, 'Pia Pending');

  assert.equal((await call('approveAccount', ADMIN, { uid: pia })).error, 'FAILED_PRECONDITION', 'only once');
});

test('roles and the reviewer flag: claims follow, the log says from what to what', async () => {
  const ana = await person('ana2');
  assert.equal((await call('setAccountRole', ADMIN, { uid: ana, role: 'leader' })).status, 200);
  assert.deepEqual(await claimsOf(ana), { status: 'approved', role: 'leader', reviewer: false });
  assert.equal((await call('setAccountReviewer', ADMIN, { uid: ana, reviewer: true })).status, 200);
  assert.deepEqual(await claimsOf(ana), { status: 'approved', role: 'leader', reviewer: true });
  assert.equal((await db.doc(`accounts/${ana}`).get()).data().claimsVersion >= 2, true, 'the app refreshes its token');
  assert.equal((await call('setAccountRole', ADMIN, { uid: ana, role: 'owner' })).error, 'INVALID_ARGUMENT');
  assert.equal((await call('setAccountReviewer', ADMIN, { uid: ana, reviewer: 'yes' })).error, 'INVALID_ARGUMENT');
  const log = await logFor(ana);
  assert.deepEqual(log.map((l) => l.action), ['set_role', 'set_reviewer']);
  assert.deepEqual(log[0].details, { from: 'teacher', to: 'leader' });
});

test('suspend and unsuspend: off the map and back; the public profile says so', async () => {
  const ben = await person('ben2', { cityId: BUC });
  await mapStore.recountCountry(db, 'RO', mapDeps());
  const before = await roTeachers();
  assert.equal((await call('suspendAccount', ADMIN, { uid: ben })).status, 200);
  assert.equal((await claimsOf(ben)).status, 'suspended');
  assert.equal((await db.doc(`users/${ben}`).get()).data().status, 'suspended');
  assert.equal(await roTeachers(), before - 1);
  assert.equal((await call('suspendAccount', ADMIN, { uid: ben })).error, 'FAILED_PRECONDITION');
  assert.equal((await call('unsuspendAccount', ADMIN, { uid: ben })).status, 200);
  assert.equal((await claimsOf(ben)).status, 'approved');
  assert.equal(await roTeachers(), before);
  assert.deepEqual((await logFor(ben)).map((l) => l.action), ['suspend', 'unsuspend']);
});

test('the last admin can\'t demote, suspend, remove or delete themselves', async () => {
  assert.equal((await call('setAccountRole', ADMIN, { uid: ADMIN, role: 'leader' })).error, 'FAILED_PRECONDITION');
  assert.equal((await call('suspendAccount', ADMIN, { uid: ADMIN })).error, 'FAILED_PRECONDITION');
  assert.equal((await call('removeAccount', ADMIN, { uid: ADMIN })).error, 'FAILED_PRECONDITION');
  assert.equal((await call('deleteMyAccount', ADMIN)).error, 'FAILED_PRECONDITION');
  assert.equal((await claimsOf(ADMIN)).role, 'admin');
  // with a second admin, the first may step down
  const second = await person('admin2', { role: 'admin' });
  assert.equal((await call('setAccountRole', ADMIN, { uid: ADMIN, role: 'leader' })).status, 200);
  assert.equal((await call('setAccountRole', second, { uid: ADMIN, role: 'admin' })).status, 200);
  assert.equal((await call('removeAccount', ADMIN, { uid: second })).status, 200);
  assert.equal((await claimsOf(ADMIN)).role, 'admin');
});

// ── deletion: what goes and what stays ────────────────────────────────────

test('remove: everything personal goes; ISP\'s documents and the map stay right', async () => {
  const ana = await person('ana3', { name: 'Ana' });
  const ben = await person('ben3', { name: 'Ben Removed', cityId: BUC });
  await mapStore.recountCountry(db, 'RO', mapDeps());
  const before = await roTeachers();
  const direct = [ana, ben].sort().join('_');
  const jpg = Buffer.from([0xff, 0xd8, 0xff]);
  const url = (p) => `http://127.0.0.1:9199/v0/b/${BUCKET}/o/${encodeURIComponent(p)}?alt=media`;
  const t = (s) => Timestamp.fromMillis(Date.now() - 1000 * s);

  // Ben's things
  for (const p of [`users/${ben}/photo.jpg`, `chat_images/global/${ben}/1.jpg`, `chat_images/${direct}/${ana}/1.jpg`,
    `chat_images/${direct}/old.jpg`, `uploads/${ben}/draft.pdf`, `chat_images/global/${ana}/1.jpg`]) {
    await bucket.file(p).save(jpg);
  }
  await db.doc('chats/global').set({ type: 'global', lastMessage: '📷 Photo', lastMessageAt: t(1) });
  await db.doc('chats/global/messages/a1').set({ senderId: ana, text: 'Ana says hi', createdAt: t(30) });
  await db.doc('chats/global/messages/b1').set({ senderId: ben, text: '', imageUrl: url(`chat_images/global/${ben}/1.jpg`), createdAt: t(1) });
  await db.doc('chats/country_romania/messages/b2').set({ senderId: ben, text: 'only Ben here', createdAt: t(5) });
  await db.doc('chats/country_romania').set({ type: 'country', lastMessage: 'only Ben here' });
  await db.doc(`chats/${direct}`).set({ type: 'direct', participantIds: [ana, ben] });
  await db.doc(`chats/${direct}/messages/d1`).set({ senderId: ana, imageUrl: url(`chat_images/${direct}/${ana}/1.jpg`), createdAt: t(9) });
  await db.doc(`chats/${direct}/messages/d2`).set({ senderId: ben, text: 'private', createdAt: t(8) });
  await db.doc(`userProgress/${ben}_l1`).set({ userId: ben, lessonId: 'l1', completed: true });
  await db.doc(`userAnswers/${ben}_l1_0`).set({ userId: ben, lessonId: 'l1', pointsEarned: 5 });
  await db.doc(`userProgress/${ana}_l1`).set({ userId: ana, lessonId: 'l1' });
  await db.doc(`accounts/${ben}/tokens/phone`).set({ token: 'fcm' });
  await db.doc(`uploaders/${ben}`).set({ email: 'x' });
  await db.doc(`documents/${id('doc')}`).set({ status: 'published', uploadedBy: ben, title: 'Lesson plan' });
  await db.doc(`translations/${id('doc')}__fr`).set({ status: 'ready', requesters: [ben, ana] });
  await db.doc(`mapRefresh/${ben}`).set({ countryCode: 'RO' });
  await rtdb.ref(`status/${ben}`).set({ connections: { c1: true }, lastChanged: Date.now() });
  await waitFor('Ben online', async () => (await exists(`presence/${ben}`)) && (await db.doc(`presence/${ben}`).get()).data().online);

  const r = await call('removeAccount', ADMIN, { uid: ben });
  assert.deepEqual(r.result, { uid: ben, status: null }, JSON.stringify(r));

  // gone
  assert.equal(await authExists(ben), false, 'the sign-in');
  for (const p of [`accounts/${ben}`, `accounts/${ben}/tokens/phone`, `users/${ben}`, `presence/${ben}`,
    `mapRefresh/${ben}`, `uploaders/${ben}`, 'chats/global/messages/b1', 'chats/country_romania/messages/b2',
    `chats/${direct}`, `chats/${direct}/messages/d1`, `chats/${direct}/messages/d2`,
    `userProgress/${ben}_l1`, `userAnswers/${ben}_l1_0`]) {
    assert.equal(await exists(p), false, p);
  }
  assert.equal((await rtdb.ref(`status/${ben}`).get()).exists(), false, 'RTDB presence');
  for (const p of [`users/${ben}/photo.jpg`, `chat_images/global/${ben}/1.jpg`, `chat_images/${direct}/${ana}/1.jpg`,
    `chat_images/${direct}/old.jpg`, `uploads/${ben}/draft.pdf`]) {
    assert.equal(await fileExists(p), false, p);
  }
  // kept
  assert.equal(await exists('chats/global/messages/a1'), true, 'other people\'s messages in group chats');
  assert.equal(await fileExists(`chat_images/global/${ana}/1.jpg`), true);
  assert.equal(await exists(`userProgress/${ana}_l1`), true);
  const docData = (await db.doc(`documents/${id('doc')}`).get()).data();
  assert.equal(docData.title, 'Lesson plan', 'ISP\'s document stays');
  assert.ok(!('uploadedBy' in docData), 'without the link to Ben');
  assert.deepEqual((await db.doc(`translations/${id('doc')}__fr`).get()).data().requesters, [ana]);
  // group chats show the newest message left
  assert.equal((await db.doc('chats/global').get()).data().lastMessage, 'Ana says hi');
  assert.equal((await db.doc('chats/country_romania').get()).data().lastMessage, null);
  // the map, and the log (uid, name, action, date: nothing else about Ben)
  assert.equal(await roTeachers(), before - 1);
  const ro = (await db.doc('mapStatsPrivate/RO').get()).data();
  assert.equal(ro.online, 0, 'not counted online any more');
  const [log] = await logFor(ben);
  assert.equal(log.action, 'remove');
  assert.equal(log.targetName, 'Ben Removed');
  assert.deepEqual(Object.keys(log).sort(), ['action', 'actorName', 'actorUid', 'at', 'details', 'targetName', 'targetUid']);
  // a late "offline" event must not bring Ben's presence back
  await new Promise((res) => setTimeout(res, 1500));
  assert.equal(await exists(`presence/${ben}`), false);
});

test('decline: a request is deleted the same way', async () => {
  const pia = await person('pia3', { status: 'pending', name: 'Pia Declined' });
  assert.equal((await call('declineAccount', ADMIN, { uid: pia })).status, 200);
  assert.equal(await authExists(pia), false);
  assert.equal(await exists(`accounts/${pia}`), false);
  assert.equal((await logFor(pia))[0].action, 'decline');
  const ana = await person('ana4');
  assert.equal((await call('declineAccount', ADMIN, { uid: ana })).error, 'FAILED_PRECONDITION', 'members are removed');
});

test('delete my account: only with a fresh sign-in (password entered again)', async () => {
  const cara = await person('cara', { name: 'Cara' });
  const old = Math.floor(Date.now() / 1000) - 10 * 60;
  assert.equal((await call('deleteMyAccount', cara, {}, TEACHER_CLAIMS, old)).error, 'UNAUTHENTICATED');
  assert.equal(await authExists(cara), true);
  assert.deepEqual((await call('deleteMyAccount', cara, {}, TEACHER_CLAIMS)).result, { deleted: true });
  assert.equal(await authExists(cara), false);
  assert.equal(await exists(`users/${cara}`), false);
  const [log] = await logFor(cara);
  assert.equal(log.action, 'delete_own_account');
  assert.equal(log.actorUid, cara);
  // someone still waiting can leave too
  const pia = await person('pia4', { status: 'pending' });
  assert.equal((await call('deleteMyAccount', pia, {}, { status: 'pending', role: 'teacher' })).status, 200);
  assert.equal(await authExists(pia), false);
});

test('sensitive countries: admins set them, the log says which', async () => {
  const r = await call('setSensitiveCountries', ADMIN, { countries: ['mn', 'KH', 'KH'] });
  assert.deepEqual(r.result, { countries: ['KH', 'MN'] });
  assert.deepEqual((await db.doc('config/mapPrivacy').get()).data().sensitiveCountries, ['KH', 'MN']);
  assert.equal((await call('setSensitiveCountries', ADMIN, { countries: ['XX'] })).error, 'INVALID_ARGUMENT');
  const logs = (await db.collection('adminLog').where('action', '==', 'set_sensitive_countries').get()).docs;
  assert.deepEqual(logs[0].data().details, { countries: ['KH', 'MN'] });
  await call('setSensitiveCountries', ADMIN, { countries: [] });
});

// ── the nightly clean-up ───────────────────────────────────────────────────

function mapDeps() {
  return { places, privacy: async (tx) => mapLogic.normalisePrivacy(
    (await (tx ? tx.get(db.doc('config/mapPrivacy')) : db.doc('config/mapPrivacy').get())).data()),
  timestamp: () => FieldValue.serverTimestamp() };
}

test('nightly clean-up: unconfirmed after 7 days, and half-finished deletions', async () => {
  const days = (n) => Timestamp.fromMillis(Date.now() - n * 86400e3);
  const oldOne = await person('unv8', { status: 'unverified', verified: false, createdAt: days(8) });
  const newOne = await person('unv2', { status: 'unverified', verified: false, createdAt: days(2) });
  const waiting = await person('pend9', { status: 'pending', createdAt: days(9) });
  // an account whose sign-in is already gone (a deletion that stopped half-way)
  const orphan = id('orphan');
  await db.doc(`accounts/${orphan}`).set({ status: 'approved', role: 'teacher', profile: { name: 'O' } });
  await db.doc(`users/${orphan}`).set({ name: 'O', country: 'Romania', countryCode: 'RO', status: 'approved' });
  await db.doc(`presence/${id('ghost')}`).set({ online: false });

  const deletionDeps = {
    db, rtdb, bucket, auth,
    presenceOffline: (uid) => mapStore.applyPresenceEvent(db, uid, { lastChanged: Date.now() }, mapDeps()),
    recountCountry: (code) => mapStore.recountCountry(db, code, mapDeps()),
    placeOf: (u) => mapLogic.placeOf(u, places),
    log: () => {},
  };
  const out = await cleanupAccounts({
    db, auth, now: () => Date.now(), log: () => {},
    deleteAccountData: (uid) => deleteAccountData(deletionDeps, uid),
  });
  assert.equal(out.unverified, 1);
  assert.equal(out.orphans, 1);
  assert.ok(out.presence >= 1);
  assert.equal(await authExists(oldOne), false, '8 days unconfirmed: deleted');
  assert.equal(await exists(`accounts/${oldOne}`), false);
  assert.equal(await authExists(newOne), true, '2 days: still has time');
  assert.equal(await authExists(waiting), true, 'confirmed and waiting: never deleted by the clean-up');
  assert.equal(await exists(`users/${orphan}`), false);
  assert.equal(await exists(`presence/${id('ghost')}`), false);
});
