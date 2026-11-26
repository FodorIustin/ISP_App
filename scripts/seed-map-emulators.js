// Fills the LOCAL EMULATORS with test teachers for the world map. It cannot touch the
// real project: the project is always the emulator-only "demo-ispapp", no key is loaded,
// and it refuses to run unless every emulator address is set and is on this computer.
//   scripts/map-emulators.sh          (in another terminal, first)
//   scripts/seed-map-emulators.sh     (sets the addresses and runs this)
// Safe to run again: it clears the emulators' map data first. Close the app first.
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

const PASSWORD = 'emulator';
const BUCHAREST = '1159151263';
const CLUJ = '1159147889';
const IASI = '1159149403';
const TIMISOARA = '1159135835';
const SOFIA = '1159151147';
const TIRANA = '1159151117';
const WARSAW = '1159151299';

// [login, name, country, code, city]
// Every city with a teacher is published (minCityCount 1) and gets a push pin: Bucharest,
// Cluj-Napoca, Iași (3 each), Timișoara (2), Sofia, Warsaw, Tirana. "Other cities" counts
// only teachers without a city ("Other / prefer not to say"). Mongolia (sensitive):
// never cities.
const USERS = [
  ['ana', 'Test Ana', 'Romania', 'RO', BUCHAREST], // account A
  ['ben', 'Test Ben', 'Romania', 'RO', CLUJ], //      account B
  ['ro3', 'Test Three', 'Romania', 'RO', BUCHAREST],
  ['ro4', 'Test Four', 'Romania', 'RO', BUCHAREST],
  ['ro5', 'Test Five', 'Romania', 'RO', CLUJ],
  ['ro6', 'Test Nineteen', 'Romania', 'RO', CLUJ],
  ['ro7', 'Test Twenty', 'Romania', 'RO', IASI],
  ['ro8', 'Test Twenty-One', 'Romania', 'RO', IASI],
  ['ro9', 'Test Twenty-Two', 'Romania', 'RO', IASI],
  ['ro10', 'Test Twenty-Three', 'Romania', 'RO', TIMISOARA], // Timișoara: 2, still a pin
  ['ro11', 'Test Twenty-Four', 'Romania', 'RO', TIMISOARA],
  ['ro12', 'Test Twenty-Five', 'Romania', 'RO', null],
  ['bg1', 'Test Six', 'Bulgaria', 'BG', SOFIA],
  ['bg2', 'Test Seven', 'Bulgaria', 'BG', SOFIA],
  ['bg3', 'Test Eight', 'Bulgaria', 'BG', SOFIA],
  ['al1', 'Test Nine', 'Albania', 'AL', TIRANA],
  ['pl1', 'Test Ten', 'Poland', 'PL', WARSAW],
  ['pl2', 'Test Twenty-Six', 'Poland', 'PL', WARSAW],
  ['pl3', 'Test Twenty-Seven', 'Poland', 'PL', WARSAW],
  // neighbours, so that bubbles collide and merge into clusters
  ['md1', 'Test Thirteen', 'Moldova', 'MD', null],
  ['md2', 'Test Fourteen', 'Moldova', 'MD', null],
  ['rs1', 'Test Fifteen', 'Serbia', 'RS', null],
  ['hu1', 'Test Sixteen', 'Hungary', 'HU', null],
  ['hu2', 'Test Seventeen', 'Hungary', 'HU', null],
  ['mk1', 'Test Eighteen', 'North Macedonia', 'MK', null],
  // ⚠ TEST ONLY: Mongolia stands in for a sensitive country; it is not a real one
  ['mn1', 'Test Eleven', 'Mongolia', 'MN', null],
  ['mn2', 'Test Twelve', 'Mongolia', 'MN', null],
];
const PRIVACY = { sensitiveCountries: ['MN'], minCityCount: 1 };
const ONLINE = ['bg1', 'hu1', 'ro7', 'mn1']; // always online; Mongolia's must not show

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
  await new Promise((r) => setTimeout(r, 1500)); // let the triggers of that finish

  // config first: the public documents must never exist without it
  await db.doc('config/mapPrivacy').set(PRIVACY);
  for (const [uid, name, country, countryCode, cityId] of USERS) {
    const account = { email: `${uid}@example.com`, password: PASSWORD, displayName: name };
    await auth.updateUser(uid, account).catch(() => auth.createUser({ uid, ...account }));
    await db.doc(`users/${uid}`).set({
      uid, name, country, countryCode, cityId, language: 'English', photoUrl: null, points: 0,
      createdAt: FieldValue.serverTimestamp(),
    });
  }

  // scheduled functions don't run in the emulators: the same code, called here
  const deps = {
    places: req('./map/places.json'),
    privacy: async () => normalisePrivacy(PRIVACY),
    timestamp: () => FieldValue.serverTimestamp(),
  };
  await mapStore.reconcileAll(db, deps);

  for (const uid of ONLINE) {
    await rtdb.ref(`status/${uid}`).set({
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

  console.log(`Seeded ${USERS.length} users in the emulators. What the app can read (mapStats):`);
  for (const d of (await db.collection('mapStats').get()).docs) {
    const { updatedAt, ...shown } = d.data(); // eslint-disable-line no-unused-vars
    console.log(`  ${d.id} ${JSON.stringify(shown)}`);
  }
  rtdb.goOffline();
  await admin.app().delete();
}

main().catch((e) => { console.error(e.message); process.exit(1); });
