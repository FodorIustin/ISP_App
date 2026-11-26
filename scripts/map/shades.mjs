// Shade per country (countries without teachers are drawn in a few close shades, so
// neighbours stand apart): a graph colouring of the land borders, computed once here.
//
// Neighbours = countries sharing a border, i.e. at least two identical vertices in the
// detail outlines (countries share one topology there, so a common border has the very
// same points). A single shared point (a corner, like Four Corners) also counts.
//
// Three shades are not enough for the world: four countries that all touch each other
// (Belgium, Germany, France, Luxembourg; 11 such groups) or a country ringed by an odd
// number of neighbours need a fourth. So the colouring uses shades 0, 1, 2 wherever it
// can and shade 3 only where it must: DSatur, lowest shade first, then a pass that moves
// a country off shade 3 when a lower one is free. About 17 of 236 countries get shade 3;
// a slow search for the true minimum only got it to ~15.

export function neighbours(countries) {
  const owners = new Map(); // "x,y" → set of codes
  for (const [code, { p: rings }] of Object.entries(countries)) {
    for (const r of rings) {
      for (let i = 0; i < r.length; i += 2) {
        const k = `${r[i]},${r[i + 1]}`;
        let s = owners.get(k);
        if (!s) owners.set(k, (s = new Set()));
        s.add(code);
      }
    }
  }
  const adj = new Map(Object.keys(countries).map((c) => [c, new Set()]));
  for (const s of owners.values()) {
    if (s.size < 2) continue;
    for (const a of s) for (const b of s) if (a !== b) adj.get(a).add(b);
  }
  return adj;
}

export function shades(adj) {
  const shade = new Map();
  const left = new Set(adj.keys());
  const used = (c) => new Set([...adj.get(c)].filter((n) => shade.has(n)).map((n) => shade.get(n)));
  while (left.size) {
    // DSatur: the country with the most different shades around it, then most neighbours,
    // then by code (so the result never depends on the input order)
    let best = null;
    let key = null;
    for (const c of left) {
      const k = [used(c).size, adj.get(c).size];
      if (!best || k[0] > key[0] || (k[0] === key[0] && (k[1] > key[1] || (k[1] === key[1] && c < best)))) {
        best = c;
        key = k;
      }
    }
    const taken = used(best);
    let s = 0;
    while (taken.has(s)) s++;
    shade.set(best, s);
    left.delete(best);
  }
  // repair: shade 3 only where all of 0, 1, 2 are taken by neighbours
  for (const [c, s] of [...shade].sort()) {
    if (s < 3) continue;
    const taken = used(c);
    for (let t = 0; t < 3; t++) {
      if (!taken.has(t)) {
        shade.set(c, t);
        break;
      }
    }
  }
  for (const [c, s] of shade) {
    for (const n of adj.get(c)) if (shade.get(n) === s) throw new Error(`shades: ${c} and ${n} share ${s}`);
  }
  return shade;
}

