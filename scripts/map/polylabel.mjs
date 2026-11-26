// Pole of inaccessibility: the point inside a polygon farthest from its edges, where a
// name reads as "in the middle" of the shape (Russia in Siberia, the USA in the lower 48).
// A grid search that keeps splitting the most promising cells (the polylabel method),
// written here so the build needs no extra package.
//
//   polylabel(rings, precision) → [x, y]
//   rings: [outer, hole, …], each a flat [x0, y0, x1, y1, …] in map units.

/** Signed distance from (x, y) to the polygon's edges: positive inside, negative outside. */
function signedDistance(x, y, rings) {
  let inside = false;
  let best = Infinity;
  for (const r of rings) {
    for (let i = 0, j = r.length - 2; i < r.length; j = i, i += 2) {
      const ax = r[i];
      const ay = r[i + 1];
      const bx = r[j];
      const by = r[j + 1];
      if (ay > y !== by > y && x < ((bx - ax) * (y - ay)) / (by - ay) + ax) inside = !inside;
      best = Math.min(best, segmentDistanceSq(x, y, ax, ay, bx, by));
    }
  }
  return (inside ? 1 : -1) * Math.sqrt(best);
}

function segmentDistanceSq(px, py, ax, ay, bx, by) {
  let x = ax;
  let y = ay;
  let dx = bx - x;
  let dy = by - y;
  if (dx !== 0 || dy !== 0) {
    const t = ((px - x) * dx + (py - y) * dy) / (dx * dx + dy * dy);
    if (t > 1) {
      x = bx;
      y = by;
    } else if (t > 0) {
      x += dx * t;
      y += dy * t;
    }
  }
  dx = px - x;
  dy = py - y;
  return dx * dx + dy * dy;
}

function cell(x, y, h, rings) {
  const d = signedDistance(x, y, rings);
  // the best any point in this cell could do
  return { x, y, h, d, max: d + h * Math.SQRT2 };
}

/** Area-weighted centroid of the outer ring: a good first guess. */
function centroidCell(rings) {
  const r = rings[0];
  let area = 0;
  let x = 0;
  let y = 0;
  for (let i = 0, j = r.length - 2; i < r.length; j = i, i += 2) {
    const f = r[i] * r[j + 1] - r[j] * r[i + 1];
    x += (r[i] + r[j]) * f;
    y += (r[i + 1] + r[j + 1]) * f;
    area += f * 3;
  }
  return area === 0 ? cell(r[0], r[1], 0, rings) : cell(x / area, y / area, 0, rings);
}

export function polylabel(rings, precision = 1) {
  const outer = rings[0];
  let minX = Infinity;
  let minY = Infinity;
  let maxX = -Infinity;
  let maxY = -Infinity;
  for (let i = 0; i < outer.length; i += 2) {
    minX = Math.min(minX, outer[i]);
    minY = Math.min(minY, outer[i + 1]);
    maxX = Math.max(maxX, outer[i]);
    maxY = Math.max(maxY, outer[i + 1]);
  }
  const size = Math.min(maxX - minX, maxY - minY);
  if (size === 0) return [minX, minY];

  // cover the polygon with square cells, best first
  const queue = [];
  const push = (c) => queue.push(c);
  const h = size / 2;
  for (let x = minX; x < maxX; x += size) {
    for (let y = minY; y < maxY; y += size) push(cell(x + h, y + h, h, rings));
  }
  let best = centroidCell(rings);
  const bboxCentre = cell(minX + (maxX - minX) / 2, minY + (maxY - minY) / 2, 0, rings);
  if (bboxCentre.d > best.d) best = bboxCentre;

  while (queue.length) {
    // the cell that could hold the farthest point
    let k = 0;
    for (let i = 1; i < queue.length; i++) if (queue[i].max > queue[k].max) k = i;
    const c = queue[k];
    queue[k] = queue[queue.length - 1];
    queue.pop();
    if (c.d > best.d) best = c;
    if (c.max - best.d <= precision) continue; // nothing better in here
    const q = c.h / 2;
    push(cell(c.x - q, c.y - q, q, rings));
    push(cell(c.x + q, c.y - q, q, rings));
    push(cell(c.x - q, c.y + q, q, rings));
    push(cell(c.x + q, c.y + q, q, rings));
  }
  return [best.x, best.y];
}
