// Label geometry shared by every map that places labels (the 049 square, the 051 / 052 zoomable maps, the 056
// location map), and the landmark rule (spec 066), the same on iOS. All in px at the layout view; a box "clears"
// another when they don't overlap.

import type { Point, Rect, Size } from "./transitMap";

/** Between a mark's edge and its label. */
export const PLACE_LABEL_GAP = 4;
/** The room a landmark's label keeps around a station dot. 1, not 2: 2 dropped the Louvre at 6× on a phone, and the
 * label's line box already leaves air above and below its glyphs. */
export const PLACE_DOT_CLEARANCE = 1;
/** The room a label keeps around marks and other labels. */
export const PLACE_LABEL_CLEARANCE = 4;
/** A landmark's marker (spec 066): a rounded square on its point, the same size at every zoom, on a paper halo. */
export const LANDMARK_MARKER = 16;
export const LANDMARK_MARKER_CORNER = 4.5;
export const LANDMARK_MARKER_HALO = 1.5;
/** A landmark's badge (its marker grown by the halo) keeps this far from every station dot's outer box (spec 066
 * decision 4: 3, the most that keeps the Louvre at ≈ 6.8×). */
export const LANDMARK_DOT_ROOM = 3;
/** The asked station's ring keeps this much more room from a landmark (round 2: a landmark 15 px above the ring read
 * as the answer's caption). */
export const LANDMARK_RING_ROOM = 16;
/** A landmark's label keeps this far off every track's casing. */
export const LANDMARK_TRACK_ROOM = 2;

export type LabelSide =
  "right" | "left" | "above" | "below" | "upper-right" | "upper-left" | "lower-right" | "lower-left";
/** A name's sides (051): beside, above and below, then the diagonals. */
export const labelSides: LabelSide[] = [
  "right",
  "left",
  "above",
  "below",
  "upper-right",
  "upper-left",
  "lower-right",
  "lower-left",
];
/** A landmark label's sides (spec 066): beside, below, above, then the diagonals, lower first. */
export const landmarkSides: LabelSide[] = [
  "right",
  "left",
  "below",
  "above",
  "lower-right",
  "upper-right",
  "lower-left",
  "upper-left",
];

/** A mark drawn on the map: its centre and its outer diameter (halo or ring included). */
export interface PlaceMark {
  c: Point;
  diameter: number;
}

/** One straight piece of an edge's track, in frame px, and half its casing's width. */
export interface TrackSegment {
  a: Point;
  b: Point;
  halfWidth: number;
}

export const intersects = (r: Rect, s: Rect) =>
  r.x < s.x + s.width && s.x < r.x + r.width && r.y < s.y + s.height && s.y < r.y + r.height;
export const grow = (r: Rect, by: number): Rect => ({
  x: r.x - by,
  y: r.y - by,
  width: r.width + 2 * by,
  height: r.height + 2 * by,
});
/** Inside `bounds` inset by `inset`. */
export const inside = (r: Rect, bounds: Rect, inset = 0) =>
  r.x >= bounds.x + inset &&
  r.y >= bounds.y + inset &&
  r.x + r.width <= bounds.x + bounds.width - inset &&
  r.y + r.height <= bounds.y + bounds.height - inset;
/** Clear of every box, with `PLACE_LABEL_CLEARANCE` between. */
export const clearOf = (r: Rect, boxes: Rect[]) =>
  boxes.every((box) => !intersects(grow(r, PLACE_LABEL_CLEARANCE), box));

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
export const TRACK_TIE = 0.001;

/** The total track length under a label's box, each segment clipped to the box grown by its half width. */
export function trackUnder(r: Rect, strokes: TrackSegment[]): number {
  let length = 0;
  for (const s of strokes) {
    const t = clip(s.a, s.b, grow(r, s.halfWidth));
    if (t) length += (t[1] - t[0]) * Math.hypot(s.b.x - s.a.x, s.b.y - s.a.y);
  }
  return length;
}

/** The box with the least track under it (`trackUnder`), the first unless another is lower by more than `TRACK_TIE`. */
export function leastTrack(rects: Rect[], strokes: TrackSegment[]): Rect | undefined {
  let least: Rect | undefined;
  let fewest = Infinity;
  for (const r of rects) {
    const under = trackUnder(r, strokes);
    if (under < fewest - TRACK_TIE) [least, fewest] = [r, under];
  }
  return least;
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

/** "Away from the target" includes the sides exactly 90° off it, as 049 (a level dot's above and below):
 *  `dot(side, away) >= -sin(AWAY_TOLERANCE)`, both unit vectors, as iOS. */
const AWAY_TOLERANCE = 0.01;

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

/** `order`'s sides, those within 90° of "away from the target" (target → dot) first, each half in `order`. */
export function sidesAway(dot: Point, target: Point, order: LabelSide[] = labelSides): LabelSide[] {
  const away = { x: dot.x - target.x, y: dot.y - target.y };
  const length = Math.hypot(away.x, away.y) || 1;
  const isAway = (side: LabelSide) =>
    (direction[side].x * away.x + direction[side].y * away.y) / length >= -Math.sin(AWAY_TOLERANCE);
  return [...order.filter(isAway), ...order.filter((side) => !isAway(side))];
}

// ---------- Landmarks (spec 066) ----------
//
// A landmark is a marker on its point with its name beside it, both clear of every dot, or nothing (decision 4). Given
// the layout's marks and offered names (`taken`, the asked ring already grown by `LANDMARK_RING_ROOM`), one landmark at
// a time, in server order:
// - its marker's box, always exactly on its point: its badge (the box grown by `LANDMARK_MARKER_HALO`) keeps
//   `LANDMARK_DOT_ROOM` from every dot's box, and the box, grown by `PLACE_LABEL_CLEARANCE`, clears `taken` and the
//   marker and label of every landmark kept before it. Tracks may pass under it: no line margin (decision 4);
// - its label goes beside it (`labelRect` with the marker's size), sides in `landmarkSides` order, those facing away
//   from the asked ring first. A side is valid when its box clears every dot's box grown by `PLACE_DOT_CLEARANCE`, and,
//   grown by `PLACE_LABEL_CLEARANCE`, `taken` and the marker and label of every landmark kept before it, and its gap
//   (`landmarkGap`: the strip between the box's and the label's facing edges) has no dot's box and no track, grown by
//   its half casing, in it (decision 6). The first valid side `LANDMARK_TRACK_ROOM` off every track's casing wins,
//   else the valid side with the least track under it (`leastTrack`);
// - a marker that fails, or no valid side: the landmark is not drawn at all, and blocks nothing after it.
// The 049 square also keeps every marker and label inside its `bounds`.

/** A landmark to place: its name, its point in px and its label's size. */
export interface LandmarkSpot {
  name: string;
  c: Point;
  size: Size;
}

/** What the landmarks make room for at one layout. */
export interface LandmarkRoom {
  /** The marks drawn (the asked ring grown by `LANDMARK_RING_ROOM`), the offered names and the roundels. */
  taken: Rect[];
  /** The asked station's ring centre: a label tries the sides facing away from it first. */
  ring: Point | null;
  /** Every station dot's box. */
  dots: Rect[];
  tracks: TrackSegment[];
  /** The 049 square's bounds (inset by its 24 px); null on a zoomable map, which has no frame test (spec 065). */
  bounds: Rect | null;
}

/** The strip between a marker's box and its label's facing edges (spec 066 decision 6). Right and left: between the
 *  near vertical edges, the box's height. Every other side: between the near horizontal edges, spanning both boxes. */
export function landmarkGap(marker: Rect, label: Rect, side: LabelSide): Rect {
  if (side === "right" || side === "left") {
    const x = side === "right" ? marker.x + marker.width : label.x + label.width;
    return { x, y: marker.y, width: PLACE_LABEL_GAP, height: marker.height };
  }
  const y = label.y > marker.y ? marker.y + marker.height : label.y + label.height;
  const x = Math.min(marker.x, label.x);
  const width = Math.max(marker.x + marker.width, label.x + label.width) - x;
  return { x, y, width, height: PLACE_LABEL_GAP };
}

/** The landmarks kept, in server order: each marker's box and its label's box. */
export function placeLandmarks<T extends LandmarkSpot>(
  spots: T[],
  room: LandmarkRoom,
): (T & { marker: Rect; label: Rect })[] {
  const fits = (r: Rect) => room.bounds === null || inside(r, room.bounds);
  const clearOfDots = (r: Rect, by: number) => !room.dots.some((d) => intersects(grow(r, by), d));
  const clearOfTracks = (r: Rect, by: number) =>
    room.tracks.every((s) => !segmentHitsRect(s.a, s.b, grow(r, s.halfWidth + by)));
  const kept: (T & { marker: Rect; label: Rect })[] = [];
  for (const spot of spots) {
    const marker = markRect({ c: spot.c, diameter: LANDMARK_MARKER });
    const taken = [...room.taken, ...kept.flatMap((k) => [k.marker, k.label])];
    const badgeClear = clearOfDots(marker, LANDMARK_MARKER_HALO + LANDMARK_DOT_ROOM);
    if (!fits(marker) || !badgeClear || !clearOf(marker, taken)) continue;
    const order = room.ring ? sidesAway(spot.c, room.ring, landmarkSides) : landmarkSides;
    const valid = order
      .map((side) => ({ side, label: labelRect(spot.c, LANDMARK_MARKER, spot.size, side) }))
      .filter(({ side, label }) => {
        const gap = landmarkGap(marker, label, side);
        return (
          fits(label) &&
          clearOfDots(label, PLACE_DOT_CLEARANCE) &&
          clearOf(label, taken) &&
          clearOfDots(gap, 0) &&
          clearOfTracks(gap, 0)
        );
      })
      .map(({ label }) => label);
    const label = valid.find((r) => clearOfTracks(r, LANDMARK_TRACK_ROOM)) ?? leastTrack(valid, room.tracks);
    if (label) kept.push({ ...spot, marker, label });
  }
  return kept;
}

/** The landmark glyph (spec 066, after SF Symbols' `building.columns.fill` at 9 pt bold): a pediment, four columns and
 *  a base, about 10 × 9 px, centred on 0, 0. Each map defines it once (`<path id>`) and every marker uses it. */
export const LANDMARK_GLYPH =
  "M-5-1.9L0-4.5L5-1.9ZM-3.8-1.1h1.3v3.6h-1.3ZM-1.7-1.1h1.3v3.6h-1.3ZM0.4-1.1h1.3v3.6h-1.3ZM2.5-1.1h1.3v3.6h-1.3ZM-5 3.2h10v1.3h-10Z";
