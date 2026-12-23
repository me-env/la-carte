// A location map's line style (spec 056 design notes revision 2, "a line map in the metro language"): the france and
// world base layers simplified and smoothed in screen points for the current zoom, so every coast, river and border
// reads as a long soft curve. Pure functions on flat `[x0, y0, x1, y1, …]` arrays in the map's unit frame; the caller
// passes `unitsPerPt` (one screen point in units at the zoom bucket). Land (one polygon per land mass) is snapped to a
// grid, which turns a ragged coast into calm runs and clean diagonals; rivers, borders and lakes go through
// Douglas–Peucker. Everything is then rounded by Chaikin corner cutting.
// A city's base (Paris: the place, station map and location cards, spec 057) reuses the same pipeline: its water as
// lakes, its parks as land (`shapeCityBase`).

/** Visible line widths, pt, fixed (not on the size curve). The coast is stroked at twice its width: the paper fill
 *  on top hides the land-side half. */
export const GEO_COAST = 2.75;
export const GEO_RIVER = 1.5;
export const GEO_BORDER = 1.25;
/** A lake's shore, in the coast's colour. */
export const GEO_SHORE = 1.5;
/** Land's snapping grid, pt. */
export const GEO_GRID = 6;
/** Douglas–Peucker tolerance for rivers and borders, and for lakes, pt. */
export const GEO_TOLERANCE = 6;
export const GEO_LAKE_TOLERANCE = 1.5;
/** Land's smoothed outline is thinned to this tolerance, pt: below what the eye sees in a 2.75 pt line. */
export const GEO_LAND_TOLERANCE = 0.25;
/** Chaikin corner-cutting passes. */
export const GEO_SMOOTHING = 3;
/** An island at least this across is always drawn, even when the grid snap collapses it, pt. */
export const GEO_MIN_ISLAND = 10;
/** Smaller pieces are dropped, pt: a lake across, a river along. */
export const GEO_MIN_LAKE = 12;
export const GEO_MIN_RIVER = 40;

/** The zoom the shapes are built for: the zoom rounded to a half octave, so they're rebuilt as the map zooms, not
 *  every frame. */
export function zoomBucket(zoom: number): number {
  return 2 ** (Math.round(Math.log2(zoom) * 2) / 2);
}

/** The larger side of the line's bounding box. */
export function extent(flat: number[]): number {
  let [x0, y0, x1, y1] = [Infinity, Infinity, -Infinity, -Infinity];
  for (let i = 0; i + 1 < flat.length; i += 2) {
    x0 = Math.min(x0, flat[i]!);
    x1 = Math.max(x1, flat[i]!);
    y0 = Math.min(y0, flat[i + 1]!);
    y1 = Math.max(y1, flat[i + 1]!);
  }
  return Math.max(x1 - x0, y1 - y0, 0);
}

/** The line's length. */
export function lineLength(flat: number[]): number {
  let total = 0;
  for (let i = 2; i + 1 < flat.length; i += 2)
    total += Math.hypot(flat[i]! - flat[i - 2]!, flat[i + 1]! - flat[i - 1]!);
  return total;
}

function reversed(flat: number[]): number[] {
  const out: number[] = [];
  for (let i = flat.length - 2; i >= 0; i -= 2) out.push(flat[i]!, flat[i + 1]!);
  return out;
}

/** Open lines chained end to end where an end of one is an end of another (France's 506 border fragments become a
 *  few long lines, smoothed as wholes). */
export function joinLines(lines: number[][]): number[][] {
  const key = (flat: number[], at: number) => `${flat[at]},${flat[at + 1]}`;
  const pool = lines.filter((flat) => flat.length >= 4);
  const used = pool.map(() => false);
  const ends = new Map<string, number[]>();
  pool.forEach((flat, i) => {
    for (const k of [key(flat, 0), key(flat, flat.length - 2)]) ends.set(k, [...(ends.get(k) ?? []), i]);
  });
  const out: number[][] = [];
  pool.forEach((start, i) => {
    if (used[i]) return;
    used[i] = true;
    let line = start;
    // Grow forward, then turn the line round and grow its other end.
    for (let side = 0; side < 2; side++) {
      for (;;) {
        const k = key(line, line.length - 2);
        const next = (ends.get(k) ?? []).find((j) => !used[j]);
        if (next === undefined) break;
        used[next] = true;
        const piece = key(pool[next]!, 0) === k ? pool[next]! : reversed(pool[next]!);
        line = line.concat(piece.slice(2));
      }
      line = reversed(line);
    }
    out.push(line);
  });
  return out;
}

/** Douglas–Peucker: the line with every point within `tolerance` of the kept ones dropped; the ends stay. */
export function simplify(flat: number[], tolerance: number): number[] {
  const n = flat.length / 2;
  if (n <= 2) return flat;
  const keep = new Array<boolean>(n).fill(false);
  keep[0] = keep[n - 1] = true;
  const spans: [number, number][] = [[0, n - 1]];
  while (spans.length > 0) {
    const [a, b] = spans.pop()!;
    const [ax, ay, bx, by] = [flat[2 * a]!, flat[2 * a + 1]!, flat[2 * b]!, flat[2 * b + 1]!];
    const [dx, dy] = [bx - ax, by - ay];
    const squared = dx * dx + dy * dy || Number.MIN_VALUE;
    let [worst, at] = [-1, -1];
    for (let i = a + 1; i < b; i++) {
      const [px, py] = [flat[2 * i]!, flat[2 * i + 1]!];
      const t = Math.max(0, Math.min(1, ((px - ax) * dx + (py - ay) * dy) / squared));
      const d = Math.hypot(ax + t * dx - px, ay + t * dy - py);
      if (d > worst) [worst, at] = [d, i];
    }
    if (worst > tolerance) {
      keep[at] = true;
      spans.push([a, at], [at, b]);
    }
  }
  return flat.filter((_, i) => keep[Math.floor(i / 2)]);
}

/** Chaikin corner cutting: each segment becomes its points at ¼ and ¾, `passes` times. An open line keeps its ends;
 *  a closed ring (no repeated closing point) comes out the same whatever its start and direction. */
export function chaikin(flat: number[], closed: boolean, passes: number): number[] {
  let points = flat;
  for (let pass = 0; pass < passes; pass++) {
    const n = points.length / 2;
    if (n < 3) return points;
    const out = closed ? [] : [points[0]!, points[1]!];
    for (let i = 0; i < (closed ? n : n - 1); i++) {
      const j = (i + 1) % n;
      const [x0, y0, x1, y1] = [points[2 * i]!, points[2 * i + 1]!, points[2 * j]!, points[2 * j + 1]!];
      out.push(0.75 * x0 + 0.25 * x1, 0.75 * y0 + 0.25 * y1, 0.25 * x0 + 0.75 * x1, 0.25 * y0 + 0.75 * y1);
    }
    if (!closed) out.push(points[2 * n - 2]!, points[2 * n - 1]!);
    points = out;
  }
  return points;
}

type Cell = [number, number];

/** A land ring on a `grid`-unit grid, as grid cells (no repeated closing point): repeats dropped; spikes (A, B, A)
 *  folded back to A until none are left; then two passes dropping saw-teeth and points on a straight run (a vertex
 *  whose triangle with its neighbours is under one cell), the first pass on cells whose `x + y` is even, the second on
 *  odd ones, so a one-cell staircase becomes a diagonal rather than vanishing. Every rule is local to a vertex: the
 *  result doesn't depend on where the ring starts or which way it runs. Empty when the ring collapses under three
 *  cells. */
export function snapRing(flat: number[], grid: number): Cell[] {
  const same = (a: Cell | undefined, b: Cell | undefined) =>
    a !== undefined && b !== undefined && a[0] === b[0] && a[1] === b[1];
  // Snapped, repeats and spikes dropped as they come: a cell equal to the one before the last folds the spike back.
  const cells: Cell[] = [];
  for (let i = 0; i + 1 < flat.length; i += 2) {
    const cell: Cell = [Math.round(flat[i]! / grid), Math.round(flat[i + 1]! / grid)];
    if (same(cells.at(-1), cell)) continue;
    if (same(cells.at(-2), cell)) cells.pop();
    else cells.push(cell);
  }
  // Then where the ring closes: a repeated end, or a spike on either side of the start (its tip goes; the two
  // equal ends it leaves are a repeated end next time round).
  for (;;) {
    if (cells.length > 1 && same(cells[0], cells.at(-1))) cells.pop();
    else if (cells.length > 2 && same(cells.at(-1), cells[1])) cells.shift();
    else if (cells.length > 2 && same(cells.at(-2), cells[0])) cells.pop();
    else break;
  }
  let ring = cells;
  for (const parity of [0, 1]) {
    const before = ring;
    const n = before.length;
    if (n < 5) break;
    ring = before.filter(([x, y], i) => {
      const [ax, ay] = before[(i - 1 + n) % n]!;
      const [cx, cy] = before[(i + 1) % n]!;
      const area = Math.abs((x - ax) * (cy - ay) - (cx - ax) * (y - ay)) / 2;
      return area >= 1 || Math.abs(x + y) % 2 !== parity;
    });
  }
  return ring.length >= 3 ? ring : [];
}

/** A land polygon's rings for the zoom: snapped to `GEO_GRID`, smoothed, then thinned by Douglas–Peucker at
 *  `GEO_LAND_TOLERANCE` (the smoothing's flattest points: about a third of them kept, no visible change). A ring the snap collapses is left out, unless it's `GEO_MIN_ISLAND` across or more
 *  (a thin island, Shikoku seen from far): that one is drawn like a lake, its own outline lightly simplified. */
export function shapeLand(polygon: number[][], unitsPerPt: number): number[][] {
  const grid = GEO_GRID * unitsPerPt;
  return polygon.flatMap((ring) => {
    const cells = snapRing(ring, grid);
    const outline =
      cells.length > 0
        ? cells.flatMap(([x, y]) => [x * grid, y * grid])
        : extent(ring) >= GEO_MIN_ISLAND * unitsPerPt
          ? simplify(ring, GEO_LAKE_TOLERANCE * unitsPerPt)
          : [];
    if (outline.length < 6) return [];
    const smooth = chaikin(outline, true, GEO_SMOOTHING);
    // Closed for Douglas–Peucker (the start kept twice), then open again.
    return [simplify([...smooth, smooth[0]!, smooth[1]!], GEO_LAND_TOLERANCE * unitsPerPt).slice(0, -2)];
  });
}

/** Lines (rivers, borders) for the zoom: simplified, pieces shorter than `minPt` dropped, smoothed. */
export function shapeLines(lines: number[][], unitsPerPt: number, minPt: number): number[][] {
  return lines
    .map((flat) => simplify(flat, GEO_TOLERANCE * unitsPerPt))
    .filter((flat) => flat.length >= 4 && lineLength(flat) >= minPt * unitsPerPt)
    .map((flat) => chaikin(flat, false, GEO_SMOOTHING));
}

/** A lake's rings for the zoom: rings under `GEO_MIN_LAKE` across dropped, the rest lightly simplified and smoothed. */
export function shapeLake(polygon: number[][], unitsPerPt: number): number[][] {
  return polygon
    .filter((ring) => extent(ring) >= GEO_MIN_LAKE * unitsPerPt)
    .map((ring) => chaikin(simplify(ring, GEO_LAKE_TOLERANCE * unitsPerPt), true, GEO_SMOOTHING));
}

// ---------- A city base in the metro language (spec 057 decision 3) ----------

/** A city's base map shaped for one zoom bucket: polygons as lists of rings, filled even-odd. */
export interface CityBase {
  /** Water, shaped as 056's lakes: filled with the sea's colour, then stroked with a `GEO_SHORE` shore. */
  water: number[][][];
  /** Parks, shaped as 056's land, no outline. */
  parks: number[][][];
  /** The shore's clip, a square ±`shoreClip` units (N2): the base's straight cut at ±`band` is never stroked. */
  shoreClip: number;
}

/** 051's (and 049's) base for the zoom, the same on every map of a city: water through `shapeLake`, parks with rings
 *  under `GEO_MIN_LAKE` across dropped then `shapeLand`. `band`: where the server clipped the layers (±1.6 on the
 *  network and Paris maps, ±1.14 on a 049 window). Roads stay raw (they meet the stations). */
export function shapeCityBase(
  base: { water: number[][][]; parks: number[][][] },
  unitsPerPt: number,
  band: number,
): CityBase {
  return {
    water: base.water.map((polygon) => shapeLake(polygon, unitsPerPt)).filter((rings) => rings.length > 0),
    parks: base.parks
      .map((polygon) =>
        shapeLand(
          polygon.filter((ring) => extent(ring) >= GEO_MIN_LAKE * unitsPerPt),
          unitsPerPt,
        ),
      )
      .filter((rings) => rings.length > 0),
    shoreClip: band - GEO_SHORE * unitsPerPt,
  };
}

/** `shapeCityBase`, kept until the base or `unitsPerPt` (the zoom bucket) changes: zooming within a half octave reuses
 *  the shapes, crossing into the next rebuilds them once (AC 9). One per map component. */
export function cityBaseCache(): typeof shapeCityBase {
  let last: { base: object; unitsPerPt: number; band: number; shapes: CityBase } | null = null;
  return (base, unitsPerPt, band) => {
    if (last?.base !== base || last.unitsPerPt !== unitsPerPt || last.band !== band) {
      last = { base, unitsPerPt, band, shapes: shapeCityBase(base, unitsPerPt, band) };
    }
    return last.shapes;
  };
}
