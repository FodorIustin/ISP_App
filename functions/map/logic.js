// World map: pure logic (no Firebase). The privacy rules live here, and only here:
// the app receives mapStats/{code} already filtered and never filters anything itself.
'use strict';

// minCityCount 1: every city with a teacher is listed (raise it in config/mapPrivacy
// without an app update); sensitive countries never list cities, whatever it is
const DEFAULT_PRIVACY = Object.freeze({ sensitiveCountries: [], minCityCount: 1 });

/** config/mapPrivacy → { sensitive: Set, minCityCount }, with safe defaults. */
function normalisePrivacy(raw) {
  const list = Array.isArray(raw && raw.sensitiveCountries) ? raw.sensitiveCountries : [];
  const min = raw && Number.isInteger(raw.minCityCount) && raw.minCityCount >= 1
    ? raw.minCityCount
    : DEFAULT_PRIVACY.minCityCount;
  return {
    sensitive: new Set(list.filter((c) => typeof c === 'string').map((c) => c.toUpperCase())),
    minCityCount: min,
  };
}

// ── presence ────────────────────────────────────────────────────────────────

/** RTDB /status/{uid} value → is the user online on at least one device? */
function isOnline(status) {
  const conns = status && status.connections;
  return !!conns && typeof conns === 'object' && Object.keys(conns).length > 0;
}

/** RTDB /status/{uid} value → its lastChanged (ms), 0 when missing. */
function lastChangedOf(status) {
  const t = Number(status && status.lastChanged);
  return Number.isFinite(t) && t > 0 ? t : 0;
}

/**
 * What to do with one presence event, given the stored presence/{uid}.
 * Events can arrive out of order; each carries the full state and its lastChanged,
 * so an event older than what is stored is ignored.
 *  → 'stale' | 'same' (state unchanged) | 'online' | 'offline'
 */
function presenceDecision(stored, online, lastChanged) {
  const storedAt = (stored && Number(stored.lastChanged)) || 0;
  if (lastChanged < storedAt) return 'stale';
  const wasOnline = !!(stored && stored.online);
  if (wasOnline === online) return 'same';
  return online ? 'online' : 'offline';
}

// ── places (what users wrote on their own document is checked here) ────────

/**
 * users/{uid} data → { countryCode, cityId } that the map may count.
 * countryCode must be a map country (else the English `country` name is tried,
 * for users not backfilled yet); cityId must be a listed city of that country,
 * anything else counts as "no city".
 */
function placeOf(user, places) {
  if (!user) return { countryCode: null, cityId: null };
  let code = typeof user.countryCode === 'string' ? user.countryCode.toUpperCase() : null;
  if (!code || !places.countries[code]) {
    const name = typeof user.country === 'string' ? user.country.trim().toLowerCase() : '';
    code = places.names[name] || null;
  }
  if (!code) return { countryCode: null, cityId: null };
  const cityId = typeof user.cityId === 'string' && places.countries[code].includes(user.cityId)
    ? user.cityId
    : null;
  return { countryCode: code, cityId };
}

/** Whether a user counts on the map at all. */
function countsAsTeacher(user) {
  // only approved members (users/{uid}.status is a server-only copy of the account's
  // status; a suspended person is not counted)
  return !!user && user.status === 'approved';
}

/** users → Map(code → { teachers, cities: {cityId: n} }) (raw, before privacy). */
function countTeachers(users, places) {
  const out = new Map();
  for (const u of users) {
    if (!countsAsTeacher(u)) continue;
    const { countryCode, cityId } = placeOf(u, places);
    if (!countryCode) continue;
    const c = out.get(countryCode) || { teachers: 0, cities: {} };
    c.teachers += 1;
    if (cityId) c.cities[cityId] = (c.cities[cityId] || 0) + 1;
    out.set(countryCode, c);
  }
  return out;
}

/** presence docs → Map(code → online count). */
function countOnline(presenceDocs) {
  const out = new Map();
  for (const p of presenceDocs) {
    if (!p || !p.online || !p.countryCode) continue;
    out.set(p.countryCode, (out.get(p.countryCode) || 0) + 1);
  }
  return out;
}

// ── the public document ─────────────────────────────────────────────────────

/**
 * Private counters of one country → the public mapStats/{code} fields, or null
 * when nothing may be shown (no teachers). The privacy rules:
 *  - a city is listed only with at least minCityCount teachers (default 1: every
 *    city); the rest (and teachers with no city, "Other / prefer not to say") are
 *    folded into otherCities;
 *  - a sensitive country shows only its total ("fewer_than_3" below 3): no
 *    online count, no cities, no otherCities.
 * The public document never says that a country is sensitive.
 */
function derivePublic(code, priv, privacy) {
  const teachers = Math.max(0, (priv && priv.teachers) || 0);
  if (teachers === 0) return null;

  if (privacy.sensitive.has(code)) {
    return teachers >= 3 ? { teachers } : { teachersLabel: 'fewer_than_3' };
  }

  const cities = {};
  let shown = 0;
  for (const [id, n] of Object.entries((priv && priv.cities) || {})) {
    if (n >= privacy.minCityCount) {
      cities[id] = n;
      shown += n;
    }
  }
  // the hourly recount can lag behind someone coming online: never more online
  // than teachers
  const online = Math.min(Math.max(0, (priv && priv.online) || 0), teachers);
  return { teachers, online, cities, otherCities: teachers - shown };
}

/** Stable text of a public document, to write it only when it really changed. */
function signature(pub) {
  if (pub === null) return 'none';
  const sortKeys = (v) => (v && typeof v === 'object' && !Array.isArray(v)
    ? Object.fromEntries(Object.keys(v).sort().map((k) => [k, sortKeys(v[k])]))
    : v);
  return JSON.stringify(sortKeys(pub));
}

module.exports = {
  DEFAULT_PRIVACY,
  normalisePrivacy,
  isOnline,
  lastChangedOf,
  presenceDecision,
  placeOf,
  countsAsTeacher,
  countTeachers,
  countOnline,
  derivePublic,
  signature,
};
