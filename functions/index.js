const functions = require('firebase-functions/v1');
const admin = require('firebase-admin');
admin.initializeApp();

exports.onUserProgressDeleted = functions.firestore
  .document('userProgress/{docId}')
  .onDelete(async (snap, context) => {
    const data = snap.data();
    const userId = data.userId;
    const lessonId = data.lessonId;
    const wasCompleted = data.completed === true;
    const pointsAwarded = data.pointsAwarded === true;

    const db = admin.firestore();
    const batch = db.batch();

    // 1. Delete all userAnswers for this user + lesson
    const answersSnapshot = await db
      .collection('userAnswers')
      .where('userId', '==', userId)
      .where('lessonId', '==', lessonId)
      .get();

    answersSnapshot.docs.forEach(doc => {
      batch.delete(doc.ref);
    });

    // 2. Subtract points if they were awarded
    if (pointsAwarded || wasCompleted) {
      // Reading points
      const lessonDoc = await db
        .collection('lessons')
        .doc(lessonId)
        .get();
      const readingPoints =
        lessonDoc.data()?.pointsForReading ?? 10;

      // Answer points
      let answerPoints = 0;
      answersSnapshot.docs.forEach(doc => {
        answerPoints += doc.data().pointsEarned ?? 0;
      });

      const totalToSubtract = readingPoints + answerPoints;

      // the account may be gone (deleting an account deletes its progress too)
      const userExists = (await db.collection('users').doc(userId).get()).exists;
      if (totalToSubtract > 0 && userExists) {
        const userRef = db.collection('users').doc(userId);
        batch.update(userRef, {
          points: admin.firestore.FieldValue
            .increment(-totalToSubtract),
        });
      }
    }

    await batch.commit();
    console.log(
      `Cleaned up progress for user ${userId} lesson ${lessonId}`
    );
  });

// ------------------------------------------------------------------ translations
// requestTranslation: a signed-in user asks for a document in a language. Returns the
// cached translation, joins one that is running, or starts the translation job
// (isp-doc-translate, Cloud Run Job "isp-translate"). Logic: translation/*.js.
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { requestTranslation, RequestError } = require('./translation/request');
const accounts = require('./accounts/logic');

// The uid of an approved member, for callables only members may use. Anyone else (not
// signed in; unverified, pending, suspended) is refused here, before any work or cost.
function approvedUid(request) {
  try {
    return accounts.memberUid(request.auth);
  } catch (e) {
    throw new HttpsError(e.code, e.message);
  }
}

const TRANSLATION = {
  region: 'us-central1',          // same region as Firestore (nam5) and the job
  job: 'isp-translate',
  // identity of the function: may read/write Firestore and start the job, nothing else
  // (granted by scripts/deploy-translation.sh)
  serviceAccount: 'isp-functions@',
};

let runClient = null;
async function runJob(recordId) {
  const { JobsClient } = require('@google-cloud/run').v2;
  runClient = runClient || new JobsClient();
  const project = process.env.GCLOUD_PROJECT;
  // start the execution; its result is the record's status, not this call
  await runClient.runJob({
    name: `projects/${project}/locations/${TRANSLATION.region}/jobs/${TRANSLATION.job}`,
    overrides: { containerOverrides: [{ args: ['worker', recordId] }] },
  });
}

// config/translation (published by the engine repo), re-read at most every 5 minutes
let configCache = { at: 0, data: {} };
async function translationConfig() {
  if (Date.now() - configCache.at < 5 * 60 * 1000) return configCache.data;
  const snap = await admin.firestore().doc('config/translation').get();
  configCache = { at: Date.now(), data: (snap.exists && snap.data()) || {} };
  return configCache.data;
}
const offeredLanguages = async () => (await translationConfig()).languages || [];
const dailyJobLimit = async () => {
  const n = (await translationConfig()).dailyJobLimit;
  return Number.isInteger(n) && n >= 0 ? n : require('./translation/logic').SETTINGS.dailyJobLimit;
};

exports.requestTranslation = onCall(
  { region: TRANSLATION.region, serviceAccount: TRANSLATION.serviceAccount, maxInstances: 10 },
  async (request) => {
    try {
      return await requestTranslation(approvedUid(request), request.data, {
        db: admin.firestore(),
        runJob,
        languages: offeredLanguages,
        dailyLimit: dailyJobLimit,
        now: () => Date.now() / 1000,
        timestamp: () => admin.firestore.FieldValue.serverTimestamp(),
        log: (...a) => console.log(...a),
      });
    } catch (e) {
      if (e instanceof HttpsError) throw e;
      if (e instanceof RequestError) throw new HttpsError(e.code, e.message);
      console.error(e);
      throw new HttpsError('internal', 'translation request failed');
    }
  },
);

// ------------------------------------------------------------------ documents
// publishDocument: an uploader turns a file they put in uploads/{uid}/ into a document.
// deleteDocument: the uploader removes it with all its translations.
// Logic: translation/documents.js. Uploaders are listed in uploaders/{uid} (server only;
// scripts/add-uploader.sh).
const { publishDocument, deleteDocument } = require('./translation/documents');

function documentDeps() {
  const fs = admin.firestore();
  const bucket = admin.storage().bucket();
  return {
    db: {
      doc: (path) => fs.doc(path),
      translationsOf: async (documentId) =>
        (await fs.collection('translations').where('documentId', '==', documentId).get())
          .docs.map((d) => d.ref),
    },
    storage: {
      size: async (path) => {
        try {
          const [meta] = await bucket.file(path).getMetadata();
          return Number(meta.size);
        } catch (e) {
          if (e && e.code === 404) return null;
          throw e;
        }
      },
      read: async (path) => (await bucket.file(path).download())[0],
      copy: (from, to) => bucket.file(from).copy(bucket.file(to)),
      delete: (path) => bucket.file(path).delete({ ignoreNotFound: true }),
      deletePrefix: (prefix) => bucket.deleteFiles({ prefix }),
    },
    newId: () => fs.collection('documents').doc().id,
    timestamp: () => admin.firestore.FieldValue.serverTimestamp(),
    log: (...a) => console.log(...a),
  };
}

function callable(fn, extra = {}) {
  return onCall(
    { region: TRANSLATION.region, serviceAccount: TRANSLATION.serviceAccount, maxInstances: 5,
      ...extra },
    async (request) => {
      try {
        return await fn(approvedUid(request), request.data, documentDeps());
      } catch (e) {
        if (e instanceof HttpsError) throw e;
        if (e instanceof RequestError) throw new HttpsError(e.code, e.message);
        console.error(e);
        throw new HttpsError('internal', 'request failed');
      }
    },
  );
}

// reads the whole upload (at most 50 MB) to check what it really is
exports.publishDocument = callable(publishDocument, { memory: '512MiB', timeoutSeconds: 120 });
exports.deleteDocument = callable(deleteDocument, { timeoutSeconds: 120 });

// ------------------------------------------------------------------ world map
// Aggregate numbers for the app's world map (docs/world-map.md). The app reads only
// mapStats/{code}; everything else here is server-only. Logic: map/logic.js (privacy
// rules), map/store.js (Firestore). No trigger on users/{uid}: the old 60-second
// presence polling writes it constantly, so teachers are recounted hourly instead.
const { onValueWritten } = require('firebase-functions/v2/database');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { FieldValue } = require('firebase-admin/firestore');
const mapLogic = require('./map/logic');
const mapStore = require('./map/store');

const MAP = {
  region: 'us-central1',
  // the full address: firebase-tools completes "isp-functions@" for the function itself,
  // but passes it unchanged to the Cloud Scheduler job, which refuses it (400 "invalid
  // argument"); test/deploy_config.test.js checks this
  serviceAccount: 'isp-functions@ispapp-9f09d.iam.gserviceaccount.com',
};

// config/mapPrivacy, never cached: each function runs in its own instances, so one that
// kept an old list in memory could publish a country that was just marked sensitive.
// With a transaction, the read is part of it (a change in between retries it).
async function mapPrivacy(tx) {
  const ref = admin.firestore().doc('config/mapPrivacy');
  const snap = await (tx ? tx.get(ref) : ref.get());
  return mapLogic.normalisePrivacy(snap.exists ? snap.data() : null);
}

function mapDeps() {
  return {
    places: require('./map/places.json'), // generated by scripts/map/build_map_data.js
    privacy: mapPrivacy,
    // from firebase-admin/firestore: admin.firestore.FieldValue is not available in
    // the Functions emulator
    timestamp: () => FieldValue.serverTimestamp(),
  };
}

// RTDB /status/{uid} changed (a device connected or disconnected): online counters
exports.onPresenceChanged = onValueWritten(
  { ref: '/status/{uid}', region: MAP.region, serviceAccount: MAP.serviceAccount, maxInstances: 10 },
  async (event) => {
    const status = event.data.after.exists() ? event.data.after.val() : null;
    await mapStore.applyPresenceEvent(admin.firestore(), event.params.uid, status, mapDeps());
  },
);

// teachers and cities per country, from users (one read per user)
exports.recountMapTeachers = onSchedule(
  { schedule: 'every 60 minutes', timeZone: 'Etc/UTC', region: MAP.region,
    serviceAccount: MAP.serviceAccount },
  async () => {
    console.log('recountMapTeachers', await mapStore.recountTeachers(admin.firestore(), mapDeps()));
  },
);

// nightly: everything recomputed from users + presence (fixes counter drift)
exports.reconcileMapStats = onSchedule(
  { schedule: '15 3 * * *', timeZone: 'Etc/UTC', region: MAP.region,
    serviceAccount: MAP.serviceAccount, timeoutSeconds: 300 },
  async () => {
    // accounts first (unconfirmed after 7 days, unfinished deletions), so the map
    // recount below never counts someone who is gone. A failure here must not stop
    // the map from being fixed.
    try {
      await cleanupAccounts(accountDeps());
    } catch (e) {
      console.error('cleanupAccounts failed', e);
    }
    console.log('reconcileMapStats', await mapStore.reconcileAll(admin.firestore(), mapDeps()));
  },
);

// ISP changed the privacy settings: every public document again
exports.onMapPrivacyWritten = onDocumentWritten(
  { document: 'config/mapPrivacy', region: MAP.region, serviceAccount: MAP.serviceAccount },
  async () => {
    console.log('onMapPrivacyWritten', await mapStore.republishAll(admin.firestore(), mapDeps()));
  },
);

// Instant pins: the app calls this after a teacher saves their profile (or registers);
// only their country (and the one they left) is recounted, within seconds. At most
// once a minute per user (map/refresh.js). The hourly recount stays the safety net.
const { refreshMapCountry } = require('./map/refresh');

exports.refreshMapCountry = onCall(
  { region: MAP.region, serviceAccount: MAP.serviceAccount, maxInstances: 5 },
  async (request) => {
    const db = admin.firestore();
    const deps = mapDeps();
    try {
      const out = await refreshMapCountry(db, approvedUid(request), request.data, {
        ...deps,
        now: () => Date.now(),
        recountCountry: (code) => mapStore.recountCountry(db, code, deps),
      });
      console.log('refreshMapCountry', out);
      return out;
    } catch (e) {
      if (e instanceof HttpsError) throw e;
      if (e instanceof RequestError) throw new HttpsError(e.code, e.message);
      console.error(e);
      throw new HttpsError('internal', 'map refresh failed');
    }
  },
);

// ------------------------------------------------------------------ accounts
// Accounts, roles and approval (docs/accounts.md). Logic: accounts/*.js. Status, role
// and reviewer flag live in each person's sign-in token (custom claims), set only here.
const { applyAdminEmails } = require('./accounts/admin_emails');
const signup = require('./accounts/signup');
const accountAdmin = require('./accounts/admin');
const { deleteAccountData } = require('./accounts/delete');
const { cleanupAccounts } = require('./accounts/cleanup');
const push = require('./accounts/push');

const ACCOUNTS = {
  region: 'us-central1',
  // isp-functions also needs "Firebase Authentication Admin" to set claims (deploy plan)
  serviceAccount: 'isp-functions@ispapp-9f09d.iam.gserviceaccount.com',
};

function accountDeps() {
  const auth = admin.auth();
  return {
    db: admin.firestore(),
    auth: {
      getUser: (uid) => auth.getUser(uid),
      getUserByEmail: async (email) => {
        try {
          return await auth.getUserByEmail(email);
        } catch (e) {
          if (e && e.code === 'auth/user-not-found') return null;
          throw e;
        }
      },
      setCustomUserClaims: (uid, claims) => auth.setCustomUserClaims(uid, claims),
      deleteUser: (uid) => auth.deleteUser(uid),
      listUsers: (max, pageToken) => auth.listUsers(max, pageToken),
    },
    places: require('./map/places.json'), // countries and cities a sign-up may choose
    placeOf: (user) => mapLogic.placeOf(user, require('./map/places.json')),
    recountCountry: (code) => mapStore.recountCountry(admin.firestore(), code, mapDeps()),
    deleteAccountData: (uid) => deleteAccountData(deletionDeps(), uid),
    now: () => Date.now(),
    timestamp: () => FieldValue.serverTimestamp(),
    log: (...a) => console.log(...a),
  };
}

// What deleting a person needs (accounts/delete.js)
function deletionDeps() {
  const db = admin.firestore();
  return {
    db,
    rtdb: admin.database(),
    bucket: admin.storage().bucket(),
    auth: admin.auth(),
    // counted offline now (the online counter), with the time of the deletion
    presenceOffline: (uid) => mapStore.applyPresenceEvent(db, uid, { lastChanged: Date.now() }, mapDeps()),
    recountCountry: (code) => mapStore.recountCountry(db, code, mapDeps()),
    placeOf: (user) => mapLogic.placeOf(user, require('./map/places.json')),
    log: (...a) => console.log(...a),
  };
}

// Callables for one's own account. Open to anyone signed in (the person is not a member
// yet); each one only ever touches the caller's own account.
function accountCallable(fn) {
  return onCall(
    // deleting a person (decline, remove, delete my account) can take a while
    { region: ACCOUNTS.region, serviceAccount: ACCOUNTS.serviceAccount, maxInstances: 5,
      timeoutSeconds: 120 },
    async (request) => {
      try {
        return await fn(request, accountDeps());
      } catch (e) {
        if (e instanceof RequestError) throw new HttpsError(e.code, e.message);
        console.error(e);
        throw new HttpsError('internal', 'account request failed');
      }
    },
  );
}

// the sign-up form's answers and consent → accounts/{uid} ("unverified")
exports.completeSignUp = accountCallable((req, deps) => signup.completeSignUp(req.auth, req.data, deps));
// email confirmed? → "pending" (or an approved admin, config/adminEmails)
exports.syncMyAccount = accountCallable((req, deps) => signup.syncMyAccount(req.auth, deps));

// config/adminEmails changed (in the Firebase console): everyone listed with a confirmed
// email becomes an approved admin. Taking someone off the list changes nothing.
exports.onAdminEmailsWritten = onDocumentWritten(
  { document: 'config/adminEmails', region: ACCOUNTS.region, serviceAccount: ACCOUNTS.serviceAccount },
  async (event) => {
    const after = event.data.after;
    if (!after.exists) return;
    const out = await applyAdminEmails(accountDeps(), after.data());
    console.log('onAdminEmailsWritten', out.map((r) => r.outcome));
  },
);

// Admin actions (accounts/admin.js). Each checks the caller is an approved admin, both
// in their token and in their account as it is now.
for (const [name, action] of [
  ['approveAccount', 'approve'], ['declineAccount', 'decline'], ['setAccountRole', 'set_role'],
  ['setAccountReviewer', 'set_reviewer'], ['suspendAccount', 'suspend'],
  ['unsuspendAccount', 'unsuspend'], ['removeAccount', 'remove'],
]) {
  exports[name] = accountCallable((req, deps) => accountAdmin.adminAction(req.auth, action, req.data, deps));
}
exports.setSensitiveCountries = accountCallable(
  (req, deps) => accountAdmin.setSensitiveCountries(req.auth, req.data, deps));
// anyone signed in, for their own account, after entering their password again
exports.deleteMyAccount = accountCallable((req, deps) => accountAdmin.deleteMyAccount(req.auth, deps));

// ── push notifications (accounts/push.js) ─────────────────────────────────

// Real FCM in production. In the Functions emulator, a stand-in that records each
// message in _pushOutbox (emulator only) instead of sending it: there is no FCM there.
// A token starting with "gone-" answers like a device whose app was deleted.
function pushMessaging() {
  if (process.env.FUNCTIONS_EMULATOR !== 'true') return admin.messaging();
  const db = admin.firestore();
  return {
    sendEachForMulticast: async (message) => {
      const responses = message.tokens.map((t) => (t.startsWith('gone-')
        ? { success: false, error: { code: 'messaging/registration-token-not-registered' } }
        : { success: true }));
      await db.collection('_pushOutbox').add({ ...message, at: FieldValue.serverTimestamp() });
      return { responses, successCount: responses.filter((r) => r.success).length };
    },
  };
}

function pushDeps() {
  return {
    db: admin.firestore(),
    messaging: pushMessaging(),
    timestamp: () => FieldValue.serverTimestamp(),
    log: (...a) => console.log(...a),
  };
}

// someone's status changed: "New request" to the admins, "You're approved" to them
exports.onAccountStatusChanged = onDocumentWritten(
  { document: 'accounts/{uid}', region: ACCOUNTS.region, serviceAccount: ACCOUNTS.serviceAccount },
  async (event) => {
    const before = event.data.before.exists ? event.data.before.data() : null;
    const after = event.data.after.exists ? event.data.after.data() : null;
    if ((before && before.status) === (after && after.status)) return;
    await push.sendForAccountChange(pushDeps(), event.params.uid, before, after);
  },
);

// this device receives the signed-in person's notifications / stops (signing out)
exports.registerPushToken = accountCallable((req) => push.registerPushToken(req.auth, req.data, pushDeps()));
exports.unregisterPushToken = accountCallable((req) => push.unregisterPushToken(req.auth, req.data, pushDeps()));
