// A place card's map (spec 051 decisions 5–7, "Design notes"), the web port of iOS `PlaceMap.Viewport`: the whole
// network in one frame, zoomed and panned by the user, every size constant in px whatever the zoom. Pure: the same
// fixture gives the same transforms, hit tests, framing and texts on iOS and the web (AC 22).
//
// Coordinates: the server's unit frame (`x` east, `y` down, every station within −1…1). A viewport is a zoom and the
// unit point drawn at the frame's centre; at zoom 1 centred on 0, 0 (the fitted view) a unit point is drawn at
// `(midX + x·s, midY + y·s)` with `s = min(width, height) / 2` (decision 6). A place card (specs 057, 061) fits it in its
// clear area instead (the frame inset by its fades): `mapSlot`.

import {
  edgeRoundels,
  mapMetrics,
  offsetPolyline,
  roundelRect,
  type MapRoundel,
  type Point,
  type Rect,
  type RoundelScene,
  type Size,
} from "./transitMap";
import type { MapEdge, NetworkMap, NetworkMapStation, TransitLine } from "./types";
import { zoomBucket } from "./geoShape";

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
/** A pick's mark (a wrong station, a location card's pin): a solid dot with a paper halo, fixed at every zoom. */
export const PLACE_SELECTED = 16;
export const PLACE_SELECTED_HALO = 3;
/** The ring around a location card's held pin (Pending: Inhale), fixed: its diameter and stroke. */
export const PLACE_PENDING_RING = 34;
export const PLACE_PENDING_RING_WIDTH = 1.5;
export const PLACE_PICK_CROSS = 7;
export const PLACE_PICK_CROSS_WIDTH = 1.5;
/** A tap selects the nearest dot whose centre is this close (half a 44 px target), whatever the drawn size. */
export const PLACE_HIT_RADIUS = 22;
/** The reveal frames the answer and the pick with this much room to the frame's edges. */
export const PLACE_FRAME_MARGIN = 44;
/** Tapping a location card's dropped pin confirms it only this long (ms) after it was dropped or moved. */
export const PLACE_CONFIRM_DELAY = 300;
/** A press that moves less than this (px) is a tap; more is a pan. */
export const PLACE_TAP_SLOP = 5;
/** The `+` and `-` keys zoom by this factor. */
export const PLACE_KEY_ZOOM = 2;
/** Between a mark's edge and its label. */
export const PLACE_LABEL_GAP = 4;

export interface Viewport {
  zoom: number;
  /** The unit point drawn at the fitted centre (the frame's centre, or its clear area's: `mapSlot`). */
  center: Point;
}

export const fittedViewport: Viewport = { zoom: 1, center: { x: 0, y: 0 } };

/** Within 1…`maxZoom` (a geo map's own top, spec 056; a network map's `PLACE_MAX_ZOOM`). */
export function clampZoom(zoom: number, maxZoom = PLACE_MAX_ZOOM): number {
  return Math.min(Math.max(zoom, 1), maxZoom);
}

/** `lerp(min, max, t)` with `t = log2(zoom) / log2(maxZoom)`: 1× → min, 4× → halfway, 16× → max on a network map;
 *  a geo map passes its own `max_zoom`, so a stroke weighs the same at the same relative depth (spec 056). */
export function placeSize([min, max]: SizeRange, zoom: number, maxZoom = PLACE_MAX_ZOOM): number {
  return min + ((max - min) * Math.log2(clampZoom(zoom, maxZoom))) / Math.log2(maxZoom);
}

// ---------- The frame: its fades and clear area (spec 057 decision 2, design notes N1, N8; spec 061) ----------

/** The base map is clipped at ±1.6 units (051 decision 5); the map fades it to the paper from 1.2 (N8). */
export const PLACE_BASE_REACH = 1.6;
export const PLACE_BASE_CLEAR = 1.2;

export interface Insets {
  top: number;
  right: number;
  bottom: number;
  left: number;
}

/** A map's frame in px. A place card (spec 057) also gives its `fades`: its fitted view is then fitted in the clear
 *  area (the frame inset by them). The whole frame shows the map (N8: no slot cap). */
export interface Frame extends Size {
  fades?: Insets;
}

/** A place card's fades (spec 061): every map's 40 px feather (`mapMetrics.feather`, iOS `mapFeather`) on all four
 *  sides, as app.css's `map-fade-y` / `map-fade-x`. */
export const placeFades: Insets = {
  top: mapMetrics.feather,
  right: mapMetrics.feather,
  bottom: mapMetrics.feather,
  left: mapMetrics.feather,
};

export interface MapSlot {
  /** px per unit at 1×: half the clear area's shorter side. */
  s: number;
  /** Where the fitted view's unit origin is drawn (frame px): the clear area's centre. */
  center: Point;
  /** The frame's fades. */
  fades: Insets;
  /** The frame inset by its fades: what the reveal framing and the revealed names must stay inside. */
  clear: Rect;
}

const noInsets: Insets = { top: 0, right: 0, bottom: 0, left: 0 };

/** The frame's fades, its clear area, and `s` and the fitted centre from it. A frame without fades is its own clear
 *  area (051, 052, 056 as before). */
export function mapSlot(frame: Frame): MapSlot {
  const fades = frame.fades ?? noInsets;
  const clear = {
    x: fades.left,
    y: fades.top,
    width: frame.width - fades.left - fades.right,
    height: frame.height - fades.top - fades.bottom,
  };
  const s = Math.max(Math.min(clear.width, clear.height), 0) / 2;
  return { s, center: { x: clear.x + clear.width / 2, y: clear.y + clear.height / 2 }, fades, clear };
}

/** The share of stations left out at each end of the place card's central box (spec 061 N13): its 5th–95th percentile. */
export const PLACE_START_TRIM = 0.05;

/** The `f` percentile of `values`: the sorted value at index `round(f·(n−1))` (spec 054's definition). */
function percentile(values: number[], f: number): number {
  const sorted = [...values].sort((a, b) => a - b);
  return sorted[Math.round(f * (sorted.length - 1))] ?? 0;
}

/** The place card's start view (spec 061 N13): framed on the stations' central box (the 5th–95th percentile of their
 *  `x` and of their `y`), centred on it at the largest zoom that fits it in the clear area less half the feather on
 *  each side, never under 1×. The outlying tails run on into the fades. It doesn't depend on the target, so every card
 *  of a network starts the same; 1× stays the fitted view and stays reachable. On a wide frame the zoom is at least
 *  `baseFillZoom`, so the base fills the width. Edge cases, as iOS `placeStart`: under
 *  2 stations, the fitted view; an axis with no spread doesn't limit the zoom; the result is clamped. */
export function startViewport(frame: Frame, stations: Point[]): Viewport {
  const { s, clear } = mapSlot(frame);
  if (s <= 0 || stations.length < 2) return fittedViewport;
  const band = (values: number[]) => [percentile(values, PLACE_START_TRIM), percentile(values, 1 - PLACE_START_TRIM)];
  const [left, right] = band(stations.map((p) => p.x)) as [number, number];
  const [top, bottom] = band(stations.map((p) => p.y)) as [number, number];
  const margin = mapMetrics.feather;
  const fit = (room: number, span: number) => (span > 0 ? (room - margin) / (span * s) : Infinity);
  const center = { x: (left + right) / 2, y: (top + bottom) / 2 };
  const zoom = Math.max(
    Math.min(fit(clear.width, right - left), fit(clear.height, bottom - top)),
    baseFillZoom(frame, center.x),
  );
  return clampViewport({ zoom, center }, frame);
}

/** The zoom at which the base (±`PLACE_BASE_REACH` units), seen from a centre at `x` units, reaches both side edges
 *  of the frame: 057 N15's width fill, `W / (3.2·s)` when centred, kept as the start's floor on a wide desktop frame
 *  (manager, 2027-01-01) so no bare paper shows inside the side fades. Never binds on a phone (width-bound already). */
export function baseFillZoom(frame: Frame, x: number): number {
  const { s, center: c } = mapSlot(frame);
  const reach = (px: number, units: number) => (units > 0 ? px / (units * s) : Infinity);
  return Math.max(reach(c.x, PLACE_BASE_REACH + x), reach(frame.width - c.x, PLACE_BASE_REACH - x));
}

/** How many px one unit spans at this zoom. */
export function pxPerUnit(frame: Frame, zoom: number): number {
  return mapSlot(frame).s * zoom;
}

export function toScreen(viewport: Viewport, frame: Frame, p: Point): Point {
  const { s, center: c } = mapSlot(frame);
  const k = s * viewport.zoom;
  return { x: c.x + (p.x - viewport.center.x) * k, y: c.y + (p.y - viewport.center.y) * k };
}

export function toUnit(viewport: Viewport, frame: Frame, p: Point): Point {
  const { s, center: c } = mapSlot(frame);
  const k = s * viewport.zoom;
  return { x: viewport.center.x + (p.x - c.x) / k, y: viewport.center.y + (p.y - c.y) / k };
}

/** The SVG transform drawing unit coordinates in the frame's px. */
export function svgTransform(viewport: Viewport, frame: Frame): string {
  const k = pxPerUnit(frame, viewport.zoom);
  const origin = toScreen(viewport, frame, { x: 0, y: 0 });
  return `translate(${origin.x} ${origin.y}) scale(${k})`;
}

/** Zoom within 1…`PLACE_MAX_ZOOM`, panned like a scroll view (iOS): the frame never shows anything it doesn't show at
 *  1×, so nothing pans at 1× and the map is never dragged partly out of view. On each axis the centre stays within
 *  `[lo, hi] · (1 − 1/zoom)` units, `lo` and `hi` being the frame's edges at 1× (in units from the fitted centre). */
export function clampViewport(viewport: Viewport, frame: Frame): Viewport {
  const zoom = clampZoom(viewport.zoom);
  const { s, center: c } = mapSlot(frame);
  const t = 1 - 1 / zoom;
  const within = (n: number, lo: number, hi: number) => Math.min(Math.max(n, (lo / s) * t), (hi / s) * t) || 0; // `|| 0`: 0, not −0, at 1×
  return {
    zoom,
    center: {
      x: within(viewport.center.x, -c.x, frame.width - c.x),
      y: within(viewport.center.y, -c.y, frame.height - c.y),
    },
  };
}

/** The view at `zoom` that draws the unit point `unit` at `at` (frame px), clamped. */
export function pinned(frame: Frame, unit: Point, at: Point, zoom: number): Viewport {
  const z = clampZoom(zoom);
  const { s, center: c } = mapSlot(frame);
  const k = s * z;
  return clampViewport({ zoom: z, center: { x: unit.x - (at.x - c.x) / k, y: unit.y - (at.y - c.y) / k } }, frame);
}

/** Zooms to `zoom` keeping the unit point under `anchor` (frame px: the pointer, the fingers' midpoint) in place. */
export function zoomAt(viewport: Viewport, frame: Frame, anchor: Point, zoom: number): Viewport {
  return pinned(frame, toUnit(viewport, frame, anchor), anchor, zoom);
}

/** Moves the map with the pointer by `dx`, `dy` px. */
export function panBy(viewport: Viewport, frame: Frame, dx: number, dy: number): Viewport {
  const k = pxPerUnit(frame, viewport.zoom);
  return clampViewport(
    { zoom: viewport.zoom, center: { x: viewport.center.x - dx / k, y: viewport.center.y - dy / k } },
    frame,
  );
}

/** The zoom a wheel event asks for: a mouse notch (100 px) ≈ ×1.35, a trackpad pinch (`ctrlKey`, small deltas)
 *  follows the fingers. */
export function wheelZoom(
  zoom: number,
  deltaY: number,
  deltaMode: number,
  ctrlKey: boolean,
  maxZoom = PLACE_MAX_ZOOM,
): number {
  const px = deltaY * (deltaMode === 1 ? 16 : deltaMode === 2 ? 400 : 1);
  return clampZoom(zoom * Math.exp(-px * (ctrlKey ? 0.01 : 0.003)), maxZoom);
}

/** The index of the station whose dot is nearest to `p` (frame px), if within `PLACE_HIT_RADIUS`; the first on a
 *  tie. */
export function hitTest(stations: NetworkMapStation[], viewport: Viewport, frame: Frame, p: Point): number | null {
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

/** The reveal margin (N4): 44 px, less on a small clear area so the room around its centre is never negative. */
export function revealMargin(clear: Rect): number {
  return Math.min(PLACE_FRAME_MARGIN, Math.min(clear.width, clear.height) / 4);
}

/** The revealed view (decision 7): the answer alone (right or no pick) keeps the current zoom; with a wrong pick,
 *  centred on their midpoint at the zoom that fits both with `revealMargin` to the clear area's edges (1…16×),
 *  so a near miss zooms in until the pick shows beside the answer. Clamped like a pan, so at 1× it stays the fitted
 *  view. */
export function framing(viewport: Viewport, frame: Frame, answer: Point, pick: Point | null): Viewport {
  if (!pick) return clampViewport({ zoom: viewport.zoom, center: answer }, frame);
  const { s, center: c, clear } = mapSlot(frame);
  const margin = revealMargin(clear);
  /** The room on each side of the centre, on one axis, less the margin. */
  const half = (lo: number, size: number, at: number) => Math.min(at - lo, lo + size - at) - margin;
  const fit = (room: number, span: number) => (span > 0 ? (2 * room) / (span * s) : Infinity);
  const zoom = Math.min(
    fit(half(clear.x, clear.width, c.x), Math.abs(answer.x - pick.x)),
    fit(half(clear.y, clear.height, c.y), Math.abs(answer.y - pick.y)),
  );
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
  frame: Frame,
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
// Fixed labels (spec 065): a zoomable map lays its labels out once per zoom bucket (`zoomBucket`'s half octave), at
// the bucket's lower edge (`layoutViewport`: the tightest spacing the bucket draws; the bucket holding the card's
// framed zoom, its start or once revealed its reveal framing, at that zoom, so that view keeps all its names: manager,
// 2027-01-01), and keeps each as its unit point plus a box in px around it (`MapLabel`). A pan moves a label with its
// point and never lays it out again; a zoom within the bucket neither. No rule looks at the frame's edges: a label
// over an edge is cut by the frame and fades under its 40 px feather. The revealed names follow the same rule: laid
// out again at each bucket, so the answer's and the pick's never overlap in the bucket viewed (manager, 2027-01-01).
//
// The rule, the same on iOS (all in px at the layout view; a box "clears" another when they don't overlap):
// 1. Landmarks (from `PLACE_MIN_PLACE_ZOOM`, minus `hidden_places`), in server order, each centred on its point: kept
//    only if its box clears every station dot's box grown by `PLACE_DOT_CLEARANCE`, and, grown by
//    `PLACE_LABEL_CLEARANCE`, clears every mark drawn (answer, pick) and every landmark kept before it.
// 2. Revealed names, the answer's then the pick's. Sides in order: the answer's right, left, above, below, then the
//    diagonals upper-right, upper-left, lower-right, lower-left; the pick's the side opposite the answer's first
//    (upper-right ↔ lower-left), then the others in that order. A side's box is `labelRect`. A name is "clear" when
//    its box clears the other marks and (the pick) the answer's name, all grown by `PLACE_LABEL_CLEARANCE`. Take the
//    first clear side that also clears every line stroke (an edge's track grown by half its casing width) and every
//    landmark of step 1 grown by `PLACE_LABEL_CLEARANCE`; else the clear side with the least track length under its
//    box (each segment clipped to the box grown by its half casing width), the first on ties (lower by at most
//    `TRACK_TIE`); else the first side. (The 056 location map, which `revealLabels` gets its frame, also keeps a
//    name inside the clear area, else the first side inside it.)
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

/** The room a landmark keeps around a station dot. 1, not 2: 2 dropped the Louvre at 6× on a phone, and the label's
 * line box already leaves air above and below its glyphs. */
export const PLACE_DOT_CLEARANCE = 1;
/** The room a label keeps around marks and other labels. */
export const PLACE_LABEL_CLEARANCE = 4;

/** A label fixed to the map (spec 065): its name, the unit point it belongs to, and its box in px with its origin at
 *  that point as drawn. */
export interface MapLabel {
  name: string;
  anchor: Point;
  box: Rect;
}

/** A label laid out at one view, in that view's frame px: its box and its unit point. */
export interface PlacedLabel {
  name: string;
  anchor: Point;
  rect: Rect;
}

/** The view a zoom bucket's labels are laid out at: the bucket's lower edge (`bucket · 2^-1/4`), or `framedZoom` when
 *  it lies in that bucket (the card's start, or its reveal framing, keeps its names). Its centre changes no label, as
 *  no rule looks at the frame's edges. */
export function layoutViewport(bucket: number, framedZoom: number | null = null): Viewport {
  const zoom = framedZoom !== null && zoomBucket(framedZoom) === bucket ? framedZoom : bucket * 2 ** -0.25;
  return { zoom, center: { x: 0, y: 0 } };
}

/** A label laid out at `view`, fixed to its point. */
function fixed({ name, anchor, rect }: PlacedLabel, view: Viewport, frame: Frame): MapLabel {
  const c = toScreen(view, frame, anchor);
  return { name, anchor, box: { ...rect, x: rect.x - c.x, y: rect.y - c.y } };
}

/** Where a fixed label is drawn at this view: its box beside its point, whatever the pan. */
export function labelAt({ anchor, box }: MapLabel, viewport: Viewport, frame: Frame): Rect {
  const c = toScreen(viewport, frame, anchor);
  return { ...box, x: c.x + box.x, y: c.y + box.y };
}

/** Boxes drawn at another view than the layout's (a station map card's start roundels, spec 065 decision 4). */
export interface PinnedBoxes {
  boxes: Rect[];
  at: Viewport;
}

/** `pinned` moved into the layout view's px as seen from a label at `anchor`: a label there clears them in the
 *  layout when, drawn at `pinned.at`, it clears them there. */
function pinnedFor(pinned: PinnedBoxes | null, view: Viewport, frame: Frame, anchor: Point): Rect[] {
  if (!pinned) return [];
  const here = toScreen(view, frame, anchor);
  const there = toScreen(pinned.at, frame, anchor);
  return pinned.boxes.map((r) => ({ ...r, x: r.x + here.x - there.x, y: r.y + here.y - there.y }));
}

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
/** Inside `bounds` (a frame's clear area: `mapSlot`) inset by `inset`. */
const inside = (r: Rect, bounds: Rect, inset = 0) =>
  r.x >= bounds.x + inset &&
  r.y >= bounds.y + inset &&
  r.x + r.width <= bounds.x + bounds.width - inset &&
  r.y + r.height <= bounds.y + bounds.height - inset;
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

/** A side has less track under it only when lower by more than this (px), so a tie keeps the first side (as iOS). */
const TRACK_TIE = 0.001;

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
export function trackSegments(map: NetworkMap, viewport: Viewport, frame: Frame): TrackSegment[] {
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

/** Step 2 for one name: a side by the tiers above (`bounds` null: no frame test, a zoomable map). */
function chooseSide(
  mark: NamedMark,
  order: LabelSide[],
  bounds: Rect | null,
  avoid: Rect[],
  strokes: TrackSegment[],
  landmarks: Rect[],
): { side: LabelSide; rect: Rect } {
  const options = order.map((side) => ({ side, rect: labelRect(mark.c, mark.diameter, mark.size, side) }));
  const fits = bounds ? options.filter((o) => inside(o.rect, bounds)) : options;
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
    if (under < fewest - TRACK_TIE) [least, fewest] = [o, under];
  }
  return least ?? fits[0] ?? options[0]!;
}

/** Step 2: the revealed names (the answer's, and a wrong pick's), each beside its mark. `frame` keeps them inside its
 *  clear area (the 056 location map); null on a zoomable network map, which has no frame test (spec 065). */
export function revealLabels(
  frame: Frame | null,
  answer: NamedMark,
  pick: NamedMark | null,
  strokes: TrackSegment[] = [],
  landmarks: Rect[] = [],
): { answer: Rect; pick: Rect | null } {
  const bounds = frame && mapSlot(frame).clear;
  const pickMarks = pick ? [markRect(pick)] : [];
  const a = chooseSide(answer, sides, bounds, pickMarks, strokes, landmarks);
  if (!pick) return { answer: a.rect, pick: null };
  const away = opposite[a.side];
  const order = [away, ...sides.filter((side) => side !== away)];
  const p = chooseSide(pick, order, bounds, [markRect(answer), a.rect], strokes, landmarks);
  return { answer: a.rect, pick: p.rect };
}

/** Step 1: the landmarks at this view (decision 10, design notes), clear of the dots, `marks` (marks or boxes already
 *  drawn) and `pinned`, wherever they fall in the frame (spec 065). */
export function visiblePlaces(
  map: NetworkMap,
  hidden: string[],
  viewport: Viewport,
  frame: Frame,
  measure: (name: string) => Size,
  marks: (PlaceMark | Rect)[] = [],
  pinned: PinnedBoxes | null = null,
): PlacedLabel[] {
  if (viewport.zoom < PLACE_MIN_PLACE_ZOOM) return [];
  const dot = placeSize(PLACE_DOT, viewport.zoom) + 2 * PLACE_DOT_CLEARANCE;
  const dots = map.stations.map((s) => markRect({ c: toScreen(viewport, frame, s), diameter: dot }));
  const markBoxes = marks.map((m) => ("c" in m ? markRect(m) : m));
  const kept: PlacedLabel[] = [];
  for (const place of map.base.places) {
    if (hidden.includes(place.name)) continue;
    const anchor = { x: place.x, y: place.y };
    const c = toScreen(viewport, frame, anchor);
    const size = measure(place.name);
    const rect = { x: c.x - size.width / 2, y: c.y - size.height / 2, ...size };
    if (dots.some((d) => intersects(rect, d))) continue;
    const taken = [...markBoxes, ...pinnedFor(pinned, viewport, frame, anchor), ...kept.map((k) => k.rect)];
    if (!clearOf(rect, taken)) continue;
    kept.push({ name: place.name, anchor, rect });
  }
  return kept;
}

/** A mark at its unit point: its outer diameter (halo or ring included). */
export interface MarkAt {
  at: Point;
  diameter: number;
}

/** A revealed station's mark, with its name and the name's size. */
export interface NamedMarkAt extends MarkAt {
  name: string;
  size: Size;
}

/** Steps 1–2 for a zoom bucket: the answer's and the pick's names, fixed to their stations while the view stays in
 *  the bucket (laid out at `framedZoom`, the reveal framing's zoom, in its own bucket). */
export function revealNames(
  map: NetworkMap,
  hidden: string[],
  bucket: number,
  frame: Frame,
  measure: (name: string) => Size,
  answer: NamedMarkAt,
  pick: NamedMarkAt | null,
  framedZoom: number | null = null,
): { answer: MapLabel; pick: MapLabel | null } {
  const view = layoutViewport(bucket, framedZoom);
  const mark = (m: NamedMarkAt) => ({ c: toScreen(view, frame, m.at), diameter: m.diameter, size: m.size });
  const [a, p] = [mark(answer), pick && mark(pick)];
  const landmarks = visiblePlaces(map, hidden, view, frame, measure, p ? [a, p] : [a]);
  const names = revealLabels(
    null,
    a,
    p,
    trackSegments(map, view, frame),
    landmarks.map((l) => l.rect),
  );
  const fix = (m: NamedMarkAt, rect: Rect) => fixed({ name: m.name, anchor: m.at, rect }, view, frame);
  return { answer: fix(answer, names.answer), pick: pick && names.pick ? fix(pick, names.pick) : null };
}

/** Steps 1 and 3 for a zoom bucket: the landmarks, clear of the `marks` drawn and of the revealed `names`. */
export function placeLabels(
  map: NetworkMap,
  hidden: string[],
  bucket: number,
  frame: Frame,
  measure: (name: string) => Size,
  marks: MarkAt[] = [],
  names: MapLabel[] = [],
  framedZoom: number | null = null,
): MapLabel[] {
  const view = layoutViewport(bucket, framedZoom);
  const drawn = marks.map((m) => ({ c: toScreen(view, frame, m.at), diameter: m.diameter }));
  const nameBoxes = names.map((n) => labelAt(n, view, frame));
  return visiblePlaces(map, hidden, view, frame, measure, drawn)
    .filter((p) => clearOf(p.rect, nameBoxes))
    .map((p) => fixed(p, view, frame));
}

// ---------- A station map card on the network's map (spec 052) ----------
//
// A `["map"]` card whose payload has `map.zoom` is drawn by the place map over the network's map, started on its 049
// window (decision 4), with 049's cues on top: the target, the offered names, and, at the start framing only, the
// edge roundels ("Design notes"). All in frame px; the same results on iOS (AC 11).

/** At the start framing the 049 window's edge sits this far inside the frame (049's fade band). */
export const MAP_WINDOW_INSET = mapMetrics.fade;
/** The target's ring keeps at least this much farther from a name than the name's own dot's ring (049). */
export const MAP_NAME_TARGET_MARGIN = 12;
/** Another dot's ring keeps at least this much farther from a name than the name's own dot's ring (049). */
export const MAP_NAME_DOT_MARGIN = 1;
/** "Away from the target" includes the sides exactly 90° off it, as 049 (a level dot's above and below):
 *  `dot(side, away) >= -sin(AWAY_TOLERANCE)`, both unit vectors, as iOS. */
const AWAY_TOLERANCE = 0.01;
/** The roundels show until the view moves more than this (px) or zooms by more than this ratio. */
export const MAP_MOVE_SLOP = 2;
export const MAP_ZOOM_SLOP = 0.02;
/** The start framing (decision 4): centred on the asked station, the window's half-width `halfWidth` (network units)
 *  spanning half the frame's shorter side minus `MAP_WINDOW_INSET`, then 051's clamp (a terminus at the network's
 *  edge starts slightly off-centre). */
export function windowViewport(center: Point, halfWidth: number, frame: Frame): Viewport {
  const s = pxPerUnit(frame, 1);
  return clampViewport({ zoom: (s - MAP_WINDOW_INSET) / (halfWidth * s), center }, frame);
}

/** Whether the view left the start framing: its centre moved more than `MAP_MOVE_SLOP` px or its zoom changed by
 *  more than `MAP_ZOOM_SLOP`. */
export function hasMoved(start: Viewport, viewport: Viewport, frame: Frame): boolean {
  const moved =
    Math.hypot(viewport.center.x - start.center.x, viewport.center.y - start.center.y) *
    pxPerUnit(frame, viewport.zoom);
  return moved > MAP_MOVE_SLOP || Math.abs(viewport.zoom / start.zoom - 1) > MAP_ZOOM_SLOP;
}

/** The distance from a point to a box (0 inside it). */
function distanceTo(p: Point, r: Rect): number {
  return Math.hypot(Math.max(r.x - p.x, 0, p.x - (r.x + r.width)), Math.max(r.y - p.y, 0, p.y - (r.y + r.height)));
}

/** A side's direction on screen (y down). */
const direction: Record<LabelSide, Point> = {
  right: { x: 1, y: 0 },
  left: { x: -1, y: 0 },
  above: { x: 0, y: -1 },
  below: { x: 0, y: 1 },
  "upper-right": { x: Math.SQRT1_2, y: -Math.SQRT1_2 },
  "upper-left": { x: -Math.SQRT1_2, y: -Math.SQRT1_2 },
  "lower-right": { x: Math.SQRT1_2, y: Math.SQRT1_2 },
  "lower-left": { x: -Math.SQRT1_2, y: Math.SQRT1_2 },
};

/** 051's eight sides, those within 90° of "away from the target" (target → dot) first, each half in 051's order. */
export function sidesAway(dot: Point, target: Point): LabelSide[] {
  const away = { x: dot.x - target.x, y: dot.y - target.y };
  const length = Math.hypot(away.x, away.y) || 1;
  const isAway = (side: LabelSide) =>
    (direction[side].x * away.x + direction[side].y * away.y) / length >= -Math.sin(AWAY_TOLERANCE);
  return [...sides.filter(isAway), ...sides.filter((side) => !isAway(side))];
}

/** The offered names at this view ("Design notes", "Names"), nearest first (payload order), each beside its own dot or
 *  not drawn, wherever it falls in the frame (spec 065: no frame test; a name over the edge is cut and faded). A name
 *  is drawn only from `PLACE_MIN_PLACE_ZOOM`, with its dot's box `PLACE_LABEL_CLEARANCE` clear of the target's box. A
 *  side (`sidesAway` order, `labelRect`) is valid when its box is (a) `PLACE_LABEL_CLEARANCE` clear of the target's
 *  box, every other dot, `pinned` (the start roundels) and the names placed before; (b) every other dot's ring at
 *  least `MAP_NAME_DOT_MARGIN` farther from it than its own dot's ring; (c) the target's ring at least
 *  `MAP_NAME_TARGET_MARGIN` farther. The first valid side clear of every track (the box grown by the halo, a track by
 *  half its casing) wins; else the valid side with the least track under it (`trackUnder`, the first unless another
 *  is lower by more than `TRACK_TIE`). */
export function mapNames(
  map: NetworkMap,
  viewport: Viewport,
  frame: Frame,
  target: NetworkMapStation,
  names: string[],
  measure: (name: string) => Size,
  pinned: PinnedBoxes | null = null,
): PlacedLabel[] {
  if (viewport.zoom < PLACE_MIN_PLACE_ZOOM) return [];
  const targetAt = toScreen(viewport, frame, target);
  const targetRadius = mapMetrics.target / 2;
  const targetBox = markRect({ c: targetAt, diameter: mapMetrics.target });
  const dot = placeSize(PLACE_DOT, viewport.zoom);
  const dots = map.stations.map((s) => ({ station: s, c: toScreen(viewport, frame, s) }));
  const strokes = trackSegments(map, viewport, frame);
  const placed: PlacedLabel[] = [];
  for (const name of names) {
    const own = dots.find((d) => d.station.name === name);
    if (!own || name === target.name) continue;
    const ownBox = markRect({ c: own.c, diameter: dot });
    if (!clearOf(ownBox, [targetBox])) continue;
    const anchor = { x: own.station.x, y: own.station.y };
    const others = dots.filter((d) => d !== own);
    const obstacles = [
      targetBox,
      ...others.map((d) => markRect({ c: d.c, diameter: dot })),
      ...pinnedFor(pinned, viewport, frame, anchor),
      ...placed.map((p) => p.rect),
    ];
    const size = measure(name);
    const valid = sidesAway(own.c, targetAt)
      .map((side) => labelRect(own.c, dot, size, side))
      .filter((rect) => {
        if (!clearOf(rect, obstacles)) return false;
        const mine = distanceTo(own.c, rect) - dot / 2;
        return (
          others.every((d) => distanceTo(d.c, rect) - dot / 2 >= mine + MAP_NAME_DOT_MARGIN) &&
          distanceTo(targetAt, rect) - targetRadius >= mine + MAP_NAME_TARGET_MARGIN
        );
      });
    const open = valid.find((rect) =>
      strokes.every((s) => !segmentHitsRect(s.a, s.b, grow(rect, s.halfWidth + mapMetrics.halo))),
    );
    let rect = open;
    if (!rect) {
      let fewest = Infinity;
      for (const r of valid) {
        const under = trackUnder(r, strokes);
        if (under < fewest - TRACK_TIE) [rect, fewest] = [r, under];
      }
    }
    if (rect) placed.push({ name, anchor, rect });
  }
  return placed;
}

/** A station map card's labels for a zoom bucket (spec 065): the names first (`mapNames`), then the landmarks (051
 *  step 1, clear of the target and the names), both clear of `pinned` (the start roundels, in their bucket only), as
 *  iOS. */
export function mapCardLabels(
  map: NetworkMap,
  hidden: string[],
  bucket: number,
  frame: Frame,
  measure: (kind: "station" | "place", name: string) => Size,
  target: NetworkMapStation,
  names: string[],
  pinned: PinnedBoxes | null = null,
  startZoom: number | null = null,
): { places: MapLabel[]; names: MapLabel[] } {
  const view = layoutViewport(bucket, startZoom);
  const placed = mapNames(map, view, frame, target, names, (name) => measure("station", name), pinned);
  const marks = [{ c: toScreen(view, frame, target), diameter: mapMetrics.target }, ...placed.map((p) => p.rect)];
  const places = visiblePlaces(map, hidden, view, frame, (name) => measure("place", name), marks, pinned);
  return { places: places.map((p) => fixed(p, view, frame)), names: placed.map((p) => fixed(p, view, frame)) };
}

// ---------- Edge roundels on the network's map (spec 057 N11) ----------

/** The network's map as drawn at this view, for `edgeRoundels`: every edge's lines at the drawn width (049's offsets),
 *  every station's dot plus the target's ring; a station is drawn when its point lies in the frame. */
export function roundelScene(
  map: NetworkMap,
  viewport: Viewport,
  frame: Frame,
  target: Point,
  inner: Rect,
): RoundelScene {
  const width = placeSize(PLACE_STROKE, viewport.zoom);
  const dot = placeSize(PLACE_DOT, viewport.zoom);
  const whole = { x: 0, y: 0, width: frame.width, height: frame.height };
  const screen = map.stations.map((s) => toScreen(viewport, frame, s));
  const strokes = map.edges.flatMap((edge) => {
    const points = track(map, edge).map((q) => toScreen(viewport, frame, q));
    const count = edge.lines.length;
    return edge.lines.map((line, k) => ({
      line,
      points: offsetPolyline(points, (k - (count - 1) / 2) * width),
      a: edge.a,
      b: edge.b,
    }));
  });
  const t = toScreen(viewport, frame, target);
  return {
    inner,
    strokes,
    dots: [...screen.map((c) => markRect({ c, diameter: dot })), markRect({ c: t, diameter: mapMetrics.target })],
    target: t,
    isInside: (i) => inside(markRect({ c: screen[i]!, diameter: 0 }), whole),
  };
}

/** The lines of the edges at `station`, in `lines` order. */
function linesAt(map: NetworkMap, station: NetworkMapStation, lines: TransitLine[]): string[] {
  const index = map.stations.indexOf(station);
  const at = map.edges.filter((e) => e.a === index || e.b === index).flatMap((e) => e.lines);
  return lines.filter((l) => at.includes(l.line)).map((l) => l.line);
}

/** A station map card's roundels at its start framing (N11), on the network's map: the asked station's lines (from
 *  the card's `lines`), then the names and landmarks clear of them (`mapCardLabels`), then the other lines clear of
 *  all. `served` is what the labels avoid. */
export function mapCardRoundels(
  map: NetworkMap,
  lines: TransitLine[],
  hidden: string[],
  start: Viewport,
  frame: Frame,
  measure: (kind: "station" | "place", name: string) => Size,
  target: NetworkMapStation,
  names: string[],
): { served: MapRoundel[]; others: MapRoundel[] } {
  // The frame actually drawn, inset by the 40 px feather (spec 061 N5).
  const inner = grow({ x: 0, y: 0, width: frame.width, height: frame.height }, -mapMetrics.feather);
  const scene = roundelScene(map, start, frame, target, inner);
  const own = linesAt(map, target, lines);
  const served = edgeRoundels(
    scene,
    lines.filter((l) => own.includes(l.line)),
    own,
    [],
  );
  const pinned = { boxes: served.map(roundelRect), at: start };
  const labels = mapCardLabels(map, hidden, zoomBucket(start.zoom), frame, measure, target, names, pinned, start.zoom);
  const drawn = [...labels.names, ...labels.places].map((label) => labelAt(label, start, frame));
  const taken = [...served.map(roundelRect), ...drawn];
  const others = edgeRoundels(
    scene,
    lines.filter((l) => !own.includes(l.line)),
    own,
    taken,
  );
  return { served, others };
}

/** A revealed place card's roundels (N11, N13), once its framing has settled: the lines running out of the clear area,
 *  the answer's first, all clear of the labels and marks already drawn (`taken`). None at 1× (no line crosses the clear
 *  area's edge there). */
export function revealRoundels(
  map: NetworkMap,
  viewport: Viewport,
  frame: Frame,
  answer: NetworkMapStation,
  taken: Rect[],
): MapRoundel[] {
  const clear = mapSlot(frame).clear;
  // A roundel stays inside the clear area, out of the fades (spec 061 N5), as on iOS.
  const scene = roundelScene(map, viewport, frame, answer, clear);
  const own = linesAt(map, answer, map.lines);
  const served = edgeRoundels(
    scene,
    map.lines.filter((l) => own.includes(l.line)),
    own,
    taken,
  );
  const others = edgeRoundels(
    scene,
    map.lines.filter((l) => !own.includes(l.line)),
    own,
    [...taken, ...served.map(roundelRect)],
  );
  return [...served, ...others];
}
