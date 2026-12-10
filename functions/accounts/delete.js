// Deleting a person: everything personal goes. Used by decline, admin remove, "delete my
// account" and the nightly clean-up of unconfirmed accounts. Safe to run again: if it
// stopped half-way, the nightly clean-up finds the account without a sign-in and finishes.
//
// What goes:
//   Firebase Auth user (first: nothing new can be written by them after that)
//   accounts/{uid} (with its sub-collections, e.g. push tokens), users/{uid},
//   presence/{uid}, mapRefresh/{uid}, uploaders/{uid}, RTDB status/{uid}, push devices
//   every chat message they sent, and its photo; their one-to-one conversations whole
//   (both sides, with their photos); group chats' "last message" recomputed
//   lesson progress and answers (userProgress, userAnswers)
//   Storage: users/{uid}/ (profile photo), uploads/{uid}/, the chat photos above
// What stays:
//   documents they uploaded (they belong to ISP): only the uploadedBy link is removed
//   translations: only their uid is removed from `requesters`
//   the admin log (uid, display name, action, date only)
// Map: their country is recounted at once, and they are counted offline.
//
// deps: { db (admin Firestore), rtdb (admin Database), bucket (admin Storage bucket),
//         auth (admin Auth), presenceOffline(uid), recountCountry(code), placeOf(user),
//         log }
'use strict';

const { FieldValue } = require('firebase-admin/firestore');

/** Storage path of a Firebase download URL ('' if it is not one of ours). */
function storagePathOf(url) {
  if (typeof url !== 'string') return '';
  const m = /\/o\/([^?#]+)/.exec(url);
  if (!m) return '';
  try {
    return decodeURIComponent(m[1]);
  } catch {
    return '';
  }
}

const isGroupChat = (chatId) => chatId === 'global' || chatId.startsWith('country_');

async function deleteQuery(db, query) {
  const snap = await query.get();
  const writer = db.bulkWriter();
  for (const d of snap.docs) writer.delete(d.ref);
  await writer.close();
  return snap.size;
}

async function deleteAccountData(deps, uid) {
  const { db } = deps;
  const report = {};

  // where they were counted on the map (now and at their last instant-pin refresh)
  const userSnap = await db.doc(`users/${uid}`).get();
  const refreshSnap = await db.doc(`mapRefresh/${uid}`).get();
  const countries = new Set([
    deps.placeOf(userSnap.exists ? userSnap.data() : null).countryCode,
    refreshSnap.exists ? refreshSnap.data().countryCode : null,
  ].filter(Boolean));

  // 1. the sign-in
  try {
    await deps.auth.deleteUser(uid);
    report.auth = true;
  } catch (e) {
    if (!e || e.code !== 'auth/user-not-found') throw e;
    report.auth = false;
  }

  // 2. presence: counted offline now, then gone
  await deps.presenceOffline(uid);
  await deps.rtdb.ref(`status/${uid}`).remove();

  // 3. messages they sent, with their photos; group chats to tidy afterwards
  const files = new Set();
  const groupChats = new Set();
  const sent = await db.collectionGroup('messages').where('senderId', '==', uid).get();
  const writer = db.bulkWriter();
  for (const d of sent.docs) {
    const path = storagePathOf(d.get('imageUrl'));
    if (path.startsWith('chat_images/')) files.add(path);
    const chatId = d.ref.parent.parent.id;
    if (isGroupChat(chatId)) groupChats.add(chatId);
    writer.delete(d.ref);
  }
  await writer.close();
  report.messages = sent.size;

  // 4. one-to-one conversations, whole (the other person's side too)
  const prefixes = [`users/${uid}/`, `uploads/${uid}/`];
  const direct = await db.collection('chats').where('participantIds', 'array-contains', uid).get();
  for (const d of direct.docs) {
    await db.recursiveDelete(d.ref);
    prefixes.push(`chat_images/${d.id}/`);
  }
  report.directChats = direct.size;

  // 5. group chats whose newest message may have been theirs: show the newest left
  for (const chatId of groupChats) {
    const ref = db.doc(`chats/${chatId}`);
    const newest = await ref.collection('messages').orderBy('createdAt', 'desc').limit(1).get();
    const m = newest.empty ? null : newest.docs[0].data();
    await ref.set({
      lastMessage: m ? (m.imageUrl ? '📷 Photo' : m.text || '') : null,
      lastMessageAt: m ? m.createdAt || null : null,
    }, { merge: true });
  }

  // 6. their own documents (the profile before the lesson progress: the points
  //    trigger on deleted progress then finds no profile and leaves it)
  await db.recursiveDelete(db.doc(`accounts/${uid}`));
  for (const path of [`users/${uid}`, `presence/${uid}`, `mapRefresh/${uid}`, `uploaders/${uid}`]) {
    await db.doc(path).delete();
  }
  report.devices = await deleteQuery(db, db.collection('pushTokens').where('uid', '==', uid));

  // 7. lessons
  report.progress = await deleteQuery(db, db.collection('userProgress').where('userId', '==', uid));
  report.answers = await deleteQuery(db, db.collection('userAnswers').where('userId', '==', uid));

  // 8. ISP's documents and translations stay; only the link to the person goes
  const uploaded = await db.collection('documents').where('uploadedBy', '==', uid).get();
  for (const d of uploaded.docs) await d.ref.update({ uploadedBy: FieldValue.delete() });
  report.documentsKept = uploaded.size;
  const asked = await db.collection('translations').where('requesters', 'array-contains', uid).get();
  for (const d of asked.docs) await d.ref.update({ requesters: FieldValue.arrayRemove(uid) });

  // 9. files
  for (const prefix of prefixes) await deps.bucket.deleteFiles({ prefix });
  for (const path of files) await deps.bucket.file(path).delete({ ignoreNotFound: true });
  report.chatPhotos = files.size;

  // 10. the map without them
  for (const code of countries) await deps.recountCountry(code);

  deps.log(`accounts: ${uid} deleted`, JSON.stringify(report));
  return report;
}

module.exports = { deleteAccountData, storagePathOf, isGroupChat };
