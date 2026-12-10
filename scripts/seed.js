const admin = require('firebase-admin');
const serviceAccount = require('./serviceAccountKey.json');
const { APP_SETTINGS, LESSONS } = require('./lessons-seed-data');

admin.initializeApp({
  credential: admin.credential.cert(serviceAccount)
});

const db = admin.firestore();

// Writes the app settings and the lessons (scripts/lessons-seed-data.js) to PRODUCTION.
async function seed() {
  await db.collection('config').doc('appSettings').set(APP_SETTINGS);
  console.log('✓ config/appSettings written');

  for (const [id, lesson] of Object.entries(LESSONS)) {
    await db.collection('lessons').doc(id).set(lesson);
    console.log(`✓ lessons/${id} written`);
  }

  console.log('\nSeed complete.');
  process.exit(0);
}

seed().catch(err => {
  console.error(err);
  process.exit(1);
});
