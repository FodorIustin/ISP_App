// Accounts on the LOCAL EMULATORS only: see scripts/accounts-emulator.sh for the commands.
// It cannot touch the real project: the project is always the emulator-only
// "demo-ispapp", no key is loaded, and it refuses to run unless the emulator addresses
// are set and on this computer.
'use strict';

const PROJECT = 'demo-ispapp';
const EMULATORS = ['FIREBASE_AUTH_EMULATOR_HOST', 'FIRESTORE_EMULATOR_HOST'];
for (const name of EMULATORS) {
  // before firebase-admin is loaded, so nothing can have connected anywhere yet
  if (!/^(127\.0\.0\.1|localhost):\d+$/.test(process.env[name] || '')) {
    console.error(`refusing to run: ${name} must be an address on this computer. `
      + 'Use scripts/accounts-emulator.sh');
    process.exit(1);
  }
}
process.env.GCLOUD_PROJECT = PROJECT;
process.env.GOOGLE_CLOUD_PROJECT = PROJECT;
delete process.env.GOOGLE_APPLICATION_CREDENTIALS;
delete process.env.FIREBASE_CONFIG;

const path = require('node:path');
const { createRequire } = require('node:module');
const req = createRequire(path.join(__dirname, '..', 'functions', 'index.js'));
const admin = req('firebase-admin');
const { FieldValue } = req('firebase-admin/firestore');
const L = req('./accounts/logic');
const store = req('./accounts/store');

const AUTH = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const USAGE = `usage:
  scripts/accounts-emulator.sh links
  scripts/accounts-emulator.sh confirm EMAIL
  scripts/accounts-emulator.sh reset EMAIL NEWPASSWORD
  scripts/accounts-emulator.sh status EMAIL pending|approved|suspended
  scripts/accounts-emulator.sh remove EMAIL`;

/** Every email the Auth emulator "sent" (it sends none; it keeps the links). */
async function emails() {
  const r = await fetch(`http://${AUTH}/emulator/v1/projects/${PROJECT}/oobCodes`).catch(() => {
    throw new Error(`no Auth emulator on ${AUTH}: start scripts/map-emulators.sh first`);
  });
  return (await r.json()).oobCodes || [];
}

const KIND = { VERIFY_EMAIL: 'confirm email', PASSWORD_RESET: 'reset password' };

async function links() {
  const all = await emails();
  if (!all.length) return console.log('No emails yet.');
  for (const e of all) {
    console.log(`${(KIND[e.requestType] || e.requestType).padEnd(15)} ${e.email}\n  ${e.oobLink}\n`);
  }
  console.log('Open a link in your Mac\'s browser (Safari / Chrome) to "click" it.');
}

async function confirm(email) {
  const mine = (await emails()).filter((e) => e.requestType === 'VERIFY_EMAIL' && e.email === email);
  if (!mine.length) throw new Error(`no confirmation email for ${email} (did the app send one?)`);
  const link = mine[mine.length - 1].oobLink; // the newest
  const r = await fetch(link);
  if (!r.ok) throw new Error(`the emulator refused the link (${r.status}): it may be used or expired`);
  console.log(`Confirmed ${email}. In the app: "I've confirmed my email" (or reopen the app).`);
}

/** Opens EMAIL's newest reset link with a new password (the emulator has no form). */
async function reset(email, password) {
  const mine = (await emails()).filter((e) => e.requestType === 'PASSWORD_RESET' && e.email === email);
  if (!mine.length) throw new Error(`no reset email for ${email} (ask for one in the app first)`);
  const link = `${mine[mine.length - 1].oobLink}&newPassword=${encodeURIComponent(password)}`;
  const r = await fetch(link);
  if (!r.ok) throw new Error(`the emulator refused the link (${r.status}): it may be used or expired`);
  console.log(`New password set for ${email}. Sign in with it in the app.`);
}

async function findUser(email) {
  try {
    return await admin.auth().getUserByEmail(email);
  } catch {
    throw new Error(`no account with ${email}`);
  }
}

const deps = () => ({
  db: admin.firestore(), auth: admin.auth(), timestamp: () => FieldValue.serverTimestamp(), log: () => {},
});

/** Test shortcut for what admins will do in the app (Phase 4). */
async function setStatus(email, status) {
  if (!['pending', 'approved', 'suspended'].includes(status)) throw new Error(USAGE);
  const user = await findUser(email);
  const db = admin.firestore();
  const acc = await db.doc(`accounts/${user.uid}`).get();
  if (!acc.exists) throw new Error(`${email} never finished signing up`);
  await db.doc(`accounts/${user.uid}`).update({ status });
  const pub = db.doc(`users/${user.uid}`);
  if (status === 'pending') {
    await pub.delete();
  } else if ((await pub.get()).exists) {
    await pub.update({ status });
  } else {
    await pub.set({ ...L.newPublicProfile(user.uid, acc.data(), FieldValue.serverTimestamp()), status });
  }
  await store.syncClaims(deps(), user.uid); // the app refreshes its sign-in by itself
  console.log(`${email} is now ${status}.`);
}

/** Test shortcut for a decline (Phase 3 deletes much more: messages, photos…). */
async function remove(email) {
  const user = await findUser(email);
  const db = admin.firestore();
  await db.doc(`accounts/${user.uid}`).delete();
  await db.doc(`users/${user.uid}`).delete();
  await admin.auth().deleteUser(user.uid);
  console.log(`${email} removed. The app shows "This account is no longer active".`);
}

async function main() {
  const [cmd, email, status] = process.argv.slice(2);
  admin.initializeApp({ projectId: PROJECT });
  const e = (email || '').trim().toLowerCase();
  if (cmd === 'links') await links();
  else if (cmd === 'confirm' && e) await confirm(e);
  else if (cmd === 'reset' && e && status) await reset(e, status);
  else if (cmd === 'status' && e && status) await setStatus(e, status);
  else if (cmd === 'remove' && e) await remove(e);
  else throw new Error(USAGE);
  await admin.app().delete();
}

main().catch((err) => { console.error(err.message); process.exit(1); });
