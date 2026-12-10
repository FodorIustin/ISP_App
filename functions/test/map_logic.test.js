// Tests for the world map's pure logic (privacy rules, presence ordering, counting).
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const L = require('../map/logic');

const places = {
  countries: { RO: ['buc', 'cluj', 'iasi'], MN: ['ulan'], KH: ['pp'] },
  names: { romania: 'RO', mongolia: 'MN', cambodia: 'KH' },
};
const privacy = (sensitive = [], minCityCount = 3) =>
  L.normalisePrivacy({ sensitiveCountries: sensitive, minCityCount });

test('privacy config: defaults and bad values', () => {
  const d = L.normalisePrivacy(null);
  assert.equal(d.minCityCount, 1, 'every city with a teacher is listed');
  assert.equal(d.sensitive.size, 0);
  const odd = L.normalisePrivacy({ sensitiveCountries: ['mn', 4], minCityCount: 0 });
  assert.deepEqual([...odd.sensitive], ['MN']);
  assert.equal(odd.minCityCount, 1);
});

test('online = at least one connection (one per device)', () => {
  assert.equal(L.isOnline(null), false);
  assert.equal(L.isOnline({ lastChanged: 5 }), false);
  assert.equal(L.isOnline({ connections: {} }), false);
  assert.equal(L.isOnline({ connections: { a: true } }), true);
  assert.equal(L.isOnline({ connections: { a: true, b: true } }), true);
});

test('presence decisions: out-of-order events are ignored', () => {
  assert.equal(L.presenceDecision(null, true, 100), 'online');
  assert.equal(L.presenceDecision({ online: true, lastChanged: 100 }, true, 150), 'same');
  assert.equal(L.presenceDecision({ online: true, lastChanged: 100 }, false, 200), 'offline');
  assert.equal(L.presenceDecision({ online: true, lastChanged: 200 }, false, 150), 'stale');
  assert.equal(L.presenceDecision({ online: false, lastChanged: 200 }, true, 200), 'online');
});

test('places: what users wrote is checked', () => {
  assert.deepEqual(L.placeOf({ countryCode: 'RO', cityId: 'buc' }, places), { countryCode: 'RO', cityId: 'buc' });
  // unknown city → no city; wrong-country city → no city
  assert.deepEqual(L.placeOf({ countryCode: 'RO', cityId: 'nope' }, places), { countryCode: 'RO', cityId: null });
  assert.deepEqual(L.placeOf({ countryCode: 'RO', cityId: 'ulan' }, places), { countryCode: 'RO', cityId: null });
  // not backfilled: from the English name; nonsense code: from the name too
  assert.deepEqual(L.placeOf({ country: 'Romania' }, places), { countryCode: 'RO', cityId: null });
  assert.deepEqual(L.placeOf({ countryCode: 'ZZ', country: 'Mongolia' }, places), { countryCode: 'MN', cityId: null });
  assert.deepEqual(L.placeOf({ country: 'Atlantis' }, places), { countryCode: null, cityId: null });
});

test('counting teachers and online', () => {
  const users = [
    { status: 'approved', countryCode: 'RO', cityId: 'buc' }, { status: 'approved', countryCode: 'RO', cityId: 'buc' },
    { status: 'approved', countryCode: 'RO', cityId: 'cluj' }, { status: 'approved', country: 'Romania' }, { status: 'approved', country: 'Atlantis' },
  ];
  const t = L.countTeachers(users, places);
  assert.deepEqual(t.get('RO'), { teachers: 4, cities: { buc: 2, cluj: 1 } });
  assert.equal(t.size, 1);
  const o = L.countOnline([
    { online: true, countryCode: 'RO' }, { online: false, countryCode: 'RO' },
    { online: true, countryCode: null }, { online: true, countryCode: 'KH' },
  ]);
  assert.deepEqual(Object.fromEntries(o), { RO: 1, KH: 1 });
});

test('public, default: every city with a teacher is listed; otherCities = no city', () => {
  const pub = L.derivePublic('RO',
    { teachers: 11, online: 0, cities: { buc: 5, cluj: 3, iasi: 2 } }, L.normalisePrivacy(null));
  assert.deepEqual(pub, { teachers: 11, online: 0, cities: { buc: 5, cluj: 3, iasi: 2 }, otherCities: 1 });
  // a sensitive country still lists no cities
  assert.deepEqual(L.derivePublic('MN', { teachers: 4, online: 1, cities: { ulan: 4 } },
    L.normalisePrivacy({ sensitiveCountries: ['MN'] })), { teachers: 4 });
});

test('public: a higher threshold (config/mapPrivacy) folds smaller cities into otherCities', () => {
  const pub = L.derivePublic('RO', { teachers: 10, online: 2, cities: { buc: 5, cluj: 3, iasi: 2 } }, privacy());
  assert.deepEqual(pub, { teachers: 10, online: 2, cities: { buc: 5, cluj: 3 }, otherCities: 2 });
  const strict = L.derivePublic('RO', { teachers: 10, online: 2, cities: { buc: 5, cluj: 3 } }, privacy([], 4));
  assert.deepEqual(strict.cities, { buc: 5 });
  assert.equal(strict.otherCities, 5);
});

test('public: sensitive countries show only a total', () => {
  const priv = { teachers: 7, online: 3, cities: { ulan: 7 } };
  assert.deepEqual(L.derivePublic('MN', priv, privacy(['MN'])), { teachers: 7 });
  assert.deepEqual(L.derivePublic('MN', { ...priv, teachers: 2 }, privacy(['MN'])), { teachersLabel: 'fewer_than_3' });
  // not sensitive: everything
  assert.ok('online' in L.derivePublic('MN', priv, privacy()));
});

test('public: nothing for no teachers; online never above teachers', () => {
  assert.equal(L.derivePublic('RO', { teachers: 0, online: 1 }, privacy()), null);
  assert.equal(L.derivePublic('RO', null, privacy()), null);
  assert.equal(L.derivePublic('RO', { teachers: 2, online: 5, cities: {} }, privacy()).online, 2);
});

test('signature is stable whatever the key order', () => {
  assert.equal(L.signature({ a: 1, b: { y: 1, x: 2 } }), L.signature({ b: { x: 2, y: 1 }, a: 1 }));
  assert.notEqual(L.signature({ a: 1 }), L.signature({ a: 2 }));
  assert.equal(L.signature(null), 'none');
});

test('places.json: the country aliases match the app (old and new names)', () => {
  const real = require('../map/places.json');
  for (const [name, code] of [
    ['Czech Republic', 'CZ'], ['Czechia', 'CZ'], ['  czech republic ', 'CZ'],
    ['North Macedonia', 'MK'], ['Macedonia', 'MK'], ['DR Congo', 'CD'],
    ['Democratic Republic of the Congo', 'CD'], ['Kosovo', 'XK'], ['Taiwan', 'TW'],
    ['United States', 'US'], ['USA', 'US'], ['Viet Nam', 'VN'], ['Cote d\'Ivoire', 'CI'],
  ]) {
    assert.equal(L.placeOf({ country: name }, real).countryCode, code, name);
  }
  // every name of the first registration list (Poland event)
  for (const name of ['Albania', 'Armenia', 'Austria', 'Belgium', 'Bulgaria', 'Czech Republic',
    'Greece', 'Hungary', 'Moldova', 'Netherlands', 'North Macedonia', 'Poland', 'Portugal',
    'Romania', 'Spain', 'Ukraine', 'Russia']) {
    assert.ok(L.placeOf({ country: name }, real).countryCode, name);
  }
});

test('only approved members are counted (not pending, suspended or anything else)', () => {
  const at = (status) => ({ status, countryCode: 'RO', cityId: 'buc' });
  assert.equal(L.countsAsTeacher(at('approved')), true);
  for (const status of ['pending', 'unverified', 'suspended', undefined, 'APPROVED']) {
    assert.equal(L.countsAsTeacher(at(status)), false, String(status));
  }
  const t = L.countTeachers([at('approved'), at('suspended'), at('pending'), { countryCode: 'RO' }], places);
  assert.deepEqual(t.get('RO'), { teachers: 1, cities: { buc: 1 } });
});
