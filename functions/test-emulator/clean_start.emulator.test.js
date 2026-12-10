// The switch-over's clean start (scripts/clean-start.py, docs/deploy-accounts.md) in the
// emulators: listing stops when there are more sign-ins than the 2 old Google test
// accounts; --mark refuses anything but exactly those; the nightly clean-up then deletes
// them and their test data, and keeps ISP's documents and translations.
// Run with scripts/test-map-emulators.sh (it runs every test-emulator/*.test.js).
// Empties the Auth emulator first (the listing must see only this test's sign-ins).
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const admin = require('firebase-admin');
const { FieldValue, Timestamp } = require('firebase-admin/firestore');
const { cleanupAccounts } = require('../accounts/cleanup');
const { deleteAccountData } = require('../accounts/delete');
const mapStore = require('../map/store');
const mapLogic = require('../map/logic');
const places = require('../map/places.json');

const PROJECT = process.env.GCLOUD_PROJECT || 'demo-ispapp';
if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) {
  throw new Error('run me with scripts/test-map-emulators.sh');
}
const app = admin.initializeApp({ projectId: PROJECT, databaseURL: `https://${PROJECT}.firebaseio.com`,
  storageBucket: `${PROJECT}.appspot.com` }, 'clean-start-test');
const db = app.firestore();
const auth = app.auth();
const RUN = Date.now().toString(36);
const OLD_A = `oldA${RUN}`;
const OLD_B = `oldB${RUN}`;

const SCRIPT = path.join(__dirname, '..', '..', 'scripts', 'clean-start.py');
function script(...args) {
  const r = spawnSync('python3', [SCRIPT, ...args], { env: { ...process.env, ISP_EMULATOR: '1' }, encoding: 'utf8' });
  return { code: r.status, out: r.stdout + r.stderr };
}
const exists = async (p) => (await db.doc(p).get()).exists;
const authExists = (uid) => auth.getUser(uid).then(() => true, () => false);

test.before(async () => {
  await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/accounts`,
    { method: 'DELETE' });
  const google = (uid, email) => ({ uid, email, emailVerified: true, displayName: 'Old Test',
    providerData: [{ uid: `g-${uid}`, email, providerId: 'google.com' }] });
  const r = await auth.importUsers([google(OLD_A, `${OLD_A}@gmail.com`), google(OLD_B, `${OLD_B}@gmail.com`)]);
  assert.equal(r.failureCount, 0);
  // their test data, the way the old app wrote it (no accounts/{uid})
  for (const uid of [OLD_A, OLD_B]) {
    await db.doc(`users/${uid}`).set({ uid, name: 'Old Test', country: 'Romania', countryCode: 'RO' });
    await db.doc(`userProgress/${uid}_lesson_1`).set({ userId: uid, lessonId: 'lesson_1', completed: true });
    await db.doc(`userAnswers/${uid}_lesson_1_q1`).set({ userId: uid, lessonId: 'lesson_1' });
  }
  await db.doc(`chats/global/messages/m${RUN}`).set({ senderId: OLD_A, text: 'hello', createdAt: Timestamp.now() });
  await db.doc(`chats/d${RUN}`).set({ participantIds: [OLD_A, OLD_B], type: 'direct' });
  await db.doc(`chats/d${RUN}/messages/m1`).set({ senderId: OLD_B, text: 'hi', createdAt: Timestamp.now() });
  await db.doc(`documents/doc${RUN}`).set({ title: 'ISP guide', status: 'published', uploadedBy: OLD_A });
  await db.doc(`translations/doc${RUN}__ro`).set({ status: 'ready', requesters: [OLD_A, 'someoneElse'] });
});

test.after(async () => {
  await app.delete();
});

test('listing: OK with the 2 Google accounts; STOP with one more', async () => {
  const ok = script();
  assert.equal(ok.code, 0, ok.out);
  assert.match(ok.out, /2 sign-in\(s\)/);
  assert.match(ok.out, new RegExp(`${OLD_A.toLowerCase()}@gmail.com\\s+google.com`));
  assert.match(ok.out, /OK: at most 2/);

  await auth.createUser({ uid: `new${RUN}`, email: `new${RUN}@example.com`, password: 'emulator1' });
  const stop = script();
  assert.equal(stop.code, 2);
  assert.match(stop.out, /STOP: more than the 2/);
  // and marking refuses while someone else exists
  const refused = script('--mark', OLD_A, OLD_B);
  assert.notEqual(refused.code, 0);
  assert.match(refused.out, /exactly all the sign-ins/);
  assert.equal(await exists(`accounts/${OLD_A}`), false, 'nothing marked');
  await auth.deleteUser(`new${RUN}`);
});

test('marking: only exactly all of them; can be taken back', async () => {
  assert.match(script('--mark', OLD_A).out, /exactly all the sign-ins/);
  assert.match(script('--mark', OLD_A, OLD_A).out, /each old account's uid once/);
  assert.equal(await exists(`accounts/${OLD_A}`), false);

  const r = script('--mark', OLD_A, OLD_B);
  assert.equal(r.code, 0, r.out);
  const a = (await db.doc(`accounts/${OLD_A}`).get()).data();
  assert.equal(a.status, 'unverified');
  assert.equal(a.cleanStart, true);
  assert.ok(a.createdAt.toMillis() < Date.now() - 7 * 86400e3, 'old enough for the clean-up');
  assert.match(script('--mark', OLD_A, OLD_B).out, /already exists/, 'not twice');

  assert.match(script('--unmark', OLD_A, OLD_B).out, /mark taken back/);
  assert.equal(await exists(`accounts/${OLD_A}`), false);
  // a real account is never "unmarked"
  await db.doc(`accounts/${OLD_A}`).set({ status: 'approved' });
  assert.match(script('--unmark', OLD_A).out, /a real account/);
  await db.doc(`accounts/${OLD_A}`).delete();

  assert.equal(script('--mark', OLD_A, OLD_B).code, 0);
});

test('the nightly clean-up deletes them and their data; documents and translations stay', async () => {
  const mapDeps = { places, timestamp: () => FieldValue.serverTimestamp(),
    privacy: async () => mapLogic.normalisePrivacy(null) };
  const deletionDeps = {
    db, rtdb: app.database(), bucket: app.storage().bucket(), auth,
    presenceOffline: (uid) => mapStore.applyPresenceEvent(db, uid, { lastChanged: Date.now() }, mapDeps),
    recountCountry: (code) => mapStore.recountCountry(db, code, mapDeps),
    placeOf: (u) => mapLogic.placeOf(u, places),
    log: () => {},
  };
  await cleanupAccounts({ db, auth, now: () => Date.now(), log: () => {},
    deleteAccountData: (uid) => deleteAccountData(deletionDeps, uid) });

  for (const uid of [OLD_A, OLD_B]) {
    assert.equal(await authExists(uid), false, `${uid}: sign-in deleted`);
    for (const p of [`accounts/${uid}`, `users/${uid}`, `userProgress/${uid}_lesson_1`, `userAnswers/${uid}_lesson_1_q1`]) {
      assert.equal(await exists(p), false, p);
    }
  }
  assert.equal(await exists(`chats/global/messages/m${RUN}`), false, 'their group message');
  assert.equal(await exists(`chats/d${RUN}`), false, 'their one-to-one chat');
  assert.equal(await exists(`chats/d${RUN}/messages/m1`), false);
  const doc = (await db.doc(`documents/doc${RUN}`).get()).data();
  assert.deepEqual(doc, { title: 'ISP guide', status: 'published' }, 'kept, without the uploader');
  assert.deepEqual((await db.doc(`translations/doc${RUN}__ro`).get()).data().requesters, ['someoneElse']);
  // nobody left to list
  assert.match(script().out, /0 sign-in\(s\)/);
});
