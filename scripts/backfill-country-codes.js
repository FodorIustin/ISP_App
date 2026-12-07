// Fills users/{uid}.countryCode (ISO alpha-2) from the English `country` name, for
// users who registered before countryCode existed. `country` is not changed, and
// cityId is not touched (missing = "other / prefer not to say").
//
//   cd scripts && node backfill-country-codes.js           # dry run: only reports
//   cd scripts && node backfill-country-codes.js --write   # really writes, and saves
//                                                          # what it changed to a file
//   cd scripts && node backfill-country-codes.js --undo backfill-<time>.json
//                                                          # puts those users back
//
// Credentials: scripts/serviceAccountKey.json if it exists (gitignored, like seed.js);
// otherwise the signed-in Google account (Cloud Shell, or after
// `gcloud auth application-default login`). Writes to the PRODUCTION Firestore with
// --write or --undo: run it only when agreed (docs/deploy-world-map.md).
//
// Names are matched (trimmed, case ignored, then also without accents) against the
// same alias table as the app (lib/data/countries.g.dart) and the server's fallback:
// functions/map/places.json `names`, made by scripts/map/build_map_data.js
// (scripts/map/country_list.mjs). "Czech Republic" and "Czechia" are both CZ.
const fs = require('fs');
const path = require('path');
const admin = require('firebase-admin');

const WRITE = process.argv.includes('--write');
const UNDO = process.argv.includes('--undo') ? process.argv[process.argv.indexOf('--undo') + 1] : null;
const PROJECT = 'ispapp-9f09d';

function initAdmin() {
  // testing against the local emulators only (never mixed with real credentials)
  const emulator = process.env.FIRESTORE_EMULATOR_HOST;
  if (emulator) {
    if (!/^(127\.0\.0\.1|localhost):\d+$/.test(emulator)) throw new Error(`refusing: ${emulator}`);
    admin.initializeApp({ projectId: 'demo-ispapp' });
    console.log(`(local emulator ${emulator}, project demo-ispapp)`);
    return admin.firestore();
  }
  const key = path.join(__dirname, 'serviceAccountKey.json');
  if (fs.existsSync(key)) {
    admin.initializeApp({ credential: admin.credential.cert(require(key)) });
  } else {
    admin.initializeApp({ credential: admin.credential.applicationDefault(), projectId: PROJECT });
  }
  return admin.firestore();
}

/** Puts back what a --write changed: countryCode as it was (removed if there was none). */
async function undo(file) {
  const db = initAdmin();
  const changes = JSON.parse(fs.readFileSync(file, 'utf8'));
  for (let i = 0; i < changes.length; i += 400) {
    const batch = db.batch();
    for (const c of changes.slice(i, i + 400)) {
      batch.update(db.collection('users').doc(c.uid), {
        countryCode: c.from === null ? admin.firestore.FieldValue.delete() : c.from,
      });
    }
    await batch.commit();
  }
  console.log(`Undone: ${changes.length} users put back as before (${file}).`);
}

function nameToCode() {
  const places = JSON.parse(
    fs.readFileSync(path.join(__dirname, '..', 'functions', 'map', 'places.json'), 'utf8'),
  );
  return new Map(Object.entries(places.names));
}

const fold = (s) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '');

async function main() {
  if (UNDO) return undo(UNDO);
  const db = initAdmin();
  const codes = nameToCode();

  const snap = await db.collection('users').get();
  const updates = [];
  const unknown = [];
  let ok = 0;
  for (const doc of snap.docs) {
    const country = (doc.get('country') || '').trim();
    const code = codes.get(country.toLowerCase()) || codes.get(fold(country.toLowerCase())) || null;
    if (!code) {
      unknown.push(`${doc.id}: "${country}"`);
      continue;
    }
    if (doc.get('countryCode') === code) {
      ok++;
      continue;
    }
    updates.push({ ref: doc.ref, from: doc.get('countryCode') ?? null, to: code, country });
  }

  console.log(`${snap.size} users: ${ok} already correct, ${updates.length} to update, ${unknown.length} unknown country`);
  for (const u of updates) console.log(`  ${u.ref.id}: "${u.country}" → ${u.to}${u.from ? ` (was ${u.from})` : ''}`);
  if (unknown.length) {
    console.log('Unknown country names (left unchanged; fix by hand or add an alias):');
    for (const s of unknown) console.log(`  ${s}`);
  }

  if (!WRITE) {
    console.log('\nDry run: nothing written. Run again with --write to apply.');
    return;
  }
  // what is about to change, first, so it can always be undone
  const log = `backfill-${new Date().toISOString().replace(/[:.]/g, '-')}.json`;
  fs.writeFileSync(path.join(__dirname, log),
    JSON.stringify(updates.map((u) => ({ uid: u.ref.id, from: u.from, to: u.to })), null, 1));
  for (let i = 0; i < updates.length; i += 400) {
    const batch = db.batch();
    for (const u of updates.slice(i, i + 400)) batch.update(u.ref, { countryCode: u.to });
    await batch.commit();
  }
  console.log(`\nWritten: ${updates.length} users updated. To undo: node backfill-country-codes.js --undo ${log}`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
