// World map: "instant pins". After a teacher saves their profile, the app calls
// refreshMapCountry; this recounts only the countries that teacher affects, so a new
// pin shows within seconds instead of at the next hourly recount. The hourly recount
// and the nightly reconcile stay as they are (the safety net).
//
//   mapRefresh/{uid}   private: { at (ms), countryCode, cityId } — when this user last
//                      asked, and where they were counted then. No app access.
'use strict';

const { placeOf } = require('./logic');
const { RequestError } = require('../translation/request');

const REFRESH = 'mapRefresh';
const SETTINGS = Object.freeze({ minIntervalMs: 60 * 1000 }); // once a minute per user

/**
 * uid: the signed-in user (null = not signed in). data: { previousCountryCode? }, a
 * hint used only the first time a user calls (afterwards the server remembers where
 * it last counted them, and the hint is ignored).
 * deps: { places, privacy, timestamp, now, recountCountry(code) }.
 * → { countries: [codes recounted] } (no numbers: the app reads them from mapStats)
 */
async function refreshMapCountry(db, uid, data, deps) {
  if (!uid) throw new RequestError('unauthenticated', 'Sign in first.');
  const hint = data && data.previousCountryCode;
  if (hint !== undefined && hint !== null && typeof hint !== 'string') {
    throw new RequestError('invalid-argument', 'previousCountryCode must be a string.');
  }

  // the limit first, in a transaction, so parallel calls can't both get through
  const ref = db.collection(REFRESH).doc(uid);
  const now = deps.now();
  const last = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const stored = snap.exists ? snap.data() : null;
    if (stored && now - (Number(stored.at) || 0) < SETTINGS.minIntervalMs) {
      throw new RequestError('resource-exhausted', 'Map already refreshed in the last minute.');
    }
    tx.set(ref, { ...(stored || {}), at: now });
    return stored;
  });

  // where the user is now, by the same rules as the recount (never what the app says)
  const user = await db.collection('users').doc(uid).get();
  const place = placeOf(user.exists ? user.data() : null, deps.places);

  // where they were counted before: remembered by the server; the app's hint only
  // when there is no memory yet. Recounting any country is harmless (it only makes
  // the numbers right), so a wrong hint costs reads, nothing else.
  let previous = null;
  if (last && 'countryCode' in last) {
    if (last.countryCode === place.countryCode && last.cityId === place.cityId) {
      return { countries: [] }; // nothing moved since the last refresh
    }
    previous = last.countryCode;
  } else if (typeof hint === 'string' && deps.places.countries[hint.toUpperCase()]) {
    previous = hint.toUpperCase();
  }

  const codes = [...new Set([place.countryCode, previous].filter(Boolean))];
  for (const code of codes) await deps.recountCountry(code);
  // remembered only once counted: if a recount failed, the next call tries again
  await ref.set({ at: now, countryCode: place.countryCode, cityId: place.cityId });
  return { countries: codes };
}

module.exports = { REFRESH, SETTINGS, refreshMapCountry };
