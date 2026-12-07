// Builds the world map's raster tiles (assets/map/tiles/), once, offline.
//
//   node build_raster_tiles.mjs
//
// Input (public domain, Natural Earth 1:50m rasters, 10800 × 5400, plate carrée), unzipped
// into scripts/map/source/raster/ (gitignored):
//   naciscdn.org/naturalearth/50m/raster/SR_50M.zip        shaded relief (grey)
//   naciscdn.org/naturalearth/50m/raster/OB_50M.zip        ocean bottom (blues)
//   naciscdn.org/naturalearth/50m/raster/NE2_50M_SR_W.zip  Natural Earth II (colours)
// Tools: macOS `sips` (decodes the TIFFs) and `cwebp` (libwebp, encodes the tiles). No
// GDAL: going from plate carrée to our Miller projection only moves rows (x stays linear
// in longitude), which is done here.
//
// Output: assets/map/tiles/<layer>/<z>_<x>_<y>.webp and assets/map/tiles/manifest.json.
// Tiles are TILE × TILE pixels in the map's coordinate space (lib/services/map_projection.dart):
// level z has scaleOf(z) = 0.5 · 2^z pixels per map unit, so tile (x, y) covers map units
// [x, x+1) × [y, y+1) times TILE / scaleOf(z). Tiles that would add nothing (flat relief,
// no ocean depth, no land) are left out and listed as absent in the manifest.
//
// Layers (each stored as what the app needs, so it never does image maths):
//   relief    grey, 128 = flat (no change); darker = shadow, lighter = sunlit slope.
//             Drawn with BlendMode.softLight over the land colours.
//   ocean     grey, 0 = shallow / land, 255 = deepest ocean. Turned into a tint of the
//             ocean colour by a colour matrix in the app.
//   physical  colours of the land (greens, browns, deserts, snow, with relief). Water is
//             filled with the nearby land colour, because the app clips this layer to its
//             own (vector) coastlines, which don't match the raster's pixel for pixel.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync, spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '../..');
const SRC = path.join(HERE, 'source/raster');
const OUT = path.join(ROOT, 'assets/map/tiles');

// must match lib/services/map_projection.dart and build_map_data.js
const WIDTH = 4096;
const LAT_MIN = -58;
const LAT_MAX = 84;
const SCALE = WIDTH / (2 * Math.PI);
const millerY = (latDeg) => 1.25 * Math.log(Math.tan(Math.PI / 4 + 0.4 * (latDeg * Math.PI) / 180));
const Y_TOP = millerY(LAT_MAX);
const HEIGHT = (Y_TOP - millerY(LAT_MIN)) * SCALE;
/** Map y (units) → latitude (degrees). */
const latOf = (y) => ((2.5 * Math.atan(Math.exp((Y_TOP - y / SCALE) / 1.25)) - 0.625 * Math.PI) * 180) / Math.PI;

const TILE = 512;
const LEVELS = [0, 1, 2]; // 0.5, 1 and 2 px per map unit (source: ~2.6 at the equator)
const scaleOf = (z) => 0.5 * 2 ** z;

// cwebp settings per layer, and whether a tile is worth shipping
const LAYERS = {
  relief: { channels: 1, args: ['-q', '62', '-m', '6', '-sharp_yuv'], keep: (s) => s.maxDev > 6 },
  // smooth: 1 px per map unit is enough (the finest level is not shipped)
  ocean: { channels: 1, args: ['-q', '55', '-m', '6'], keep: (s) => s.max > 8, maxZ: 1 },
  physical: { channels: 3, args: ['-q', '70', '-m', '6', '-sharp_yuv'], keep: (s) => s.land > 0 },
};
const only = process.argv[2]; // optional: one layer

// ── Source images ─────────────────────────────────────────────────────────────
const SW = 10800;
const SH = 5400;

/** Decodes a Natural Earth TIFF to {data: RGB bytes, top-down}. */
function loadTiff(rel) {
  const tif = path.join(SRC, rel);
  const bmp = tif.replace(/\.tif$/, '.bmp');
  if (!fs.existsSync(bmp)) execFileSync('sips', ['-s', 'format', 'bmp', tif, '--out', bmp], { stdio: 'ignore' });
  const b = fs.readFileSync(bmp);
  const off = b.readUInt32LE(10);
  const w = b.readInt32LE(18);
  const h = b.readInt32LE(22);
  const bpp = b.readUInt16LE(28);
  if (w !== SW || Math.abs(h) !== SH || bpp !== 24) throw new Error(`${rel}: unexpected ${w}×${h}×${bpp}`);
  const row = Math.ceil((SW * 3) / 4) * 4;
  const data = Buffer.alloc(SW * SH * 3);
  for (let j = 0; j < SH; j++) {
    const src = off + (h < 0 ? j : SH - 1 - j) * row;
    for (let i = 0; i < SW; i++) {
      // BMP is BGR
      data[(j * SW + i) * 3] = b[src + i * 3 + 2];
      data[(j * SW + i) * 3 + 1] = b[src + i * 3 + 1];
      data[(j * SW + i) * 3 + 2] = b[src + i * 3];
    }
  }
  return data;
}

/**
 * Resamples a source (per-pixel function of source index → values) onto the finest level
 * in our projection, 2 × 2 samples per pixel, bilinear.
 */
function reproject(channels, valueAt) {
  const s = scaleOf(LEVELS.at(-1));
  const w = Math.ceil((WIDTH * s) / TILE) * TILE;
  const h = Math.ceil((HEIGHT * s) / TILE) * TILE;
  const out = new Float32Array(w * h * channels);
  const acc = new Float32Array(channels);
  const tmp = new Float32Array(channels);
  for (let py = 0; py < h; py++) {
    const rows = [];
    for (const dy of [0.25, 0.75]) {
      const y = Math.min((py + dy) / s, HEIGHT); // beyond the map: its bottom edge repeated
      const lat = latOf(y);
      const sy = Math.min(Math.max((90 - lat) * 30 - 0.5, 0), SH - 1.001);
      rows.push(sy);
    }
    for (let px = 0; px < w; px++) {
      acc.fill(0);
      for (const sy of rows) {
        for (const dx of [0.25, 0.75]) {
          const lon = (((px + dx) / s) / WIDTH) * 360 - 180;
          const sx = Math.min(Math.max((lon + 180) * 30 - 0.5, 0), SW - 1.001);
          const i = Math.floor(sx), j = Math.floor(sy);
          const fx = sx - i, fy = sy - j;
          for (const [ii, jj, wgt] of [[i, j, (1 - fx) * (1 - fy)], [i + 1, j, fx * (1 - fy)], [i, j + 1, (1 - fx) * fy], [i + 1, j + 1, fx * fy]]) {
            valueAt(jj * SW + ii, tmp);
            for (let c = 0; c < channels; c++) acc[c] += tmp[c] * wgt * 0.25;
          }
        }
      }
      out.set(acc, (py * w + px) * channels);
    }
  }
  return { w, h, channels, data: out };
}

/** Halves an image (2 × 2 average). */
function half(img) {
  const w = img.w / 2, h = img.h / 2, c = img.channels;
  const data = new Float32Array(w * h * c);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      for (let k = 0; k < c; k++) {
        const at = (yy, xx) => img.data[(yy * img.w + xx) * c + k];
        data[(y * w + x) * c + k] = (at(2 * y, 2 * x) + at(2 * y, 2 * x + 1) + at(2 * y + 1, 2 * x) + at(2 * y + 1, 2 * x + 1)) / 4;
      }
    }
  }
  return { w, h, channels: c, data };
}

// ── Layers ────────────────────────────────────────────────────────────────────
function reliefLayer() {
  const sr = loadTiff('SR_50M/SR_50M.tif');
  const FLAT = 206; // flat land and all water (checked: 206 is ~75% of the pixels)
  return reproject(1, (k, o) => {
    const v = sr[k * 3];
    // 128 = no change under softLight; shadows down to 0, sunlit slopes up to ~190
    o[0] = v <= FLAT ? 128 * (v / FLAT) ** 1.15 : 128 + ((v - FLAT) / (255 - FLAT)) * 62;
  });
}

function oceanLayer() {
  const ob = loadTiff('OB_50M/OB_50M/OB_50M.tif');
  const lum = (k) => 0.299 * ob[k * 3] + 0.587 * ob[k * 3 + 1] + 0.114 * ob[k * 3 + 2];
  const SHALLOW = 0.299 * 129 + 0.587 * 183 + 0.114 * 219; // OB's land and shallowest shelf
  let deepest = SHALLOW;
  for (let k = 0; k < SW * SH; k += 7) deepest = Math.min(deepest, lum(k));
  console.log(`ocean: shallow ${SHALLOW.toFixed(1)}, deepest ${deepest.toFixed(1)}`);
  return reproject(1, (k, o) => {
    const d = Math.min(Math.max((SHALLOW - lum(k)) / (SHALLOW - deepest), 0), 1);
    o[0] = 255 * d ** 0.8;
  });
}

function physicalLayer() {
  const ne = loadTiff('NE2_50M_SR_W/NE2_50M_SR_W/NE2_50M_SR_W.tif');
  // 4 channels while building: RGB + "is land" (0..1); water is recognised by its colour
  const img = reproject(4, (k, o) => {
    const r = ne[k * 3], g = ne[k * 3 + 1], b = ne[k * 3 + 2];
    const water = b - r > 45 && b >= g - 4 ? 1 : 0;
    o[0] = r; o[1] = g; o[2] = b; o[3] = 1 - water;
  });
  // the land colour only, without the blue of the water mixed in at coastlines
  const { w, h, data } = img;
  const land = new Uint8Array(w * h);
  for (let p = 0; p < w * h; p++) {
    const a = data[p * 4 + 3];
    land[p] = a > 0.99 ? 1 : 0;
  }
  // grow the land colour into the water, 12 px (6 map units) at the finest level
  let frontier = land;
  for (let it = 0; it < 12; it++) {
    const next = frontier.slice();
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const p = y * w + x;
        if (frontier[p]) continue;
        let n = 0, r = 0, g = 0, b = 0;
        for (const q of [p - 1, p + 1, p - w, p + w]) {
          if (q < 0 || q >= w * h || !frontier[q]) continue;
          n++; r += data[q * 4]; g += data[q * 4 + 1]; b += data[q * 4 + 2];
        }
        if (n) {
          data[p * 4] = r / n; data[p * 4 + 1] = g / n; data[p * 4 + 2] = b / n;
          next[p] = 1;
        }
      }
    }
    frontier = next;
  }
  const out = new Float32Array(w * h * 3);
  for (let p = 0; p < w * h; p++) {
    if (frontier[p]) {
      out[p * 3] = data[p * 4]; out[p * 3 + 1] = data[p * 4 + 1]; out[p * 3 + 2] = data[p * 4 + 2];
    } else {
      out[p * 3] = 200; out[p * 3 + 1] = 206; out[p * 3 + 2] = 178; // never seen (clipped)
    }
  }
  return { img: { w, h, channels: 3, data: out }, land: frontier };
}

// ── Tiles ─────────────────────────────────────────────────────────────────────
async function writeTiles(name, img, landMask) {
  const cfg = LAYERS[name];
  const dir = path.join(OUT, name);
  fs.rmSync(dir, { recursive: true, force: true });
  fs.mkdirSync(dir, { recursive: true });
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), `tiles-${name}-`));
  const jobs = [];
  const levels = {};
  let mask = landMask ? { w: img.w, h: img.h, data: landMask } : null;
  let cur = img;
  for (const z of [...LEVELS].reverse()) {
    const cols = Math.ceil((WIDTH * scaleOf(z)) / TILE);
    const rows = Math.ceil((HEIGHT * scaleOf(z)) / TILE);
    const present = [];
    const skip = cfg.maxZ != null && z > cfg.maxZ;
    for (let ty = 0; ty < (skip ? 0 : rows); ty++) {
      for (let tx = 0; tx < cols; tx++) {
        const c = cur.channels;
        const buf = Buffer.alloc(TILE * TILE * c);
        let maxDev = 0, max = 0, landPx = 0;
        for (let y = 0; y < TILE; y++) {
          for (let x = 0; x < TILE; x++) {
            const p = (ty * TILE + y) * cur.w + tx * TILE + x;
            for (let k = 0; k < c; k++) {
              const v = Math.round(Math.min(Math.max(cur.data[p * c + k], 0), 255));
              buf[(y * TILE + x) * c + k] = v;
              maxDev = Math.max(maxDev, Math.abs(v - 128));
              max = Math.max(max, v);
            }
            if (mask && mask.data[p]) landPx++;
          }
        }
        if (!cfg.keep({ maxDev, max, land: landPx })) continue;
        present.push(ty * cols + tx);
        const file = `${z}_${tx}_${ty}`;
        const header = Buffer.from(`${c === 1 ? 'P5' : 'P6'}\n${TILE} ${TILE}\n255\n`);
        const src = path.join(tmp, `${file}.${c === 1 ? 'pgm' : 'ppm'}`);
        fs.writeFileSync(src, Buffer.concat([header, buf]));
        jobs.push(['cwebp', ['-quiet', ...cfg.args, src, '-o', path.join(dir, `${file}.webp`)]]);
      }
    }
    if (!skip) levels[z] = { cols, rows, tiles: present };
    if (z > LEVELS[0]) {
      cur = half(cur);
      if (mask) {
        // land at the coarser level where any of its four pixels is land
        const m = new Uint8Array(cur.w * cur.h);
        for (let y = 0; y < cur.h; y++) for (let x = 0; x < cur.w; x++) {
          const at = (yy, xx) => mask.data[yy * mask.w + xx];
          m[y * cur.w + x] = at(2 * y, 2 * x) | at(2 * y, 2 * x + 1) | at(2 * y + 1, 2 * x) | at(2 * y + 1, 2 * x + 1);
        }
        mask = { w: cur.w, h: cur.h, data: m };
      }
    }
  }
  await runAll(jobs, os.cpus().length);
  fs.rmSync(tmp, { recursive: true, force: true });
  let bytes = 0;
  for (const f of fs.readdirSync(dir)) bytes += fs.statSync(path.join(dir, f)).size;
  const count = Object.values(levels).reduce((n, l) => n + l.tiles.length, 0);
  console.log(`${name}: ${count} tiles, ${(bytes / 1024 / 1024).toFixed(2)} MB`);
  return levels;
}

function runAll(jobs, n) {
  let next = 0;
  const worker = () => new Promise((resolve, reject) => {
    const go = () => {
      if (next >= jobs.length) return resolve();
      const [cmd, args] = jobs[next++];
      const p = spawn(cmd, args, { stdio: 'inherit' });
      p.on('exit', (code) => (code === 0 ? go() : reject(new Error(`${cmd} failed (${code})`))));
    };
    go();
  });
  return Promise.all(Array.from({ length: n }, worker));
}

// ── Main ──────────────────────────────────────────────────────────────────────
const manifestPath = path.join(OUT, 'manifest.json');
const manifest = fs.existsSync(manifestPath)
  ? JSON.parse(fs.readFileSync(manifestPath, 'utf8'))
  : { version: 1, tile: TILE, levels: LEVELS.map((z) => ({ z, scale: scaleOf(z) })), layers: {} };
fs.mkdirSync(OUT, { recursive: true });

if (!only || only === 'relief') manifest.layers.relief = await writeTiles('relief', reliefLayer());
if (!only || only === 'ocean') manifest.layers.ocean = await writeTiles('ocean', oceanLayer());
if (!only || only === 'physical') {
  const { img, land } = physicalLayer();
  manifest.layers.physical = await writeTiles('physical', img, land);
}
fs.writeFileSync(manifestPath, JSON.stringify(manifest));
