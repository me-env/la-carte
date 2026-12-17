// A location card's map (spec 056), the web port of iOS `GeoMath`: projection, distances and the result line, the
// start view, the pin's hit test and the reveal framing. Pure: the shared fixtures (`api/tests/fixtures/geo/`) give
// the same numbers here, on iOS and in the API's reference (`geo.py`).
//
// Coordinates: the map's unit frame (`x` east, `y` down), drawn as 051's place map (`lib/placeMap.ts`: `toScreen`,
// `toUnit`, the size curve). Unlike a network map, the centre may go anywhere within −1…1 on both axes (the base
// layers reach ±1.6) and the zoom runs to the map's own `max_zoom`.

import {
  clampZoom,
  PLACE_CASING,
  PLACE_FRAME_MARGIN,
  PLACE_HIT_RADIUS,
  PLACE_STROKE,
  placeSize,
  pxPerUnit,
  toScreen,
  toUnit,
  type SizeRange,
  type TrackSegment,
  type Viewport,
} from "./placeMap";
import { offsetPolyline, type Point, type Size } from "./transitMap";
import type { AreaMap, AreaTrack, Geo, GeoStart, TransitLine } from "./types";

/** Mean Earth radius (haversine) and km per degree of latitude, as `geo.py`. */
export const EARTH_KM = 6371.0088;
export const KM_PER_DEGREE = 111.195;
/** A river (france): 1 → 2.5 px on the size curve ("Design notes"). */
export const PLACE_RIVER: SizeRange = [1, 2.5];
/** A land border (france, world): 0.5 → 1.5 px. */
export const PLACE_BORDER: SizeRange = [0.5, 1.5];

/** The three maps' display names (decision 14), for rows and the editor, which have no `AreaMap` at hand. */
const mapNames: Record<string, string> = { paris: "Paris", france: "France", world: "World" };

export function mapName(id: string): string {
  return mapNames[id] ?? id;
}

/** `study.geo`'s label: never the answer. */
export function mapLabel(id: string): string {
  return id === "world" ? "World map" : `Map of ${mapName(id)}`;
}

/** The editor's name for a location card: "Place it" (`["name"]`) or "Name it" (`["position"]`). */
export function locationCardLabel(prompt: string[]): string {
  return prompt[0] === "position" ? "Name it" : "Place it";
}

/** The editor's position (decision 13): the stored "45.7640, -4.8357" as "45.7640° N, 4.8357° W". */
export function positionText(position: string): string {
  const [lat, lon] = position.split(",").map(Number);
  if (lat === undefined || lon === undefined || Number.isNaN(lat) || Number.isNaN(lon)) return position;
  const part = (n: number, plus: string, minus: string) => `${Math.abs(n).toFixed(4)}° ${n < 0 ? minus : plus}`;
  return `${part(lat, "N", "S")}, ${part(lon, "E", "W")}`;
}

// ---------- Projection and distances ----------

export interface LatLon {
  lat: number;
  lon: number;
}

type Frame = Pick<AreaMap, "lat0" | "lon0" | "deg_per_unit">;

export function project(map: Frame, { lat, lon }: LatLon): Point {
  const k = map.deg_per_unit;
  return { x: ((lon - map.lon0) * Math.cos((map.lat0 * Math.PI) / 180)) / k, y: (map.lat0 - lat) / k };
}

export function unproject(map: Frame, p: Point): LatLon {
  const k = map.deg_per_unit;
  return { lat: map.lat0 - p.y * k, lon: map.lon0 + (p.x * k) / Math.cos((map.lat0 * Math.PI) / 180) };
}

export function kmPerUnit(map: Pick<AreaMap, "deg_per_unit">): number {
  return map.deg_per_unit * KM_PER_DEGREE;
}

/** The great-circle distance between two points, in km. */
export function haversineKm(a: LatLon, b: LatLon): number {
  const rad = Math.PI / 180;
  const h =
    Math.sin(((b.lat - a.lat) * rad) / 2) ** 2 +
    Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(((b.lon - a.lon) * rad) / 2) ** 2;
  return 2 * EARTH_KM * Math.asin(Math.min(1, Math.sqrt(h)));
}

export type Tier = "right" | "close" | "far";

export function tier(map: Pick<AreaMap, "right_km" | "close_km">, km: number): Tier {
  return km <= map.right_km ? "right" : km <= map.close_km ? "close" : "far";
}

/** "0.4 km" under 10 km, else whole km with a thousands separator ("1,250 km"); rounded to one decimal first, so
 *  9.96 km is "10 km". `toFixed` rounds binary halves, so an exact tie (x.x5) may differ from the API's `round`. */
export function distanceText(km: number): string {
  const tenths = Math.round(km * 10); // halves up, like geo.py (toFixed rounds the binary value: 0.35 → 0.3)
  return tenths < 100
    ? `${(tenths / 10).toFixed(1)} km`
    : `${Math.floor((tenths + 5) / 10).toLocaleString("en-US")} km`;
}

/** The result line, in its two inks ("Design notes"): "Right" all ink; "Close" ink + " · 34 km away" secondary;
 *  "340 km away" all secondary. The text is `ink + secondary`. */
export function resultLine(
  map: Pick<AreaMap, "right_km" | "close_km">,
  km: number,
): { ink: string; secondary: string } {
  switch (tier(map, km)) {
    case "right":
      return { ink: "Right", secondary: "" };
    case "close":
      return { ink: "Close", secondary: ` · ${distanceText(km)} away` };
    case "far":
      return { ink: "", secondary: `${distanceText(km)} away` };
  }
}

export function verdict(map: Pick<AreaMap, "right_km" | "close_km">, km: number): string {
  const { ink, secondary } = resultLine(map, km);
  return ink + secondary;
}

/** How far the pin (unit point) is from the card's place, in km. */
export function pinDistanceKm(map: Frame, geo: LatLon, pin: Point): number {
  return haversineKm(unproject(map, pin), geo);
}

// ---------- The view ----------

/** Zoom within 1…`maxZoom`, the centre within −1…1 on both axes (decision 7). */
export function clampGeo(viewport: Viewport, maxZoom: number): Viewport {
  const within = (n: number) => Math.min(Math.max(n, -1), 1);
  return {
    zoom: clampZoom(viewport.zoom, maxZoom),
    center: { x: within(viewport.center.x), y: within(viewport.center.y) },
  };
}

/** The card's first view: centred on `start`, zoom `1 / half_width` (the fitted view is 1×). */
export function startViewport(start: GeoStart, maxZoom: number): Viewport {
  return clampGeo({ zoom: 1 / start.half_width, center: { x: start.x, y: start.y } }, maxZoom);
}

/** The view at `zoom` that draws the unit point `unit` at `at` (frame px), clamped: a pan, a pinch, a wheel. */
export function geoPinned(frame: Size, unit: Point, at: Point, zoom: number, maxZoom: number): Viewport {
  const z = clampZoom(zoom, maxZoom);
  const k = pxPerUnit(frame, z);
  return clampGeo(
    { zoom: z, center: { x: unit.x - (at.x - frame.width / 2) / k, y: unit.y - (at.y - frame.height / 2) / k } },
    maxZoom,
  );
}

/** Zooms to `zoom` keeping the unit point under `anchor` (frame px) in place. */
export function geoZoomAt(viewport: Viewport, frame: Size, anchor: Point, zoom: number, maxZoom: number): Viewport {
  return geoPinned(frame, toUnit(viewport, frame, anchor), anchor, zoom, maxZoom);
}

/** Whether a tap at `p` (frame px) is on the pin: within `PLACE_HIT_RADIUS` of its centre. */
export function hitsPin(pin: Point, viewport: Viewport, frame: Size, p: Point): boolean {
  const at = toScreen(viewport, frame, pin);
  return Math.hypot(at.x - p.x, at.y - p.y) <= PLACE_HIT_RADIUS;
}

/** The reveal's margins (decision 9): 44 px to the left and right edges, 64 px to the top and bottom (the 48 px fade
 *  + 16). */
export const GEO_FRAME_MARGIN = { x: PLACE_FRAME_MARGIN, y: 64 };

/** The Study column's width (`--container-measure`): a wider map (desktop, full content width) frames the reveal as
 *  if it were this wide, so the extra width only shows more map (design notes revision 1). */
export const GEO_COLUMN_WIDTH = 640;

/** The revealed view (decision 9): centred on the box around the answer and a pick (the answer alone when right or no
 *  pin), at the zoom that keeps the box inside `GEO_FRAME_MARGIN` but never deeper than the start zoom; then clamped.
 *  The zoom the user reached while hidden doesn't count. The fit uses the column (`GEO_COLUMN_WIDTH`) centred in a
 *  wider frame. */
export function revealViewport(
  frame: Size,
  start: GeoStart,
  answer: Point,
  pick: Point | null,
  maxZoom: number,
): Viewport {
  const startZoom = 1 / start.half_width;
  if (!pick) return clampGeo({ zoom: startZoom, center: answer }, maxZoom);
  const column = { width: Math.min(frame.width, GEO_COLUMN_WIDTH), height: frame.height };
  const s = pxPerUnit(column, 1);
  const fit = (room: number, margin: number, span: number) => (span > 0 ? (room - 2 * margin) / (span * s) : Infinity);
  const fitZoom = clampZoom(
    Math.min(
      fit(column.width, GEO_FRAME_MARGIN.x, Math.abs(answer.x - pick.x)),
      fit(column.height, GEO_FRAME_MARGIN.y, Math.abs(answer.y - pick.y)),
    ),
    maxZoom,
  );
  const center = { x: (answer.x + pick.x) / 2, y: (answer.y + pick.y) / 2 };
  return clampGeo({ zoom: Math.min(fitZoom, startZoom), center }, maxZoom);
}

/** The card's place and, once revealed, its pin as a pick: the pin is "Right" (no pick drawn) or a pick. */
export function revealed(
  map: AreaMap,
  geo: Geo,
  pin: Point | null,
): { answer: Point; pick: Point | null; km: number | null } {
  const answer = project(map, geo);
  if (!pin) return { answer, pick: null, km: null };
  const km = pinDistanceKm(map, geo, pin);
  return { answer, pick: tier(map, km) === "right" ? null : pin, km };
}

// ---------- Drawing: the Paris tracks ----------

const points = (flat: number[]): Point[] => {
  const out: Point[] = [];
  for (let i = 0; i + 1 < flat.length; i += 2) out.push({ x: flat[i]!, y: flat[i + 1]! });
  return out;
};

const round = (n: number) => Math.round(n * 1e5) / 1e5;
const polyline = (ps: Point[]) => ps.map((p, i) => `${i === 0 ? "M" : "L"}${round(p.x)} ${round(p.y)}`).join("");

/** A track's casing width in px: its strokes plus the paper casing on each side. */
export function trackCasing(track: AreaTrack, zoom: number, maxZoom: number): number {
  return track.lines.length * placeSize(PLACE_STROKE, zoom, maxZoom) + 2 * placeSize(PLACE_CASING, zoom, maxZoom);
}

/** Every track's casing path and its lines' strokes (049 rule: a shared track's lines side by side), in unit
 *  coordinates for this zoom: the offsets are px, so they are recomputed when the zoom changes. */
export function geoStrokes(
  map: AreaMap,
  frame: Size,
  zoom: number,
): { casings: string[]; strokes: { line: TransitLine; d: string; shared: boolean }[] } {
  const unitsPerPx = 1 / pxPerUnit(frame, zoom);
  const width = placeSize(PLACE_STROKE, zoom, map.max_zoom);
  const casings: string[] = [];
  const strokes: { line: TransitLine; d: string; shared: boolean }[] = [];
  for (const track of map.tracks) {
    const ps = points(track.points);
    casings.push(polyline(ps));
    const count = track.lines.length;
    track.lines.forEach((label, k) => {
      const line = map.lines.find((l) => l.line === label) ?? { line: label, color: "#888888", text_color: "#FFFFFF" };
      strokes.push({
        line,
        d: polyline(offsetPolyline(ps, (k - (count - 1) / 2) * width * unitsPerPx)),
        shared: count > 1,
      });
    });
  }
  return { casings, strokes };
}

/** The tracks as frame px segments with half their casing width, for the answer's name to stay clear of them. */
export function geoTrackSegments(map: AreaMap, viewport: Viewport, frame: Size): TrackSegment[] {
  const segments: TrackSegment[] = [];
  for (const track of map.tracks) {
    const ps = points(track.points).map((p) => toScreen(viewport, frame, p));
    const halfWidth = trackCasing(track, viewport.zoom, map.max_zoom) / 2;
    for (let i = 0; i + 1 < ps.length; i++) segments.push({ a: ps[i]!, b: ps[i + 1]!, halfWidth });
  }
  return segments;
}
