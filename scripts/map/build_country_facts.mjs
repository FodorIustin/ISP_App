// Builds assets/map/facts.json: each country's capital and population, for the
// "Did you know?" line in the map's country sheet. Offline, once.
//
//   cd scripts/map && node build_country_facts.mjs
//
// Input: the Natural Earth files build_map_data.js already uses (scripts/map/source/):
// ne_50m_admin_0_countries (POP_EST, POP_YEAR) and ne_10m_populated_places (ADM0CAP).
// Country codes as in build_map_data.js (ISO_A2_EH; Kosovo XK). No teacher data.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import mapshaper from 'mapshaper';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '../..');
const SRC = path.join(HERE, 'source');
const shp = (name) => path.join(SRC, name, `${name}.shp`);
// Where Natural Earth's flagged capital is not the one to show: contested (none shown,
// only the population), or the seat of government where the official capital differs.
const CAPITAL = {
  IL: null,
  PS: null,
  TZ: 'Dodoma',
  BJ: 'Porto-Novo',
  LK: 'Sri Jayawardenepura Kotte',
  SS: 'Juba', // not flagged in Natural Earth
};
const usable = (c) => typeof c === 'string' && /^[A-Z]{2}$/.test(c);

async function read(name) {
  const out = await mapshaper.applyCommands(`-i "${shp(name)}" -o format=geojson out.json`);
  return JSON.parse(out['out.json']).features.map((f) => f.properties);
}

const world = JSON.parse(fs.readFileSync(path.join(ROOT, 'assets/map/world.json'), 'utf8'));
const codes = new Set(Object.keys(world.countries));

const facts = {};
const a3ToCode = new Map();
for (const p of await read('ne_50m_admin_0_countries')) {
  const code = p.ADM0_A3 === 'KOS' ? 'XK' : p.ISO_A2_EH;
  if (!usable(code) || !codes.has(code)) continue;
  a3ToCode.set(p.ADM0_A3, code);
  const pop = p.POP_EST ?? 0;
  // a merged country (e.g. Australia + its small territories): the main feature
  if (!facts[code] || pop > facts[code].population) {
    facts[code] = { population: Math.round(pop), year: p.POP_YEAR ?? null, capitals: [] };
  }
}

for (const p of await read('ne_10m_populated_places')) {
  if (p.ADM0CAP !== 1) continue; // Natural Earth's capital flag
  const code = a3ToCode.get(p.ADM0_A3) ?? a3ToCode.get(p.SOV_A3);
  if (!code) continue;
  // English where the local name differs (København → Copenhagen), one space
  const local = String(p.NAME).replace(/\s+/g, ' ').trim();
  const en = String(p.NAME_EN || p.NAME).replace(/\s+/g, ' ').trim();
  const name = local.startsWith(en) ? local : en;
  facts[code].capitals.push({ name, pop: p.POP_MAX ?? 0 });
}

const out = {};
for (const code of [...Object.keys(facts)].sort()) {
  const f = facts[code];
  const capitals = code in CAPITAL
    ? [CAPITAL[code]].filter(Boolean)
    : f.capitals.sort((a, b) => b.pop - a.pop).map((c) => c.name);
  out[code] = {
    ...(capitals.length ? { capital: capitals.join(', ') } : {}),
    ...(f.population > 0 ? { population: f.population, year: f.year } : {}),
  };
}
const missing = [...codes].filter((c) => !out[c]?.capital);
fs.writeFileSync(path.join(ROOT, 'assets/map/facts.json'), JSON.stringify({ version: 1, countries: out }));
console.log(`facts: ${Object.keys(out).length} countries; no capital: ${missing.join(' ') || 'none'}`);
for (const c of ['RO', 'BG', 'ZA', 'BO', 'NL', 'MN', 'GL', 'HK', 'SS', 'PS', 'GB', 'DK', 'US', 'IL', 'JP', 'NL', 'TZ', 'LK', 'BJ']) console.log(c, JSON.stringify(out[c]));
