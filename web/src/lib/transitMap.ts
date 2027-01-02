// A station map's drawing (spec 049 "Design notes", final table), the web port of iOS `StationMap.Layout`: where the
// strokes run, which roundels and labels fit and where. Pure: the component measures each text with `getBBox()` and
// passes the sizes in, so the same payload always gives the same layout, on both faces of the card. The server cuts the
// window (`Transit.map`); this only lays it out.

import { isCapsule } from "./transit";
import { LANDMARK_RING_ROOM, placeLandmarks, type TrackSegment } from "./mapLabels";
import type { MapEdge, MapStation, TransitLine, TransitMap } from "./types";

/** The sizes in px (design notes: the same numbers as iOS `Theme.Station`). The square is drawn at its side on screen,
 *  1 unit = 1 px (spec 061 N14): the geometry scales with the side, every size here stays. */
export const mapMetrics = {
  /** The side when not measured yet (the 049 square before N14). */
  side: 340,
  /** The fade band: the window −1…1 maps into the square inset by it (at 340: 300 px across, 150 px per unit). */
  fade: 20,
  /** The feather (spec 061, iOS `mapFeather`): the drawing fades over the square's outer 40 px, 0 → 0.25 at half → 1,
   *  at every side (N14's stops); the roundels sit where their line crosses this far in (spec 057 N7, N11). */
  feather: 40,
  stroke: 5,
  casing: 1.5,
  dot: 12,
  ring: 3,
  interchange: 14,
  target: 26,
  targetRing: 4,
  /** A lines card's dots: one neutral ring. */
  neutralRing: 2.5,
  roundel: 20,
  /** A "bis" roundel is a capsule this much wider. */
  capsule: 6,
  labelGap: 4,
  labelClearance: 4,
  /** The label halo: a 2 px ring, drawn as a 4 px stroke under the text. */
  halo: 2,
  /** Tier (e): other lines may cover at most this many label heights of a label (a steep crossing, not along it). */
  labelCrossing: 1.5,
  /** A label's first and last letter: this many label heights wide at either end of its glyph box. */
  labelEnd: 0.4,
  /** Its own lines may still pass above or below a first or last letter: this many label heights of the box's top and
   *  bottom are not the letter's body. */
  labelEndInset: 0.2,
  /** A station name's text box, a landmark's marker and its label keep this far from the square's edge, out of the
   *  fade's outer part (spec 061 N5; spec 066 decision 3), else the name, the marker or that label side is dropped. The
   *  name's halo stroke is not counted: N5 is measured on the text's own box (the browser's getBoundingClientRect). */
  edgeInset: 24,
  road: 3,
  /** A lines card's dot on none of the drawn lines, once revealed. */
  offLineDot: 0.3,
};

const { fade, feather } = mapMetrics;
/** Px per window unit in a square `side` px wide: −1…1 fills it inside the fade band. */
export const unitOf = (side: number) => (side - 2 * fade) / 2;

export interface Point {
  x: number;
  y: number;
}

export interface Rect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface Size {
  width: number;
  height: number;
}

/** What a text measures: a neighbour's name or a landmark's. */
export type TextKind = "station" | "place";
export type Measure = (text: string, kind: TextKind) => Size;

/** A window coordinate in the px of a square `side` px wide. */
export function point(x: number, y: number, side = mapMetrics.side): Point {
  const unit = unitOf(side);
  return { x: side / 2 + x * unit, y: side / 2 + y * unit };
}

/** An outside station that still lies in the square: |x|, |y| ≤ 1 + fade / unit. */
const inSquare = (s: MapStation, side: number) =>
  !s.inside && Math.max(Math.abs(s.x), Math.abs(s.y)) <= 1 + fade / unitOf(side);

/** An edge's track in px, `a` to `b`. An outside end still inside the square (in the fade band) continues past the
 *  square along the last segment, so the stroke reaches the square's edge; one beyond the square already does. */
export function edgePolyline(map: TransitMap, edge: MapEdge, side = mapMetrics.side): Point[] {
  const a = map.stations[edge.a]!;
  const b = map.stations[edge.b]!;
  const at = (x: number, y: number) => point(x, y, side);
  const points = [at(a.x, a.y)];
  for (let i = 0; i + 1 < edge.points.length; i += 2) points.push(at(edge.points[i]!, edge.points[i + 1]!));
  points.push(at(b.x, b.y));
  const beyond = (from: Point, to: Point): Point => {
    const length = Math.max(Math.hypot(to.x - from.x, to.y - from.y), 0.001);
    return { x: to.x + ((to.x - from.x) / length) * side, y: to.y + ((to.y - from.y) / length) * side };
  };
  if (inSquare(b, side)) points.push(beyond(points.at(-2)!, points.at(-1)!));
  if (inSquare(a, side)) points.unshift(beyond(points[1]!, points[0]!));
  return points;
}

/** The polyline moved `distance` px to its right (screen coordinates), point by point. */
export function offsetPolyline(points: Point[], distance: number): Point[] {
  if (distance === 0) return points;
  return points.map((p, i) => {
    const a = points[Math.max(i - 1, 0)]!;
    const b = points[Math.min(i + 1, points.length - 1)]!;
    const length = Math.max(Math.hypot(b.x - a.x, b.y - a.y), 0.001);
    return { x: p.x - ((b.y - a.y) / length) * distance, y: p.y + ((b.x - a.x) / length) * distance };
  });
}

/** One line's stroke along one edge. */
export interface MapStroke {
  edge: number;
  line: TransitLine;
  points: Point[];
  /** Round caps on a single-line edge, butt caps on a shared one (the strokes sit side by side). */
  shared: boolean;
}

/** Every stroke: a shared edge's lines side by side, `stroke` apart centre to centre, centred on its track, in `lines`
 *  order (AC 23). */
export function mapStrokes(map: TransitMap, side = mapMetrics.side): MapStroke[] {
  return map.edges.flatMap((edge, index) => {
    const track = edgePolyline(map, edge, side);
    const count = edge.lines.length;
    return edge.lines.map((label, k) => ({
      edge: index,
      line: map.lines.find((line) => line.line === label) ?? { line: label, color: "#888888", text_color: "#FFFFFF" },
      points: offsetPolyline(track, (k - (count - 1) / 2) * mapMetrics.stroke),
      shared: count > 1,
    }));
  });
}

/** The casing under an edge's strokes: as wide as them plus `casing` each side. */
export function casingWidth(edge: MapEdge): number {
  return edge.lines.length * mapMetrics.stroke + 2 * mapMetrics.casing;
}

/** The lines at each station index, from the edges that end there (in edge order). */
export function linesAtStations(map: TransitMap): Map<number, string[]> {
  const at = new Map<number, string[]>();
  for (const edge of map.edges) {
    for (const index of [edge.a, edge.b]) {
      const lines = at.get(index) ?? [];
      for (const line of edge.lines) if (!lines.includes(line)) lines.push(line);
      at.set(index, lines);
    }
  }
  return at;
}

/** A dot's size: the target, an interchange (station ask), or a plain stop. */
export function dotDiameter(map: TransitMap, index: number, linesAt: Map<number, string[]>): number {
  if (index === 0) return mapMetrics.target;
  if (map.ask === "lines") return mapMetrics.dot;
  return (linesAt.get(index)?.length ?? 0) > 1 ? mapMetrics.interchange : mapMetrics.dot;
}

/** A neighbour's name. */
export interface MapLabel {
  text: string;
  rect: Rect;
}

/** A landmark (spec 066): its marker's box on its point, its name's box beside it. */
export interface SquareLandmark {
  text: string;
  marker: Rect;
  label: Rect;
}

export interface MapRoundel {
  line: TransitLine;
  center: Point;
  width: number;
}

export interface MapLayout {
  roundels: MapRoundel[];
  labels: MapLabel[];
  landmarks: SquareLandmark[];
}

// Rect helpers, with CGRect's semantics so the rules read as on iOS.
const inset = (r: Rect, d: number): Rect => ({
  x: r.x + d,
  y: r.y + d,
  width: r.width - 2 * d,
  height: r.height - 2 * d,
});
const intersects = (r: Rect, s: Rect) =>
  r.x < s.x + s.width && s.x < r.x + r.width && r.y < s.y + s.height && s.y < r.y + r.height;
const containsRect = (outer: Rect, r: Rect) =>
  r.x >= outer.x &&
  r.y >= outer.y &&
  r.x + r.width <= outer.x + outer.width &&
  r.y + r.height <= outer.y + outer.height;
const containsPoint = (r: Rect, p: Point) => p.x >= r.x && p.x < r.x + r.width && p.y >= r.y && p.y < r.y + r.height;
const distance = (p: Point, r: Rect) =>
  Math.hypot(Math.max(r.x - p.x, 0, p.x - (r.x + r.width)), Math.max(r.y - p.y, 0, p.y - (r.y + r.height)));
const angleDistance = (a: number, b: number) => {
  const d = Math.abs(a - b) % (2 * Math.PI);
  return Math.min(d, 2 * Math.PI - d);
};
/** The segment's bounding box misses the rect, so no sample of it can lie inside (a cheap skip, same result). */
const missesBox = (a: Point, b: Point, r: Rect) =>
  Math.max(a.x, b.x) < r.x ||
  Math.min(a.x, b.x) >= r.x + r.width ||
  Math.max(a.y, b.y) < r.y ||
  Math.min(a.y, b.y) >= r.y + r.height;
/** Whether the segment passes through the rect (sampled every 2 px). */
function crosses(a: Point, b: Point, r: Rect): boolean {
  if (missesBox(a, b, r)) return false;
  const n = Math.max(Math.floor(Math.hypot(b.x - a.x, b.y - a.y) / 2), 1);
  for (let t = 0; t <= n; t++) {
    if (containsPoint(r, { x: a.x + ((b.x - a.x) * t) / n, y: a.y + ((b.y - a.y) * t) / n })) return true;
  }
  return false;
}
/** The point `length` px along a polyline from its first point; it stops at the polyline's end. So a roundel slides
 *  along the track, not off it where the track bends. */
function walk(points: Point[], length: number): Point {
  let left = length;
  for (let i = 1; i < points.length && left > 0; i++) {
    const [at, to] = [points[i - 1]!, points[i]!];
    const d = Math.hypot(to.x - at.x, to.y - at.y);
    if (d >= left) return { x: at.x + ((to.x - at.x) * left) / d, y: at.y + ((to.y - at.y) * left) / d };
    left -= d;
  }
  return left > 0 ? points.at(-1)! : points[0]!;
}

function pathLength(points: Point[]): number {
  let length = 0;
  for (let i = 1; i < points.length; i++)
    length += Math.hypot(points[i]!.x - points[i - 1]!.x, points[i]!.y - points[i - 1]!.y);
  return length;
}

/** The parameters (0…1) where the segment enters and leaves the rect, null when it misses it (Liang–Barsky, as iOS
 *  `StationMap.Layout.clip`). */
export function clip(a: Point, b: Point, r: Rect): [number, number] | null {
  const dx = b.x - a.x;
  const dy = b.y - a.y;
  let enter = 0;
  let exit = 1;
  const sides: [number, number][] = [
    [-dx, a.x - r.x],
    [dx, r.x + r.width - a.x],
    [-dy, a.y - r.y],
    [dy, r.y + r.height - a.y],
  ];
  for (const [p, q] of sides) {
    if (p === 0) {
      if (q < 0) return null;
    } else if (p < 0) {
      enter = Math.max(enter, q / p);
    } else {
      exit = Math.min(exit, q / p);
    }
    if (enter > exit) return null;
  }
  return [enter, exit];
}

/** `f`, computed on the first call only. */
function once<T>(f: () => T): () => T {
  let value: { v: T } | undefined;
  return () => (value ??= { v: f() }).v;
}

/** A label's rect in slot direction `d` (radians, screen), `r` px from the dot's centre. */
function slot(c: Point, r: number, d: number, size: Size): Rect {
  const dx = Math.cos(d);
  const dy = Math.sin(d);
  const ax = c.x + r * dx;
  const ay = c.y + r * dy;
  const x = Math.abs(dx) < 0.1 ? ax - size.width / 2 : dx > 0 ? ax : ax - size.width;
  const y = Math.abs(dy) < 0.1 ? ay - size.height / 2 : dy > 0 ? ay : ay - size.height;
  return { x, y, width: size.width, height: size.height };
}

/** What the edge roundels are placed on (spec 057 N11), in the space the map is drawn in. */
export interface RoundelScene {
  /** The drawn frame inset by the 40 px fade: a line's candidates start where its stroke crosses this rect's edge, and
   *  a roundel's whole box stays inside it (spec 061 N5). */
  inner: Rect;
  /** The drawn strokes, one per line per edge, with the edge's two station ids. */
  strokes: { line: string; points: Point[]; a: number; b: number }[];
  /** The drawn dots' boxes, the target's ring included. */
  dots: Rect[];
  /** The target's centre: a roundel keeps a badge's width from its ring. */
  target: Point;
  /** Whether a station is drawn (a line walks on through it). */
  isInside: (station: number) => boolean;
}

export function roundelRect(roundel: MapRoundel): Rect {
  const height = mapMetrics.roundel;
  return { x: roundel.center.x - roundel.width / 2, y: roundel.center.y - height / 2, width: roundel.width, height };
}

/** The edge roundels of `lines`, in order (spec 057 N11; the same rule on the station map, the zoomable map card and
 *  the revealed place card). Each line's candidates, per crossing of its stroke with `inner`'s edge (clockwise from
 *  north around `inner`'s centre): at the crossing and 10 px out, then 12, 24, 36 px inward along the line, on through
 *  its drawn stations onto its next edge; a `served` line then every 4 px on to the line's end. The first valid one
 *  wins: its whole box inside `inner` (spec 061 N5), 4 px clear of every dot, 6 px clear of `taken` and the roundels placed before, and a
 *  badge's width from the target ring. A served line is never dropped: failing that, it may touch a dot, then ignore
 *  them. Any other line with no valid candidate then tries every 4 px along the same onward paths, to the line's end,
 *  same validity; a line never gets more than one roundel. */
export function edgeRoundels(scene: RoundelScene, lines: TransitLine[], served: string[], taken: Rect[]): MapRoundel[] {
  const m = mapMetrics;
  const { inner, strokes } = scene;
  const centre = { x: inner.x + inner.width / 2, y: inner.y + inner.height / 2 };
  /** Clockwise from north around `inner`'s centre, 0…2π. */
  const clockOf = (p: Point) => {
    const a = Math.atan2(p.x - centre.x, -(p.y - centre.y));
    return a < 0 ? a + 2 * Math.PI : a;
  };
  /** `path` (ending at station `end` of `from`) continued along the same line: at a drawn station, onto the line's
   *  first other stroke there not yet walked, and so on to the line's end. */
  const onward = (path: Point[], from: RoundelScene["strokes"][number], end: number): Point[] => {
    const walked = new Set([from]);
    let points = path;
    let at = end;
    while (scene.isInside(at)) {
      const next = strokes.find((s) => s.line === from.line && !walked.has(s) && (s.a === at || s.b === at));
      if (!next) break;
      walked.add(next);
      points = [...points, ...(next.a === at ? next.points : [...next.points].reverse())];
      at = next.a === at ? next.b : next.a;
    }
    return points;
  };
  const boxes = [...taken];
  const placed: MapRoundel[] = [];
  const clearance = m.target / 2 + m.roundel;
  for (const line of lines) {
    const isServed = served.includes(line.line);
    const candidates: { at: Point; key: [number, number, number] }[] = [];
    /** A line not served: every 4 px of its onward paths, tried only when no step above fits (spec 061 N5). */
    const fallback: { at: Point; key: [number, number, number] }[] = [];
    for (const stroke of strokes.filter((s) => s.line === line.line)) {
      const pts = stroke.points;
      for (let s = 1; s < pts.length; s++) {
        const a = pts[s - 1]!;
        const b = pts[s]!;
        const aIn = containsPoint(inner, a);
        const clipped = clip(a, b, inner);
        if (aIn === containsPoint(inner, b) || !clipped) continue;
        const t = aIn ? clipped[1] : clipped[0];
        const cross = { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t };
        const clock = clockOf(cross);
        const toA = [cross, ...pts.slice(0, s).reverse()];
        const toB = [cross, ...pts.slice(s)];
        // Out: from the crossing toward the outside end, at it and 10 px out (rank 0).
        const out = aIn ? toB : toA;
        candidates.push({ at: walk(out, 0), key: [0, clock, 0] });
        candidates.push({ at: walk(out, 10), key: [0, clock, 1] });
        // In: 12, 24, 36 px (ranks 2–4) along the line; then every 4 px to its end (a served line's next candidates, any
        // other line's fallback).
        const path = aIn ? onward(toA, stroke, stroke.a) : onward(toB, stroke, stroke.b);
        for (let k = 1; k <= 3; k++) candidates.push({ at: walk(path, 12 * k), key: [k + 1, clock, k + 1] });
        const length = pathLength(path);
        for (let d = 40; d <= length; d += 4) {
          (isServed ? candidates : fallback).push({ at: walk(path, d), key: [100 + d, clock, 0] });
        }
      }
    }
    const byKey = (p: { key: number[] }, q: { key: number[] }) =>
      p.key[0]! - q.key[0]! || p.key[1]! - q.key[1]! || p.key[2]! - q.key[2]!;
    candidates.sort(byKey);
    fallback.sort(byKey);
    const width = m.roundel + (isCapsule(line.line) ? m.capsule : 0);
    const box = (at: Point) => ({ x: at.x - width / 2, y: at.y - m.roundel / 2, width, height: m.roundel });
    /** Valid with the dots `dotPad` px clear (null: dots ignored; the target's clearance covers its ring). */
    const fits = (r: Rect, dotPad: number | null) =>
      containsRect(inner, r) &&
      !boxes.some((t) => intersects(inset(t, -6), r)) &&
      distance(scene.target, r) >= clearance &&
      (dotPad === null || !scene.dots.some((d) => intersects(inset(d, -dotPad), r)));
    // One roundel a line at most: the first pass that fits places it and stops.
    const passes: [typeof candidates, number | null][] = isServed
      ? [
          [candidates, 4],
          [candidates, 0],
          [candidates, null],
        ]
      : [
          [candidates, 4],
          [fallback, 4],
        ];
    for (const [list, dotPad] of passes) {
      const pick = list.find(({ at }) => fits(box(at), dotPad));
      if (!pick) continue;
      placed.push({ line, center: pick.at, width });
      boxes.push(box(pick.at));
      break;
    }
  }
  return placed;
}

/** Places a map's roundels, neighbour labels and landmarks, in priority order (spec 057 N11): the target, the asked
 *  station's roundels, neighbours nearest the target first, the landmarks in server order (spec 066, `placeLandmarks`:
 *  one at a time, marker and label or neither, all inside the square inset by `edgeInset`), then the other lines'
 *  roundels. A later item never moves an earlier one; one that fits nowhere is dropped (049 AC 24).
 *  `drawn` is the square's side on screen (px; 0 = not measured, taken at 340), as iOS `Layout`'s `side`: the layout is
 *  in its px, the positions scale with it, the sizes (labels, dots, roundels, insets) don't (spec 061 N5, N14). */
export function layoutMap(map: TransitMap, measure: Measure, drawn = 0): MapLayout {
  const m = mapMetrics;
  const side = drawn > 0 ? drawn : m.side;
  const at = (x: number, y: number) => point(x, y, side);
  /** Where a station name's text box goes (N5). */
  const frame = inset({ x: 0, y: 0, width: side, height: side }, m.edgeInset);
  /** The roundels sit on its edge (N7, N11). */
  const inner = inset({ x: 0, y: 0, width: side, height: side }, feather);
  const linesAt = linesAtStations(map);

  // Dots by station index, so a label can ignore its own.
  const dots = new Map<number, Rect>();
  map.stations.forEach((station, index) => {
    if (!station.inside) return;
    const r = dotDiameter(map, index, linesAt) / 2;
    const c = at(station.x, station.y);
    dots.set(index, { x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r });
  });
  const taken: Rect[] = [];
  const segments: { a: Point; b: Point; from: number; to: number }[] = [];
  const strokes = mapStrokes(map, side);
  for (const stroke of strokes) {
    const edge = map.edges[stroke.edge]!;
    for (let s = 1; s < stroke.points.length; s++) {
      segments.push({ a: stroke.points[s - 1]!, b: stroke.points[s]!, from: edge.a, to: edge.b });
    }
  }

  const hitsDot = (r: Rect, own: number | null, pad: number) =>
    [...dots].some(([index, dot]) => index !== own && intersects(inset(dot, -pad), r));
  const hitsTaken = (r: Rect, pad: number) => taken.some((t) => intersects(inset(t, -pad), r));
  /** A stroke not leaving the dot `own` (none: every stroke) runs through the rect. */
  const crossesStroke = (r: Rect, own: number | null = null) =>
    segments.some((s) => s.from !== own && s.to !== own && crosses(s.a, s.b, r));
  /** How many px of strokes lie inside the rect: a line crossing a label covers about its height, one along it more. */
  const strokeCover = (r: Rect, own: number | null = null) =>
    segments.reduce((sum, s) => {
      if (s.from === own || s.to === own || missesBox(s.a, s.b, r)) return sum;
      const length = Math.hypot(s.b.x - s.a.x, s.b.y - s.a.y);
      const n = Math.max(Math.floor(length), 1);
      let inside = 0;
      for (let t = 0; t < n; t++) {
        if (containsPoint(r, { x: s.a.x + ((s.b.x - s.a.x) * t) / n, y: s.a.y + ((s.b.y - s.a.y) * t) / n })) inside++;
      }
      return sum + (inside * length) / n;
    }, 0);

  // Roundels (spec 057 N11): the asked station's lines first, then the labels clear of them, then every other line's
  // roundel clear of both.
  const scene: RoundelScene = {
    inner,
    strokes: strokes.map((s) => ({
      line: s.line.line,
      points: s.points,
      a: map.edges[s.edge]!.a,
      b: map.edges[s.edge]!.b,
    })),
    dots: [...dots.values()],
    target: at(0, 0),
    isInside: (index) => map.stations[index]!.inside,
  };
  const own = linesAt.get(0) ?? [];
  const served = edgeRoundels(
    scene,
    map.lines.filter((l) => own.includes(l.line)),
    own,
    [],
  );
  taken.push(...served.map(roundelRect));

  // The target's keep-out: its row band (ring + clearance above and below) 75 px either side, its column band 40 px
  // above and below. A label may enter the row band only beyond its own dot with that dot on the label's row, the
  // column band only beyond it with the dot in the label's column: its dot between it and the target.
  const centre = at(0, 0);
  const band = m.target / 2 + m.labelClearance;
  const inKeepOut = (rect: Rect, own: Point, ownRadius: number) => {
    const row = { x: centre.x - 75, y: centre.y - band, width: 150, height: 2 * band };
    const column = { x: centre.x - band, y: centre.y - 40, width: 2 * band, height: 80 };
    const beyondX = own.x > centre.x ? rect.x >= own.x + ownRadius : rect.x + rect.width <= own.x - ownRadius;
    const beyondY = own.y > centre.y ? rect.y >= own.y + ownRadius : rect.y + rect.height <= own.y - ownRadius;
    const ownRow = own.y + ownRadius > rect.y && own.y - ownRadius < rect.y + rect.height;
    const ownColumn = own.x + ownRadius > rect.x && own.x - ownRadius < rect.x + rect.width;
    return (intersects(rect, row) && !(beyondX && ownRow)) || (intersects(rect, column) && !(beyondY && ownColumn));
  };

  // Neighbour labels, nearest the target first: 8 slots around the dot, one line, never wrapped.
  const labels: MapLabel[] = [];
  const order = map.stations
    .map((station, index) => ({ station, index }))
    .filter(({ station, index }) => index !== 0 && station.name !== null && station.inside)
    .sort((p, q) => Math.hypot(p.station.x, p.station.y) - Math.hypot(q.station.x, q.station.y));
  for (const { station, index } of order) {
    const text = station.name!;
    const size = measure(text, "station");
    const c = at(station.x, station.y);
    const r = dotDiameter(map, index, linesAt) / 2 + m.labelGap;
    const away = Math.atan2(c.y - centre.y, c.x - centre.x);
    // Away half first (within 90° of "away from the target"); in each half, beside (E/W) before the diagonals before
    // above/below (N/S); then by the angle to "away".
    const key = (d: number) => {
      const a = angleDistance(d, away);
      return [
        a <= Math.PI / 2 + 0.01 ? 0 : 1,
        Math.abs(Math.sin(d)) < 0.1 ? 0 : Math.abs(Math.cos(d)) < 0.1 ? 2 : 1,
        a,
      ];
    };
    const directions = Array.from({ length: 8 }, (_, k) => (k * Math.PI) / 4).sort((p, q) => {
      const [kp, kq] = [key(p), key(q)];
      return kp[0]! - kq[0]! || kp[1]! - kq[1]! || kp[2]! - kq[2]!;
    });
    // No line through a first or last letter: another line stays out of the glyph box's ends (the halo cuts the
    // rest), its own lines out of the letters' body (the ends without the top and bottom `labelEndInset`). A line is
    // its stroke, not its centre: each end is widened by half a stroke on both sides.
    const end = m.labelEnd * size.height;
    const body = m.labelEndInset * size.height;
    const ends = (rect: Rect, trim: number) =>
      [rect.x, rect.x + rect.width - end].map((x) => ({
        x: x - m.stroke / 2,
        y: rect.y + trim,
        width: end + m.stroke,
        height: rect.height - 2 * trim,
      }));
    const endsClear = (rect: Rect) => ends(rect, body).every((zone) => !crossesStroke(zone));
    // The stroke tests are the costly part: each runs only when a tier asks for it, once.
    const candidates: {
      rect: Rect;
      away: boolean;
      clear: () => boolean;
      ownOnly: () => boolean;
      crossing: () => boolean;
    }[] = [];
    for (const d of directions) {
      // Beside the dot: centred on it, then raised, then lowered by a third of the label's height. Above/below:
      // centred, then slid by a sixth, a third, a half of the label's width, away from the target before toward it.
      const sideways = c.x >= centre.x ? 1 : -1;
      const shifts: [number, number][] =
        Math.abs(Math.sin(d)) < 0.1
          ? [
              [0, 0],
              [0, -size.height / 3],
              [0, size.height / 3],
            ]
          : Math.abs(Math.cos(d)) < 0.1
            ? [0, 1, -1, 2, -2, 3, -3].map((k) => [(sideways * k * size.width) / 6, 0])
            : [[0, 0]];
      for (const [dx, dy] of shifts) {
        const base = slot(c, r, d, size);
        const rect = { ...base, x: base.x + dx, y: base.y + dy };
        if (!containsRect(frame, rect) || hitsDot(rect, index, m.labelClearance) || hitsTaken(rect, m.labelClearance)) {
          continue;
        }
        // Clearly its own dot. Any other dot, from the label's anchor (its point nearest its own dot): more than 4 px
        // farther and at least twice as far as its own dot. The target: its ring 12 px farther from the label than this
        // dot's ring.
        const mine = distance(c, rect);
        const anchor = {
          x: Math.min(Math.max(c.x, rect.x), rect.x + rect.width),
          y: Math.min(Math.max(c.y, rect.y), rect.y + rect.height),
        };
        const owned = [...dots.keys()].every((j) => {
          if (j === index) return true;
          const o = at(map.stations[j]!.x, map.stations[j]!.y);
          if (j === 0) return distance(o, rect) - m.target / 2 >= mine - (r - m.labelGap) + 12;
          const far = Math.hypot(o.x - anchor.x, o.y - anchor.y);
          const ring = dotDiameter(map, j, linesAt) / 2;
          // Level with the label (in its row), a dot also stays 12 px clear of either end.
          const level = o.y > rect.y && o.y < rect.y + rect.height;
          const ends = { ...rect, x: rect.x - 12 - ring, width: rect.width + 24 + 2 * ring };
          return (
            far > mine + 4 &&
            far >= 2 * mine &&
            distance(o, rect) - ring > mine - (r - m.labelGap) + 1 &&
            !(level && containsPoint(ends, o))
          );
        });
        if (!owned) continue;
        // Off the target's row and column (a name there reads as the answer), unless its own dot sits between.
        if (inKeepOut(rect, c, r - m.labelGap)) continue;
        candidates.push({
          rect,
          away: angleDistance(d, away) <= Math.PI / 2 + 0.01,
          clear: once(() => !crossesStroke(inset(rect, -m.halo))),
          ownOnly: once(() => !crossesStroke(inset(rect, -m.halo), index) && endsClear(rect)),
          crossing: once(
            () =>
              strokeCover(rect, index) <= m.labelCrossing * rect.height &&
              ends(rect, 0).every((zone) => !crossesStroke(zone, index)) &&
              endsClear(rect),
          ),
        });
      }
    }
    // Tiers, first hit wins: away and clear; any clear; away crossing only its own lines; any such; away, other lines
    // crossing it steeply between its first and last letter (under the halo); any such.
    const tiers = [
      (k: (typeof candidates)[number]) => k.away && k.clear(),
      (k: (typeof candidates)[number]) => k.clear(),
      (k: (typeof candidates)[number]) => k.away && k.ownOnly(),
      (k: (typeof candidates)[number]) => k.ownOnly(),
      (k: (typeof candidates)[number]) => k.away && k.crossing(),
      (k: (typeof candidates)[number]) => k.crossing(),
    ];
    let pick: Rect | undefined;
    for (const tier of tiers) {
      pick = candidates.find(tier)?.rect;
      if (pick) break;
    }
    if (pick) {
      labels.push({ text, rect: pick });
      taken.push(pick);
    }
  }

  // Landmarks (spec 066): the badge 3 px off the dots, the label clear of them with nothing between it and its badge;
  // both clear of the target's ring grown by `LANDMARK_RING_ROOM`, the roundels and the names. The tracks are the
  // gap's test and the labels' preference.
  const tracks: TrackSegment[] = map.edges.flatMap((edge) => {
    const points = edgePolyline(map, edge, side);
    return points.slice(1).map((b, i) => ({ a: points[i]!, b, halfWidth: casingWidth(edge) / 2 }));
  });
  const ring = dots.get(0);
  const landmarks = placeLandmarks(
    map.base.places.map((place) => ({ name: place.name, c: at(place.x, place.y), size: measure(place.name, "place") })),
    {
      taken: [...(ring ? [inset(ring, -LANDMARK_RING_ROOM)] : []), ...taken],
      ring: ring ? centre : null,
      dots: [...dots.values()],
      tracks,
      bounds: frame,
    },
  ).map(({ name, marker, label }) => ({ text: name, marker, label }));
  for (const landmark of landmarks) taken.push(landmark.marker, landmark.label);

  const others = edgeRoundels(
    scene,
    map.lines.filter((l) => !own.includes(l.line)),
    own,
    taken,
  );
  return { roundels: [...served, ...others], labels, landmarks };
}

/** The feather as a share of a side drawn `length` px long (spec 061 N4): 40 px of screen at every size, whatever the
 *  SVG's own units; a side not measured yet (0) is taken at the square's 340. */
export function featherShare(length: number): number {
  return Math.min(mapMetrics.feather / (length > 0 ? length : mapMetrics.side), 0.5);
}

/** The visible fade's gradient stops, `[offset, opacity]`, for a fade `f` of the side (spec 057 N14): 0 at the edge,
 *  0.25 at `f / 2`, 1 at `f`, alike on both ends. */
export function featherStops(f: number): [number, number][] {
  return [
    [0, 0],
    [f / 2, 0.25],
    [f, 1],
    [1 - f, 1],
    [1 - f / 2, 0.25],
    [1, 0],
  ];
}

/** A map's edge fade (spec 066 decision 8): a place card's straight 0 → 1 over the feather (app.css's `map-fade-x` /
 *  `-y`, tested against these stops), or a station map's feather (`featherStops`, the SVG masks). */
export type EdgeFade = "place" | "station";

/** The fade's gradient stops, `[offset, opacity]`, along a side drawn `length` px long: the masks' and the landmarks'
 *  one source. */
export function edgeFadeStops(fade: EdgeFade, length: number): [number, number][] {
  const f = featherShare(length);
  return fade === "station"
    ? featherStops(f)
    : [
        [0, 0],
        [f, 1],
        [1 - f, 1],
        [1, 0],
      ];
}

/** The fade's opacity at `position` px along a side `length` px long, as the gradient interpolates its stops; 0 on
 *  or beyond the side's ends. */
export function edgeFadeAt(fade: EdgeFade, position: number, length: number): number {
  const t = position / length;
  if (!(t > 0 && t < 1)) return 0;
  const stops = edgeFadeStops(fade, length);
  const i = stops.findIndex(([offset]) => offset >= t);
  const [[a, from], [b, to]] = [stops[i - 1]!, stops[i]!];
  return b > a ? from + ((to - from) * (t - a)) / (b - a) : to;
}

/** The one opacity a landmark's marker and label are drawn at (spec 066 decision 8): the lowest the edge fades give
 *  anywhere over their boxes in a `size` frame, 1 without fades. The fade is separable and rises from each edge, so over
 *  a box it is the lower of its two sides' x opacity times the lower of its two sides' y opacity; 0 once a box touches
 *  or crosses the frame's edge. */
export function landmarkOpacity(boxes: Rect[], size: Size, fade: EdgeFade | null): number {
  if (fade === null) return 1;
  const over = (r: Rect) =>
    Math.min(edgeFadeAt(fade, r.x, size.width), edgeFadeAt(fade, r.x + r.width, size.width)) *
    Math.min(edgeFadeAt(fade, r.y, size.height), edgeFadeAt(fade, r.y + r.height, size.height));
  return Math.min(...boxes.map(over));
}

/** The asked station's lines, network order. */
export function stationLines(map: TransitMap): TransitLine[] {
  const own = linesAtStations(map).get(0) ?? [];
  return map.lines.filter((line) => own.includes(line.line));
}

/** The map's accessibility label (spec 049 "Accessibility identifiers"): every labelled neighbour and place in the
 *  payload, drawn or dropped; the asked station is named once it is the prompt or revealed, its lines once they are
 *  not the question. "Map around the hidden station. Lines 1, 4. Next to: Pont Neuf, Cité. Near: Louvre". */
export function mapLabel(map: TransitMap, revealed: boolean): string {
  const name = map.stations[0]?.name ?? "";
  const neighbours = map.stations.slice(1).flatMap((s) => (s.name !== null && s.inside ? [s.name] : []));
  const places = map.base.places.map((place) => place.name);
  const showName = map.ask === "lines" || revealed;
  const showLines = map.ask === "station" || revealed;
  const lines = stationLines(map).map((line) => line.line);
  return [
    showName ? `Map around ${name}` : "Map around the hidden station",
    showLines ? `Lines ${lines.join(", ")}` : "",
    neighbours.length > 0 ? `Next to: ${neighbours.join(", ")}` : "",
    places.length > 0 ? `Near: ${places.join(", ")}` : "",
  ]
    .filter(Boolean)
    .join(". ");
}

/** The SVG path data of a polyline or a polygon's rings (window coordinates, flat `x, y`). */
export function pathData(rings: number[][], closed: boolean, side = mapMetrics.side): string {
  return rings
    .map((flat) => {
      const parts: string[] = [];
      for (let i = 0; i + 1 < flat.length; i += 2) {
        const p = point(flat[i]!, flat[i + 1]!, side);
        parts.push(`${i === 0 ? "M" : "L"}${round(p.x)} ${round(p.y)}`);
      }
      return parts.join("") + (closed ? "Z" : "");
    })
    .join("");
}

/** A polyline in px as SVG path data. */
export function polylineData(points: Point[]): string {
  return points.map((p, i) => `${i === 0 ? "M" : "L"}${round(p.x)} ${round(p.y)}`).join("");
}

const round = (n: number) => Math.round(n * 100) / 100;
