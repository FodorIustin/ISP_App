// Lakes and main rivers (Natural Earth 1:50m) → assets/map/water.json. Each ring or line:
// x, y of the first point, then differences, in units of 1/q map units.
import fs from 'node:fs';
import path from 'node:path';
import mapshaper from 'mapshaper';

export const WATER = {
  lakes: 'ne_50m_lakes',
  rivers: 'ne_50m_rivers_lake_centerlines',
  riverRank: 4, // main rivers only (scalerank 0–4)
  simplify: 0.02, // degrees
  q: 16,
};

export async function buildWater({ srcDir, outFile, project, log, clip }) {
  const { q, simplify } = WATER;
  async function lines(source, filter) {
    const res = await mapshaper.applyCommands(
      `-i "${path.join(srcDir, source, `${source}.shp`)}" -filter "${filter}" ` +
        `-clip bbox=-180,${clip[0]},180,${clip[1]} ` +
        `-simplify planar interval=${simplify} keep-shapes -o format=geojson`,
    );
    const out = [];
    for (const { geometry: g } of JSON.parse(Object.values(res)[0]).features) {
      if (!g) continue;
      const list = g.type === 'LineString' ? [g.coordinates]
        : g.type === 'MultiPolygon' ? g.coordinates.flat() : g.coordinates;
      for (const l of list) {
        const e = encodeArc(l, project, q);
        if (e.length >= (g.type.includes('Polygon') ? 6 : 4)) out.push(e);
      }
    }
    return out;
  }
  const lakes = await lines(WATER.lakes, 'true');
  const rivers = await lines(WATER.rivers, `scalerank <= ${WATER.riverRank}`);
  const json = JSON.stringify({ version: 1, q, lakes, rivers });
  fs.writeFileSync(outFile, json);
  log(`\nWater: ${lakes.length} lake outlines, ${rivers.length} river lines, ${(json.length / 1024).toFixed(0)} KB`);
}

/**
 * One line as integers in units of 1/q map units: the first point absolute, the rest as
 * deltas (repeated points dropped, the last kept).
 */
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
