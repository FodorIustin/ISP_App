// Fills the LOCAL EMULATORS with test teachers for the world map, and one test account
// in each state (scripts/accounts-seed-data.js). It cannot touch the
// real project: the project is always the emulator-only "demo-ispapp", no key is loaded,
// and it refuses to run unless every emulator address is set and is on this computer.
//   scripts/map-emulators.sh          (in another terminal, first)
//   scripts/seed-map-emulators.sh     (sets the addresses and runs this)
// Safe to run again: it clears the emulators' data and accounts first. Close the app first.
'use strict';

const PROJECT = 'demo-ispapp';
const EMULATORS = ['FIREBASE_AUTH_EMULATOR_HOST', 'FIRESTORE_EMULATOR_HOST', 'FIREBASE_DATABASE_EMULATOR_HOST'];
for (const name of EMULATORS) {
  // before firebase-admin is loaded, so nothing can have connected anywhere yet
  if (!/^(127\.0\.0\.1|localhost):\d+$/.test(process.env[name] || '')) {
    console.error(`refusing to run: ${name} must be an address on this computer `
      + `(it is ${process.env[name] ? `"${process.env[name]}"` : 'not set'}). Use scripts/seed-map-emulators.sh`);
    process.exit(1);
  }
}
process.env.GCLOUD_PROJECT = PROJECT;
process.env.GOOGLE_CLOUD_PROJECT = PROJECT;
delete process.env.GOOGLE_APPLICATION_CREDENTIALS;
delete process.env.FIREBASE_CONFIG;

const path = require('node:path');
const { createRequire } = require('node:module');
const fn = path.join(__dirname, '..', 'functions');
const req = createRequire(path.join(fn, 'index.js'));
const admin = req('firebase-admin');
const { FieldValue } = req('firebase-admin/firestore');
const mapStore = req('./map/store');
const { normalisePrivacy } = req('./map/logic');
const accountStore = req('./accounts/store');

// one password for every test account (8+ characters, a letter and a number)
const { PASSWORD, ACCOUNTS } = require('./accounts-seed-data');
// who the test teachers are and where (also checked by functions/test/seed_data.test.js)
const { USERS, PRIVACY } = require('./map-seed-data');
const { APP_SETTINGS, LESSONS } = require('./lessons-seed-data');
const ONLINE = ['bg1', 'hu1', 'ro7', 'mn1']; // always online; Mongolia's must not show

// New user ids on every run (login "ben" → id "ben-<run>"): a sign-in the app saved
// before re-seeding then points at an id that no longer exists, so the app signs out
// and shows Sign in. (Re-made with the same id, the emulator would keep accepting it.)
const RUN = Date.now().toString(36);
const uidOf = (login) => `${login}-${RUN}`;

async function main() {
  for (const name of EMULATORS) {
    await fetch(`http://${process.env[name]}/`).catch(() => {
      throw new Error(`no emulator on ${process.env[name]}: start scripts/map-emulators.sh first`);
    });
  }
  admin.initializeApp({ projectId: PROJECT, databaseURL: `https://${PROJECT}-default-rtdb.firebaseio.com` });
  const db = admin.firestore();
  const rtdb = admin.database();
  const auth = admin.auth();

  await rtdb.ref().set(null);
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
  await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/accounts`,
    { method: 'DELETE' });
  await new Promise((r) => setTimeout(r, 1500)); // let the triggers of that finish

  // config first: the public documents must never exist without it
  await db.doc('config/mapPrivacy').set(PRIVACY);
  // the real lessons and settings (the same copy scripts/seed.js puts in production)
  await db.doc('config/appSettings').set(APP_SETTINGS);
  for (const [id, lesson] of Object.entries(LESSONS)) await db.doc(`lessons/${id}`).set(lesson);
  // the map's test teachers are approved members; then one account in each state
  const everyone = [
    ...USERS.map(([uid, name, country, countryCode, cityId]) =>
      [uid, name, 'approved', 'teacher', true, country, countryCode, cityId]),
    ...ACCOUNTS,
  ];
  const accountDeps = { db, auth, timestamp: () => FieldValue.serverTimestamp(), log: () => {} };
  for (const [login, name, status, role, emailVerified, country, countryCode, cityId] of everyone) {
    const uid = uidOf(login);
    const email = `${login}@example.com`;
    await auth.createUser({ uid, email, emailVerified, password: PASSWORD, displayName: name });
    const profile = { name, country, countryCode, cityId, language: 'English' };
    await db.doc(`accounts/${uid}`).set({
      email, status, role, reviewer: false, profile,
      consentAt: FieldValue.serverTimestamp(), policyVersion: 'seed',
      createdAt: FieldValue.serverTimestamp(), claimsVersion: 0,
      ...(emailVerified ? { verifiedAt: FieldValue.serverTimestamp() } : {}),
    });
    if (status === 'approved' || status === 'suspended') { // members have a public profile
      await db.doc(`users/${uid}`).set({
        uid, name, country, countryCode, cityId, language: 'English', photoUrl: null, points: 0,
        status, createdAt: FieldValue.serverTimestamp(),
      });
    }
    await accountStore.syncClaims(accountDeps, uid); // their sign-in carries the state
  }
  // the unverified account's confirmation "email" (scripts/accounts-emulator.sh links)
  for (const [login, , , , emailVerified] of ACCOUNTS) {
    if (!emailVerified) await auth.generateEmailVerificationLink(`${login}@example.com`);
  }

  // scheduled functions don't run in the emulators: the same code, called here
  const deps = {
    places: req('./map/places.json'),
    privacy: async () => normalisePrivacy(PRIVACY),
    timestamp: () => FieldValue.serverTimestamp(),
  };
  await mapStore.reconcileAll(db, deps);

  for (const login of ONLINE) {
    await rtdb.ref(`status/${uidOf(login)}`).set({
      connections: { seed: true }, lastChanged: admin.database.ServerValue.TIMESTAMP,
    });
  }
  const end = Date.now() + 20000;
  for (;;) { // counted by the real function, in the Functions emulator
    const bg = (await db.doc('mapStats/BG').get()).data();
    const hu = (await db.doc('mapStats/HU').get()).data();
    const ro = (await db.doc('mapStats/RO').get()).data();
    const mn = (await db.doc('mapStatsPrivate/MN').get()).data();
    if (bg.online === 1 && hu.online === 1 && ro.online === 1 && mn.online === 1) break;
    if (Date.now() > end) throw new Error('onPresenceChanged did not run: is the Functions emulator up?');
    await new Promise((r) => setTimeout(r, 200));
  }

  console.log(`Seeded ${USERS.length} map teachers and ${ACCOUNTS.length} test accounts (password ${PASSWORD}):`);
  for (const [login, name, status, role] of ACCOUNTS) {
    console.log(`  ${login}@example.com`.padEnd(30) + `${name}, ${status}${status === 'approved' ? ` ${role}` : ''}`);
  }
  console.log('What the app can read (mapStats):');
  for (const d of (await db.collection('mapStats').get()).docs) {
    const { updatedAt, ...shown } = d.data(); // eslint-disable-line no-unused-vars
    console.log(`  ${d.id} ${JSON.stringify(shown)}`);
  }
  rtdb.goOffline();
  await admin.app().delete();
}

main().catch((e) => { console.error(e.message); process.exit(1); });
