// In-memory Firestore + Firebase Auth, just enough for functions/accounts (not a test
// file itself: the test runner only picks up *.test.js).
'use strict';

const TS = Object.freeze({ serverTimestamp: true }); // stands in for FieldValue.serverTimestamp()

function fakeDb(initial = {}) {
  const data = structuredClone(initial); // 'col/id' → fields
  let nextId = 1;
  const doc = (path) => ({
    path,
    get: async () => ({
      id: path.split('/').pop(),
      exists: path in data,
      data: () => structuredClone(data[path]),
    }),
    set: async (v) => { data[path] = structuredClone(v); },
    update: async (v) => {
      if (!(path in data)) throw Object.assign(new Error(`no document ${path}`), { code: 5 });
      data[path] = { ...data[path], ...structuredClone(v) };
    },
  });
  return {
    data,
    doc,
    collection: (col) => ({
      add: async (v) => {
        const path = `${col}/auto${nextId++}`;
        data[path] = structuredClone(v);
        return doc(path);
      },
    }),
    // writes are applied only if fn finishes (a throw discards them, like Firestore)
    runTransaction: async (fn) => {
      const ops = [];
      const out = await fn({
        get: (ref) => ref.get(),
        set: (ref, v) => ops.push(() => ref.set(v)),
        update: (ref, v) => ops.push(() => ref.update(v)),
        delete: (ref) => ops.push(() => { delete data[ref.path]; }),
      });
      for (const op of ops) await op();
      return out;
    },
  };
}

/** users: { uid: { email, emailVerified } } */
function fakeAuth(users = {}) {
  const state = structuredClone(users);
  const claims = {};
  const calls = [];
  return {
    state,
    claims,
    calls,
    getUser: async (uid) => (state[uid] ? { uid, ...state[uid] } : null),
    getUserByEmail: async (email) => {
      const uid = Object.keys(state).find((u) => state[u].email === email);
      return uid ? { uid, ...state[uid] } : null;
    },
    setCustomUserClaims: async (uid, c) => {
      calls.push(['setCustomUserClaims', uid]);
      claims[uid] = c;
    },
  };
}

function deps(initialDb = {}, authUsers = {}) {
  const logs = [];
  return {
    db: fakeDb(initialDb),
    auth: fakeAuth(authUsers),
    timestamp: () => TS,
    log: (...a) => logs.push(a.join(' ')),
    logs,
  };
}

/** The admin log entries, oldest first. */
const logOf = (d) => Object.entries(d.db.data)
  .filter(([p]) => p.startsWith('adminLog/'))
  .map(([, v]) => v);

/** A finished sign-up, as completeSignUp will write it (Phase 2). */
function account(over = {}) {
  return {
    email: 'ana@example.com',
    status: 'pending',
    role: 'teacher',
    reviewer: false,
    profile: { name: 'Ana Pop', country: 'Romania', countryCode: 'RO', cityId: null, language: 'Romanian' },
    consentAt: TS,
    policyVersion: 'test',
    claimsVersion: 0,
    ...over,
  };
}

module.exports = { TS, fakeDb, fakeAuth, deps, logOf, account };
