// Fills users/{uid}.countryCode (ISO alpha-2) from the English `country` name, for
// users who registered before countryCode existed. `country` is not changed, and
// cityId is not touched (missing = "other / prefer not to say").
//
//   cd scripts && node backfill-country-codes.js           # dry run: only reports
//   cd scripts && node backfill-country-codes.js --write   # really writes
//
// Needs scripts/serviceAccountKey.json (gitignored), like seed.js. Writes to the
// PRODUCTION Firestore with --write: run it only when agreed.
//
// Names are matched against the map's own English names (assets/map/world.json),
// the same table the app uses for the 17 registration countries.
const fs = require('fs');
const path = require('path');
const admin = require('firebase-admin');

const WRITE = process.argv.includes('--write');

function nameToCode() {
  const world = JSON.parse(
    fs.readFileSync(path.join(__dirname, '..', 'assets', 'map', 'world.json'), 'utf8'),
  );
  const map = new Map();
  for (const [code, c] of Object.entries(world.countries)) map.set(c.name.toLowerCase(), code);
  return map;
}

async function main() {
  const serviceAccount = require('./serviceAccountKey.json');
  admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });
  const db = admin.firestore();
  const codes = nameToCode();

  const snap = await db.collection('users').get();
  const updates = [];
  const unknown = [];
  let ok = 0;
  for (const doc of snap.docs) {
    const country = (doc.get('country') || '').trim();
    const code = codes.get(country.toLowerCase()) || null;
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
  for (let i = 0; i < updates.length; i += 400) {
    const batch = db.batch();
    for (const u of updates.slice(i, i + 400)) batch.update(u.ref, { countryCode: u.to });
    await batch.commit();
  }
  console.log(`\nWritten: ${updates.length} users updated.`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
