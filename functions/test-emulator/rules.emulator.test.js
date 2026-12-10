// Security rules, every case: Firestore (firestore.rules), Storage (storage.rules) and
// Realtime Database (database.rules.json), against the emulators.
//   scripts/test-map-emulators.sh   (runs every test-emulator/*.test.js)
// People are sign-in tokens with the claims the server sets (functions/accounts). Each
// run uses new ids, so nothing here depends on (or disturbs) the other emulator tests.
'use strict';

const test = require('node:test');
const { before, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
  initializeTestEnvironment, assertSucceeds, assertFails,
} = require('@firebase/rules-unit-testing');
const {
  doc, getDoc, setDoc, updateDoc, deleteDoc, collection, query, where, getDocs, serverTimestamp,
  Timestamp,
} = require('firebase/firestore');

const ROOT = path.join(__dirname, '..', '..');
const PROJECT = 'demo-ispapp';
const RUN = Date.now().toString(36);
const id = (name) => `${name}${RUN}`; // uids: letters and digits only (no "_": chat ids use it)

const hostPort = (env) => {
  const [host, port] = String(process.env[env] || '').split(':');
  return host ? { host, port: Number(port) } : undefined;
};

let env;

// the people
const ADMIN = id('admin');
const ANA = id('ana'); // approved teacher
const BEN = id('ben'); // approved teacher
const CARA = id('cara'); // approved teacher, not in Ana and Ben's chat
const PENDING = id('pend');
const UNVERIFIED = id('unv');
const SUSPENDED = id('susp');
const DIRECT = [ANA, BEN].sort().join('_');

const claims = {
  [ADMIN]: { status: 'approved', role: 'admin', email_verified: true },
  [ANA]: { status: 'approved', role: 'teacher', email_verified: true },
  [BEN]: { status: 'approved', role: 'teacher', email_verified: true },
  [CARA]: { status: 'approved', role: 'leader', email_verified: true },
  [PENDING]: { status: 'pending', role: 'teacher', email_verified: true },
  [UNVERIFIED]: { status: 'unverified', role: 'teacher', email_verified: false },
  [SUSPENDED]: { status: 'suspended', role: 'teacher', email_verified: true },
};
const as = (uid) => env.authenticatedContext(uid, { ...claims[uid], reviewer: false, email: `${uid}@example.com` });
const db = (uid) => as(uid).firestore();
const anon = () => env.unauthenticatedContext().firestore();
// a token that says approved, but the email is not confirmed
const approvedUnconfirmed = () => env.authenticatedContext(id('x'),
  { status: 'approved', role: 'teacher', email_verified: false }).firestore();

const PROFILE = (uid, name) => ({ uid, name, country: 'Romania', countryCode: 'RO', cityId: null,
  status: 'approved', points: 0, createdAt: Timestamp.now() });

before(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT,
    firestore: { rules: fs.readFileSync(path.join(ROOT, 'firestore.rules'), 'utf8'), ...hostPort('FIRESTORE_EMULATOR_HOST') },
    storage: { rules: fs.readFileSync(path.join(ROOT, 'storage.rules'), 'utf8'), ...hostPort('FIREBASE_STORAGE_EMULATOR_HOST') },
    database: { rules: fs.readFileSync(path.join(ROOT, 'database.rules.json'), 'utf8'), ...hostPort('FIREBASE_DATABASE_EMULATOR_HOST') },
  });
  await env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    for (const [uid, name] of [[ADMIN, 'Test Admin'], [ANA, 'Ana'], [BEN, 'Ben'], [CARA, 'Cara']]) {
      await setDoc(doc(f, `users/${uid}`), PROFILE(uid, name));
      await setDoc(doc(f, `accounts/${uid}`), { status: 'approved', role: claims[uid].role });
    }
    await setDoc(doc(f, `users/${SUSPENDED}`), { ...PROFILE(SUSPENDED, 'Sam'), status: 'suspended' });
    await setDoc(doc(f, `accounts/${PENDING}`), { status: 'pending', role: 'teacher' });
    await setDoc(doc(f, `accounts/${UNVERIFIED}`), { status: 'unverified', role: 'teacher' });
    await setDoc(doc(f, `adminLog/${id('log')}`), { action: 'approve' });
    for (const d of ['translation', 'mapPrivacy', 'adminEmails']) await setDoc(doc(f, `config/${d}`), { x: 1 });
    await setDoc(doc(f, 'chats/global'), { type: 'global', lastMessage: null, lastMessageAt: null });
    await setDoc(doc(f, `chats/${DIRECT}`), { type: 'direct', participantIds: [ANA, BEN], lastMessage: null });
    await setDoc(doc(f, `chats/${DIRECT}/messages/m1`), { senderId: ANA, text: 'hi' });
    await setDoc(doc(f, 'chats/global/messages/' + id('g1')), { senderId: BEN, text: 'hello' });
    await setDoc(doc(f, `lessons/${id('l')}`), { title: 'L' });
    await setDoc(doc(f, `userProgress/${BEN}_l1`), { userId: BEN, lessonId: 'l1' });
    await setDoc(doc(f, `documents/${id('pub')}`), { status: 'published' });
    await setDoc(doc(f, `documents/${id('draft')}`), { status: 'in_review' });
    await setDoc(doc(f, `uploaders/${ANA}`), { email: 'a' });
    await setDoc(doc(f, `translations/${id('t')}`), { status: 'ready' });
    await setDoc(doc(f, 'mapStats/RO'), { teachers: 3 });
    for (const c of ['mapStatsPrivate/RO', `presence/${ANA}`, `mapRefresh/${ANA}`]) await setDoc(doc(f, c), { x: 1 });

    const s = ctx.storage();
    const jpg = new Uint8Array([0xff, 0xd8, 0xff]);
    for (const p of [`users/${ANA}/photo.jpg`, `chat_images/${DIRECT}/${ANA}/1.jpg`,
      `chat_images/global/${BEN}/1.jpg`, `chat_images/${DIRECT}/old.jpg`, `documents/${id('pub')}/f.pdf`]) {
      await s.ref(p).put(jpg, { contentType: 'image/jpeg' });
    }
  });
});

after(async () => {
  if (env) await env.cleanup();
});

// ── who counts as a member ─────────────────────────────────────────────────

test('only approved members with a confirmed email get in (users as the example)', async () => {
  const path = `users/${BEN}`;
  await assertSucceeds(getDoc(doc(db(ANA), path)));
  await assertSucceeds(getDoc(doc(db(ADMIN), path)));
  for (const uid of [PENDING, UNVERIFIED, SUSPENDED]) await assertFails(getDoc(doc(db(uid), path)));
  await assertFails(getDoc(doc(anon(), path)));
  await assertFails(getDoc(doc(approvedUnconfirmed(), path)));
});

// ── accounts and the admin log ─────────────────────────────────────────────

test('accounts: everyone reads only their own (admins all); nobody writes', async () => {
  for (const uid of [PENDING, UNVERIFIED, ANA]) await assertSucceeds(getDoc(doc(db(uid), `accounts/${uid}`)));
  await assertSucceeds(getDoc(doc(db(SUSPENDED), `accounts/${SUSPENDED}`)), 'even one that does not exist');
  await assertFails(getDoc(doc(db(ANA), `accounts/${BEN}`)));
  await assertFails(getDoc(doc(db(PENDING), `accounts/${ANA}`)));
  await assertSucceeds(getDoc(doc(db(ADMIN), `accounts/${PENDING}`)));
  await assertSucceeds(getDocs(query(collection(db(ADMIN), 'accounts'), where('status', '==', 'pending'))));
  await assertFails(getDocs(collection(db(ANA), 'accounts')));
  await assertFails(getDoc(doc(anon(), `accounts/${ANA}`)));
  // nobody approves themselves, changes their role, or touches their consent
  await assertFails(updateDoc(doc(db(PENDING), `accounts/${PENDING}`), { status: 'approved' }));
  await assertFails(updateDoc(doc(db(ANA), `accounts/${ANA}`), { role: 'admin' }));
  await assertFails(updateDoc(doc(db(ADMIN), `accounts/${PENDING}`), { status: 'approved' }));
  await assertFails(setDoc(doc(db(id('new')), `accounts/${id('new')}`), { status: 'approved' }));
  await assertFails(deleteDoc(doc(db(ANA), `accounts/${ANA}`)));
  await assertFails(setDoc(doc(db(ANA), `accounts/${ANA}/tokens/t1`), { token: 'x' }));
  // push devices: only through the functions; nobody reads tokens
  await assertFails(setDoc(doc(db(ANA), 'pushTokens/t1'), { uid: ANA, token: 'x' }));
  await assertFails(getDoc(doc(db(ADMIN), 'pushTokens/t1')));
  await assertFails(getDocs(collection(db(ADMIN), 'pushTokens')));
  await assertFails(getDocs(collection(db(ADMIN), '_pushOutbox')));
});

test('admin log: admins read, nobody writes', async () => {
  await assertSucceeds(getDocs(collection(db(ADMIN), 'adminLog')));
  for (const uid of [ANA, CARA, PENDING]) await assertFails(getDocs(collection(db(uid), 'adminLog')));
  await assertFails(setDoc(doc(db(ADMIN), `adminLog/${id('fake')}`), { action: 'approve' }));
  await assertFails(deleteDoc(doc(db(ADMIN), `adminLog/${id('log')}`)));
});

// ── public profiles ────────────────────────────────────────────────────────

test('profiles: members edit their own profile fields, nothing else', async () => {
  const mine = doc(db(ANA), `users/${ANA}`);
  await assertSucceeds(updateDoc(mine, { name: 'Ana M', country: 'Moldova', countryCode: 'MD', cityId: null }));
  await assertSucceeds(updateDoc(mine, { photoUrl: 'https://x/p.jpg', language: 'Română' }));
  await assertSucceeds(updateDoc(mine, { isOnline: true, lastSeen: serverTimestamp() }));
  for (const field of [{ status: 'suspended' }, { role: 'admin' }, { uid: BEN }, { createdAt: Timestamp.now() },
    { reviewer: true }, { name: '' }, { name: 'x'.repeat(81) }]) {
    await assertFails(updateDoc(mine, field));
  }
  await assertFails(updateDoc(doc(db(BEN), `users/${ANA}`), { name: 'Not Ana' }));
  await assertFails(updateDoc(doc(db(ADMIN), `users/${ANA}`), { name: 'Not Ana' }));
  await assertFails(updateDoc(doc(db(SUSPENDED), `users/${SUSPENDED}`), { name: 'Back' }));
  await assertFails(setDoc(doc(db(PENDING), `users/${PENDING}`), PROFILE(PENDING, 'P')));
  await assertFails(setDoc(doc(db(ANA), `users/${id('fake')}`), PROFILE(id('fake'), 'F')));
  await assertFails(deleteDoc(mine));
  // back as it was, for the message tests
  await assertSucceeds(updateDoc(mine, { name: 'Ana', country: 'Romania', countryCode: 'RO' }));
});

// ── config ─────────────────────────────────────────────────────────────────

test('config: translation for members, mapPrivacy for admins, adminEmails for nobody', async () => {
  await assertSucceeds(getDoc(doc(db(ANA), 'config/translation')));
  await assertFails(getDoc(doc(db(PENDING), 'config/translation')));
  await assertSucceeds(getDoc(doc(db(ADMIN), 'config/mapPrivacy')));
  await assertFails(getDoc(doc(db(ANA), 'config/mapPrivacy')));
  for (const uid of [ADMIN, ANA, PENDING]) await assertFails(getDoc(doc(db(uid), 'config/adminEmails')));
  await assertFails(getDoc(doc(anon(), 'config/adminEmails')));
  await assertFails(getDocs(collection(db(ADMIN), 'config')));
  await assertFails(setDoc(doc(db(ADMIN), 'config/adminEmails'), { emails: ['me@example.com'] }));
  await assertFails(setDoc(doc(db(ADMIN), 'config/mapPrivacy'), { sensitiveCountries: [] }));
});

// ── lessons ────────────────────────────────────────────────────────────────

test('lessons and progress: members read; each writes only their own', async () => {
  await assertSucceeds(getDoc(doc(db(ANA), `lessons/${id('l')}`)));
  await assertFails(getDoc(doc(db(PENDING), `lessons/${id('l')}`)));
  await assertFails(setDoc(doc(db(ADMIN), `lessons/${id('l')}`), { title: 'changed' }));

  const progress = { userId: ANA, lessonId: 'l1', completed: true };
  await assertSucceeds(setDoc(doc(db(ANA), `userProgress/${ANA}_l1`), progress));
  await assertSucceeds(getDoc(doc(db(ANA), `userProgress/${BEN}_l1`)));
  await assertFails(setDoc(doc(db(ANA), `userProgress/${BEN}_l2`), { ...progress, userId: BEN }));
  await assertFails(setDoc(doc(db(ANA), `userProgress/${ANA}_l2`), { ...progress, userId: BEN }));
  await assertFails(deleteDoc(doc(db(ANA), `userProgress/${BEN}_l1`)));
  await assertSucceeds(deleteDoc(doc(db(ANA), `userProgress/${ANA}_l1`)));
  await assertSucceeds(deleteDoc(doc(db(ANA), `userProgress/${ANA}_never`)), 'reset of a lesson never started');
  await assertSucceeds(setDoc(doc(db(ANA), `userAnswers/${ANA}_l1_0`), { userId: ANA, lessonId: 'l1' }));
  await assertFails(setDoc(doc(db(ANA), `userAnswers/${BEN}_l1_0`), { userId: ANA, lessonId: 'l1' }));
  await assertFails(setDoc(doc(db(PENDING), `userProgress/${PENDING}_l1`), { userId: PENDING }));
});

test('the real lessons: an approved teacher reads one and answers; a pending person can\'t', async () => {
  const { LESSONS } = require('../../scripts/lessons-seed-data');
  await env.withSecurityRulesDisabled(async (ctx) => {
    for (const [lessonId, lesson] of Object.entries(LESSONS)) await setDoc(doc(ctx.firestore(), `lessons/${lessonId}`), lesson);
  });
  // the Lessons tab's query (lib/services/lesson_service.dart getLessons)
  const visible = (f) => getDocs(query(collection(f, 'lessons'), where('isVisible', '==', true)));
  const list = await assertSucceeds(visible(db(BEN)));
  assert.ok(list.docs.filter((d) => d.id.startsWith('lesson_')).length === 4, 'the 4 lessons');
  await assertFails(visible(db(PENDING)));
  await assertFails(visible(db(UNVERIFIED)));
  await assertFails(visible(db(SUSPENDED)));
  await assertFails(getDoc(doc(db(PENDING), 'lessons/lesson_1')));

  // Ben opens lesson 1, reads to the end, answers question 1 (what the app writes)
  const f = db(BEN);
  const progress = doc(f, `userProgress/${BEN}_lesson_1`);
  await assertSucceeds(getDoc(doc(f, 'lessons/lesson_1')));
  await assertSucceeds(getDocs(query(collection(f, 'userAnswers'),
    where('userId', '==', BEN), where('lessonId', '==', 'lesson_1'))));
  await assertSucceeds(setDoc(progress, { userId: BEN, lessonId: 'lesson_1', progress: 1,
    currentSection: 3, updatedAt: serverTimestamp() }, { merge: true }));
  await assertSucceeds(setDoc(progress, { userId: BEN, lessonId: 'lesson_1', completed: true,
    completedAt: serverTimestamp(), pointsAwarded: true }, { merge: true }));
  await assertSucceeds(setDoc(doc(f, `userAnswers/${BEN}_lesson_1_0`), { userId: BEN, lessonId: 'lesson_1',
    questionIndex: 0, isCorrect: true, pointsEarned: 20, answeredAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(doc(f, `users/${BEN}`), { points: 30 }));
  // and a pending person can't record progress or answers
  await assertFails(setDoc(doc(db(PENDING), `userProgress/${PENDING}_lesson_1`), { userId: PENDING, lessonId: 'lesson_1' }));
  await assertFails(setDoc(doc(db(PENDING), `userAnswers/${PENDING}_lesson_1_0`), { userId: PENDING, lessonId: 'lesson_1' }));
});

// ── chats ──────────────────────────────────────────────────────────────────

const message = (sender, name, extra = {}) => ({
  senderId: sender, senderName: name, senderCountry: 'Romania', text: 'Hello',
  createdAt: serverTimestamp(), chatId: 'global', ...extra,
});

test('chats: group chats for members; a one-to-one chat only for its two people', async () => {
  await assertSucceeds(getDoc(doc(db(CARA), 'chats/global')));
  await assertSucceeds(getDoc(doc(db(CARA), 'chats/country_romania')), 'may not exist yet: still allowed');
  await assertFails(getDoc(doc(db(PENDING), 'chats/global')));
  await assertSucceeds(getDoc(doc(db(ANA), `chats/${DIRECT}`)));
  await assertFails(getDoc(doc(db(CARA), `chats/${DIRECT}`)), 'someone else\'s conversation');
  await assertFails(getDoc(doc(db(ADMIN), `chats/${DIRECT}`)), 'admins neither');
  // the list of my direct chats; not everyone's
  await assertSucceeds(getDocs(query(collection(db(ANA), 'chats'),
    where('participantIds', 'array-contains', ANA), where('type', '==', 'direct'))));
  await assertFails(getDocs(query(collection(db(CARA), 'chats'), where('type', '==', 'direct'))));
  await assertFails(getDocs(collection(db(ANA), 'chats')));
  // messages
  await assertSucceeds(getDocs(collection(db(BEN), `chats/${DIRECT}/messages`)));
  await assertFails(getDocs(collection(db(CARA), `chats/${DIRECT}/messages`)));
  await assertFails(getDoc(doc(db(CARA), `chats/${DIRECT}/messages/m1`)));
  await assertSucceeds(getDocs(collection(db(CARA), 'chats/global/messages')));
  await assertFails(getDocs(collection(db(SUSPENDED), 'chats/global/messages')));
});

test('chats: starting one', async () => {
  const newDirect = [ANA, CARA].sort().join('_');
  await assertSucceeds(setDoc(doc(db(ANA), `chats/${newDirect}`),
    { type: 'direct', participantIds: [ANA, CARA], lastMessage: null }));
  const other = [BEN, CARA].sort().join('_');
  await assertFails(setDoc(doc(db(ANA), `chats/${other}`),
    { type: 'direct', participantIds: [BEN, CARA] }), 'a chat between two other people');
  await assertFails(setDoc(doc(db(ANA), `chats/${ANA}_x`),
    { type: 'direct', participantIds: [ANA, BEN] }), 'the id must be the two people');
  await assertFails(setDoc(doc(db(ANA), `chats/${id('room')}`), { type: 'global' }), 'no other rooms');
  await assertSucceeds(setDoc(doc(db(ANA), `chats/country_${id('place')}`), { type: 'country', lastMessage: null }));
  await assertFails(setDoc(doc(db(PENDING), 'chats/country_chile'), { type: 'country' }));
  await assertFails(deleteDoc(doc(db(ANA), `chats/${DIRECT}`)));
  // the preview of the last message, and nothing else
  await assertSucceeds(updateDoc(doc(db(BEN), 'chats/global'), { lastMessage: 'hi', lastMessageAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(db(BEN), 'chats/global'), { type: 'direct' }));
  await assertFails(updateDoc(doc(db(CARA), `chats/${DIRECT}`), { lastMessage: 'spoof' }));
  await assertFails(updateDoc(doc(db(ANA), `chats/${DIRECT}`), { participantIds: [ANA, BEN, CARA] }));
});

test('messages: sent as yourself, with your own name and country, now', async () => {
  const msgs = (uid, chat = 'global') => collection(db(uid), `chats/${chat}/messages`);
  const send = (uid, data, chat = 'global') => setDoc(doc(msgs(uid, chat)), data);
  await assertSucceeds(send(ANA, message(ANA, 'Ana')));
  await assertSucceeds(send(ANA, message(ANA, 'Ana', { chatId: DIRECT }), DIRECT));
  await assertFails(send(ANA, message(BEN, 'Ben')), 'posting as someone else');
  await assertFails(send(ANA, message(ANA, 'Ben')), 'someone else\'s name');
  await assertFails(send(ANA, message(ANA, 'Ana', { senderCountry: 'France' })), 'a made-up country');
  await assertFails(send(ANA, message(ANA, 'Ana', { createdAt: Timestamp.fromDate(new Date(2020, 0, 1)) })), 'back-dated');
  await assertFails(send(ANA, message(ANA, 'Ana', { chatId: 'other' })), 'chatId must be this chat');
  await assertFails(send(ANA, message(ANA, 'Ana', { pinned: true })), 'unknown fields');
  await assertFails(send(ANA, message(ANA, 'Ana', { text: 'x'.repeat(4001) })));
  await assertFails(send(CARA, message(CARA, 'Cara', { chatId: DIRECT }), DIRECT), 'not in that conversation');
  await assertFails(send(PENDING, message(PENDING, 'P')));
  await assertFails(send(SUSPENDED, message(SUSPENDED, 'Sam')));
  // nobody edits or deletes messages, not even their own (account deletion does it on the server)
  await assertFails(updateDoc(doc(db(ANA), `chats/${DIRECT}/messages/m1`), { text: 'edited' }));
  await assertFails(deleteDoc(doc(db(ANA), `chats/${DIRECT}/messages/m1`)));
  await assertFails(deleteDoc(doc(db(ANA), `chats/global/messages/${id('g1')}`)), 'someone else\'s');
});

test('messages: a photo only from the sender\'s own folder of this chat', async () => {
  const url = (chat, uid) => 'https://firebasestorage.googleapis.com/v0/b/demo-ispapp.appspot.com/o/'
    + `chat_images%2F${chat}%2F${uid}%2F17.jpg?alt=media&token=abc`;
  const send = (data, chat = 'global') => setDoc(doc(collection(db(ANA), `chats/${chat}/messages`)), data);
  await assertSucceeds(send(message(ANA, 'Ana', { imageUrl: url('global', ANA), text: '' })));
  await assertSucceeds(send(message(ANA, 'Ana', { imageUrl: url(DIRECT, ANA), text: '', chatId: DIRECT }), DIRECT));
  await assertFails(send(message(ANA, 'Ana', { imageUrl: url('global', BEN), text: '' })), 'someone else\'s photo');
  await assertFails(send(message(ANA, 'Ana', { imageUrl: url(DIRECT, ANA), text: '' })), 'a photo from another chat');
  await assertFails(send(message(ANA, 'Ana', { imageUrl: 'https://evil.example/x.jpg', text: '' })));
});

// ── documents and translations (Milestone 2 keeps these as they are) ──────

test('documents, uploaders, translations: members read; the server writes', async () => {
  await assertSucceeds(getDoc(doc(db(ANA), `documents/${id('pub')}`)));
  await assertFails(getDoc(doc(db(ANA), `documents/${id('draft')}`)));
  await assertFails(getDoc(doc(db(PENDING), `documents/${id('pub')}`)));
  await assertFails(setDoc(doc(db(ADMIN), `documents/${id('new')}`), { status: 'published' }));
  await assertSucceeds(getDoc(doc(db(ANA), `uploaders/${ANA}`)));
  await assertFails(getDoc(doc(db(ANA), `uploaders/${BEN}`)));
  await assertFails(setDoc(doc(db(BEN), `uploaders/${BEN}`), { email: 'b' }));
  await assertSucceeds(getDoc(doc(db(ANA), `translations/${id('t')}`)));
  await assertFails(getDoc(doc(db(PENDING), `translations/${id('t')}`)));
  await assertFails(setDoc(doc(db(ANA), `translations/${id('t2')}`), { status: 'queued' }));
});

// ── the map ────────────────────────────────────────────────────────────────

test('map: members read the public numbers; the rest is server only', async () => {
  await assertSucceeds(getDoc(doc(db(ANA), 'mapStats/RO')));
  await assertFails(getDoc(doc(db(PENDING), 'mapStats/RO')));
  await assertFails(setDoc(doc(db(ADMIN), 'mapStats/RO'), { teachers: 999 }));
  for (const p of ['mapStatsPrivate/RO', `presence/${ANA}`, `mapRefresh/${ANA}`]) {
    await assertFails(getDoc(doc(db(ADMIN), p)));
    await assertFails(setDoc(doc(db(ANA), p), { x: 2 }));
  }
});

// ── Storage ────────────────────────────────────────────────────────────────

const jpg = new Uint8Array([0xff, 0xd8, 0xff, 0xe0]);
const store = (uid) => as(uid).storage();
const put = (uid, p, type = 'image/jpeg') => store(uid).ref(p).put(jpg, { contentType: type }).then((s) => s);
const read = (uid, p) => store(uid).ref(p).getMetadata();

test('storage: profile photos (members see them; only the owner changes theirs)', async () => {
  await assertSucceeds(put(ANA, `users/${ANA}/photo.jpg`));
  await assertFails(put(ANA, `users/${BEN}/photo.jpg`));
  await assertFails(put(ANA, `users/${ANA}/notes.txt`, 'text/plain'));
  await assertFails(put(PENDING, `users/${PENDING}/photo.jpg`), 'the photo comes after approval');
  await assertSucceeds(read(BEN, `users/${ANA}/photo.jpg`));
  await assertFails(read(PENDING, `users/${ANA}/photo.jpg`));
  await assertFails(env.unauthenticatedContext().storage().ref(`users/${ANA}/photo.jpg`).getMetadata());
  await assertFails(store(BEN).ref(`users/${ANA}/photo.jpg`).delete());
});

test('storage: chat photos under the sender, readable only where the chat is', async () => {
  await assertSucceeds(put(ANA, `chat_images/global/${ANA}/2.jpg`));
  await assertSucceeds(put(BEN, `chat_images/${DIRECT}/${BEN}/2.jpg`));
  await assertFails(put(ANA, `chat_images/global/${BEN}/3.jpg`), 'in someone else\'s folder');
  await assertFails(put(CARA, `chat_images/${DIRECT}/${CARA}/1.jpg`), 'a chat Cara is not in');
  await assertFails(put(ANA, `chat_images/${DIRECT}/${ANA}/1.jpg`), 'replacing a sent photo');
  await assertFails(put(ANA, `chat_images/global/${ANA}/x.pdf`, 'application/pdf'));
  await assertFails(put(PENDING, `chat_images/global/${PENDING}/1.jpg`));
  await assertFails(put(ANA, `chat_images/${DIRECT}/new.jpg`), 'the old place is read-only');
  await assertSucceeds(read(BEN, `chat_images/${DIRECT}/${ANA}/1.jpg`));
  await assertFails(read(CARA, `chat_images/${DIRECT}/${ANA}/1.jpg`));
  await assertSucceeds(read(CARA, `chat_images/global/${BEN}/1.jpg`));
  await assertSucceeds(read(BEN, `chat_images/${DIRECT}/old.jpg`), 'older photos still show');
  await assertFails(read(CARA, `chat_images/${DIRECT}/old.jpg`));
  await assertFails(store(ANA).ref(`chat_images/${DIRECT}/${ANA}/1.jpg`).delete());
});

test('storage: uploads and documents', async () => {
  const pdf = 'application/pdf';
  await assertSucceeds(put(ANA, `uploads/${ANA}/a.pdf`, pdf));
  await assertFails(put(ANA, `uploads/${BEN}/a.pdf`, pdf));
  await assertFails(put(PENDING, `uploads/${PENDING}/a.pdf`, pdf));
  await assertFails(put(ANA, `uploads/${ANA}/a.exe`, 'application/octet-stream'));
  await assertSucceeds(read(ANA, `documents/${id('pub')}/f.pdf`));
  await assertFails(read(PENDING, `documents/${id('pub')}/f.pdf`));
  await assertFails(put(ADMIN, `documents/${id('pub')}/g.pdf`, pdf));
});

// ── Realtime Database (presence) ───────────────────────────────────────────

test('presence: members say they are here; nobody else, and only about themselves', async () => {
  const rtdb = (uid) => as(uid).database();
  const here = { connections: { c1: true }, lastChanged: Date.now() - 1000 };
  await assertSucceeds(rtdb(ANA).ref(`status/${ANA}`).set(here));
  await assertSucceeds(rtdb(ANA).ref(`status/${ANA}`).get());
  await assertFails(rtdb(BEN).ref(`status/${ANA}`).get());
  await assertFails(rtdb(BEN).ref(`status/${ANA}`).set(here));
  for (const uid of [PENDING, UNVERIFIED, SUSPENDED]) {
    await assertFails(rtdb(uid).ref(`status/${uid}`).set(here));
  }
  await assertFails(rtdb(ANA).ref(`status/${ANA}/isAdmin`).set(true), 'unknown fields');
  await assertFails(rtdb(ANA).ref(`status/${ANA}/lastChanged`).set(Date.now() + 3600e3), 'from the future');
  await assertFails(rtdb(ANA).ref('status').get());
  await assertFails(env.unauthenticatedContext().database().ref(`status/${ANA}`).set(here));
  assert.ok(true);
});
