// Builds the world map assets used by the app (assets/map/*.json), once, offline.
//
//   cd scripts/map && npm install && node build_map_data.js
//
// Input: Natural Earth (public domain) in scripts/map/source/ (gitignored); see
// SOURCES below for the download links. Output: assets/map/world.json, detail.json,
// cities.json, all in the same projected coordinate space, so the app never does any
// projection maths and never calls the network for the map.
//
// Coordinate space (must match lib/services/map_projection.dart):
//   Miller cylindrical, central meridian 0, latitudes clipped to LAT_MIN..LAT_MAX.
//   x = (lon + 180°) mapped to 0..WIDTH, y = 0 at LAT_MAX growing southwards.
//   Each file stores integers in units of 1/q of that space (q is in the file), so
//   tiny countries keep their shape: the app divides by q when it builds its paths.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import mapshaper from 'mapshaper';
import { geoMillerRaw } from 'd3-geo-projection';
import { REGIONS, buildRegions } from './regions.mjs';
import { WATER, buildWater } from './water.mjs';
import { neighbours, shades } from './shades.mjs';
import { polylabel } from './polylabel.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '../..');
const SRC = path.join(HERE, 'source');
const OUT = path.join(ROOT, 'assets/map');

// https://www.naturalearthdata.com/downloads/ (unzip each into source/<name>/)
const SOURCES = {
  countries: 'ne_50m_admin_0_countries', //  naciscdn.org/naturalearth/50m/cultural/…zip
  disputed: 'ne_50m_admin_0_breakaway_disputed_areas',
  places: 'ne_10m_populated_places', //       naciscdn.org/naturalearth/10m/cultural/…zip
  lakes: WATER.lakes, //                      naciscdn.org/naturalearth/50m/physical/…zip
  rivers: WATER.rivers,
  regions: REGIONS.source, //                 naciscdn.org/naturalearth/10m/cultural/…zip
};
const shp = (name) => path.join(SRC, name, `${name}.shp`);

// ── Settings ──────────────────────────────────────────────────────────────────
const WIDTH = 4096;
const LAT_MIN = -58;
const LAT_MAX = 84;
const LEVELS = {
  // simplify = share of removable points kept (mapshaper -simplify, keep-shapes)
  world: { simplify: '12%', q: 4, file: 'world.json', budgetKB: 400 },
  detail: { simplify: '80%', q: 16, file: 'detail.json', budgetKB: 1024 },
};
// Disputed areas that stay normal, tappable countries (ISP works there).
const ALWAYS_COUNTRY = new Set(['TW', 'XK']);
const ALWAYS_COUNTRY_A3 = new Set(['TWN', 'KOS']);
const CITY = { minPop: 100000, minPerCountry: 15, maxPerCountry: 80 };
// Cities inside a disputed area are left out of every city list. Exceptions
// (by Natural Earth ne_id): Nicosia stays under Cyprus. It is the capital and the
// city is divided; Natural Earth's single point happens to fall on the northern side.
const KEEP_IN_GREY = new Map([['1159151209', 'Nicosia (CY)']]);
const REPORT_CITY_COUNTS = ['RO', 'BG', 'AL', 'UA', 'KH'];

// Country labels (docs/world-map.md, "Map design spec (final)", B): tiers by how big the
// largest polygon looks on OUR map (projected area): 0 = the 7 largest, 1 = the next 15,
// 2 = the next 30, 3 = the rest, 4 = very small (below verySmall map units²).
const LABEL_TIERS = { counts: [7, 15, 30], verySmall: 150 };
// Natural Earth NAME, made shorter where it is still long (labels only)
const SHORT_NAMES = { US: 'USA', BA: 'Bosnia', MK: 'N. Macedonia', CD: 'DR Congo' };

// ── Projection ────────────────────────────────────────────────────────────────
const RAD = Math.PI / 180;
const SCALE = WIDTH / (2 * Math.PI); // units per radian of longitude
const millerY = (latDeg) => geoMillerRaw(0, latDeg * RAD)[1];
const Y_TOP = millerY(LAT_MAX);
const HEIGHT = (Y_TOP - millerY(LAT_MIN)) * SCALE;

function project(lon, lat) {
  const clamped = Math.max(LAT_MIN, Math.min(LAT_MAX, lat));
  const [x, y] = geoMillerRaw(lon * RAD, clamped * RAD);
  return [(x + Math.PI) * SCALE, (Y_TOP - y) * SCALE];
}

// ── Helpers ───────────────────────────────────────────────────────────────────
const log = (...a) => console.log(...a);
const usable = (code) => typeof code === 'string' && /^[A-Z]{2}$/.test(code);

async function runMapshaper(commands) {
  const out = await mapshaper.applyCommands(commands);
  const files = Object.values(out);
  return files.map((f) => JSON.parse(typeof f === 'string' ? f : Buffer.from(f).toString()));
}

/** GeoJSON geometry → list of polygons, each a list of rings of [lon, lat]. */
function polygonsOf(geometry) {
  if (!geometry) return [];
  if (geometry.type === 'Polygon') return [geometry.coordinates];
  if (geometry.type === 'MultiPolygon') return geometry.coordinates;
  return [];
}

/** Projects + quantises one ring; drops repeated points; null if it collapses. */
function quantRing(ring, q) {
  const flat = [];
  let px = null;
  let py = null;
  for (const [lon, lat] of ring) {
    const [x, y] = project(lon, lat);
    const ix = Math.round(x * q);
    const iy = Math.round(y * q);
    if (ix === px && iy === py) continue;
    flat.push(ix, iy);
    px = ix;
    py = iy;
  }
  // the closing point repeats the first one: drop it (paths are closed by the app)
  if (flat.length >= 4 && flat[0] === flat[flat.length - 2] && flat[1] === flat[flat.length - 1]) {
    flat.length -= 2;
  }
  return flat.length >= 6 ? flat : null;
}

/** Signed-area-free size of a flat ring (projected units², ignoring holes). */
function ringArea(flat) {
  let a = 0;
  for (let i = 0; i < flat.length; i += 2) {
    const j = (i + 2) % flat.length;
    a += flat[i] * flat[j + 1] - flat[j] * flat[i + 1];
  }
  return Math.abs(a) / 2;
}

function bboxOf(rings) {
  let b = [Infinity, Infinity, -Infinity, -Infinity];
  for (const r of rings) {
    for (let i = 0; i < r.length; i += 2) {
      b = [Math.min(b[0], r[i]), Math.min(b[1], r[i + 1]), Math.max(b[2], r[i]), Math.max(b[3], r[i + 1])];
    }
  }
  return b;
}

/** Even-odd point-in-polygon on lon/lat (flat; fine for these small areas). */
function pointInPolys(x, y, polys) {
  let inside = false;
  for (const poly of polys) {
    for (const ring of poly) {
      for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        const [xi, yi] = ring[i];
        const [xj, yj] = ring[j];
        if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) inside = !inside;
      }
    }
  }
  return inside;
}

const r1 = (n) => Math.round(n * 10) / 10;
const bboxToUnits = (b, q) => b.map((v) => r1(v / q));

// ── Read + simplify (countries and disputed areas share one topology, so their
//    borders are simplified identically and line up exactly) ──────────────────
async function loadLevel(level) {
  const { simplify } = LEVELS[level];
  const [countries, disputed] = await runMapshaper(
    `-i combine-files "${shp(SOURCES.countries)}" "${shp(SOURCES.disputed)}" ` +
      `-clip bbox=-180,${LAT_MIN},180,${LAT_MAX} ` +
      `-simplify ${simplify} keep-shapes ` +
      `-o format=geojson`,
  );
  return { countries: countries.features, disputed: disputed.features };
}

function classify(features, disputedFeatures) {
  const countries = new Map(); // code → { props (main feature), polys: [geojson polygon] }
  const grey = []; // { name, note, polys }
  const noCode = [];

  for (const f of features) {
    const p = f.properties;
    if (p.ADM0_A3 === 'ATA' || p.ISO_A3_EH === 'ATA') continue;
    const code = p.ADM0_A3 === 'KOS' ? 'XK' : p.ISO_A2_EH;
    // Only the disputed layer decides what is disputed. The country layer's own TYPE
    // ("Disputed" for Israel, Kosovo, the Falklands…) is deliberately not used.
    if (!usable(code)) {
      // not drawn as a country; Somaliland, N. Cyprus and Siachen are all in the
      // disputed layer, so they still appear (as land of their own)
      noCode.push(`${p.ADM0_A3} ${p.NAME} (ISO_A2_EH=${p.ISO_A2_EH}, type ${p.TYPE})`);
      continue;
    }
    const entry = countries.get(code) ?? { props: p, polys: [], area: -1 };
    entry.polys.push(...polygonsOf(f.geometry));
    // the main feature of a merged country (e.g. Australia + its small territories)
    // gives the name and label point: the one with the largest population
    if ((p.POP_EST ?? 0) > (entry.props.POP_EST ?? 0)) entry.props = p;
    countries.set(code, entry);
  }

  for (const f of disputedFeatures) {
    const p = f.properties;
    if (ALWAYS_COUNTRY_A3.has(p.ADM0_A3) || ALWAYS_COUNTRY_A3.has(p.BRK_A3)) continue;
    grey.push({ name: p.BRK_NAME || p.NAME, note: p.NOTE_BRK || p.TYPE || '', polys: polygonsOf(f.geometry) });
  }
  return { countries, grey, noCode };
}

function encodePolys(polys, q) {
  const rings = [];
  for (const poly of polys) {
    for (const ring of poly) {
      const flat = quantRing(ring, q);
      if (flat) rings.push(flat);
    }
  }
  return rings;
}

/** Bounding box of the main landmass: the largest polygon plus any polygon near it
 *  (so France = mainland + Corsica, without French Guiana). Used for fly-to. */
function focusBbox(polys, q) {
  const outers = polys.map((poly) => quantRing(poly[0], q)).filter(Boolean);
  if (outers.length === 0) return null;
  outers.sort((a, b) => ringArea(b) - ringArea(a));
  const main = bboxOf([outers[0]]);
  const w = main[2] - main[0];
  const h = main[3] - main[1];
  const pad = Math.max(w, h) * 0.5;
  const near = [main[0] - pad, main[1] - pad, main[2] + pad, main[3] + pad];
  const kept = outers.filter((r) => {
    const b = bboxOf([r]);
    return b[0] >= near[0] && b[1] >= near[1] && b[2] <= near[2] && b[3] <= near[3];
  });
  return bboxOf(kept);
}

function labelPoint(props, polys, q) {
  if (Number.isFinite(props.LABEL_X) && Number.isFinite(props.LABEL_Y)) {
    return project(props.LABEL_X, props.LABEL_Y).map(r1);
  }
  // centroid of the largest polygon's outer ring
  const outers = polys.map((poly) => quantRing(poly[0], q)).filter(Boolean);
  outers.sort((a, b) => ringArea(b) - ringArea(a));
  const r = outers[0];
  let cx = 0;
  let cy = 0;
  let a = 0;
  for (let i = 0; i < r.length; i += 2) {
    const j = (i + 2) % r.length;
    const cross = r[i] * r[j + 1] - r[j] * r[i + 1];
    a += cross;
    cx += (r[i] + r[j]) * cross;
    cy += (r[i + 1] + r[j + 1]) * cross;
  }
  return [r1(cx / (3 * a) / q), r1(cy / (3 * a) / q)];
}

/** The largest polygon on our map (projected): its rings (outer first) and its area. */
function largestPolygon(polys, q) {
  let best = null;
  for (const poly of polys) {
    const outer = quantRing(poly[0], q);
    if (!outer) continue; // smaller than one grid step
    const rings = [outer, ...poly.slice(1).map((r) => quantRing(r, q)).filter(Boolean)];
    const area = ringArea(outer) / (q * q);
    if (!best || area > best.area) best = { rings, area };
  }
  return best;
}

/** Where the name goes: the pole of inaccessibility of the largest polygon (the point
 *  inside it farthest from its edges), in map units. */
function labelAt(props, polys, q) {
  const main = largestPolygon(polys, q);
  if (!main) return labelPoint(props, polys, q);
  const [x, y] = polylabel(main.rings, q); // precision: 1 map unit (q grid steps)
  return [r1(x / q), r1(y / q)];
}

/** Tiers by projected area of the largest polygon: rank → tier. */
function labelTiers(areas) {
  const { counts, verySmall } = LABEL_TIERS;
  const ranked = [...areas].sort((a, b) => b[1] - a[1]);
  const tiers = new Map();
  ranked.forEach(([code, area], i) => {
    let tier = 3;
    if (i < counts[0]) tier = 0;
    else if (i < counts[0] + counts[1]) tier = 1;
    else if (i < counts[0] + counts[1] + counts[2]) tier = 2;
    else if (area < verySmall) tier = 4;
    tiers.set(code, tier);
  });
  return tiers;
}

function translatedNames(props) {
  const names = {};
  for (const [k, v] of Object.entries(props)) {
    const m = /^NAME_([A-Z]{2,3})$/.exec(k);
    if (m && m[1] !== 'EN' && typeof v === 'string' && v.trim()) names[m[1].toLowerCase()] = v.trim();
  }
  return names;
}

// ── Cities ────────────────────────────────────────────────────────────────────
async function buildCities(a3ToCode, codes, greyGeo) {
  const [places] = await runMapshaper(`-i "${shp(SOURCES.places)}" -o format=geojson`);
  const byCountry = new Map();
  const removed = [];
  const keptInGrey = [];
  let unmatched = 0;
  for (const f of places.features) {
    const p = f.properties;
    const code = a3ToCode.get(p.ADM0_A3) ?? a3ToCode.get(p.SOV_A3) ?? (usable(p.ISO_A2) ? p.ISO_A2 : null);
    if (!code || !codes.has(code)) {
      unmatched++;
      continue;
    }
    const [lon, lat] = f.geometry.coordinates;
    const grey = greyGeo.find((g) => pointInPolys(lon, lat, g.polys));
    if (grey && !KEEP_IN_GREY.has(String(p.NE_ID))) {
      removed.push({ code, name: p.NAME, area: grey.name, pop: p.POP_MAX ?? 0 });
      continue;
    }
    if (grey) keptInGrey.push(`${code} ${p.NAME} (in ${grey.name}, kept by exception)`);
    const list = byCountry.get(code) ?? [];
    list.push({
      id: String(p.NE_ID),
      name: p.NAME,
      region: p.ADM1NAME || '',
      pop: p.POP_MAX ?? 0,
      capital: p.ADM0CAP === 1 || /Admin-0 capital/.test(p.FEATURECLA ?? ''),
      lon,
      lat,
    });
    byCountry.set(code, list);
  }

  const out = {};
  const counts = {};
  for (const [code, list] of [...byCountry].sort()) {
    list.sort((a, b) => b.pop - a.pop);
    let chosen = list.filter((c) => c.pop >= CITY.minPop || c.capital);
    if (chosen.length < CITY.minPerCountry) {
      const extra = list.filter((c) => !chosen.includes(c)).slice(0, CITY.minPerCountry - chosen.length);
      chosen = [...chosen, ...extra].sort((a, b) => b.pop - a.pop);
    }
    if (chosen.length > CITY.maxPerCountry) {
      const capitals = chosen.filter((c) => c.capital);
      const rest = chosen.filter((c) => !c.capital).slice(0, CITY.maxPerCountry - capitals.length);
      chosen = [...capitals, ...rest].sort((a, b) => b.pop - a.pop);
    }
    // Natural Earth's region names are unreliable (Tirana is listed in "Durrës"), so
    // a region is kept only to tell apart two cities with the same name
    const nameCount = new Map();
    for (const c of chosen) nameCount.set(c.name, (nameCount.get(c.name) ?? 0) + 1);
    out[code] = chosen.map((c) => {
      const [x, y] = project(c.lon, c.lat);
      const city = { id: c.id, name: c.name, x: r1(x), y: r1(y) };
      if (c.region && nameCount.get(c.name) > 1) city.region = c.region;
      return city;
    });
    counts[code] = chosen.length;
  }
  return { cities: out, counts, unmatched, removed, keptInGrey };
}

// ── Registration list comparison ──────────────────────────────────────────────
function registrationCountries() {
  const dart = fs.readFileSync(path.join(ROOT, 'lib/screens/register_profile_screen.dart'), 'utf8');
  const block = /_countries = \[([\s\S]*?)\];/.exec(dart)?.[1] ?? '';
  return [...block.matchAll(/\(\s*'[^']*',\s*'([^']+)'\s*\)/g)].map((m) => m[1]);
}

// ── Main ──────────────────────────────────────────────────────────────────────
async function main() {
  for (const name of Object.values(SOURCES)) {
    if (!fs.existsSync(shp(name))) throw new Error(`Missing ${shp(name)}: download it first (see SOURCES).`);
  }
  fs.mkdirSync(OUT, { recursive: true });
  log(`Projection: Miller, ${WIDTH} × ${r1(HEIGHT)} units, latitudes ${LAT_MIN}..${LAT_MAX}`);

  const outputs = {};
  let worldCodes = null;
  let meta = null;
  let greyForCities = null;
  let countryPolys = null;

  for (const level of Object.keys(LEVELS)) {
    const { q, file } = LEVELS[level];
    const { countries: feats, disputed } = await loadLevel(level);
    const { countries, grey, noCode } = classify(feats, disputed);

    if (level === 'world') {
      log('\nFeatures with no usable country code (not tappable):');
      for (const s of noCode) log(`  - ${s}`);
    }

    const codes = [...countries.keys()].sort();
    if (worldCodes && codes.join() !== worldCodes.join()) throw new Error('world/detail country sets differ');
    worldCodes = codes;

    const countryOut = {};
    for (const code of codes) {
      const { props, polys } = countries.get(code);
      let rings = encodePolys(polys, q);
      if (rings.length === 0) {
        // smaller than one grid step (e.g. Vatican at world level): keep a tiny
        // diamond at its label point so the country still exists on every level
        const [lx, ly] = labelPoint(props, polys, q).map((v) => Math.round(v * q));
        rings = [[lx, ly - 1, lx + 1, ly, lx, ly + 1, lx - 1, ly]];
        log(`  (${level}: ${code} is smaller than one grid step, stored as a minimal diamond)`);
      }
      countryOut[code] = { p: rings };
      if (level === 'detail') {
        // metadata from the detail level (most precise), stored once in world.json
        meta ??= {};
        meta[code] = {
          name: props.NAME_EN || props.NAME,
          names: translatedNames(props),
          bbox: bboxToUnits(bboxOf(rings), q),
          focus: bboxToUnits(focusBbox(polys, q), q),
          label: labelAt(props, polys, q),
          short: SHORT_NAMES[code] ?? props.NAME,
          mainArea: largestPolygon(polys, q)?.area ?? 0,
        };
      }
    }
    const greyOut = grey
      .map((g) => ({ name: g.name, p: encodePolys(g.polys, q) }))
      .filter((g) => g.p.length > 0);

    if (level === 'detail') {
      countryPolys = new Map([...countries].map(([c, e]) => [c, e.polys]));
      greyForCities = grey.map((g) => ({ name: g.name, polys: g.polys }));
      log('\nDisputed areas (drawn as land in a neighbour\'s shade, no name, not tappable):');
      for (const g of grey) log(`  - ${g.name}: ${g.note}`);
      log(`  (kept as normal countries: ${[...ALWAYS_COUNTRY].join(', ')})`);
    }
    outputs[level] = { q, file, countries: countryOut, disputed: greyOut };
  }

  const a3ToCode = new Map();
  const countriesSrc = (await runMapshaper(`-i "${shp(SOURCES.countries)}" -o format=geojson`))[0];
  for (const f of countriesSrc.features) {
    const p = f.properties;
    const code = p.ADM0_A3 === 'KOS' ? 'XK' : p.ISO_A2_EH;
    if (usable(code)) a3ToCode.set(p.ADM0_A3, code);
  }
  const codeSet = new Set(worldCodes);

  const regionCounts = await buildRegions({
    srcDir: SRC, outFile: path.join(OUT, 'region_lines.json'), project, a3ToCode, codes: codeSet,
    greys: greyForCities, countryPolys, log, clip: [LAT_MIN, LAT_MAX],
  });
  for (const [code, n] of regionCounts) meta[code].regions = n;

  await buildWater({ srcDir: SRC, outFile: path.join(OUT, 'water.json'), project, log, clip: [LAT_MIN, LAT_MAX] });

  // label tiers, by the largest polygon's area on our map
  const tierOf = labelTiers(worldCodes.map((c) => [c, meta[c].mainArea]));
  for (const code of worldCodes) {
    meta[code].labelTier = tierOf.get(code);
    delete meta[code].mainArea;
  }

  // a shade per country, so neighbours without teachers stand apart (shades.mjs).
  // Disputed areas are drawn as ordinary land too, by the same rule: each its own shade,
  // never the same as a neighbour's, so none looks like part of the country next to it
  // (no name, no tap, no selection, no counts).
  const adj = neighbours({
    ...outputs.detail.countries,
    ...Object.fromEntries(outputs.detail.disputed.map((d) => [`disputed:${d.name}`, { p: d.p }])),
  });
  const shade = shades(adj);
  for (const code of worldCodes) meta[code].shade = shade.get(code);
  // only 4 shades: where disputed pieces crowd together (Kashmir) one may share a shade
  // with another disputed piece, never with a country
  const isCountry = (n) => !n.startsWith('disputed:');
  const disputedShade = new Map(
    outputs.detail.disputed.map((d) => {
      const key = `disputed:${d.name}`;
      let s = shade.get(key) ?? 0;
      if (s > 3) {
        const taken = new Set([...adj.get(key)].filter(isCountry).map((n) => shade.get(n)));
        s = [0, 1, 2, 3].find((t) => !taken.has(t)) ?? 0;
      }
      return [d.name, { shade: s }];
    }),
  );
  for (const level of Object.keys(LEVELS)) {
    for (const d of outputs[level].disputed) d.shade = disputedShade.get(d.name)?.shade ?? 0;
  }

  // world.json carries the metadata; detail.json only geometry (same codes)
  for (const code of worldCodes) Object.assign(outputs.world.countries[code], meta[code]);

  for (const level of Object.keys(LEVELS)) {
    const o = outputs[level];
    const json = {
      version: 1,
      source: 'Natural Earth 1:50m (public domain)',
      projection: { name: 'miller', width: WIDTH, height: r1(HEIGHT), latMin: LAT_MIN, latMax: LAT_MAX },
      q: o.q,
      countries: o.countries,
      disputed: o.disputed,
    };
    fs.writeFileSync(path.join(OUT, o.file), JSON.stringify(json));
  }

  // cities
  const { cities, counts, unmatched, removed, keptInGrey } = await buildCities(a3ToCode, codeSet, greyForCities);
  fs.writeFileSync(path.join(OUT, 'cities.json'), JSON.stringify({ version: 1, cities }));

  // For the Cloud Functions (functions/map/): which country codes and city ids exist,
  // and English name → code, so the server can check what users wrote on their own
  // document and count users whose countryCode is not filled in yet.
  const places = {
    version: 1,
    countries: Object.fromEntries(worldCodes.map((code) => [code, (cities[code] ?? []).map((c) => c.id)])),
    names: Object.fromEntries(worldCodes.map((code) => [meta[code].name.toLowerCase(), code])),
  };
  fs.writeFileSync(path.join(ROOT, 'functions/map/places.json'), JSON.stringify(places));

  // ── Reports ──
  log(`\nCountries on the map: ${worldCodes.length}`);
  log('\nFile sizes:');
  for (const [file, budget] of [
    ['world.json', LEVELS.world.budgetKB],
    ['detail.json', LEVELS.detail.budgetKB],
    ['cities.json', null],
    ['../../functions/map/places.json', null],
  ]) {
    const kb = fs.statSync(path.join(OUT, file)).size / 1024;
    log(`  ${file.padEnd(12)} ${kb.toFixed(0).padStart(5)} KB${budget ? ` (target ≤ ${budget} KB)${kb > budget ? '  OVER' : ''}` : ''}`);
  }

  const byShade = [0, 1, 2, 3].map((s) => worldCodes.filter((c) => shade.get(c) === s));
  for (const [n, v] of disputedShade) {
    for (const m of [...adj.get(`disputed:${n}`)].filter(isCountry)) {
      if (shade.get(m) === v.shade) throw new Error(`disputed ${n} shares a shade with ${m}`);
    }
  }
  const tiers = [0, 1, 2, 3, 4].map((t) => worldCodes.filter((c) => meta[c].labelTier === t));
  log(`\nLabel tiers (7 largest / next 15 / next 30 / rest / very small): ${tiers.map((l) => l.length).join(' / ')}`);
  for (const t of [0, 1]) log(`  tier ${t + 1}: ${tiers[t].map((c) => meta[c].short).join(', ')}`);
  log(`  very small: ${tiers[4].map((c) => c).join(' ')}`);
  for (const c of ['RU', 'US', 'CA', 'CN']) {
    const [x, y] = meta[c].label;
    log(`  ${c} label at ${x}, ${y}`);
  }

  log(`\nShades (countries without teachers): ${byShade.map((l) => l.length).join(' / ')}`);
  log(`  fourth shade, where three can't keep neighbours apart: ${byShade[3].join(' ') || 'none'}`);
  log(`  disputed areas (shades): ${[...disputedShade].map(([n, v]) => `${n} ${v.shade}`).join(', ')}`);

  log('\nCities per country (selected):');
  for (const c of REPORT_CITY_COUNTS) log(`  ${c}: ${counts[c] ?? 0}`);
  const total = Object.values(counts).reduce((a, b) => a + b, 0);
  log(`  all countries: ${total} cities in ${Object.keys(counts).length} countries; ${unmatched} places not matched to a map country`);
  const noCities = worldCodes.filter((c) => !counts[c]);
  if (noCities.length) log(`  countries with no cities: ${noCities.join(' ')}`);
  log(`\nPlaces inside a grey area, removed from every city list (${removed.length}):`);
  for (const r of removed.sort((a, b) => a.code.localeCompare(b.code) || b.pop - a.pop)) {
    log(`  - ${r.code} ${r.name} (in ${r.area}, pop ${r.pop.toLocaleString('en')})`);
  }
  for (const s of keptInGrey) log(`  + ${s}`);
  for (const [id, label] of KEEP_IN_GREY) {
    if (!keptInGrey.some((s) => s.includes(label.split(' ')[0]))) throw new Error(`exception ${label} (${id}) not found`);
  }

  log('\nRegistration list vs map (lib/screens/register_profile_screen.dart):');
  const byName = new Map();
  for (const code of worldCodes) {
    const m = meta[code];
    byName.set(m.name.toLowerCase(), code);
  }
  for (const f of countriesSrc.features) {
    const p = f.properties;
    const code = p.ADM0_A3 === 'KOS' ? 'XK' : p.ISO_A2_EH;
    if (!codeSet.has(code)) continue;
    for (const n of [p.NAME, p.NAME_LONG, p.ADMIN, p.NAME_EN, p.FORMAL_EN]) {
      if (n && !byName.has(n.toLowerCase())) byName.set(n.toLowerCase(), `${code} (as "${n}")`);
    }
  }
  for (const name of registrationCountries()) {
    const exact = worldCodes.find((c) => meta[c].name === name);
    if (exact) log(`  ok        ${name} → ${exact}`);
    else log(`  MISMATCH  ${name} → ${byName.get(name.toLowerCase()) ?? 'no match'} (map name differs)`);
  }
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
