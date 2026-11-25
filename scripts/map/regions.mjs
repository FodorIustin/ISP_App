// Regions (Natural Earth 1:10m states/provinces) → assets/map/regions/XX.json, one
// file per country, loaded by the app only for the country being looked at.
//
// A file stores each border once ("arcs", as in TopoJSON): a region is a list of rings,
// a ring a list of arc numbers (~n = arc n backwards). Arc: x, y of the first point,
// then differences, in units of 1/q map units. An arc used by two regions is an inner
// border: only those are drawn, so regions (1:10m) never fight with the country's own
// outline (1:50m).
import fs from 'node:fs';
import path from 'node:path';
import mapshaper from 'mapshaper';

export const REGIONS = {
  source: 'ne_10m_admin_1_states_provinces',
  simplify: 0.01, // degrees: details smaller than this are dropped
  q: 16,
  budgetKB: 4096,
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

/** → { codes: Map(code → regions count), sizes, report lines } */
export async function buildRegions({ srcDir, outDir, project, a3ToCode, codes, greys, countryPolys, log, clip }) {
  const { source, simplify, q, budgetKB } = REGIONS;
  const file = path.join(srcDir, source, `${source}.shp`);
  const res = await mapshaper.applyCommands(
    `-i "${file}" -clip bbox=-180,${clip[0]},180,${clip[1]} ` +
      `-each "cx=this.innerX, cy=this.innerY" -simplify planar interval=${simplify} keep-shapes ` +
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

  fs.rmSync(outDir, { recursive: true, force: true });
  fs.mkdirSync(outDir, { recursive: true });
  const sizes = new Map();
  const counts = new Map();
  for (const [code, list] of [...byCode].sort()) {
    if (list.length < 2) continue; // one region = the country itself
    const out = await mapshaper.applyCommands(
      '-i r.json -o out.json format=topojson no-quantization',
      { 'r.json': { type: 'FeatureCollection', features: list } },
    );
    const topo = JSON.parse(Object.values(out)[0]);
    const arcs = topo.arcs.map((a) => encodeArc(a, project, q));
    const regions = Object.values(topo.objects)[0].geometries
      .filter((g) => g.arcs)
      .map((g) => {
        const rings = (g.type === 'Polygon' ? [g.arcs] : g.arcs).flat();
        const [x, y] = project(g.properties.cx, g.properties.cy).map((v) => Math.round(v * 10) / 10);
        return { n: g.properties.n, l: [x, y], a: rings };
      });
    const json = JSON.stringify({ version: 1, q, arcs, regions });
    fs.writeFileSync(path.join(outDir, `${code}.json`), json);
    sizes.set(code, Buffer.byteLength(json));
    counts.set(code, regions.length);
  }

  const total = [...sizes.values()].reduce((a, b) => a + b, 0) / 1024;
  log(`\nRegions: ${[...counts.values()].reduce((a, b) => a + b, 0)} in ${counts.size} countries, ` +
    `${total.toFixed(0)} KB (target ≤ ${budgetKB} KB)${total > budgetKB ? '  OVER' : ''}`);
  const line = (c) => `  ${c}  ${(sizes.get(c) / 1024).toFixed(0).padStart(4)} KB, ${counts.get(c)} regions`;
  log(' largest files:');
  for (const [c] of [...sizes].sort((a, b) => b[1] - a[1]).slice(0, 8)) log(line(c));
  log(' asked for:');
  for (const c of ['US', 'RU', 'CA', 'CN', 'RO']) log(line(c));
  log(` left out (${dropped.length}):`);
  for (const d of dropped.sort()) log(`  - ${d}`);
  log(` not matched to a map country: ${[...unmatched].map(([a, n]) => `${a} ${n}`).join(', ')}`);
  return counts;
}
