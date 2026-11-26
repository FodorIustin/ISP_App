// Region borders (Natural Earth 1:10m states/provinces) → assets/map/region_lines.json:
// one line mesh of the INTERIOR boundaries between regions of the same country (no
// coastlines, no country borders), at two detail levels like the countries, so the app
// draws all of them at every zoom (docs/world-map.md, "Map design spec (final)", A).
//
// Per country, its regions go through a TopoJSON topology, which stores each border once
// ("arcs"); an arc used by two regions is an interior border. File:
//   { version, q, world: { XX: { b: [line, …] } }, detail: { XX: { b: [line, …] } } }
// A line: x, y of the first point, then differences, in units of 1/q map units.
// b = size bucket: the smaller of the two regions a line separates is about 2^(b/2) map
// units across (the diagonal of its box), so the app draws a line only once both
// regions are big enough on screen (docs/world-map.md, "Map design spec (final)", A).
import fs from 'node:fs';
import path from 'node:path';
import mapshaper from 'mapshaper';

export const REGIONS = {
  source: 'ne_10m_admin_1_states_provinces',
  // degrees: details smaller than this are dropped (world: zoomed out, detail: zoomed in)
  simplify: { world: 0.08, detail: 0.01 },
  q: 16,
  budgetKB: { world: 400, detail: 1536 },
};

const inRings = (x, y, rings) => {
  let inside = false;
  for (const ring of rings) {
    for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      const [xi, yi] = ring[i];
      const [xj, yj] = ring[j];
      if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) inside = !inside;
    }
  }
  return inside;
};
const inPolys = (x, y, polys) => inRings(x, y, polys.flat());

/** Share of a region (by sample points) that lies in grey areas. */
function greyShare(polys, greys) {
  const pts = polys.flat(2);
  const xs = pts.map((p) => p[0]);
  const ys = pts.map((p) => p[1]);
  const min = (a) => a.reduce((m, v) => Math.min(m, v), Infinity);
  const max = (a) => a.reduce((m, v) => Math.max(m, v), -Infinity);
  const [x0, x1, y0, y1] = [min(xs), max(xs), min(ys), max(ys)];
  let inside = 0;
  let grey = 0;
  const N = 24;
  for (let i = 0; i < N; i++) {
    for (let j = 0; j < N; j++) {
      const x = x0 + ((i + 0.5) / N) * (x1 - x0);
      const y = y0 + ((j + 0.5) / N) * (y1 - y0);
      if (!inPolys(x, y, polys)) continue;
      inside++;
      if (greys.some((g) => inPolys(x, y, g.polys))) grey++;
    }
  }
  return inside ? grey / inside : 0;
}

export function encodeArc(arc, project, q) {
  const out = [];
  let px = 0;
  let py = 0;
  arc.forEach(([lon, lat], i) => {
    const [x, y] = project(lon, lat).map((v) => Math.round(v * q));
    if (i > 0 && x === px && y === py && i < arc.length - 1) return;
    out.push(i === 0 ? x : x - px, i === 0 ? y : y - py);
    px = x;
    py = y;
  });
  return out;
}

/** Arcs of a topology used by two or more regions: the interior borders. */
function interiorArcs(topo, project) {
  const users = new Map(); // arc → set of geometry indices
  const geometries = Object.values(topo.objects)[0].geometries;
  geometries.forEach((g, gi) => {
    if (!g.arcs) return;
    const rings = (g.type === 'Polygon' ? [g.arcs] : g.arcs).flat();
    for (const ring of rings) {
      for (const n of ring) {
        const id = n < 0 ? ~n : n;
        let s = users.get(id);
        if (!s) users.set(id, (s = new Set()));
        s.add(gi);
      }
    }
  });
  // each region's size on our map: the diagonal of its projected box
  const across = geometries.map((g) => {
    if (!g.arcs) return 0;
    let x0 = Infinity;
    let y0 = Infinity;
    let x1 = -Infinity;
    let y1 = -Infinity;
    for (const ring of (g.type === 'Polygon' ? [g.arcs] : g.arcs).flat()) {
      for (const n of ring) {
        for (const [lon, lat] of topo.arcs[n < 0 ? ~n : n]) {
          const [x, y] = project(lon, lat);
          x0 = Math.min(x0, x);
          y0 = Math.min(y0, y);
          x1 = Math.max(x1, x);
          y1 = Math.max(y1, y);
        }
      }
    }
    return Math.hypot(x1 - x0, y1 - y0);
  });
  return [...users]
    .filter(([, s]) => s.size >= 2)
    .map(([id, s]) => ({ arc: topo.arcs[id], size: Math.min(...[...s].map((g) => across[g])) }));
}

/** Half-octave size bucket of a line (see the file format above). */
export const sizeBucket = (size) => Math.floor(Math.log2(Math.max(size, 0.01)) * 2);

/** → Map(code → regions count); writes [outFile] */
export async function buildRegions({ srcDir, outFile, project, a3ToCode, codes, greys, countryPolys, log, clip }) {
  const { source, simplify, q, budgetKB } = REGIONS;
  const file = path.join(srcDir, source, `${source}.shp`);
  const res = await mapshaper.applyCommands(
    `-i "${file}" -clip bbox=-180,${clip[0]},180,${clip[1]} ` +
      `-each "cx=this.innerX, cy=this.innerY" -simplify planar interval=${simplify.detail} keep-shapes ` +
      `-o format=geojson`,
  );
  const { features } = JSON.parse(Object.values(res)[0]);

  const byCode = new Map();
  const unmatched = new Map();
  const dropped = [];
  for (const f of features) {
    const p = f.properties;
    const g = f.geometry;
    if (!g) continue;
    const polys = g.type === 'Polygon' ? [g.coordinates] : g.coordinates;
    const code = a3ToCode.get(p.adm0_a3) ?? (codes.has(p.iso_a2) ? p.iso_a2 : null);
    if (!code || !codes.has(code)) {
      unmatched.set(p.admin, (unmatched.get(p.admin) ?? 0) + 1);
      continue;
    }
    const name = (p.name_en || p.name || '').trim();
    // the grey rule: a region mostly inside a disputed area belongs to no list
    const share = greyShare(polys, greys);
    if (share >= 0.5) {
      dropped.push(`${code} ${name} (${Math.round(share * 100)}% grey)`);
      continue;
    }
    // Natural Earth's two layers disagree: the land is another country on our map
    const other = [...countryPolys].find(([c, cp]) => c !== code && inPolys(p.cx, p.cy, cp));
    if (other && !inPolys(p.cx, p.cy, countryPolys.get(code))) {
      dropped.push(`${code} ${name} (drawn as ${other[0]} on the map)`);
      continue;
    }
    const list = byCode.get(code) ?? [];
    list.push({ type: 'Feature', properties: { n: name, cx: p.cx, cy: p.cy }, geometry: g });
    byCode.set(code, list);
  }

  const lines = { world: {}, detail: {} };
  const counts = new Map();
  const roSizes = [];
  for (const [code, list] of [...byCode].sort()) {
    if (list.length < 2) continue; // one region = the country itself: no interior borders
    counts.set(code, list.length);
    for (const level of ['world', 'detail']) {
      const extra = level === 'world' ? `-simplify planar interval=${simplify.world} keep-shapes ` : '';
      const out = await mapshaper.applyCommands(
        `-i r.json ${extra}-o out.json format=topojson no-quantization`,
        { 'r.json': { type: 'FeatureCollection', features: list } },
      );
      const byBucket = {};
      for (const { arc, size } of interiorArcs(JSON.parse(Object.values(out)[0]), project)) {
        const e = encodeArc(arc, project, q);
        if (e.length < 4) continue;
        (byBucket[sizeBucket(size)] ??= []).push(e);
        if (level === 'detail' && code === 'RO') roSizes.push(size);
      }
      if (Object.keys(byBucket).length) lines[level][code] = byBucket;
    }
  }
  const json = JSON.stringify({ version: 2, q, ...lines });
  fs.writeFileSync(outFile, json);

  const kb = (level) => JSON.stringify(lines[level]).length / 1024;
  log(`\nRegion borders: ${[...counts.values()].reduce((a, b) => a + b, 0)} regions in ${counts.size} countries; ` +
    `interior lines ${(json.length / 1024).toFixed(0)} KB`);
  for (const level of ['world', 'detail']) {
    log(`  ${level}: ${kb(level).toFixed(0)} KB (target ≤ ${budgetKB[level]} KB)${kb(level) > budgetKB[level] ? '  OVER' : ''}`);
  }
  const without = [...counts.keys()].filter((c) => !lines.detail[c]);
  if (without.length) log(`  countries with regions but no interior line: ${without.join(' ')}`);
  // Romania selected on a phone: about 3.3 px per map unit; lines need 50 px
  const shown = roSizes.filter((s) => s * 3.3 >= 50).length;
  log(`  RO: ${counts.get('RO')} regions, ${roSizes.length} interior lines; ` +
    `${shown} drawn when Romania is selected on a phone (3.3 px/unit), all from ` +
    `${(50 / Math.min(...roSizes)).toFixed(1)} px/unit`);
  log(` left out (${dropped.length}):`);
  for (const d of dropped.sort()) log(`  - ${d}`);
  log(` not matched to a map country: ${[...unmatched].map(([a, n]) => `${a} ${n}`).join(', ')}`);
  return counts;
}
