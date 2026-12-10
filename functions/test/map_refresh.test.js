// Tests for instant pins: refreshMapCountry (map/refresh.js) and the one-country
// recount (map/store.js recountCountry), on a small in-memory Firestore.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const L = require('../map/logic');
const store = require('../map/store');
const { refreshMapCountry, SETTINGS } = require('../map/refresh');

const places = {
  countries: { RO: ['buc', 'cluj'], MD: ['chis'], KH: ['pp'] },
  names: { romania: 'RO', moldova: 'MD', 'republic of moldova': 'MD', cambodia: 'KH' },
};

// Enough of Firestore for the map code: docs, equality / "in" queries, select,
// transactions and batches. Counts document reads, like Firestore bills them.
function fakeDb(initial = {}) {
  const data = structuredClone(initial); // 'col/id' → fields
  const stats = { reads: 0, queries: [] };
  const snap = (path) => ({
    id: path.split('/')[1],
    exists: path in data,
    data: () => structuredClone(data[path]),
    ref: doc(path),
  });
  function doc(path) {
    return {
      id: path.split('/')[1],
      path,
      get: async () => { stats.reads += 1; return snap(path); },
      set: async (v) => { data[path] = structuredClone(v); },
    };
  }
  function query(col, filters = []) {
    return {
      where: (f, op, v) => query(col, [...filters, [f, op, v]]),
      select: () => query(col, filters),
      doc: (id) => doc(`${col}/${id}`),
      get: async () => {
        stats.queries.push({ col, filters });
        const docs = Object.keys(data)
          .filter((p) => p.startsWith(`${col}/`))
          .filter((p) => filters.every(([f, op, v]) => (op === '==' ? data[p][f] === v : v.includes(data[p][f]))))
          .map(snap);
        stats.reads += Math.max(1, docs.length);
        return { docs };
      },
    };
  }
  const writer = () => {
    const ops = [];
    return {
      ops,
      get: (r) => r.get(),
      set: (r, v) => ops.push(() => { data[r.path] = structuredClone(v); }),
      delete: (r) => ops.push(() => { delete data[r.path]; }),
    };
  };
  return {
    data,
    stats,
    collection: (col) => query(col),
    runTransaction: async (fn) => {
      const w = writer();
      const out = await fn(w); // a throw discards the writes, like Firestore
      w.ops.forEach((op) => op());
      return out;
    },
  };
}

function setup(users, extra = {}) {
  const initial = { ...extra };
  // approved members (the map counts nobody else), unless a test says otherwise
  for (const [uid, u] of Object.entries(users)) initial[`users/${uid}`] = { status: 'approved', ...u };
  const db = fakeDb(initial);
  let clock = 1_000_000;
  const recounted = [];
  const mapDeps = {
    places,
    privacy: async () => L.normalisePrivacy(null),
    timestamp: () => 'TS',
  };
  const deps = {
    ...mapDeps,
    now: () => clock,
    recountCountry: async (code) => { recounted.push(code); return store.recountCountry(db, code, mapDeps); },
  };
  return {
    db, deps, recounted,
    tick: (ms) => { clock += ms; },
    pub: (code) => {
      const d = db.data[`mapStats/${code}`];
      if (!d) return null;
      const { updatedAt, ...rest } = d; // eslint-disable-line no-unused-vars
      return rest;
    },
  };
}

const RO = (cityId = null) => ({ country: 'Romania', countryCode: 'RO', cityId });

// ── the one-country recount ────────────────────────────────────────────────

test('recountCountry: suspended and pending people are not counted', async () => {
  const { db, deps, pub } = setup({
    a: RO('buc'), b: { ...RO('buc'), status: 'suspended' }, c: { ...RO('cluj'), status: 'pending' },
  });
  assert.deepEqual(await store.recountCountry(db, 'RO', deps), { country: 'RO', teachers: 1 });
  assert.deepEqual(pub('RO'), { teachers: 1, online: 0, cities: { buc: 1 }, otherCities: 0 });
});

test('recountCountry: counts only that country, with the same rules as the hourly one', async () => {
  const { db, deps, pub } = setup({
    a: RO('buc'), b: RO('buc'), c: RO('cluj'), d: RO(null),
    e: { country: 'Romania' },                       // not backfilled: counted by name
    f: { country: 'Romania', countryCode: 'MD' },    // the code wins over the name
    g: { country: 'Cambodia', countryCode: 'KH', cityId: 'pp' },
  });
  const out = await store.recountCountry(db, 'RO', deps);
  assert.deepEqual(out, { country: 'RO', teachers: 5 });
  assert.deepEqual(pub('RO'), { teachers: 5, online: 0, cities: { buc: 2, cluj: 1 }, otherCities: 2 });
  assert.equal(pub('KH'), null, 'other countries are not touched');
  assert.equal(pub('MD'), null);
  // and the same numbers as the hourly recount
  const hourly = L.countTeachers(Object.values(db.data).filter((u) => u.country), places).get('RO');
  assert.deepEqual(db.data['mapStatsPrivate/RO'].cities, hourly.cities);
  assert.equal(db.data['mapStatsPrivate/RO'].teachers, hourly.teachers);
});

test('recountCountry: keeps the online counter; a country left empty disappears', async () => {
  const { db, deps, pub } = setup({ a: { country: 'Moldova', countryCode: 'MD' } }, {
    'mapStatsPrivate/RO': { teachers: 1, online: 1, cities: { buc: 1 }, publicSig: 'x' },
    'mapStats/RO': { teachers: 1, online: 1, cities: { buc: 1 }, otherCities: 0 },
  });
  await store.recountCountry(db, 'RO', deps);
  assert.equal(pub('RO'), null, 'nobody left: no public document');
  assert.equal(db.data['mapStatsPrivate/RO'].online, 1, 'online is the presence trigger’s');
  assert.equal(db.data['mapStatsPrivate/RO'].teachers, 0);
});

test('recountCountry: the privacy rules apply (sensitive country: only a total)', async () => {
  const { db, deps, pub } = setup({ a: RO('buc') });
  await store.recountCountry(db, 'RO', { ...deps, privacy: async () => L.normalisePrivacy({ sensitiveCountries: ['RO'] }) });
  assert.deepEqual(pub('RO'), { teachersLabel: 'fewer_than_3' });
});

test('recountCountry: reads only that country’s users', async () => {
  const users = { a: RO('buc') };
  for (let i = 0; i < 50; i += 1) users[`k${i}`] = { country: 'Cambodia', countryCode: 'KH' };
  const { db, deps } = setup(users);
  await store.recountCountry(db, 'RO', deps);
  assert.ok(db.stats.reads < 10, `reads: ${db.stats.reads}`);
  // the name lookup uses the spellings the app stores
  const byName = db.stats.queries.find((q) => q.filters[0][0] === 'country');
  assert.ok(byName.filters[0][2].includes('Romania'));
});

test('namesOf: every English name, as stored by the app (title case) and lower case', () => {
  assert.deepEqual(store.namesOf('MD', places).sort(),
    ['Moldova', 'Republic Of Moldova', 'moldova', 'republic of moldova']);
  const real = require('../map/places.json');
  for (const n of ['Czech Republic', 'North Macedonia', 'Romania', 'Netherlands']) {
    assert.ok(store.namesOf(real.names[n.toLowerCase()], real).includes(n), n);
  }
});

// ── the callable ───────────────────────────────────────────────────────────

test('a new teacher: their country is recounted at once and a pin appears', async () => {
  const { db, deps, recounted, pub } = setup({ a: RO('buc'), b: RO('cluj') });
  const out = await refreshMapCountry(db, 'a', {}, deps);
  assert.deepEqual(out, { countries: ['RO'] });
  assert.deepEqual(recounted, ['RO']);
  assert.deepEqual(pub('RO').cities, { buc: 1, cluj: 1 });
  assert.deepEqual(db.data['mapRefresh/a'], { at: 1_000_000, countryCode: 'RO', cityId: 'buc' });
});

test('not signed in, or a bad argument: refused', async () => {
  const { db, deps } = setup({ a: RO('buc') });
  await assert.rejects(refreshMapCountry(db, null, {}, deps), { code: 'unauthenticated' });
  await assert.rejects(refreshMapCountry(db, 'a', { previousCountryCode: 5 }, deps), { code: 'invalid-argument' });
});

test('at most once a minute per user; other users are not affected', async () => {
  const { db, deps, tick } = setup({ a: RO('buc'), b: RO('cluj') });
  await refreshMapCountry(db, 'a', {}, deps);
  tick(SETTINGS.minIntervalMs - 1);
  await assert.rejects(refreshMapCountry(db, 'a', {}, deps), { code: 'resource-exhausted' });
  assert.deepEqual(await refreshMapCountry(db, 'b', {}, deps), { countries: ['RO'] });
  tick(1);
  db.data['users/a'] = RO('cluj');
  assert.deepEqual(await refreshMapCountry(db, 'a', {}, deps), { countries: ['RO'] });
});

test('a refused call (too soon) does not count as a refresh', async () => {
  const { db, deps, tick } = setup({ a: RO('buc') });
  await refreshMapCountry(db, 'a', {}, deps);
  tick(1000);
  db.data['users/a'] = { status: 'approved', country: 'Moldova', countryCode: 'MD', cityId: 'chis' };
  await assert.rejects(refreshMapCountry(db, 'a', {}, deps), { code: 'resource-exhausted' });
  tick(SETTINGS.minIntervalMs);
  // the move is still seen: both countries are recounted
  assert.deepEqual(await refreshMapCountry(db, 'a', {}, deps), { countries: ['MD', 'RO'] });
});

test('moving country: the new one and the one left are both recounted', async () => {
  const { db, deps, tick, pub } = setup({ a: RO('buc'), b: RO('cluj') });
  await refreshMapCountry(db, 'a', {}, deps);
  await refreshMapCountry(db, 'b', {}, deps);
  assert.equal(pub('RO').teachers, 2);
  tick(SETTINGS.minIntervalMs);
  db.data['users/a'] = { status: 'approved', country: 'Moldova', countryCode: 'MD', cityId: 'chis' };
  assert.deepEqual(await refreshMapCountry(db, 'a', {}, deps), { countries: ['MD', 'RO'] });
  assert.deepEqual(pub('MD'), { teachers: 1, online: 0, cities: { chis: 1 }, otherCities: 0 });
  assert.deepEqual(pub('RO'), { teachers: 1, online: 0, cities: { cluj: 1 }, otherCities: 0 });
});

test('first call ever: the app’s previousCountryCode is used to fix the country left', async () => {
  const { db, deps, pub } = setup({ a: { country: 'Moldova', countryCode: 'MD' } }, {
    'mapStatsPrivate/RO': { teachers: 1, online: 0, cities: { buc: 1 }, publicSig: 'x' },
    'mapStats/RO': { teachers: 1, online: 0, cities: { buc: 1 }, otherCities: 0 },
  });
  const out = await refreshMapCountry(db, 'a', { previousCountryCode: 'ro' }, deps);
  assert.deepEqual(out, { countries: ['MD', 'RO'] });
  assert.equal(pub('RO'), null, 'the old pin is gone at once');
});

test('the hint is ignored once the server remembers, and when it is not a map country', async () => {
  const { db, deps, tick, recounted } = setup({ a: RO('buc') });
  assert.deepEqual(await refreshMapCountry(db, 'a', { previousCountryCode: 'ZZ' }, deps), { countries: ['RO'] });
  tick(SETTINGS.minIntervalMs);
  db.data['users/a'] = RO('cluj');
  // only a city change: RO again, not the KH the app claims
  assert.deepEqual(await refreshMapCountry(db, 'a', { previousCountryCode: 'KH' }, deps), { countries: ['RO'] });
  assert.deepEqual(recounted, ['RO', 'RO']);
});

test('nothing moved since the last refresh: no recount (only 2 reads)', async () => {
  const { db, deps, tick, recounted } = setup({ a: RO('buc') });
  await refreshMapCountry(db, 'a', {}, deps);
  tick(SETTINGS.minIntervalMs);
  const before = db.stats.reads;
  assert.deepEqual(await refreshMapCountry(db, 'a', {}, deps), { countries: [] });
  assert.deepEqual(recounted, ['RO']);
  assert.equal(db.stats.reads - before, 2);
});

test('a user with no map country (or no profile): nothing to count, no error', async () => {
  const { db, deps } = setup({ a: { country: 'Atlantis' } });
  assert.deepEqual(await refreshMapCountry(db, 'a', {}, deps), { countries: [] });
  assert.deepEqual(await refreshMapCountry(db, 'nobody', {}, deps), { countries: [] });
});

test('a failed recount is retried by the next call', async () => {
  const { db, deps, tick } = setup({ a: RO('buc') });
  const failing = { ...deps, recountCountry: async () => { throw new Error('boom'); } };
  await assert.rejects(refreshMapCountry(db, 'a', {}, failing), /boom/);
  tick(SETTINGS.minIntervalMs);
  assert.deepEqual(await refreshMapCountry(db, 'a', {}, deps), { countries: ['RO'] });
});
