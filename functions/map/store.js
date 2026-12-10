// World map: reading and writing Firestore. The rules themselves are in logic.js.
//
//   presence/{uid}              private: { online, lastChanged, countryCode }
//   mapStatsPrivate/{code}      private: { teachers, online, cities: {cityId: n}, publicSig }
//   mapStats/{code}             public (signed-in users read it): what logic.derivePublic allows
//   config/mapPrivacy           private: { sensitiveCountries: [], minCityCount: 1 }
//
// None of the private ones can be read by the app (firestore.rules).
'use strict';

const {
  isOnline, lastChangedOf, presenceDecision, placeOf, countsAsTeacher, countTeachers, countOnline,
  derivePublic, signature,
} = require('./logic');

const PRESENCE = 'presence';
const PRIVATE = 'mapStatsPrivate';
const PUBLIC = 'mapStats';

/**
 * Writes one country's private counters, and its public document only when what
 * may be shown actually changed (or when [force]). [w] is a transaction or a batch.
 */
function writeCountry(w, db, code, priv, privacy, deps, force = false) {
  const pub = derivePublic(code, priv, privacy);
  const sig = signature(pub);
  if (force || sig !== priv.publicSig) {
    const ref = db.collection(PUBLIC).doc(code);
    if (pub === null) w.delete(ref);
    else w.set(ref, { ...pub, updatedAt: deps.timestamp() });
  }
  w.set(db.collection(PRIVATE).doc(code), {
    teachers: priv.teachers || 0,
    online: priv.online || 0,
    cities: priv.cities || {},
    publicSig: sig,
  });
}

/**
 * One change of RTDB /status/{uid}. Online = at least one connection (one per
 * device). Adjusts the online counter of the user's country in a transaction.
 * The country is the one stored when the user came online, so going offline
 * decrements the same country even if the user changed country in between.
 * → 'stale' | 'same' | 'online' | 'offline'
 */
async function applyPresenceEvent(db, uid, status, deps) {
  const online = isOnline(status);
  const at = lastChangedOf(status);

  return db.runTransaction(async (tx) => {
    const presenceRef = db.collection(PRESENCE).doc(uid);
    const snap = await tx.get(presenceRef);
    const stored = snap.exists ? snap.data() : null;
    const decision = presenceDecision(stored, online, at);
    if (decision === 'stale') return decision;
    if (decision === 'same') {
      // offline, and never seen online: nothing to record (e.g. the late event after a
      // deleted account's presence was removed: it must not come back)
      if (!stored && !online) return decision;
      // keep the newest time, so a later out-of-order event is recognised as stale
      if (!stored || at > (stored.lastChanged || 0)) {
        tx.set(presenceRef, { online, lastChanged: at, countryCode: (stored && stored.countryCode) || null });
      }
      return decision;
    }

    // all reads before any write (Firestore transactions require it)
    let code;
    if (decision === 'online') {
      const user = await tx.get(db.collection('users').doc(uid));
      const data = user.exists ? user.data() : null;
      // someone not counted on the map (pending, suspended) is not counted online either
      code = countsAsTeacher(data) ? placeOf(data, deps.places).countryCode : null;
    } else {
      code = (stored && stored.countryCode) || null;
    }
    const privSnap = code ? await tx.get(db.collection(PRIVATE).doc(code)) : null;
    const privacy = code ? await deps.privacy(tx) : null;

    tx.set(presenceRef, { online, lastChanged: at, countryCode: code });
    if (code) {
      const priv = privSnap.exists ? privSnap.data() : { teachers: 0, online: 0, cities: {} };
      priv.online = Math.max(0, (priv.online || 0) + (decision === 'online' ? 1 : -1));
      writeCountry(tx, db, code, priv, privacy, deps);
    }
    return decision;
  });
}

async function readUsers(db) {
  // one read per user; only the fields the map needs
  const snap = await db.collection('users').select('country', 'countryCode', 'cityId', 'status').get();
  return snap.docs.map((d) => d.data());
}

const sameCities = (a, b) => {
  const ka = Object.keys(a || {});
  const kb = Object.keys(b || {});
  return ka.length === kb.length && ka.every((k) => (a[k] || 0) === (b || {})[k]);
};

/**
 * Hourly: teachers and cities per country, from users. Writes a country only when
 * its numbers changed (and its public document only when what is shown changed).
 * The online counter is left as the presence trigger keeps it.
 */
async function recountTeachers(db, deps) {
  const users = await readUsers(db);
  const counts = countTeachers(users, deps.places);
  const existing = new Map((await db.collection(PRIVATE).get()).docs.map((d) => [d.id, d.data()]));

  let changed = 0;
  for (const code of new Set([...counts.keys(), ...existing.keys()])) {
    const want = counts.get(code) || { teachers: 0, cities: {} };
    const have = existing.get(code);
    if (have && (have.teachers || 0) === want.teachers && sameCities(have.cities, want.cities)) continue;
    await saveTeacherCounts(db, code, want, deps);
    changed += 1;
  }
  return { users: users.length, countries: counts.size, changed };
}

/**
 * Sets one country's teachers and cities (the online counter is kept) and its
 * public document, in a transaction with the privacy list as it is now.
 */
function saveTeacherCounts(db, code, want, deps) {
  return db.runTransaction(async (tx) => {
    const ref = db.collection(PRIVATE).doc(code);
    const snap = await tx.get(ref);
    const privacy = await deps.privacy(tx);
    const priv = snap.exists ? snap.data() : { online: 0 };
    priv.teachers = want.teachers;
    priv.cities = want.cities;
    writeCountry(tx, db, code, priv, privacy, deps);
  });
}

/** The spellings of a country's English names that users may have stored. */
function namesOf(code, places) {
  const title = (n) => n.replace(/(^|[\s-])(\p{L})/gu, (m, a, b) => a + b.toUpperCase());
  const out = new Set();
  for (const [name, c] of Object.entries(places.names)) {
    if (c === code) {
      out.add(name);
      out.add(title(name));
    }
  }
  return [...out];
}

/**
 * Recounts ONE country from the users in it (for instant pins after a profile
 * save): the users with that countryCode, plus users not backfilled yet whose
 * English `country` name is one of the country's names (exact spelling as stored;
 * an odd spelling is caught by the hourly recount). Every user found is checked
 * with the same rules as the hourly recount (logic.placeOf).
 * Reads: one per user in that country.
 */
async function recountCountry(db, code, deps) {
  const users = db.collection('users');
  const fields = ['country', 'countryCode', 'cityId', 'status'];
  const found = new Map();
  for (const d of (await users.where('countryCode', '==', code).select(...fields).get()).docs) {
    found.set(d.id, d.data());
  }
  const names = namesOf(code, deps.places);
  for (let i = 0; i < names.length; i += 30) { // Firestore: at most 30 values in "in"
    const q = users.where('country', 'in', names.slice(i, i + 30)).select(...fields);
    for (const d of (await q.get()).docs) found.set(d.id, d.data());
  }
  const mine = [...found.values()]
    .filter((u) => countsAsTeacher(u) && placeOf(u, deps.places).countryCode === code);
  const want = countTeachers(mine, deps.places).get(code) || { teachers: 0, cities: {} };
  await saveTeacherCounts(db, code, want, deps);
  return { country: code, teachers: want.teachers };
}

/**
 * Nightly: recomputes every private and public document from users (teachers,
 * cities) and presence (online), fixing any drift in the counters.
 */
async function reconcileAll(db, deps) {
  const privacy = await deps.privacy();
  const users = await readUsers(db);
  const presence = (await db.collection(PRESENCE).get()).docs.map((d) => d.data());
  const teachers = countTeachers(users, deps.places);
  const online = countOnline(presence);
  const privateIds = (await db.collection(PRIVATE).select().get()).docs.map((d) => d.id);
  const publicIds = (await db.collection(PUBLIC).select().get()).docs.map((d) => d.id);

  const codes = new Set([...teachers.keys(), ...online.keys(), ...privateIds, ...publicIds]);
  let batch = db.batch();
  let ops = 0;
  for (const code of codes) {
    const t = teachers.get(code) || { teachers: 0, cities: {} };
    const priv = { teachers: t.teachers, cities: t.cities, online: online.get(code) || 0 };
    writeCountry(batch, db, code, priv, privacy, deps, true);
    ops += 2;
    if (ops >= 400) {
      await batch.commit();
      batch = db.batch();
      ops = 0;
    }
  }
  if (ops > 0) await batch.commit();
  return { users: users.length, presence: presence.length, countries: codes.size };
}

/**
 * config/mapPrivacy changed: every public document again, from the private ones.
 * One transaction per country, with the list as it is now: two quick changes can't
 * end with the older list, and a counter moving at the same time is not lost.
 */
async function republishAll(db, deps) {
  const refs = (await db.collection(PRIVATE).select().get()).docs.map((d) => d.ref);
  for (const ref of refs) {
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const privacy = await deps.privacy(tx);
      if (snap.exists) writeCountry(tx, db, ref.id, snap.data(), privacy, deps, true);
    });
  }
  return { countries: refs.length };
}

module.exports = {
  PRESENCE, PRIVATE, PUBLIC,
  applyPresenceEvent, recountTeachers, recountCountry, reconcileAll, republishAll, writeCountry,
  namesOf,
};
