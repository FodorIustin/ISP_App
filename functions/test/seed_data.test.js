// The emulator seed (scripts/map-seed-data.js) through the real privacy rules: every
// seeded city with a teacher is published (so it gets a push pin), except in sensitive
// countries. No emulator needed.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const L = require('../map/logic');
const places = require('../map/places.json');
const { USERS, PRIVACY } = require('../../scripts/map-seed-data');

// the seed makes them all approved members (scripts/seed-map-emulators.js)
const users = USERS.map(([, name, country, countryCode, cityId]) =>
  ({ name, country, countryCode, cityId, status: 'approved' }));
const privacy = L.normalisePrivacy(PRIVACY);
const published = new Map(
  [...L.countTeachers(users, places)].map(([code, c]) => [code, L.derivePublic(code, { ...c, online: 0 }, privacy)]),
);

test('seed: every city is a real one', () => {
  for (const u of users) {
    if (u.cityId) assert.ok(places.countries[u.countryCode].includes(u.cityId), `${u.countryCode} ${u.cityId}`);
  }
});

test('seed: every city with at least 1 teacher is published, except in sensitive countries', () => {
  assert.equal(privacy.minCityCount, 1);
  for (const u of users) {
    if (!u.cityId) continue;
    const pub = published.get(u.countryCode);
    if (privacy.sensitive.has(u.countryCode)) {
      assert.equal(pub.cities, undefined, `${u.countryCode}: a sensitive country lists no cities`);
    } else {
      assert.ok(pub.cities[u.cityId] >= 1, `${u.countryCode} ${u.cityId} published`);
    }
  }
  // the ones that had only a bubble before: now cities
  for (const code of ['HU', 'RS', 'MK', 'MD', 'AL']) {
    assert.ok(Object.keys(published.get(code).cities).length >= 1, code);
  }
  // a city with 2 (Timișoara) and with 1 (Tirana)
  assert.equal(published.get('RO').cities['1159135835'], 2);
  assert.equal(published.get('AL').cities['1159151117'], 1);
});

test('seed: "Other cities" = only the teacher who chose no city', () => {
  assert.equal(published.get('RO').otherCities, 1);
  for (const [code, pub] of published) {
    if (code !== 'RO' && pub.otherCities !== undefined) assert.equal(pub.otherCities, 0, code);
  }
});
