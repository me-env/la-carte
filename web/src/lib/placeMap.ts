// A place card's map (spec 051 decisions 5–7, "Design notes"), the web port of iOS `PlaceMap.Viewport`: the whole
// network in one frame, zoomed and panned by the user, every size constant in px whatever the zoom. Pure: the same
// fixture gives the same transforms, hit tests, framing and texts on iOS and the web (AC 22).
//
// Coordinates: the server's unit frame (`x` east, `y` down, every station within −1…1). A viewport is a zoom and the
// unit point drawn at the frame's centre; at zoom 1 centred on 0, 0 (the fitted view) a unit point is drawn at
// `(midX + x·s, midY + y·s)` with `s = min(width, height) / 2` (decision 6).

import { offsetPolyline, type Point, type Rect, type Size } from "./transitMap";
import type { MapEdge, NetworkMap, NetworkMapStation, TransitLine } from "./types";

/** A size that follows the zoom: `min` at 1×, `max` at `PLACE_MAX_ZOOM` (design notes, "Size curve"). */
export type SizeRange = readonly [number, number];

export const PLACE_MAX_ZOOM = 16;
/** Landmarks show from this zoom, so the fitted view isn't crowded. */
export const PLACE_MIN_PLACE_ZOOM = 3;
export const PLACE_STROKE: SizeRange = [2, 5];
/** The paper casing on each side of an edge's strokes. */
export const PLACE_CASING: SizeRange = [1, 1.5];
export const PLACE_ROAD: SizeRange = [0.75, 3];
/** A station dot's diameter, ring included, and its ring. */
export const PLACE_DOT: SizeRange = [3, 12];
export const PLACE_DOT_RING: SizeRange = [0.75, 2.5];
/** The selected (and the wrong pick's) mark: a solid dot with a paper halo, fixed at every zoom. */
export const PLACE_SELECTED = 16;
export const PLACE_SELECTED_HALO = 3;
export const PLACE_PICK_CROSS = 7;
export const PLACE_PICK_CROSS_WIDTH = 1.5;
/** A tap selects the nearest dot whose centre is this close (half a 44 px target), whatever the drawn size. */
export const PLACE_HIT_RADIUS = 22;
/** The reveal frames the answer and the pick with this much room to the frame's edges. */
export const PLACE_FRAME_MARGIN = 44;
/** Tapping the selected dot again confirms only this long (ms) after it was selected. */
export const PLACE_CONFIRM_DELAY = 300;
/** A press that moves less than this (px) is a tap; more is a pan. */
export const PLACE_TAP_SLOP = 5;
/** The `+` and `-` keys zoom by this factor. */
export const PLACE_KEY_ZOOM = 2;
/** Between a mark's edge and its label. */
export const PLACE_LABEL_GAP = 4;

export interface Viewport {
  zoom: number;
  /** The unit point drawn at the frame's centre. */
  center: Point;
}

export const fittedViewport: Viewport = { zoom: 1, center: { x: 0, y: 0 } };

export function clampZoom(zoom: number): number {
  return Math.min(Math.max(zoom, 1), PLACE_MAX_ZOOM);
}

/** `lerp(min, max, t)` with `t = log2(zoom) / log2(PLACE_MAX_ZOOM)`: 1× → min, 4× → halfway, 16× → max. */
export function placeSize([min, max]: SizeRange, zoom: number): number {
  return min + ((max - min) * Math.log2(clampZoom(zoom))) / Math.log2(PLACE_MAX_ZOOM);
}

/** How many px one unit spans at this zoom. */
export function pxPerUnit(frame: Size, zoom: number): number {
  return (Math.min(frame.width, frame.height) / 2) * zoom;
}

export function toScreen(viewport: Viewport, frame: Size, p: Point): Point {
  const k = pxPerUnit(frame, viewport.zoom);
  return { x: frame.width / 2 + (p.x - viewport.center.x) * k, y: frame.height / 2 + (p.y - viewport.center.y) * k };
}

export function toUnit(viewport: Viewport, frame: Size, p: Point): Point {
  const k = pxPerUnit(frame, viewport.zoom);
  return { x: viewport.center.x + (p.x - frame.width / 2) / k, y: viewport.center.y + (p.y - frame.height / 2) / k };
}

/** The SVG transform drawing unit coordinates in the frame's px. */
export function svgTransform(viewport: Viewport, frame: Size): string {
  const k = pxPerUnit(frame, viewport.zoom);
  const origin = toScreen(viewport, frame, { x: 0, y: 0 });
  return `translate(${origin.x} ${origin.y}) scale(${k})`;
}

/** Zoom within 1…`PLACE_MAX_ZOOM`, panned like a scroll view (iOS): the map always covers the fitted (1×) view, so
 *  nothing pans at 1× and the map is never dragged partly out of view. On each axis the centre stays within
 *  `half · (1 − 1/zoom)` units of the fitted centre, `half` being the fitted view's half-width (or half-height). */
export function clampViewport(viewport: Viewport, frame: Size): Viewport {
  const zoom = clampZoom(viewport.zoom);
  const s = pxPerUnit(frame, 1);
  const within = (n: number, half: number) => {
    const reach = half * (1 - 1 / zoom);
    return Math.min(Math.max(n, -reach), reach) || 0; // `|| 0`: 0, not −0, at 1×
  };
  return {
    zoom,
    center: { x: within(viewport.center.x, frame.width / 2 / s), y: within(viewport.center.y, frame.height / 2 / s) },
  };
}

/** The view at `zoom` that draws the unit point `unit` at `at` (frame px), clamped. */
export function pinned(frame: Size, unit: Point, at: Point, zoom: number): Viewport {
  const z = clampZoom(zoom);
  const k = pxPerUnit(frame, z);
  return clampViewport(
    { zoom: z, center: { x: unit.x - (at.x - frame.width / 2) / k, y: unit.y - (at.y - frame.height / 2) / k } },
    frame,
  );
}

/** Zooms to `zoom` keeping the unit point under `anchor` (frame px: the pointer, the fingers' midpoint) in place. */
export function zoomAt(viewport: Viewport, frame: Size, anchor: Point, zoom: number): Viewport {
  return pinned(frame, toUnit(viewport, frame, anchor), anchor, zoom);
}

/** Moves the map with the pointer by `dx`, `dy` px. */
export function panBy(viewport: Viewport, frame: Size, dx: number, dy: number): Viewport {
  const k = pxPerUnit(frame, viewport.zoom);
  return clampViewport(
    { zoom: viewport.zoom, center: { x: viewport.center.x - dx / k, y: viewport.center.y - dy / k } },
    frame,
  );
}

/** The zoom a wheel event asks for: a mouse notch (100 px) ≈ ×1.35, a trackpad pinch (`ctrlKey`, small deltas)
 *  follows the fingers. */
export function wheelZoom(zoom: number, deltaY: number, deltaMode: number, ctrlKey: boolean): number {
  const px = deltaY * (deltaMode === 1 ? 16 : deltaMode === 2 ? 400 : 1);
  return clampZoom(zoom * Math.exp(-px * (ctrlKey ? 0.01 : 0.003)));
}

/** The index of the station whose dot is nearest to `p` (frame px), if within `PLACE_HIT_RADIUS`; the first on a
 *  tie. */
export function hitTest(stations: NetworkMapStation[], viewport: Viewport, frame: Size, p: Point): number | null {
  let best: number | null = null;
  let bestDistance = Infinity;
  stations.forEach((station, index) => {
    const s = toScreen(viewport, frame, station);
    const distance = Math.hypot(s.x - p.x, s.y - p.y);
    if (distance <= PLACE_HIT_RADIUS && distance < bestDistance) {
      best = index;
      bestDistance = distance;
    }
  });
  return best;
}

/** The revealed view (decision 7): the answer alone (right or no pick) keeps the current zoom; with a wrong pick,
 *  centred on their midpoint at the zoom that fits both with `PLACE_FRAME_MARGIN` to the edges (1…16×), so a near
 *  miss zooms in until the pick shows beside the answer. Clamped like a pan, so at 1× it stays the fitted view. */
export function framing(viewport: Viewport, frame: Size, answer: Point, pick: Point | null): Viewport {
  if (!pick) return clampViewport({ zoom: viewport.zoom, center: answer }, frame);
  const s = pxPerUnit(frame, 1);
  const fit = (room: number, span: number) => (span > 0 ? (room - 2 * PLACE_FRAME_MARGIN) / (span * s) : Infinity);
  const zoom = Math.min(fit(frame.width, Math.abs(answer.x - pick.x)), fit(frame.height, Math.abs(answer.y - pick.y)));
  return clampViewport({ zoom, center: { x: (answer.x + pick.x) / 2, y: (answer.y + pick.y) / 2 } }, frame);
}

/** A step of the reveal's animation, `t` from 0 to 1: the zoom moves geometrically, the centre linearly. */
export function between(from: Viewport, to: Viewport, t: number): Viewport {
  return {
    zoom: from.zoom * (to.zoom / from.zoom) ** t,
    center: {
      x: from.center.x + (to.center.x - from.center.x) * t,
      y: from.center.y + (to.center.y - from.center.y) * t,
    },
  };
}

/** `study.place`'s value: "Zoom 100%". */
export function zoomText(zoom: number): string {
  return `Zoom ${Math.round(zoom * 100)}%`;
}

export function stationNamed(map: NetworkMap, name: string): NetworkMapStation | undefined {
  return map.stations.find((station) => station.name === name);
}

/** The straight-line distance between two stations, in km. */
export function distanceKm(map: NetworkMap, a: Point, b: Point): number {
  return Math.hypot(a.x - b.x, a.y - b.y) * map.km_per_unit;
}

/** The line under the revealed map: "Right", "You picked Les Halles · 0.4 km away", or nothing without a pick. */
export function resultText(map: NetworkMap, answer: string, pick: string | null): string {
  if (pick === null) return "";
  if (pick === answer) return "Right";
  const a = stationNamed(map, answer);
  const p = stationNamed(map, pick);
  if (!a || !p) return `You picked ${pick}`;
  return `You picked ${pick} · ${distanceKm(map, a, p).toFixed(1)} km away`;
}

// ---------- Drawing ----------

/** Unit coordinates as SVG path data (flat `x, y`; the transform scales them). */
export function unitPath(rings: number[][], closed: boolean): string {
  return rings
    .map((flat) => {
      const parts: string[] = [];
      for (let i = 0; i + 1 < flat.length; i += 2) parts.push(`${i === 0 ? "M" : "L"}${flat[i]} ${flat[i + 1]}`);
      return parts.join("") + (closed ? "Z" : "");
    })
    .join("");
}

const round = (n: number) => Math.round(n * 1e5) / 1e5;

function track(map: NetworkMap, edge: MapEdge): Point[] {
  const a = map.stations[edge.a]!;
  const b = map.stations[edge.b]!;
  const points = [{ x: a.x, y: a.y }];
  for (let i = 0; i + 1 < edge.points.length; i += 2) points.push({ x: edge.points[i]!, y: edge.points[i + 1]! });
  points.push({ x: b.x, y: b.y });
  return points;
}

const polyline = (points: Point[]) =>
  points.map((p, i) => `${i === 0 ? "M" : "L"}${round(p.x)} ${round(p.y)}`).join("");

export interface PlaceStroke {
  line: TransitLine;
  d: string;
  /** Butt caps when the edge's lines sit side by side, round caps otherwise. */
  shared: boolean;
}

/** Every edge's track (for its casing) and lines (049 rule: a shared edge's lines `width` px apart centre to centre),
 *  in unit coordinates for this zoom: the offsets are px, so they are recomputed when the zoom changes. */
export function placeStrokes(
  map: NetworkMap,
  frame: Size,
  zoom: number,
): { casings: string[]; strokes: PlaceStroke[] } {
  const unitsPerPx = 1 / pxPerUnit(frame, zoom);
  const width = placeSize(PLACE_STROKE, zoom);
  const casings: string[] = [];
  const strokes: PlaceStroke[] = [];
  for (const edge of map.edges) {
    const points = track(map, edge);
    casings.push(polyline(points));
    const count = edge.lines.length;
    edge.lines.forEach((label, k) => {
      const line = map.lines.find((l) => l.line === label) ?? { line: label, color: "#888888", text_color: "#FFFFFF" };
      const d = polyline(offsetPolyline(points, (k - (count - 1) / 2) * width * unitsPerPx));
      strokes.push({ line, d, shared: count > 1 });
    });
  }
  return { casings, strokes };
}

/** An edge's casing width in px: its strokes plus the casing on each side. */
export function casingWidth(edge: MapEdge, zoom: number): number {
  return edge.lines.length * placeSize(PLACE_STROKE, zoom) + 2 * placeSize(PLACE_CASING, zoom);
}

// ---------- Labels ----------
//
// The rule, the same on iOS (all in frame px; a box "clears" another when they don't overlap):
// 1. Landmarks (from `PLACE_MIN_PLACE_ZOOM`, minus `hidden_places`), in server order, each centred on its point: kept
//    only if its box lies fully inside the frame inset by `PLACE_LABEL_INSET`, clears every station dot's box grown by
//    `PLACE_DOT_CLEARANCE`, and, grown by `PLACE_LABEL_CLEARANCE`, clears every mark drawn (selected; answer, pick) and
//    every landmark kept before it.
// 2. Revealed names, the answer's then the pick's. Sides in order: the answer's right, left, above, below, then the
//    diagonals upper-right, upper-left, lower-right, lower-left; the pick's the side opposite the answer's first
//    (upper-right ↔ lower-left), then the others in that order. A side's box is `labelRect`. A name is "clear" when
//    its box is inside the frame and clears the other marks and (the pick) the answer's name, all grown by
//    `PLACE_LABEL_CLEARANCE`. Take the first clear side that also clears every line stroke (an edge's track grown by
//    half its casing width) and every landmark of step 1 grown by `PLACE_LABEL_CLEARANCE`; else the clear side with
//    the least track length under its box (each segment clipped to the box grown by its half casing width), the first
//    on ties; else the first inside the frame; else the first side.
// 3. A landmark of step 1 whose box, grown by `PLACE_LABEL_CLEARANCE`, overlaps a name of step 2 is dropped.

export type LabelSide =
  "right" | "left" | "above" | "below" | "upper-right" | "upper-left" | "lower-right" | "lower-left";
const sides: LabelSide[] = [
  "right",
  "left",
  "above",
  "below",
  "upper-right",
  "upper-left",
  "lower-right",
  "lower-left",
];
const opposite: Record<LabelSide, LabelSide> = {
  right: "left",
  left: "right",
  above: "below",
  below: "above",
  "upper-right": "lower-left",
  "upper-left": "lower-right",
  "lower-right": "upper-left",
  "lower-left": "upper-right",
};

/** Landmarks keep this far inside the frame's edges. */
export const PLACE_LABEL_INSET = 8;
/** The room a landmark keeps around a station dot. 1, not 2: 2 dropped the Louvre at 6× on a phone, and the label's
 * line box already leaves air above and below its glyphs. */
export const PLACE_DOT_CLEARANCE = 1;
/** The room a label keeps around marks and other labels. */
export const PLACE_LABEL_CLEARANCE = 4;

/** A mark drawn on the map: its centre and its outer diameter (halo or ring included). */
export interface PlaceMark {
  c: Point;
  diameter: number;
}

/** A named mark: its label's size too. */
export interface NamedMark extends PlaceMark {
  size: Size;
}

/** One straight piece of an edge's track, in frame px, and half its casing's width. */
export interface TrackSegment {
  a: Point;
  b: Point;
  halfWidth: number;
}

const intersects = (r: Rect, s: Rect) =>
  r.x < s.x + s.width && s.x < r.x + r.width && r.y < s.y + s.height && s.y < r.y + r.height;
const grow = (r: Rect, by: number): Rect => ({
  x: r.x - by,
  y: r.y - by,
  width: r.width + 2 * by,
  height: r.height + 2 * by,
});
const inside = (r: Rect, frame: Size, inset = 0) =>
  r.x >= inset && r.y >= inset && r.x + r.width <= frame.width - inset && r.y + r.height <= frame.height - inset;
/** Clear of every box, with `PLACE_LABEL_CLEARANCE` between. */
const clearOf = (r: Rect, boxes: Rect[]) => boxes.every((box) => !intersects(grow(r, PLACE_LABEL_CLEARANCE), box));

export function markRect({ c, diameter }: PlaceMark): Rect {
  return { x: c.x - diameter / 2, y: c.y - diameter / 2, width: diameter, height: diameter };
}

/** The part of the segment `a`–`b` inside the box, as `[t0, t1]` along it, or null (Liang–Barsky clipping). */
function clip(a: Point, b: Point, r: Rect): [number, number] | null {
  const dx = b.x - a.x;
  const dy = b.y - a.y;
  let t0 = 0;
  let t1 = 1;
  const edges: [number, number][] = [
    [-dx, a.x - r.x],
    [dx, r.x + r.width - a.x],
    [-dy, a.y - r.y],
    [dy, r.y + r.height - a.y],
  ];
  for (const [p, q] of edges) {
    if (p === 0) {
      if (q < 0) return null;
      continue;
    }
    const t = q / p;
    if (p < 0) {
      if (t > t1) return null;
      t0 = Math.max(t0, t);
    } else {
      if (t < t0) return null;
      t1 = Math.min(t1, t);
    }
  }
  return [t0, t1];
}

/** Whether the segment `a`–`b` crosses or touches the box. */
export function segmentHitsRect(a: Point, b: Point, r: Rect): boolean {
  return clip(a, b, r) !== null;
}

/** The total track length under a label's box, each segment clipped to the box grown by its half width. */
export function trackUnder(r: Rect, strokes: TrackSegment[]): number {
  let length = 0;
  for (const s of strokes) {
    const t = clip(s.a, s.b, grow(r, s.halfWidth));
    if (t) length += (t[1] - t[0]) * Math.hypot(s.b.x - s.a.x, s.b.y - s.a.y);
  }
  return length;
}

/** Every edge's track as frame px segments, with half the edge's casing width (its lines and their casing). */
export function trackSegments(map: NetworkMap, viewport: Viewport, frame: Size): TrackSegment[] {
  const segments: TrackSegment[] = [];
  for (const edge of map.edges) {
    const points = track(map, edge).map((p) => toScreen(viewport, frame, p));
    const halfWidth = casingWidth(edge, viewport.zoom) / 2;
    for (let i = 0; i + 1 < points.length; i++) segments.push({ a: points[i]!, b: points[i + 1]!, halfWidth });
  }
  return segments;
}

/** A label's box on one side of a mark: `PLACE_LABEL_GAP` from the mark's outer edge, centred on the other axis; a
 * diagonal's box is that far beyond the edge on both axes (its near corner towards the mark). */
export function labelRect(c: Point, diameter: number, size: Size, side: LabelSide): Rect {
  const d = diameter / 2 + PLACE_LABEL_GAP;
  const toRight = c.x + d;
  const toLeft = c.x - d - size.width;
  const toAbove = c.y - d - size.height;
  const toBelow = c.y + d;
  switch (side) {
    case "right":
      return { x: toRight, y: c.y - size.height / 2, ...size };
    case "left":
      return { x: toLeft, y: c.y - size.height / 2, ...size };
    case "above":
      return { x: c.x - size.width / 2, y: toAbove, ...size };
    case "below":
      return { x: c.x - size.width / 2, y: toBelow, ...size };
    case "upper-right":
      return { x: toRight, y: toAbove, ...size };
    case "upper-left":
      return { x: toLeft, y: toAbove, ...size };
    case "lower-right":
      return { x: toRight, y: toBelow, ...size };
    case "lower-left":
      return { x: toLeft, y: toBelow, ...size };
  }
}

/** Step 2 for one name: a side by the tiers above. */
function chooseSide(
  mark: NamedMark,
  order: LabelSide[],
  frame: Size,
  avoid: Rect[],
  strokes: TrackSegment[],
  landmarks: Rect[],
): { side: LabelSide; rect: Rect } {
  const options = order.map((side) => ({ side, rect: labelRect(mark.c, mark.diameter, mark.size, side) }));
  const fits = options.filter((o) => inside(o.rect, frame));
  const clear = fits.filter((o) => clearOf(o.rect, avoid));
  const open = clear.find(
    (o) => clearOf(o.rect, landmarks) && strokes.every((s) => !segmentHitsRect(s.a, s.b, grow(o.rect, s.halfWidth))),
  );
  if (open) return open;
  // The least track under the box, the first on ties.
  let least = clear[0];
  let fewest = Infinity;
  for (const o of clear) {
    const under = trackUnder(o.rect, strokes);
    if (under < fewest) [least, fewest] = [o, under];
  }
  return least ?? fits[0] ?? options[0]!;
}

/** Step 2: the revealed names (the answer's, and a wrong pick's), each beside its mark. */
export function revealLabels(
  frame: Size,
  answer: NamedMark,
  pick: NamedMark | null,
  strokes: TrackSegment[] = [],
  landmarks: Rect[] = [],
): { answer: Rect; pick: Rect | null } {
  const pickMarks = pick ? [markRect(pick)] : [];
  const a = chooseSide(answer, sides, frame, pickMarks, strokes, landmarks);
  if (!pick) return { answer: a.rect, pick: null };
  const away = opposite[a.side];
  const order = [away, ...sides.filter((side) => side !== away)];
  const p = chooseSide(pick, order, frame, [markRect(answer), a.rect], strokes, landmarks);
  return { answer: a.rect, pick: p.rect };
}

/** Step 1: the landmarks drawn at this view (decision 10, design notes), clear of the dots and `marks`. */
export function visiblePlaces(
  map: NetworkMap,
  hidden: string[],
  viewport: Viewport,
  frame: Size,
  measure: (name: string) => Size,
  marks: PlaceMark[] = [],
): { name: string; rect: Rect }[] {
  if (viewport.zoom < PLACE_MIN_PLACE_ZOOM) return [];
  const dot = placeSize(PLACE_DOT, viewport.zoom) + 2 * PLACE_DOT_CLEARANCE;
  const dots = map.stations.map((s) => markRect({ c: toScreen(viewport, frame, s), diameter: dot }));
  const markBoxes = marks.map(markRect);
  const kept: { name: string; rect: Rect }[] = [];
  for (const place of map.base.places) {
    if (hidden.includes(place.name)) continue;
    const c = toScreen(viewport, frame, place);
    const size = measure(place.name);
    const rect = { x: c.x - size.width / 2, y: c.y - size.height / 2, ...size };
    if (!inside(rect, frame, PLACE_LABEL_INSET)) continue;
    if (dots.some((d) => intersects(rect, d))) continue;
    if (!clearOf(rect, [...markBoxes, ...kept.map((k) => k.rect)])) continue;
    kept.push({ name: place.name, rect });
  }
  return kept;
}

/** Steps 1–3: the landmarks and the revealed names (`answer` null while hidden). */
export function placeLabels(
  map: NetworkMap,
  hidden: string[],
  viewport: Viewport,
  frame: Size,
  measure: (name: string) => Size,
  marks: { selected: PlaceMark | null; answer: NamedMark | null; pick: NamedMark | null },
): { places: { name: string; rect: Rect }[]; answer: Rect | null; pick: Rect | null } {
  const drawn = [marks.selected, marks.answer, marks.pick].filter((m) => m !== null);
  const candidates = visiblePlaces(map, hidden, viewport, frame, measure, drawn);
  if (!marks.answer) return { places: candidates, answer: null, pick: null };
  const strokes = trackSegments(map, viewport, frame);
  const names = revealLabels(
    frame,
    marks.answer,
    marks.pick,
    strokes,
    candidates.map((p) => p.rect),
  );
  const nameBoxes = [names.answer, ...(names.pick ? [names.pick] : [])];
  return { places: candidates.filter((p) => clearOf(p.rect, nameBoxes)), ...names };
}
