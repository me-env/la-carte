// The place map's pure model (spec 051 decisions 5–7, AC 22, design notes "Size curve"): fitted transform, zoom at an
// anchor, clamping, the hit test, the reveal framing and the result text, on 051a's Paris map. The tap table is the
// one iOS checks too (same frame, same points, same answers).
import { describe, expect, it } from "vitest";
import {
  clampViewport,
  distanceKm,
  hasMoved,
  mapCardLabels,
  mapCardRoundels,
  mapNames,
  mapSlot,
  MAP_NAME_TARGET_MARGIN,
  fittedViewport,
  framing,
  hitTest,
  panBy,
  PLACE_DOT,
  PLACE_MAX_ZOOM,
  PLACE_STROKE,
  placeSize,
  casingWidth,
  labelAt,
  landmarkAt,
  landmarkRects,
  layoutViewport,
  placeLabels,
  placeStrokes,
  resultText,
  revealNames,
  revealRoundels,
  roundelLabel,
  revealLabels,
  roundelScene,
  startViewport,
  baseFillZoom,
  PLACE_BASE_REACH,
  stationNamed,
  placeFades,
  pxPerUnit,
  toScreen,
  toUnit,
  trackSegments,
  visiblePlaces,
  wheelZoom,
  windowViewport,
  zoomAt,
  zoomText,
  type MapLabel,
  type Frame,
  type MapLandmark,
  type Viewport,
} from "../src/lib/placeMap";
import { zoomBucket } from "../src/lib/geoShape";
import {
  grow,
  LANDMARK_DOT_ROOM,
  LANDMARK_MARKER,
  LANDMARK_MARKER_HALO,
  landmarkGap,
  landmarkSides,
  PLACE_DOT_CLEARANCE,
  labelRect,
  markRect,
  placeLandmarks,
  segmentHitsRect,
  sidesAway,
  trackUnder,
  type LabelSide,
} from "../src/lib/mapLabels";
import { landmarkOpacity, roundelRect, type Point, type Rect } from "../src/lib/transitMap";
import type { Card, NetworkMap } from "../src/lib/types";
import parisNetworkMap from "./fixtures/place/paris-network-map.json";
import anversMapCard from "./fixtures/station-map/anvers-map.json";
import chateletMapCard from "./fixtures/station-map/chatelet-map.json";
import grandsBoulevardsMapCard from "./fixtures/station-map/grands-boulevards-map.json";
import laDefenseMapCard from "./fixtures/station-map/la-defense-map.json";
import republiqueMapCard from "./fixtures/station-map/republique-map.json";
import sentierMapCard from "./fixtures/station-map/sentier-map.json";
import { textBox } from "./textBox";

const map = parisNetworkMap as unknown as NetworkMap;
/** A phone's map frame (390 px window, 24 px margins). */
const frame = { width: 342, height: 480 };
const at = (name: string) => stationNamed(map, name)!;
const near = (a: { x: number; y: number }, b: { x: number; y: number }) => {
  expect(a.x).toBeCloseTo(b.x, 6);
  expect(a.y).toBeCloseTo(b.y, 6);
};
/** Every landmark's marker and label box where they are drawn at `v`. */
const landmarkBoxes = (places: MapLandmark[], v: Viewport, f: Frame) =>
  places.flatMap((p) => landmarkRects(landmarkAt(p, v, f)));
const nearRect = (a: Rect, b: Rect) => {
  near(a, b);
  expect(a.width).toBe(b.width);
  expect(a.height).toBe(b.height);
};
/** 16× anchored at Châtelet's dot in the fitted view: Châtelet stays where it was. */
const zoomed: Viewport = { zoom: 16, center: { x: -0.0403125, y: -0.1775625 } };

describe("the viewport (AC 22)", () => {
  it("fitted: a unit point is drawn at (midX + x·s, midY + y·s), s = min(width, height) / 2", () => {
    near(toScreen(fittedViewport, frame, { x: 0, y: 0 }), { x: 171, y: 240 });
    near(toScreen(fittedViewport, frame, at("Châtelet")), { x: 171 - 0.043 * 171, y: 240 - 0.1894 * 171 });
    near(toScreen(fittedViewport, frame, at("La Défense")), { x: 55.3356, y: 157.4241 });
    // Every station is inside the frame.
    for (const s of map.stations) {
      const p = toScreen(fittedViewport, frame, s);
      expect(p.x >= 0 && p.x <= frame.width && p.y >= 0 && p.y <= frame.height).toBe(true);
    }
    near(toUnit(fittedViewport, frame, toScreen(fittedViewport, frame, at("Châtelet"))), at("Châtelet"));
  });

  it("zooms at an anchor: the point under it stays put", () => {
    const anchor = toScreen(fittedViewport, frame, at("Châtelet"));
    const view = zoomAt(fittedViewport, frame, anchor, 16);
    expect(view.zoom).toBe(16);
    near(view.center, zoomed.center);
    near(toScreen(view, frame, at("Châtelet")), anchor);
  });

  it("clamps the zoom to 1…16 and pans like a scroll view: the map always covers the fitted view", () => {
    expect(PLACE_MAX_ZOOM).toBe(16);
    expect(zoomAt(fittedViewport, frame, { x: 0, y: 0 }, 0.5)).toEqual(fittedViewport);
    expect(zoomAt(fittedViewport, frame, { x: 171, y: 240 }, 40).zoom).toBe(16);
    // At 1× a drag doesn't move the map.
    expect(panBy(fittedViewport, frame, 30, -10)).toEqual(fittedViewport);
    expect(panBy(fittedViewport, frame, 1000, 0)).toEqual(fittedViewport);
    // At z the centre reaches half · (1 − 1/z) units: the fitted view's half-width is 1 unit, its half-height 240 / 171.
    expect(panBy({ zoom: 2, center: { x: 0, y: 0 } }, frame, 10000, 10000)).toEqual({
      zoom: 2,
      center: { x: -0.5, y: -(240 / 171) * 0.5 },
    });
    expect(clampViewport({ zoom: 16, center: { x: 3, y: -3 } }, frame)).toEqual({
      zoom: 16,
      center: { x: 15 / 16, y: -(240 / 171) * (15 / 16) },
    });
    // The map's edge then sits on the frame's edge: never dragged partly out of view.
    const corner = clampViewport({ zoom: 4, center: { x: -9, y: -9 } }, frame);
    near(toScreen(corner, frame, { x: -1, y: -240 / 171 }), { x: 0, y: 0 });
    // A pan moves the map with the pointer.
    const moved = panBy(zoomed, frame, 30, -10);
    near(toScreen(moved, frame, at("Châtelet")), { x: 163.647 + 30, y: 207.6126 - 10 });
    // At 16× you can still pan to La Défense, near the west edge: centred on it.
    const laDefense = toScreen(zoomed, frame, at("La Défense"));
    const there = panBy(zoomed, frame, frame.width / 2 - laDefense.x, frame.height / 2 - laDefense.y);
    near(there.center, at("La Défense"));
    near(toScreen(there, frame, at("La Défense")), { x: 171, y: 240 });
  });

  it("wheel: down zooms out, up zooms in, a trackpad pinch more finely; clamped", () => {
    expect(wheelZoom(2, -100, 0, false)).toBeCloseTo(2 * Math.exp(0.3), 6);
    expect(wheelZoom(2, 100, 0, false)).toBeCloseTo(2 * Math.exp(-0.3), 6);
    expect(wheelZoom(2, -10, 0, true)).toBeCloseTo(2 * Math.exp(0.1), 6);
    expect(wheelZoom(2, -3, 1, false)).toBeCloseTo(2 * Math.exp(0.144), 6);
    expect(wheelZoom(1, 100, 0, false)).toBe(1);
    expect(wheelZoom(16, -100, 0, false)).toBe(16);
  });

  it("the value reads 'Zoom 100%'", () => {
    expect([1, 2.345, 16].map(zoomText)).toEqual(["Zoom 100%", "Zoom 235%", "Zoom 1600%"]);
  });
});

describe("the hit test: nearest dot within 22 px (AC 22 tap table, frame 342 × 480)", () => {
  const cases: [string, Viewport, { x: number; y: number }, string | null][] = [
    ["1×, on La Défense", fittedViewport, { x: 55.34, y: 157.42 }, "La Défense"],
    ["1×, 21 px right of La Défense", fittedViewport, { x: 76.34, y: 157.42 }, "Esplanade de La Défense"],
    ["1×, 15 px right of Pont de Sèvres", fittedViewport, { x: 64.44, y: 250.81 }, "Marcel Sembat"],
    ["1×, 25 px below Pont de Sèvres", fittedViewport, { x: 49.44, y: 275.81 }, null],
    ["1×, on Châtelet", fittedViewport, { x: 163.65, y: 207.61 }, "Châtelet"],
    ["1×, 6 px right of Châtelet", fittedViewport, { x: 169.65, y: 207.61 }, "Hôtel de Ville"],
    ["1×, the top-left corner", fittedViewport, { x: 10, y: 10 }, null],
    ["16× at Châtelet, 20 px right of it", zoomed, { x: 183.65, y: 207.61 }, "Châtelet"],
    ["16× at Châtelet, 15 px up-left of it", zoomed, { x: 148.65, y: 192.61 }, "Châtelet"],
    ["16× at Châtelet, 10 px right of Les Halles", zoomed, { x: 153.67, y: 114.59 }, "Les Halles"],
    ["16× at Châtelet, halfway to Les Halles", zoomed, { x: 158.66, y: 161.1 }, null],
  ];
  for (const [title, view, point, expected] of cases) {
    it(`${title} → ${expected ?? "nothing"}`, () => {
      const index = hitTest(map.stations, view, frame, point);
      expect(index === null ? null : map.stations[index]!.name).toBe(expected);
    });
  }
});

describe("the reveal (AC 17, 18, 22)", () => {
  it("frames the answer alone (right pick or none) at the current zoom", () => {
    const chatelet = { x: -0.043, y: -0.1894 };
    expect(framing(zoomed, frame, chatelet, null)).toEqual({ zoom: 16, center: chatelet });
    // At 1× the framing is clamped like a pan: the fitted view stays put.
    expect(framing(fittedViewport, frame, chatelet, null)).toEqual(fittedViewport);
  });

  it("frames answer and pick on their midpoint at the zoom that fits both 44 px inside, whatever the current zoom", () => {
    const inside = (view: Viewport, names: string[]) => {
      for (const name of names) {
        const p = toScreen(view, frame, at(name));
        expect(p.x).toBeGreaterThanOrEqual(44 - 1e-9);
        expect(p.x).toBeLessThanOrEqual(frame.width - 44 + 1e-9);
        expect(p.y).toBeGreaterThanOrEqual(44 - 1e-9);
        expect(p.y).toBeLessThanOrEqual(frame.height - 44 + 1e-9);
      }
    };
    // A near miss (6 px apart at 1×) zooms in from the fitted view: the fit, (480 − 88) / (|Δy| · 171) ≈ 67×, is
    // clamped to 16×, where the pick sits ≈ 95 px from the answer, clear of its 26 px target.
    const close = framing(fittedViewport, frame, at("Châtelet"), at("Les Halles"));
    expect(close.zoom).toBe(PLACE_MAX_ZOOM);
    const [answer, pick] = [toScreen(close, frame, at("Châtelet")), toScreen(close, frame, at("Les Halles"))];
    expect(Math.hypot(answer.x - pick.x, answer.y - pick.y)).toBeCloseTo(Math.hypot(0.0073, 0.034) * 171 * 16, 6);
    near(close.center, { x: -0.04665, y: -0.2064 });
    inside(close, ["Châtelet", "Les Halles"]);
    // The same from 16×: the framing doesn't depend on the current zoom.
    expect(framing(zoomed, frame, at("Châtelet"), at("Les Halles"))).toEqual(close);
    // Far apart: (342 − 88) / (|Δx| · 171), the width is the tighter side; zooms out from 16×.
    const far = framing(zoomed, frame, at("La Défense"), at("Château de Vincennes"));
    expect(far.zoom).toBeCloseTo(254 / ((0.4946 + 0.6764) * 171), 6);
    inside(far, ["La Défense", "Château de Vincennes"]);
    expect(framing(fittedViewport, frame, at("La Défense"), at("Château de Vincennes"))).toEqual(far);
  });

  it("says Right, the pick and its distance (1 decimal, km_per_unit), or nothing", () => {
    expect(resultText(map, "Châtelet", "Châtelet")).toBe("Right");
    expect(resultText(map, "Châtelet", "Les Halles")).toBe("You picked Les Halles · 0.4 km away");
    expect(resultText(map, "Châtelet", "La Défense")).toBe("You picked La Défense · 8.9 km away");
    expect(resultText(map, "Châtelet", null)).toBe("");
    expect(distanceKm(map, at("Châtelet"), at("Les Halles"))).toBeCloseTo(
      Math.hypot(0.0073, 0.034) * map.km_per_unit,
      9,
    );
  });

  it("puts the answer's name right of its target, the pick's away from it, inside the frame", () => {
    const size = { width: 60, height: 14 };
    const answer = { c: { x: 100, y: 200 }, diameter: 26, size };
    const pick = { c: { x: 140, y: 160 }, diameter: 22, size };
    const labels = revealLabels(frame, answer, pick);
    expect(labels.answer).toEqual({ x: 117, y: 193, ...size });
    // The answer's name is on the right: the pick's goes left (15 px from its centre), clear of it and of the target.
    expect(labels.pick).toEqual({ x: 65, y: 153, ...size });
    // A pick level with the answer, 40 px right: the answer's name would cover its mark, so it goes left; the pick's
    // then goes right, away from it.
    expect(revealLabels(frame, answer, { ...pick, c: { x: 140, y: 195 } })).toEqual({
      answer: { x: 23, y: 193, ...size },
      pick: { x: 155, y: 188, ...size },
    });
    // Near the right edge the answer's name goes left.
    expect(revealLabels(frame, { ...answer, c: { x: 330, y: 200 } }, null).answer.x).toBe(330 - 17 - 60);
    // The answer's name keeps 4 px from the pick's mark: a pick just right of it sends the name left.
    expect(revealLabels(frame, answer, { ...pick, c: { x: 150, y: 200 } }).answer.x).toBe(100 - 17 - 60);
  });

  it("a name takes the first side clear of line strokes and landmarks, else the first clear of the marks", () => {
    const size = { width: 60, height: 14 };
    const answer = { c: { x: 100, y: 200 }, diameter: 26, size };
    // A horizontal track through the answer (2 px half width): right and left are on it, above is clear.
    const track = [{ a: { x: 0, y: 200 }, b: { x: 342, y: 200 }, halfWidth: 2 }];
    expect(revealLabels(frame, answer, null, track).answer).toEqual({ x: 70, y: 169, ...size });
    // The track 4 px below the label's box (half width 2 + nothing between): still clear on the right.
    const below = [{ a: { x: 0, y: 211 }, b: { x: 342, y: 211 }, halfWidth: 2 }];
    expect(revealLabels(frame, answer, null, below).answer.x).toBe(117);
    // A landmark 3 px right of the right-side box: too close (4 px), so left.
    const landmark = { x: 180, y: 190, width: 50, height: 12 };
    expect(revealLabels(frame, answer, null, [], [landmark]).answer.x).toBe(100 - 17 - 60);
    // A cross through the answer: right, left, above and below are on it, the upper-right diagonal is clear.
    const cross = [...track, { a: { x: 100, y: 0 }, b: { x: 100, y: 480 }, halfWidth: 2 }];
    expect(revealLabels(frame, answer, null, cross).answer).toEqual({ x: 117, y: 169, ...size });
  });

  it("a diagonal box is PLACE_LABEL_GAP beyond the mark's outer edge on both axes", () => {
    const size = { width: 60, height: 14 };
    const c = { x: 100, y: 200 };
    // Outer edge 13 px from the centre, so 17 px with the gap.
    expect(labelRect(c, 26, size, "upper-right")).toEqual({ x: 117, y: 169, ...size });
    expect(labelRect(c, 26, size, "upper-left")).toEqual({ x: 23, y: 169, ...size });
    expect(labelRect(c, 26, size, "lower-right")).toEqual({ x: 117, y: 217, ...size });
    expect(labelRect(c, 26, size, "lower-left")).toEqual({ x: 23, y: 217, ...size });
  });

  it("the diagonals come after the four sides, and the pick's name starts opposite the answer's (diagonals too)", () => {
    const size = { width: 60, height: 14 };
    const answer = { c: { x: 100, y: 200 }, diameter: 26, size };
    // Tracks at y 200 (right, left) and y 176 (above, upper-right, upper-left), and a short one at x 125 below the
    // answer (below, lower-right): only lower-left is clear.
    const strokes = [
      { a: { x: 0, y: 200 }, b: { x: 342, y: 200 }, halfWidth: 2 },
      { a: { x: 0, y: 176 }, b: { x: 342, y: 176 }, halfWidth: 2 },
      { a: { x: 125, y: 210 }, b: { x: 125, y: 240 }, halfWidth: 2 },
    ];
    const pick = { c: { x: 250, y: 400 }, diameter: 22, size };
    expect(revealLabels(frame, answer, pick, strokes)).toEqual({
      answer: labelRect(answer.c, 26, size, "lower-left"),
      pick: labelRect(pick.c, 22, size, "upper-right"),
    });
  });

  it("no side clears the tracks: the least track length under the box, the first on ties", () => {
    const size = { width: 60, height: 14 };
    const answer = { c: { x: 171, y: 240 }, diameter: 26, size };
    // Three full-width tracks through the side boxes' rows: every side has 64 px under it (60 + 2 × 2).
    const rows = [216, 240, 264].map((y) => ({ a: { x: 0, y }, b: { x: 342, y }, halfWidth: 2 }));
    expect(trackUnder(labelRect(answer.c, 26, size, "right"), rows)).toBe(64);
    expect(revealLabels(frame, answer, null, rows).answer).toEqual(labelRect(answer.c, 26, size, "right"));
    // A short track across the right box adds 18 px there (20 px long, clipped to the box grown by 2): left wins.
    const more = [...rows, { a: { x: 220, y: 230 }, b: { x: 220, y: 250 }, halfWidth: 2 }];
    expect(trackUnder(labelRect(answer.c, 26, size, "right"), more)).toBe(82);
    expect(revealLabels(frame, answer, null, more).answer).toEqual(labelRect(answer.c, 26, size, "left"));
    // A tie is "lower by at most 0.001": 0.0005 px more on the right keeps the right, 0.002 px more gives the left.
    const extra = (length: number) => [
      ...rows,
      { a: { x: 220, y: 235 }, b: { x: 220, y: 235 + length }, halfWidth: 2 },
    ];
    expect(revealLabels(frame, answer, null, extra(0.0005)).answer).toEqual(labelRect(answer.c, 26, size, "right"));
    expect(revealLabels(frame, answer, null, extra(0.002)).answer).toEqual(labelRect(answer.c, 26, size, "left"));
  });

  it("clips a segment against a box (touching counts)", () => {
    const box = { x: 10, y: 10, width: 20, height: 10 };
    expect(segmentHitsRect({ x: 0, y: 15 }, { x: 40, y: 15 }, box)).toBe(true);
    expect(segmentHitsRect({ x: 0, y: 0 }, { x: 40, y: 0 }, box)).toBe(false);
    expect(segmentHitsRect({ x: 0, y: 0 }, { x: 9, y: 9 }, box)).toBe(false);
    expect(segmentHitsRect({ x: 0, y: 0 }, { x: 10, y: 10 }, box)).toBe(true);
    expect(segmentHitsRect({ x: 15, y: 12 }, { x: 16, y: 13 }, box)).toBe(true);
    expect(segmentHitsRect({ x: 0, y: 40 }, { x: 40, y: 0 }, box)).toBe(true);
  });
});

describe("drawing", () => {
  it("sizes follow the zoom: 1× → min, 4× → halfway, 16× → max", () => {
    expect([1, 4, 16].map((zoom) => placeSize(PLACE_DOT, zoom))).toEqual([3, 7.5, 12]);
    expect([1, 4, 16].map((zoom) => placeSize(PLACE_STROKE, zoom))).toEqual([2, 3.5, 5]);
  });

  it("every line along its tracks; a shared edge's lines one stroke apart in px at any zoom", () => {
    const { casings, strokes } = placeStrokes(map, frame, 1);
    expect(casings.length).toBe(map.edges.length);
    expect(strokes.length).toBe(map.edges.reduce((n, edge) => n + edge.lines.length, 0));
    expect(new Set(strokes.map((stroke) => stroke.line.color))).toEqual(new Set(map.lines.map((line) => line.color)));
    const shared = map.edges.findIndex((edge) => edge.lines.length === 2 && edge.points.length === 0);
    const first = (d: string) => d.slice(1).split("L")[0]!.split(" ").map(Number) as [number, number];
    for (const zoom of [1, 16]) {
      const all = placeStrokes(map, frame, zoom).strokes;
      const before = map.edges.slice(0, shared).reduce((n, edge) => n + edge.lines.length, 0);
      const [a, b] = [first(all[before]!.d), first(all[before + 1]!.d)];
      const px = Math.hypot(a[0] - b[0], a[1] - b[1]) * 171 * zoom;
      expect(px).toBeCloseTo(placeSize(PLACE_STROKE, zoom), 1);
    }
  });

  /** A map of `stations` and `places` given in frame px at `view`, no edges. */
  const view = { zoom: 3, center: { x: 0, y: 0 } };
  const tiny = (places: Record<string, { x: number; y: number }>, stations: { x: number; y: number }[] = []) => ({
    ...map,
    stations: stations.map((p, i) => ({ name: `S${i}`, ...toUnit(view, frame, p) })),
    edges: [],
    base: { ...map.base, places: Object.entries(places).map(([name, p]) => ({ name, ...toUnit(view, frame, p) })) },
  });
  const measure = () => ({ width: 80, height: 12 });
  const names = (places: { name: string }[]) => places.map((place) => place.name);

  it("landmarks from 3×, minus the card's hidden ones", () => {
    const m = tiny({ A: { x: 100, y: 100 }, B: { x: 100, y: 200 } });
    expect(visiblePlaces(m, [], { ...view, zoom: 2.9 }, frame, measure)).toEqual([]);
    expect(names(visiblePlaces(m, [], view, frame, measure))).toEqual(["A", "B"]);
    expect(names(visiblePlaces(m, ["A"], view, frame, measure))).toEqual(["B"]);
  });

  it("a landmark over the frame's edge is kept: cut by the frame, not dropped (spec 065 decision 2, AC 3)", () => {
    const m = tiny({
      Left: { x: 10, y: 100 },
      Top: { x: 200, y: 2 },
      Right: { x: 340, y: 300 },
      Out: { x: 200, y: 520 },
    });
    expect(names(visiblePlaces(m, [], view, frame, measure))).toEqual(["Left", "Top", "Right", "Out"]);
  });

  /** The side a landmark's label took at `view`. */
  const sideOf = (place: { name: string; anchor: Point; label: Rect }, v: Viewport = view, f = frame) => {
    const label = place.label;
    const c = toScreen(v, f, place.anchor);
    const size = { width: label.width, height: label.height };
    return landmarkSides.find((side) => {
      const r = labelRect(c, LANDMARK_MARKER, size, side);
      return Math.abs(r.x - label.x) < 1e-6 && Math.abs(r.y - label.y) < 1e-6;
    });
  };
  const size = measure();
  /** A station dot in each of the eight label boxes of a landmark at 100, 100 (an 80 × 12 label). */
  const boxes = [
    { x: 152, y: 100 },
    { x: 48, y: 100 },
    { x: 100, y: 118 },
    { x: 100, y: 82 },
    { x: 152, y: 118 },
    { x: 152, y: 82 },
    { x: 48, y: 118 },
    { x: 48, y: 82 },
  ];

  it("a marker is 16 px on its point; its label beside it, 4 px from the marker's edge (spec 066 Design 1, 2)", () => {
    const [a] = visiblePlaces(tiny({ A: { x: 100, y: 100 } }), [], view, frame, measure);
    nearRect(a!.marker, { x: 92, y: 92, width: 16, height: 16 });
    nearRect(a!.label, { x: 112, y: 94, ...size });
  });

  it("markers clear marks, offered names and earlier landmarks by 4 px (spec 066 decision 1.2)", () => {
    // A 22 px mark: its edge 4 px from the marker's box (x 92…108) is too close, 4.01 is clear.
    const mark = (x: number) => [{ c: { x, y: 100 }, diameter: 22 }];
    const a = tiny({ A: { x: 100, y: 100 } });
    expect(visiblePlaces(a, [], view, frame, measure, mark(108 + 11 + 3.99))).toEqual([]);
    expect(names(visiblePlaces(a, [], view, frame, measure, mark(108 + 11 + 4.01)))).toEqual(["A"]);
    // Two markers: the later is dropped within 4 px (server order wins).
    expect(
      names(visiblePlaces(tiny({ A: { x: 100, y: 100 }, B: { x: 100, y: 119.99 } }), [], view, frame, measure)),
    ).toEqual(["A"]);
    expect(
      names(visiblePlaces(tiny({ A: { x: 100, y: 100 }, B: { x: 100, y: 120.01 } }), [], view, frame, measure)),
    ).toEqual(["A", "B"]);
  });

  it("a badge 2.5 px from a dot draws nothing; 3.5 px, both, the marker on its point (spec 066 decision 4, AC 3)", () => {
    // At 3× a dot is placeSize(PLACE_DOT, 3) px across; the badge (the 16 px box and its 1.5 px halo) ends at x 109.5,
    // its label's left side is clear.
    expect(LANDMARK_MARKER_HALO + LANDMARK_DOT_ROOM).toBe(4.5);
    const r = placeSize(PLACE_DOT, 3) / 2;
    const at = (x: number) => visiblePlaces(tiny({ A: { x: 100, y: 100 } }, [{ x, y: 100 }]), [], view, frame, measure);
    expect(at(100)).toEqual([]);
    expect(at(109.5 + 2.5 + r)).toEqual([]);
    const [a] = at(109.5 + 3.5 + r);
    nearRect(a!.marker, { x: 92, y: 92, width: 16, height: 16 });
    expect(sideOf(a!)).toBe("left");
  });

  it("a track under a marker, outside the right side's gap, drops nothing (spec 066 decision 4, AC 3)", () => {
    // A vertical track through the marker's centre crosses the gaps above, below and on the diagonals, not the right's.
    const m = tiny({ A: { x: 100, y: 100 } }, [
      { x: 100, y: -200 },
      { x: 100, y: 400 },
    ]);
    const [a] = visiblePlaces({ ...m, edges: [{ a: 0, b: 1, lines: ["1"], points: [] }] }, [], view, frame, measure);
    nearRect(a!.marker, { x: 92, y: 92, width: 16, height: 16 });
    expect(sideOf(a!)).toBe("right");
  });

  it("the asked ring keeps 16 px more room from a marker (spec 066 decision 1.2, AC 5)", () => {
    // The ring (26 px, box 187…213) grown by 16, then the marker's 4: its centre 8 + 4 + 16 + 13 = 41 px from the ring's.
    const a = (x: number) => tiny({ A: { x, y: 200 } });
    const ring = { x: 200, y: 200 };
    expect(visiblePlaces(a(240.99), [], view, frame, measure, [], ring)).toEqual([]);
    expect(names(visiblePlaces(a(241.01), [], view, frame, measure, [], ring))).toEqual(["A"]);
  });

  it("a mark may be a box; a marker dropped for a mark never blocks a later one (052: names, then landmarks)", () => {
    // A name's box over A: A is dropped, so B, within 4 px of A but clear of the box, stays.
    const m = tiny({ A: { x: 100, y: 100 }, B: { x: 100, y: 115 } });
    const nameBox = { x: 60, y: 90, width: 80, height: 10 };
    expect(names(visiblePlaces(m, [], view, frame, measure, [nameBox]))).toEqual(["B"]);
  });

  it("a label clears every dot by PLACE_DOT_CLEARANCE: a dot in its right box sends it left (spec 066 AC 5)", () => {
    // At 3× a dot is placeSize(PLACE_DOT, 3) px across; the right box (x 112…192) ends at y 106, the marker at x 108.
    const r = placeSize(PLACE_DOT, 3) / 2 + PLACE_DOT_CLEARANCE;
    const at = (y: number) =>
      visiblePlaces(tiny({ A: { x: 100, y: 100 } }, [{ x: 150, y }]), [], view, frame, measure)[0]!;
    expect(sideOf(at(106 + r + 0.01))).toBe("right");
    expect(sideOf(at(106 + r - 0.01))).toBe("left");
  });

  it("landmarks are placed whole in server order: the first's right covers the second's marker, the second goes (AC 6)", () => {
    // B's marker (x 134…150) lies in A's right box (x 112…192).
    const [a, ...rest] = visiblePlaces(
      tiny({ A: { x: 100, y: 100 }, B: { x: 142, y: 100 } }),
      [],
      view,
      frame,
      measure,
    );
    expect(a!.name).toBe("A");
    expect(sideOf(a!)).toBe("right");
    expect(rest).toEqual([]);
  });

  it("a first landmark with no valid side is dropped and blocks nothing: the second is placed as if it weren't there (AC 6)", () => {
    // A dot in each of A's eight label boxes; B's marker (x 111…127) lies within 4 px of A's (x 92…108).
    const m = tiny({ A: { x: 100, y: 100 }, B: { x: 119, y: 119 } }, boxes);
    const alone = visiblePlaces(tiny({ B: { x: 119, y: 119 } }, boxes), [], view, frame, measure);
    expect(names(alone)).toEqual(["B"]);
    expect(visiblePlaces(m, [], view, frame, measure)).toEqual(alone);
  });

  it("a valid side clear of tracks wins over an earlier valid side a track crosses (AC 7)", () => {
    // A vertical track at x 150 through A's right box, beyond its gap (x 108…112); the left is clear.
    const m = tiny({ A: { x: 100, y: 100 } }, [
      { x: 150, y: -200 },
      { x: 150, y: 400 },
    ]);
    const crossed = { ...m, edges: [{ a: 0, b: 1, lines: ["1"], points: [] }] };
    expect(sideOf(visiblePlaces(crossed, [], view, frame, measure)[0]!)).toBe("left");
    // 2 px off a track's casing: the track at x 192 + half casing + 2 still crosses the right, a bit farther doesn't.
    const half = casingWidth(crossed.edges[0]!, 3) / 2;
    const at = (x: number) => {
      const stations = [
        { x, y: -200 },
        { x, y: 400 },
      ].map((p, i) => ({ name: `S${i}`, ...toUnit(view, frame, p) }));
      return sideOf(visiblePlaces({ ...crossed, stations }, [], view, frame, measure)[0]!);
    };
    expect(at(192 + half + 1.99)).toBe("left");
    expect(at(192 + half + 2.01)).toBe("right");
  });

  it("with no valid side, neither the marker nor the label is drawn (AC 8)", () => {
    // A dot in each of the eight boxes: no side is valid, so no landmark.
    expect(visiblePlaces(tiny({ A: { x: 100, y: 100 } }, boxes), [], view, frame, measure)).toEqual([]);
  });

  it("the sides facing away from the asked ring first, each half in the landmark order (spec 066 decision 1.3)", () => {
    const ring = { x: 100, y: 100 };
    expect(sidesAway({ x: 100, y: 50 }, ring, landmarkSides)).toEqual([
      "right",
      "left",
      "above",
      "upper-right",
      "upper-left",
      "below",
      "lower-right",
      "lower-left",
    ]);
    // East of the ring, a dot in its right box: below and above come within the ring's room, so lower-right (facing
    // away), not left (facing the ring, first without one).
    const a = tiny({ A: { x: 160, y: 100 } }, [{ x: 230, y: 100 }]);
    expect(sideOf(visiblePlaces(a, [], view, frame, measure, [], ring)[0]!)).toBe("lower-right");
    expect(sideOf(visiblePlaces(a, [], view, frame, measure)[0]!)).toBe("left");
  });

  it("revealed: names avoid the landmarks they can; a name over a landmark's label or marker drops both (AC 8)", () => {
    // Bucket 4 is laid out at 4 · 2^-1/4 ×: the map given in px there.
    const lay = layoutViewport(4);
    const tinyAt = (places: Record<string, Point>) => ({
      ...map,
      stations: [],
      edges: [],
      base: { ...map.base, places: Object.entries(places).map(([name, p]) => ({ name, ...toUnit(lay, frame, p) })) },
    });
    const nameSize = { width: 60, height: 14 };
    const c = { x: 200, y: 200 };
    const answer = { at: toUnit(lay, frame, c), name: "A", diameter: 26, size: nameSize };
    const drawn = (label: MapLabel) => labelAt(label, lay, frame);
    // A marker where the answer's right-side name would go: the name goes left, the landmark stays.
    const right = tinyAt({ R: { x: 260, y: 200 } });
    const a = revealNames(right, [], 4, frame, measure, answer, null);
    expect(drawn(a.answer).x).toBeCloseTo(200 - 17 - 60, 9);
    expect(names(placeLabels(right, [], 4, frame, measure, answer.at, [], [a.answer]))).toEqual(["R"]);
    // A name (fixed to a point) over R's label (right, x 272…352): the marker goes with it.
    const name = (box: Rect) => ({
      name: "N",
      anchor: toUnit(lay, frame, c),
      box: { ...box, x: box.x - c.x, y: box.y - c.y },
    });
    expect(
      placeLabels(right, [], 4, frame, measure, null, [], [name({ x: 300, y: 195, width: 40, height: 10 })]),
    ).toEqual([]);
    // Over R's marker (x 252…268): both go.
    expect(
      placeLabels(right, [], 4, frame, measure, null, [], [name({ x: 240, y: 195, width: 10, height: 10 })]),
    ).toEqual([]);
    // Hidden: no names, the landmark drawn.
    expect(names(placeLabels(right, [], 4, frame, measure))).toEqual(["R"]);
  });

  it("on the Paris fixture, 390 × 340, no marks: every badge 3 px off every dot, every label clear of them; no Catacombs (AC 3, AC 5)", () => {
    const card = { width: 390, height: 340, fades: placeFades };
    const lay = layoutViewport(zoomBucket(3.8));
    expect(lay.zoom).toBeCloseTo(3.36, 2);
    const measurePlace = (name: string) => textBox(name, "place");
    const overlaps = (p: Rect, q: Rect) =>
      p.x < q.x + q.width && q.x < p.x + p.width && p.y < q.y + q.height && q.y < p.y + p.height;
    for (const zoom of [lay.zoom, 4.76, 6, 6.73, 9.5]) {
      const v = { ...lay, zoom };
      const kept = visiblePlaces(map, [], v, card, measurePlace);
      const dot = placeSize(PLACE_DOT, zoom);
      for (const { marker, label } of kept) {
        for (const s of map.stations) {
          const c = toScreen(v, card, s);
          const badge = markRect({ c, diameter: dot + 2 * (LANDMARK_MARKER_HALO + LANDMARK_DOT_ROOM) });
          const box = markRect({ c, diameter: dot + 2 * PLACE_DOT_CLEARANCE });
          expect(overlaps(marker, badge) || overlaps(label, box), `${zoom}× ${s.name}`).toBe(false);
        }
      }
      // Denfert-Rochereau's dot is on the Catacombs' point.
      expect(names(kept)).not.toContain("Catacombs");
    }
  });

  // Châtelet answered, Les Halles picked: the reveal frames both at 16×. "Châtelet" and "Les Halles" in the label font
  // (13 px), measured on the 2× renders: ink 46 and 57 px wide, so getBBox boxes of about 48 × 16 and 59 × 16.
  const chatelet = { width: 48, height: 16 };
  const lesHalles = { width: 59, height: 16 };
  /** The two names on the real tracks in `frame`. */
  const reveal = (frame: { width: number; height: number }) => {
    const viewport = framing(fittedViewport, frame, at("Châtelet"), at("Les Halles"));
    expect(viewport.zoom).toBe(16);
    const strokes = trackSegments(map, viewport, frame);
    const answer = { c: toScreen(viewport, frame, at("Châtelet")), diameter: 26, size: chatelet };
    const pick = { c: toScreen(viewport, frame, at("Les Halles")), diameter: 22, size: lesHalles };
    const labels = revealLabels(frame, answer, pick, strokes);
    const side = (c: { x: number; y: number }, diameter: number, size: typeof chatelet) =>
      (["right", "left", "above", "below"] as const).map((s) => trackUnder(labelRect(c, diameter, size, s), strokes));
    return { labels, strokes, answer, pick, side };
  };

  // The phone frames: 342 × 480 (spec 051's phone frame) and 340 × 493.9 (the SVG's box in a 390 × 844 window).
  for (const frame of [
    { width: 342, height: 480 },
    { width: 340, height: 493.9 },
  ])
    it(`on the real tracks in ${frame.width} × ${frame.height}: Châtelet's name upper-right, clear of every track`, () => {
      const { labels, strokes, answer, pick, side } = reveal(frame);
      // A five-line hub: right, left, above and below all cross a track.
      for (const under of side(answer.c, 26, chatelet)) expect(under).toBeGreaterThan(0);
      expect(labels.answer).toEqual(labelRect(answer.c, 26, chatelet, "upper-right"));
      expect(trackUnder(labels.answer, strokes)).toBe(0);
      // Les Halles: lower-left (opposite) and left cross a track, right is clear.
      expect(labels.pick).toEqual(labelRect(pick.c, 22, lesHalles, "right"));
      expect(trackUnder(labels.pick!, strokes)).toBe(0);
    });

  it("on the real tracks in 590 × 272.2 (a 1280 × 800 window): no side clears, upper-right has the least track", () => {
    // Desktop's map is shorter, so 16× is fewer px per unit and the tracks sit closer: line 11 grazes the upper-right
    // box (6 px of track under it, grown by its half casing), still the least of the eight.
    const frame = { width: 590, height: 272.2 };
    const { labels, strokes, answer, pick } = reveal(frame);
    const sides = [
      "right",
      "left",
      "above",
      "below",
      "upper-right",
      "upper-left",
      "lower-right",
      "lower-left",
    ] as const;
    const under = sides.map((s) => trackUnder(labelRect(answer.c, 26, chatelet, s), strokes));
    for (const u of under) expect(u).toBeGreaterThan(0);
    expect(labels.answer).toEqual(labelRect(answer.c, 26, chatelet, "upper-right"));
    expect(trackUnder(labels.answer, strokes)).toBe(Math.min(...under));
    expect(labels.pick).toEqual(labelRect(pick.c, 22, lesHalles, "right"));
    expect(trackUnder(labels.pick!, strokes)).toBe(0);
  });
});

// Spec 052: a station map card on the network's map. The shared fixture (AC 11): 051a's Paris map and 052a's Châtelet
// and La Défense map cards, in 340² and 300² frames; names measured by `textBox` (13 px footnote, 5.46 px a
// character, 16 px high), so iOS can check the same table with the same sizes.
describe("a station map card on the network's map (spec 052)", () => {
  const cardOf = (json: unknown) => (json as Card).transit!.map!;
  const chateletCard = cardOf(chateletMapCard);
  const laDefenseCard = cardOf(laDefenseMapCard);
  const grandsBoulevardsCard = cardOf(grandsBoulevardsMapCard);
  const republiqueCard = cardOf(republiqueMapCard);
  const sentierCard = cardOf(sentierMapCard);
  const offered = (card: typeof chateletCard) => card.stations.slice(1).flatMap((s) => (s.name ? [s.name] : []));
  const square = (side: number) => ({ width: side, height: side });
  /** Spec 061's map frames: web at 390, and the study column at 1280 × 800 and 1280 × 900. */
  const bleedFrames = [
    { width: 390, height: 340 },
    { width: 640, height: 259 },
    { width: 640, height: 299 },
  ];
  const measure = (name: string) => textBox(name, "station");
  const measureLabel = (kind: "station" | "place", name: string) => textBox(name, kind);
  /** The card's roundels at its start framing (N11): the served ones, the others. */
  const roundelsOf = (card: typeof chateletCard, frame: { width: number; height: number }) => {
    const target = at(card.stations[0]!.name!);
    const v = start(card, frame);
    return mapCardRoundels(map, card.lines, card.zoom!.hidden_places, v, frame, measureLabel, target, offered(card));
  };
  const start = (card: typeof chateletCard, frame: { width: number; height: number }) =>
    windowViewport(at(card.stations[0]!.name!), card.zoom!.half_width, frame);

  it("starts on the 049 window: z0 = (s − 20) / (half_width · s), centred on the station (decision 4, AC 5)", () => {
    const v340 = start(chateletCard, square(340));
    expect(v340.zoom).toBeCloseTo(150 / (0.0943 * 170), 9);
    expect(zoomText(v340.zoom)).toBe("Zoom 936%");
    near(toScreen(v340, square(340), at("Châtelet")), { x: 170, y: 170 });
    expect(start(chateletCard, square(300)).zoom).toBeCloseTo(130 / (0.0943 * 150), 9);
    // La Défense (2.5 km): about 4.5×, its target inside the frame.
    const terminus = start(laDefenseCard, square(340));
    expect(terminus.zoom).toBeCloseTo(150 / (0.1964 * 170), 9);
    const t = toScreen(terminus, square(340), at("La Défense"));
    expect(t.x > 13 && t.x < 327 && t.y > 13 && t.y < 327).toBe(true);
    // 051's clamp: a window wider than the network is the fitted view; one past its edge moves inward.
    expect(windowViewport(at("Châtelet"), 2, square(340))).toEqual(fittedViewport);
    const edge = windowViewport({ x: -1, y: 0 }, 0.5, square(340));
    expect(edge.center.x).toBeCloseTo(-(1 - 1 / edge.zoom), 9);
  });

  it("the roundels show until the view moves more than 2 px or zooms by more than 2 % (AC 7)", () => {
    const frame = square(340);
    const v = start(chateletCard, frame);
    const k = v.zoom * 170;
    expect(hasMoved(v, v, frame)).toBe(false);
    expect(hasMoved(v, { ...v, center: { x: v.center.x + 1.9 / k, y: v.center.y } }, frame)).toBe(false);
    expect(hasMoved(v, { ...v, center: { x: v.center.x + 2.1 / k, y: v.center.y } }, frame)).toBe(true);
    expect(hasMoved(v, { ...v, zoom: v.zoom * 1.019 }, frame)).toBe(false);
    expect(hasMoved(v, { ...v, zoom: v.zoom * 0.979 }, frame)).toBe(true);
  });

  it("orders a name's sides away from the target first, each half in 051's order", () => {
    const c = { x: 100, y: 100 };
    // Level with the target, east of it: right, above and below are away (within 90°).
    expect(sidesAway({ x: 150, y: 100 }, c)).toEqual([
      "right",
      "above",
      "below",
      "upper-right",
      "lower-right",
      "left",
      "upper-left",
      "lower-left",
    ]);
    // Up and a bit left (−40, −60): left, above, upper-right and upper-left are within 90°.
    expect(sidesAway({ x: 60, y: 40 }, c)).toEqual([
      "left",
      "above",
      "upper-right",
      "upper-left",
      "right",
      "below",
      "lower-right",
      "lower-left",
    ]);
  });

  /** The start bucket's labels (spec 065), clear of the served roundels where they are drawn at the start. */
  const startLabels = (card: typeof chateletCard, frame: { width: number; height: number }, hidden: string[] = []) => {
    const v = start(card, frame);
    const { served } = roundelsOf(card, frame);
    const target = at(card.stations[0]!.name!);
    const pinned = served.map((r) => roundelLabel(r, v, frame));
    return mapCardLabels(map, hidden, zoomBucket(v.zoom), frame, measureLabel, target, offered(card), pinned, v.zoom);
  };

  /** The names of the start bucket, laid out at its lower edge `lay`, with the side each took (the table iOS checks
   *  too). */
  const drawnSides = (card: typeof chateletCard, frame: { width: number; height: number }) => {
    const v = start(card, frame);
    const lay = layoutViewport(zoomBucket(v.zoom), v.zoom);
    const target = at(card.stations[0]!.name!);
    const { served, others } = roundelsOf(card, frame);
    const roundels = [...served, ...others];
    const names = startLabels(card, frame).names.map((n) => ({ name: n.name, rect: labelAt(n, lay, frame) }));
    const dot = placeSize(PLACE_DOT, lay.zoom);
    const sides = names.map(({ name, rect }) => {
      const c = toScreen(lay, frame, at(name));
      const side = sidesAway(c, toScreen(lay, frame, target)).find((s) => {
        const r = labelRect(c, dot, measure(name), s);
        return Math.abs(r.x - rect.x) < 1e-6 && Math.abs(r.y - rect.y) < 1e-6;
      });
      return [name, side];
    });
    return { v, lay, target, names, roundels, sides, dot };
  };

  // Spec 065: the start bucket is laid out at the start zoom itself (manager, 2027-01-01), so the start keeps its names.
  it("Châtelet at its start in 340²: 7 of its 7 offered names (the design gate: at least 5, AC 11)", () => {
    const { sides } = drawnSides(chateletCard, square(340));
    expect(offered(chateletCard)).toHaveLength(7);
    expect(sides).toEqual([
      ["Hôtel de Ville", "upper-right"],
      ["Pont Neuf", "lower-left"],
      ["Cité", "right"],
      ["Les Halles", "right"],
      ["Louvre–Rivoli", "lower-left"],
      ["Pont Marie", "lower-left"],
      ["Pyramides", "upper-right"],
    ]);
  });

  it("Châtelet in 300² and La Défense in both: the same rule, fewer names where they don't fit (AC 11)", () => {
    expect(drawnSides(chateletCard, square(300)).sides).toEqual([
      ["Hôtel de Ville", "upper-right"],
      ["Pont Neuf", "lower-left"],
      ["Cité", "lower-right"],
      // Spec 065: no 24 px inset any more, so these three fit too (Pyramides on its upper-left, clear of the roundel).
      ["Louvre–Rivoli", "lower-left"],
      ["Pont Marie", "right"],
      ["Pyramides", "upper-left"],
    ]);
    // Spec 065: with no frame inset, its first side away from the target (upper-right) is valid.
    for (const side of [340, 300]) {
      expect(drawnSides(laDefenseCard, square(side)).sides).toEqual([["Pont de Neuilly", "upper-right"]]);
    }
  });

  for (const [name, card] of [
    ["Châtelet", chateletCard],
    ["La Défense", laDefenseCard],
  ] as const)
    for (const frame of [square(340), square(300), ...bleedFrames])
      it(`${name} in ${frame.width} × ${frame.height}: every name beside its own dot, clear of marks and of each other at its layout zoom (AC 11; spec 065 AC 7)`, () => {
        const { v, lay, target, names, roundels, dot } = drawnSides(card, frame);
        const t = toScreen(lay, frame, target);
        const targetBox = { x: t.x - 13, y: t.y - 13, width: 26, height: 26 };
        const apart = (a: Rect, b: Rect) =>
          a.x + a.width + 4 <= b.x ||
          b.x + b.width + 4 <= a.x ||
          a.y + a.height + 4 <= b.y ||
          b.y + b.height + 4 <= a.y;
        const distance = (p: Point, r: Rect) =>
          Math.hypot(Math.max(r.x - p.x, 0, p.x - r.x - r.width), Math.max(r.y - p.y, 0, p.y - r.y - r.height));
        for (const [i, { name: n, rect }] of names.entries()) {
          const c = toScreen(lay, frame, at(n));
          expect(apart(rect, targetBox)).toBe(true);
          // The roundels where they are drawn: at the start framing, the name there too.
          const atStart = {
            ...rect,
            x: rect.x + toScreen(v, frame, at(n)).x - c.x,
            y: rect.y + toScreen(v, frame, at(n)).y - c.y,
          };
          for (const r of roundels) expect(apart(atStart, roundelRect(r))).toBe(true);
          for (const other of names.slice(0, i)) expect(apart(rect, other.rect)).toBe(true);
          // Its own dot is the nearest; the target's ring is 12 px farther.
          const mine = distance(c, rect) - dot / 2;
          expect(distance(t, rect) - 13).toBeGreaterThanOrEqual(mine + MAP_NAME_TARGET_MARGIN);
          for (const s of map.stations) {
            if (s.name === n) continue;
            const o = toScreen(lay, frame, s);
            expect(apart(rect, { x: o.x - dot / 2, y: o.y - dot / 2, width: dot, height: dot })).toBe(true);
            expect(distance(o, rect) - dot / 2).toBeGreaterThanOrEqual(mine + 1);
          }
        }
      });

  it("no names below 3× nor under the target; a dot off the frame keeps its name (spec 065)", () => {
    const frame = square(340);
    const target = at("Châtelet");
    const below = { zoom: 2.99, center: target };
    expect(mapNames(map, below, frame, target, offered(chateletCard), measure)).toEqual([]);
    // Panned left so that Pyramides (west) is off the frame: still named, beside its dot.
    const v = start(chateletCard, frame);
    const away = panBy(v, frame, -250, 0);
    expect(toScreen(away, frame, at("Pyramides")).x).toBeLessThan(0);
    const names = mapNames(map, away, frame, target, offered(chateletCard), measure).map((n) => n.name);
    expect(names).toContain("Pyramides");
    // At 3×, Les Halles' dot is within 4 px of the target's box: not drawn.
    const three = { zoom: 3, center: target };
    expect(mapNames(map, three, frame, target, ["Les Halles"], measure)).toEqual([]);
  });

  // Re-derived for spec 061 N5: `inner` is the frame inset by 40 px at every size, and a roundel's whole box stays inside
  // it, so a line with no such place is dropped (Grands Boulevards' 5, 12 at 300²; République's 7, 4 at 300²).
  it("its roundels at the start framing, 340² (N12's lists) and 300² (spec 057 N11, N12, AC 14; spec 061 N5)", () => {
    const lines = (card: typeof chateletCard, side: number) => {
      const { served, others } = roundelsOf(card, square(side));
      return [...served, ...others].map((r) => r.line.line);
    };
    expect(lines(chateletCard, 340)).toEqual(["1", "4", "7", "11", "14", "3", "10"]);
    expect(lines(chateletCard, 300)).toEqual(["1", "4", "7", "11", "14"]);
    // Line 3 crosses but no 12 / 24 / 36 px step fits: the onward fallback badges it (spec 061 N5).
    expect(lines(grandsBoulevardsCard, 340)).toEqual(["8", "9", "1", "3", "4", "7", "11", "12", "14"]);
    expect(lines(grandsBoulevardsCard, 300)).toEqual(["8", "9", "1", "3", "4", "7", "11", "14"]);
    expect(lines(republiqueCard, 340)).toEqual(["3", "5", "8", "9", "11", "2", "4"]);
    expect(lines(republiqueCard, 300)).toEqual(["3", "5", "8", "9", "11", "2"]);
    expect(lines(sentierCard, 340)).toEqual(["3", "1", "4", "5", "7", "8", "9", "11", "14"]);
    expect(lines(sentierCard, 300)).toEqual(["3", "1", "4", "5", "7", "8", "9", "11", "14"]);
    for (const side of [340, 300]) expect(lines(laDefenseCard, side)).toEqual(["1"]);
  });

  it("its roundels at the start framing on 390 × 340, iOS's rows (spec 061 N5)", () => {
    const lines = (card: typeof chateletCard) => {
      const { served, others } = roundelsOf(card, { width: 390, height: 340 });
      return [...served, ...others].map((r) => r.line.line);
    };
    expect(lines(chateletCard)).toEqual(["1", "4", "7", "11", "14", "3", "10"]);
    expect(lines(republiqueCard)).toEqual(["3", "5", "8", "9", "11", "2", "4"]);
    expect(lines(sentierCard)).toEqual(["3", "1", "4", "5", "7", "8", "9", "11", "12", "14"]);
  });

  it("on spec 061's frames: every served line has a roundel, first, its whole box inside the frame inset by 40 (N5)", () => {
    for (const card of [chateletCard, grandsBoulevardsCard, laDefenseCard, republiqueCard, sentierCard])
      for (const frame of bleedFrames) {
        const target = at(card.stations[0]!.name!);
        const own = map.edges.filter((e) => [e.a, e.b].includes(map.stations.indexOf(target))).flatMap((e) => e.lines);
        const { served } = roundelsOf(card, frame);
        expect(served.map((r) => r.line.line)).toEqual(
          card.lines.filter((l) => own.includes(l.line)).map((l) => l.line),
        );
      }
    // Grands Boulevards' 7 squeezed between two dots at both crossings on the 390 × 340 frame: the fallback places it
    // (spec 057 AC 14 on 061's frames).
    const boulevards = roundelsOf(grandsBoulevardsCard, { width: 390, height: 340 });
    expect([...boulevards.served, ...boulevards.others].map((r) => r.line.line)).toEqual([
      "8",
      "9",
      "1",
      "3",
      "4",
      "5",
      "7",
      "11",
      "12",
      "14",
    ]);
    // The inner edge is 40 px in at every size, the first candidates and the fallback alike.
    for (const card of [chateletCard, grandsBoulevardsCard, laDefenseCard, republiqueCard, sentierCard])
      for (const frame of [...bleedFrames, square(340), square(300)]) {
        const { served, others } = roundelsOf(card, frame);
        for (const r of [...served, ...others]) {
          const box = roundelRect(r);
          expect(
            Math.min(box.x, box.y, frame.width - box.x - box.width, frame.height - box.y - box.height),
          ).toBeGreaterThanOrEqual(40);
        }
      }
  });

  // iOS's rows on its 240-tall minimum (`StationMapZoomTests`): the same names, sides and roundels (spec 065 AC 7).
  it("parity with iOS on 402 × 240: Châtelet's and La Défense's names, and the cards' roundels (spec 065 decision 7)", () => {
    const short = { width: 402, height: 240 };
    expect(drawnSides(chateletCard, short).sides).toEqual([
      ["Pont Neuf", "lower-left"],
      ["Cité", "below"],
      ["Louvre–Rivoli", "lower-left"],
      ["Pyramides", "right"],
    ]);
    expect(drawnSides(laDefenseCard, short).sides).toEqual([["Pont de Neuilly", "lower-left"]]);
    const lines = (card: typeof chateletCard) => {
      const { served, others } = roundelsOf(card, short);
      return [...served, ...others].map((r) => r.line.line);
    };
    expect(lines(chateletCard)).toEqual(["1", "4", "7", "11", "14", "3"]);
    expect(lines(laDefenseCard)).toEqual(["1"]);
    // Spec 066: Grands Boulevards' 12 finds room once the landmark whose name didn't fit is no longer drawn.
    expect(lines(grandsBoulevardsCard)).toEqual(["8", "9", "1", "5", "7", "11", "12", "14"]);
    expect(lines(sentierCard)).toEqual(["3", "1", "5", "8", "9", "11", "14"]);
    // République's 14, iOS's row: the Louvre's label no longer sits where its centred name did (spec 066).
    expect(lines(republiqueCard)).toEqual(["3", "5", "8", "9", "11", "2", "14"]);
    const hideAll = map.base.places.map((p) => p.name);
    const { served, others } = mapCardRoundels(
      map,
      republiqueCard.lines,
      hideAll,
      start(republiqueCard, short),
      short,
      measureLabel,
      at(republiqueCard.stations[0]!.name!),
      [],
    );
    expect([...served, ...others].map((r) => r.line.line)).toEqual(["3", "5", "8", "9", "11", "2", "14"]);
  });

  it("Grands Boulevards keeps Opéra beside its roundels (N12)", () => {
    const labels = startLabels(grandsBoulevardsCard, square(340));
    expect(labels.names.map((n) => n.name)).toEqual(["Opéra"]);
  });

  for (const [name, card] of [
    ["Châtelet", chateletCard],
    ["Grands Boulevards", grandsBoulevardsCard],
    ["La Défense", laDefenseCard],
    ["République", republiqueCard],
    ["Sentier", sentierCard],
  ] as const)
    for (const side of [340, 300])
      it(`${name} in ${side}²: served lines first and all there, on their strokes, inside, clear of the ring and every label (N11)`, () => {
        const frame = square(side);
        const v = start(card, frame);
        const target = at(card.stations[0]!.name!);
        const { served, others } = roundelsOf(card, frame);
        const scene = roundelScene(map, v, frame, target, { x: 0, y: 0, ...frame });
        const own = map.edges.filter((e) => [e.a, e.b].includes(map.stations.indexOf(target))).flatMap((e) => e.lines);
        expect(served.map((r) => r.line.line)).toEqual(
          card.lines.filter((l) => own.includes(l.line)).map((l) => l.line),
        );
        const labels = startLabels(card, frame, card.zoom!.hidden_places);
        const boxes = [
          ...labels.names.map((label) => labelAt(label, v, frame)),
          ...landmarkBoxes(labels.places, v, frame),
        ];
        const overlaps = (a: Rect, b: Rect) =>
          a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
        const dist = (p: Point, r: Rect) =>
          Math.hypot(Math.max(r.x - p.x, 0, p.x - r.x - r.width), Math.max(r.y - p.y, 0, p.y - r.y - r.height));
        for (const r of [...served, ...others]) {
          const box = roundelRect(r);
          expect(box.x >= 40 && box.y >= 40 && box.x + box.width <= side - 40 && box.y + box.height <= side - 40).toBe(
            true,
          );
          expect(dist(scene.target, box)).toBeGreaterThanOrEqual(33);
          for (const label of boxes) expect(overlaps(box, label)).toBe(false);
          const strokes = scene.strokes.filter((s) => s.line === r.line.line);
          const onStroke = strokes.some((s) =>
            s.points.slice(1).some((b, i) => {
              const a = s.points[i]!;
              const [dx, dy] = [b.x - a.x, b.y - a.y];
              const t = Math.min(
                Math.max(((r.center.x - a.x) * dx + (r.center.y - a.y) * dy) / (dx * dx + dy * dy || 1), 0),
                1,
              );
              return Math.hypot(a.x + t * dx - r.center.x, a.y + t * dy - r.center.y) < 0.5;
            }),
          );
          expect(onStroke).toBe(true);
        }
      });

  it("landmarks drop where a name or a roundel is, and keep off the target", () => {
    const frame = square(340);
    const v = start(chateletCard, frame);
    const roundels = roundelsOf(chateletCard, frame).served;
    const labels = startLabels(chateletCard, frame);
    expect(labels.names).toHaveLength(7);
    const taken = [...labels.names.map((n) => labelAt(n, v, frame)), ...roundels.map(roundelRect)];
    const overlaps = (a: Rect, b: Rect) =>
      a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
    for (const place of landmarkBoxes(labels.places, v, frame))
      for (const box of taken) expect(overlaps(place, box)).toBe(false);
  });
});

describe("the place card's start view (spec 061 N13, AC16) and revealed roundels (spec 057 N13; AC17)", () => {
  const wide = { width: 640, height: 425, fades: placeFades };

  // Spec 061 N13, AC16: the central box (5th–95th percentile of x and of y, index round(f·(n−1))) fitted in the clear
  // area less half the feather each side; computed here from the fixture, independently of the module.
  const centralBox = () => {
    const band = (values: number[]) => {
      const sorted = [...values].sort((a, b) => a - b);
      const pick = (f: number) => sorted[Math.round(f * (sorted.length - 1))]!;
      return [pick(0.05), pick(0.95)] as const;
    };
    const [left, right] = band(map.stations.map((p) => p.x));
    const [top, bottom] = band(map.stations.map((p) => p.y));
    return { left, right, top, bottom };
  };
  const centre = () => {
    const box = centralBox();
    return { x: (box.left + box.right) / 2, y: (box.top + box.bottom) / 2 };
  };
  const inside = (p: Point, r: Rect) => p.x >= r.x && p.x <= r.x + r.width && p.y >= r.y && p.y <= r.y + r.height;

  it("starts on the stations' central box: Paris on an iPhone 17 Pro's 402 × 468 frame at 1.94×, width-bound, ≈ 312 px a unit (061 N13)", () => {
    const phone = { width: 402, height: 468, fades: placeFades };
    const box = centralBox();
    const { s, clear } = mapSlot(phone);
    const fit = Math.min(
      (clear.width - 40) / ((box.right - box.left) * s),
      (clear.height - 40) / ((box.bottom - box.top) * s),
    );
    const v = startViewport(phone, map.stations);
    expect(Math.abs(v.zoom / fit - 1)).toBeLessThan(0.02);
    expect(v.zoom).toBeCloseTo(1.937, 3);
    expect(pxPerUnit(phone, v.zoom)).toBeCloseTo(311.9, 1);
    expect(v.center).toEqual({ x: (box.left + box.right) / 2, y: (box.top + box.bottom) / 2 });
    // The box's left and right edges sit half the feather (20 px) inside the clear area; its top and bottom inside.
    expect(toScreen(v, phone, { x: box.left, y: 0 }).x).toBeCloseTo(clear.x + 20, 6);
    expect(toScreen(v, phone, { x: box.right, y: 0 }).x).toBeCloseTo(clear.x + clear.width - 20, 6);
    expect(toScreen(v, phone, { x: 0, y: box.top }).y).toBeGreaterThanOrEqual(clear.y + 20);
    expect(toScreen(v, phone, { x: 0, y: box.bottom }).y).toBeLessThanOrEqual(clear.y + clear.height - 20);
    // The core in the clear area, the tails (14 to Orly, 1 to La Défense) running on into the fades.
    const shown = map.stations.filter((p) => inside(toScreen(v, phone, p), clear));
    expect(shown.length).toBeGreaterThanOrEqual(285);
    expect(shown.length).toBeLessThan(map.stations.length);
    expect(inside(toScreen(v, phone, at("La Défense")), clear)).toBe(false);
  });

  it("the web's frames: 1.93× on a 390 × 462 phone (central-box fit), never under 1×", () => {
    expect(startViewport({ width: 390, height: 468, fades: placeFades }, map.stations).zoom).toBeCloseTo(1.926, 3);
    expect(startViewport({ width: 390, height: 461.9, fades: placeFades }, map.stations).zoom).toBeCloseTo(1.926, 3);
    // A network spread past the unit square's corners would fit under 1×: it starts at the fitted view.
    const spread = [-1, -0.9, 0.9, 1].flatMap((x) => [-1, 1].map((y) => ({ x, y })));
    expect(startViewport({ width: 402, height: 468, fades: placeFades }, spread)).toEqual(fittedViewport);
    expect(startViewport({ width: 402, height: 468, fades: placeFades }, [])).toEqual(fittedViewport);
  });

  // Manager, 2027-01-01 (057 AC17 kept for the desktop): start zoom = max(N13's central-box fit, the base's width fill).
  it.each([
    [246.1, 2.46, 1.833],
    [286.1, 1.983, 1.953],
  ])(
    "a laptop's 640 × %s frame starts where the base fills the width: %s× (the central-box fit alone, %s×, leaves paper)",
    (height, zoom, boxFit) => {
      const laptop = { width: 640, height, fades: placeFades };
      const v = startViewport(laptop, map.stations);
      expect(v.zoom).toBeCloseTo(zoom, 3);
      expect(v.zoom).toBeGreaterThan(boxFit);
      expect(v.center).toEqual(centre());
      // The base's ±1.6 square reaches both side edges of the frame (on one side exactly, the binding one).
      const left = toScreen(v, laptop, { x: -PLACE_BASE_REACH, y: 0 }).x;
      const right = toScreen(v, laptop, { x: PLACE_BASE_REACH, y: 0 }).x;
      expect(left).toBeLessThanOrEqual(1e-9);
      expect(right).toBeGreaterThanOrEqual(640 - 1e-9);
      expect(Math.min(-left, right - 640)).toBeCloseTo(0, 9);
    },
  );

  it("the base's width fill never binds on a phone: 390 and 402 wide start at the central-box fit", () => {
    for (const frame of [
      { width: 390, height: 461.9, fades: placeFades },
      { width: 402, height: 455.3, fades: placeFades },
    ]) {
      expect(baseFillZoom(frame, centre().x)).toBeLessThan(1);
    }
    expect(baseFillZoom({ width: 640, height: 246.1, fades: placeFades }, 0)).toBeCloseTo(640 / (3.2 * 83.05), 9);
  });

  it("the edge cases, as iOS: under 2 stations the fitted view; a flat axis doesn't limit the zoom; then clamped", () => {
    const phone = { width: 402, height: 468, fades: placeFades };
    expect(startViewport(phone, [{ x: 0.3, y: 0.2 }])).toEqual(fittedViewport);
    // A horizontal row: the width alone sets the zoom.
    const row = [-0.5, 0, 0.5].map((x) => ({ x, y: 0 }));
    const { s, clear } = mapSlot(phone);
    expect(startViewport(phone, row).zoom).toBeCloseTo((clear.width - 40) / (1 * s), 9);
    // Two stations on one spot: no axis limits it, the clamp does.
    expect(
      startViewport(phone, [
        { x: 0, y: 0 },
        { x: 0, y: 0 },
      ]).zoom,
    ).toBe(PLACE_MAX_ZOOM);
  });

  it("pinch-out reaches 1× from the start view, which shows every station (061 AC16)", () => {
    const phone = { width: 402, height: 468, fades: placeFades };
    const out = zoomAt(startViewport(phone, map.stations), phone, { x: 201, y: 234 }, 0.5);
    expect(out).toEqual(fittedViewport);
    const { clear } = mapSlot(phone);
    expect(map.stations.every((p) => inside(toScreen(out, phone, p), clear))).toBe(true);
  });

  it("revealed, framed on Pont de Neuilly and La Défense at 640 × 425: line 1 first, clear of the labels and ring", () => {
    const answer = at("Pont de Neuilly");
    const pick = at("La Défense");
    const v = framing(startViewport(wide, map.stations), wide, answer, pick);
    const measurePlace = (name: string) => textBox(name, "place");
    const named = revealNames(
      map,
      [],
      zoomBucket(v.zoom),
      wide,
      measurePlace,
      { at: answer, name: answer.name, diameter: 26, size: textBox("Pont de Neuilly", "station") },
      { at: pick, name: pick.name, diameter: 22, size: textBox("La Défense", "station") },
    );
    const pickMark = [{ at: pick, diameter: 22 }];
    const names = [named.answer, named.pick!];
    const places = placeLabels(map, [], zoomBucket(v.zoom), wide, measurePlace, answer, pickMark, names);
    const taken = [...names.map((label) => labelAt(label, v, wide)), ...landmarkBoxes(places, v, wide)];
    const roundels = revealRoundels(map, v, wide, answer, taken);
    expect(roundels[0]!.line.line).toBe("1");
    const c = toScreen(v, wide, answer);
    const clear = mapSlot(wide).clear;
    for (const r of roundels) {
      const box = roundelRect(r);
      // Inside the clear area, out of the fades (spec 061 N5).
      expect(box.x).toBeGreaterThanOrEqual(clear.x);
      expect(box.y).toBeGreaterThanOrEqual(clear.y);
      expect(box.x + box.width).toBeLessThanOrEqual(clear.x + clear.width);
      expect(box.y + box.height).toBeLessThanOrEqual(clear.y + clear.height);
      expect(
        Math.hypot(
          Math.max(box.x - c.x, 0, c.x - box.x - box.width),
          Math.max(box.y - c.y, 0, c.y - box.y - box.height),
        ),
      ).toBeGreaterThanOrEqual(33);
      for (const t of taken)
        expect(
          box.x < t.x + t.width && t.x < box.x + box.width && box.y < t.y + t.height && t.y < box.y + box.height,
        ).toBe(false);
    }
  });

  it("none on an overview reveal: at 1× no line crosses the clear area's edge", () => {
    const frame = { width: 390, height: 340, fades: placeFades };
    expect(revealRoundels(map, fittedViewport, frame, at("Châtelet"), [])).toEqual([]);
  });
});

// Spec 065: on the zoomable maps labels are laid out once per zoom bucket, in map coordinates; a pan never lays them
// out again, and no rule looks at the frame's edges.
describe("fixed map labels (spec 065)", () => {
  const phone = { width: 402, height: 468, fades: placeFades };
  const square = { width: 340, height: 340 };
  const measure = (name: string) => textBox(name, "station");
  const measurePlace = (name: string) => textBox(name, "place");
  const measureLabel = (kind: "station" | "place", name: string) => textBox(name, kind);
  const chateletCard = (chateletMapCard as unknown as Card).transit!.map!;
  const target = at("Châtelet");
  const offered = chateletCard.stations.slice(1).flatMap((s) => (s.name ? [s.name] : []));
  const pans = [
    [120, 0],
    [-120, 0],
    [0, 120],
    [0, -120],
  ] as const;
  const overlaps = (a: Rect, b: Rect) =>
    a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
  const crossesEdge = (r: Rect, f: { width: number; height: number }) =>
    (r.x < 0 && r.x + r.width > 0) ||
    (r.y < 0 && r.y + r.height > 0) ||
    (r.x < f.width && r.x + r.width > f.width) ||
    (r.y < f.height && r.y + r.height > f.height);

  it("layouts take the zoom bucket: two zooms of one bucket give identical labels (AC 1, 6)", () => {
    expect(layoutViewport(4)).toEqual({ zoom: 4 * 2 ** -0.25, center: { x: 0, y: 0 } });
    // The bucket holding the card's start zoom is laid out at it; any other bucket at its lower edge.
    expect(layoutViewport(8, 9.36).zoom).toBe(9.36);
    expect(layoutViewport(4, 9.36).zoom).toBe(4 * 2 ** -0.25);
    // 3.5× and 4.6× both round to bucket 4.
    expect([zoomBucket(3.5), zoomBucket(4.6)]).toEqual([4, 4]);
    expect(placeLabels(map, [], zoomBucket(3.5), phone, measurePlace)).toEqual(
      placeLabels(map, [], zoomBucket(4.6), phone, measurePlace),
    );
    const card = (zoom: number) => mapCardLabels(map, [], zoomBucket(zoom), square, measureLabel, target, offered);
    expect(card(7)).toEqual(card(9.4));
    // Crossing into the next bucket may change the set (collisions at its own layout zoom).
    expect(card(9.6).names.length).toBeGreaterThanOrEqual(card(9.4).names.length);
  });

  it("a layout doesn't depend on the view's centre: mapNames and visiblePlaces at two centres, fixed, agree (AC 1)", () => {
    const a = { zoom: 6, center: { x: 0, y: 0 } };
    const b = { zoom: 6, center: { x: 0.4, y: -0.3 } };
    const fixedAt = (v: Viewport, r: { name: string; anchor: Point; rect: Rect }) => {
      const c = toScreen(v, square, r.anchor);
      return { name: r.name, x: r.rect.x - c.x, y: r.rect.y - c.y };
    };
    const names = (v: Viewport) => mapNames(map, v, square, target, offered, measure).map((r) => fixedAt(v, r));
    const places = (v: Viewport) =>
      visiblePlaces(map, [], v, square, measurePlace).map((p) => ({
        marker: fixedAt(v, { ...p, rect: p.marker }),
        label: p.label && fixedAt(v, { ...p, rect: p.label }),
      }));
    expect(names(a).length).toBeGreaterThan(0);
    expect(names(b)).toHaveLength(names(a).length);
    names(b).forEach((n, i) => {
      expect(n.name).toBe(names(a)[i]!.name);
      expect(n.x).toBeCloseTo(names(a)[i]!.x, 6);
      expect(n.y).toBeCloseTo(names(a)[i]!.y, 6);
    });
    expect(places(b).map((p) => p.marker.name)).toEqual(places(a).map((p) => p.marker.name));
    places(b).forEach((p, i) => {
      const q = places(a)[i]!;
      expect(p.marker.x).toBeCloseTo(q.marker.x, 6);
      expect(p.label === null).toBe(q.label === null);
      if (p.label && q.label)
        expect([p.label.x, p.label.y]).toEqual([q.label.x, q.label.y].map((n) => expect.closeTo(n, 6)));
    });
  });
  it("a place card at 4×: a 120 px pan moves every marker, landmark label and revealed name by the pan, none removed, one over the edge kept (AC 2, 3, 5; spec 066 AC 10)", () => {
    const answer = at("Châtelet");
    const pick = at("Les Halles");
    const v = clampViewport({ zoom: 4, center: answer }, phone);
    const names = revealNames(
      map,
      [],
      zoomBucket(v.zoom),
      phone,
      measurePlace,
      { at: answer, name: "Châtelet", diameter: 26, size: measure("Châtelet") },
      { at: pick, name: "Les Halles", diameter: 22, size: measure("Les Halles") },
    );
    const pickMark = [{ at: pick, diameter: 22 }];
    const revealed = [names.answer, names.pick!];
    const landmarks = placeLabels(map, [], zoomBucket(v.zoom), phone, measurePlace, answer, pickMark, revealed);
    expect(landmarks.length).toBeGreaterThan(0);
    expect(landmarks.some((l) => l.label !== null)).toBe(true);
    /** Every box drawn at `view`: the revealed names, then each landmark's marker and label. */
    const boxes = (view: Viewport) => [
      ...revealed.map((label) => labelAt(label, view, phone)),
      ...landmarkBoxes(landmarks, view, phone),
    ];
    let crossed = 0;
    for (const [dx, dy] of pans) {
      const moved = {
        ...v,
        center: { x: v.center.x - dx / pxPerUnit(phone, 4), y: v.center.y - dy / pxPerUnit(phone, 4) },
      };
      // The same landmarks, markers and sides for the moved view: the bucket didn't change.
      expect(placeLabels(map, [], zoomBucket(moved.zoom), phone, measurePlace, answer, pickMark, revealed)).toEqual(
        landmarks,
      );
      const [before, after] = [boxes(v), boxes(moved)];
      after.forEach((box, i) => {
        expect(Math.abs(box.x - before[i]!.x - dx)).toBeLessThanOrEqual(0.5);
        expect(Math.abs(box.y - before[i]!.y - dy)).toBeLessThanOrEqual(0.5);
        expect([box.width, box.height]).toEqual([before[i]!.width, before[i]!.height]);
        if (crossesEdge(box, phone)) crossed++;
      });
    }
    // At least one marker or label over the frame's edge after a pan, still there.
    expect(crossed).toBeGreaterThan(0);
  });

  it("a marker is 16 px at every zoom: 3.36×, 6× and 16× (spec 066 AC 2)", () => {
    for (const zoom of [4, 6, 16]) {
      const [first] = placeLabels(map, [], zoomBucket(zoom), phone, measurePlace);
      for (const v of [layoutViewport(zoomBucket(zoom)), { zoom, center: { x: 0, y: 0 } }]) {
        const { marker } = landmarkAt(first!, v, phone);
        expect([marker.width, marker.height]).toEqual([16, 16]);
      }
    }
  });

  it("a station map card: the start names on the same sides after panning the target to each edge (AC 4)", () => {
    const v = windowViewport(target, chateletCard.zoom!.half_width, square);
    const start = mapCardLabels(map, [], zoomBucket(v.zoom), square, measureLabel, target, offered);
    expect(start.names.length).toBeGreaterThan(0);
    for (const [dx, dy] of [
      [150, 0],
      [-150, 0],
      [0, 150],
      [0, -150],
    ] as const) {
      const moved = panBy(v, square, dx, dy);
      expect(moved.zoom).toBe(v.zoom);
      expect(mapCardLabels(map, [], zoomBucket(moved.zoom), square, measureLabel, target, offered)).toEqual(start);
      for (const label of start.names) {
        const shift = {
          x: toScreen(moved, square, label.anchor).x - toScreen(v, square, label.anchor).x,
          y: toScreen(moved, square, label.anchor).y - toScreen(v, square, label.anchor).y,
        };
        const [a, b] = [labelAt(label, v, square), labelAt(label, moved, square)];
        expect(b.x - a.x).toBeCloseTo(shift.x, 9);
        expect(b.y - a.y).toBeCloseTo(shift.y, 9);
      }
    }
  });

  /** Châtelet answered, Les Halles picked: their names laid out for `bucket`, the reveal framing's bucket at its zoom. */
  const revealedAt = (bucket: number, framedZoom: number | null = null) =>
    revealNames(
      map,
      [],
      bucket,
      phone,
      measurePlace,
      { at: at("Châtelet"), name: "Châtelet", diameter: 26, size: measure("Châtelet") },
      { at: at("Les Halles"), name: "Les Halles", diameter: 22, size: measure("Les Halles") },
      framedZoom,
    );

  it("revealed names keep their sides through any pan and any pinch within a zoom step (AC 5; manager 2027-01-01)", () => {
    const answer = at("Châtelet");
    const named = revealedAt(8);
    for (const v of [
      { zoom: 7, center: answer },
      { zoom: 9.4, center: { x: answer.x + 0.02, y: answer.y } },
      { zoom: 8, center: { x: 0, y: 0 } },
    ]) {
      // The same layout for every view of the step, each name beside its station by the same offset.
      expect(revealedAt(zoomBucket(v.zoom))).toEqual(named);
      const c = toScreen(v, phone, answer);
      const r = labelAt(named.answer, v, phone);
      expect({ x: r.x - c.x, y: r.y - c.y }).toEqual({ x: named.answer.box.x, y: named.answer.box.y });
    }
  });

  it("zoomed out several steps from the reveal, the answer's and the pick's names never overlap in the step viewed (manager 2027-01-01)", () => {
    const reveal = framing(startViewport(phone, map.stations), phone, at("Châtelet"), at("Les Halles"));
    const top = zoomBucket(reveal.zoom);
    // The reveal step is laid out at the reveal framing's zoom.
    expect(layoutViewport(top, reveal.zoom).zoom).toBe(reveal.zoom);
    const steps = [top, top / 2, top / 4, top / 8];
    expect(steps.at(-1)! * 2 ** -0.25).toBeGreaterThanOrEqual(1);
    for (const bucket of steps) {
      const named = revealedAt(bucket, reveal.zoom);
      // From the step's lower edge (or the reveal zoom) to its upper edge.
      for (const zoom of [layoutViewport(bucket, reveal.zoom).zoom, bucket, bucket * 2 ** 0.24]) {
        const v = { zoom, center: at("Châtelet") };
        const [a, p] = [labelAt(named.answer, v, phone), labelAt(named.pick!, v, phone)];
        expect(overlaps(a, p), `bucket ${bucket} at ${zoom}×`).toBe(false);
      }
    }
    // The sides laid out at the reveal no longer hold two steps out: there the names overlap.
    const kept = revealedAt(top, reveal.zoom);
    const far = { zoom: (top / 4) * 2 ** -0.25, center: at("Châtelet") };
    expect(overlaps(labelAt(kept.answer, far, phone), labelAt(kept.pick!, far, phone))).toBe(true);
  });

  it("the Châtelet card's labels clear each other and every other dot across their bucket (AC 7)", () => {
    const bucket = 8;
    const labels = mapCardLabels(map, [], bucket, square, measureLabel, target, offered);
    // The names and the landmark labels; the markers clear them and each other (their dot test is `visiblePlaces`').
    const all = [...labels.names, ...labels.places.map((p) => p.label)];
    for (const zoom of [bucket * 2 ** -0.25, bucket, bucket * 2 ** 0.24]) {
      const v = { zoom, center: target };
      const dot = placeSize(PLACE_DOT, zoom);
      const boxes = all.map((label) => labelAt(label, v, square));
      const markers = labels.places.map((p) => landmarkAt(p, v, square).marker);
      [...boxes, ...markers].forEach((box, i, every) => {
        for (const other of every.slice(i + 1)) expect(overlaps(box, other)).toBe(false);
      });
      boxes.forEach((box, i) => {
        for (const s of map.stations) {
          if (s.name === all[i]!.name) continue;
          const c = toScreen(v, square, s);
          expect(overlaps(box, { x: c.x - dot / 2, y: c.y - dot / 2, width: dot, height: dot })).toBe(false);
        }
      });
    }
  });
});

// Spec 066 decision 6: nothing between a name and its badge. A landmark at 100, 100 with an 80 × 12 label: its marker's
// box is x 92…108, y 92…108; its label 4 px beyond it.
describe("a landmark's gap (spec 066 decision 6, AC 7a)", () => {
  const spot = { name: "A", c: { x: 100, y: 100 }, size: { width: 80, height: 12 } };
  const marker = markRect({ c: spot.c, diameter: LANDMARK_MARKER });
  const track = (a: Point, b: Point) => ({ a, b, halfWidth: 1 });
  const dotAt = (x: number, y: number) => ({ x: x - 2, y: y - 2, width: 4, height: 4 });
  /** A dot in each of A's label boxes but `open`'s, none in a gap. */
  const blockAllBut = (open: LabelSide) =>
    landmarkSides
      .filter((side) => side !== open)
      .map((side) => {
        const r = labelRect(spot.c, LANDMARK_MARKER, spot.size, side);
        return dotAt(r.x + r.width / 2, r.y + r.height / 2);
      });
  const place = (dots: Rect[], tracks: ReturnType<typeof track>[]) =>
    placeLandmarks([spot], { taken: [], ring: null, dots, tracks, bounds: null });
  const label = (side: LabelSide) => labelRect(spot.c, LANDMARK_MARKER, spot.size, side);

  it("is the strip between the box's and the label's facing edges", () => {
    expect(landmarkGap(marker, label("right"), "right")).toEqual({ x: 108, y: 92, width: 4, height: 16 });
    expect(landmarkGap(marker, label("left"), "left")).toEqual({ x: 88, y: 92, width: 4, height: 16 });
    expect(landmarkGap(marker, label("below"), "below")).toEqual({ x: 60, y: 108, width: 80, height: 4 });
    expect(landmarkGap(marker, label("above"), "above")).toEqual({ x: 60, y: 88, width: 80, height: 4 });
    expect(landmarkGap(marker, label("lower-right"), "lower-right")).toEqual({ x: 92, y: 108, width: 100, height: 4 });
    expect(landmarkGap(marker, label("upper-left"), "upper-left")).toEqual({ x: 8, y: 88, width: 100, height: 4 });
  });

  it("a track through the strip between the box and a right-side label sends it left", () => {
    // Every side is crossed (x 110, and x 50 through the left label beyond its gap): without the gap the right side
    // would win, with no track under its box.
    const tracks = [track({ x: 110, y: -200 }, { x: 110, y: 400 }), track({ x: 50, y: -200 }, { x: 50, y: 400 })];
    expect(place([], tracks)[0]!.label).toEqual(label("left"));
  });

  it("a track or a dot crossing a below label's top edge 10 px left of the box makes below invalid", () => {
    const dots = blockAllBut("below");
    expect(place(dots, [])[0]!.label).toEqual(label("below"));
    expect(place(dots, [track({ x: 82, y: 110 }, { x: 82, y: 118 })])).toEqual([]);
    expect(place([...dots, { x: 80, y: 108.2, width: 3, height: 2.6 }], [])).toEqual([]);
  });

  it("the Orsay case: a track down between an upper-left name and its badge makes upper-left invalid", () => {
    const dots = blockAllBut("upper-left");
    expect(place(dots, [])[0]!.label).toEqual(label("upper-left"));
    expect(place(dots, [track({ x: 90, y: 60 }, { x: 90, y: 96 })])).toEqual([]);
  });

  it("with every side's gap crossed, neither marker nor label is drawn", () => {
    // Two tracks crossing under the badge: the horizontal one through the right and left gaps, the vertical one through
    // the others.
    const tracks = [track({ x: -200, y: 100 }, { x: 400, y: 100 }), track({ x: 100, y: -200 }, { x: 100, y: 400 })];
    expect(place([], tracks)).toEqual([]);
  });

  it("a track through the lower half of a below label, clear of its top edge, leaves below valid (least track)", () => {
    const [a] = place(blockAllBut("below"), [track({ x: -200, y: 120 }, { x: 400, y: 120 })]);
    expect(a!.label).toEqual(label("below"));
  });
});

// Spec 066: the tables iOS checks too (AC 12), with `textBox`'s sizes (a landmark: 13 px semibold, 5.85 px a character,
// 16 px high). A landmark is listed with the side its label took.
describe("landmark markers (spec 066)", () => {
  const measurePlace = (name: string) => textBox(name, "place");
  const sides = (places: MapLandmark[], v: Viewport, f: Frame) =>
    places.map((p) => {
      const { label } = landmarkAt(p, v, f);
      const c = toScreen(v, f, p.anchor);
      const side = landmarkSides.find((s) => {
        const r = labelRect(c, LANDMARK_MARKER, measurePlace(p.name), s);
        return Math.abs(r.x - label.x) < 1e-6 && Math.abs(r.y - label.y) < 1e-6;
      });
      return [p.name, side] as const;
    });

  it("the Paris place fixture at 3.36× in 390 × 340: these landmarks, on these sides (AC 3, AC 12)", () => {
    const card = { width: 390, height: 340 };
    const bucket = zoomBucket(3.8);
    expect(sides(placeLabels(map, [], bucket, card, measurePlace), layoutViewport(bucket), card)).toEqual([
      ["La Villette Park", "upper-right"],
      ["Montsouris Park", "below"],
      ["Stade de France", "right"],
      ["Bois de Boulogne", "left"],
      ["Bois de Vincennes", "right"],
      ["Parc des Princes", "lower-left"],
    ]);
  });

  it("the Paris place fixture at 6× in 390 × 340: these landmarks, on these sides (AC 12)", () => {
    const card = { width: 390, height: 340, fades: placeFades };
    const v = { ...layoutViewport(zoomBucket(3.8)), zoom: 6 };
    const placed = visiblePlaces(map, [], v, card, measurePlace);
    const table = placed.map((p) => [
      p.name,
      landmarkSides.find((s) => {
        const r = labelRect(toScreen(v, card, p.anchor), LANDMARK_MARKER, measurePlace(p.name), s);
        return Math.abs(r.x - p.label.x) < 1e-6 && Math.abs(r.y - p.label.y) < 1e-6;
      }),
    ]);
    expect(table).toEqual([
      ["Eiffel Tower", "upper-right"],
      ["Sacré-Cœur", "left"],
      ["Panthéon", "left"],
      ["La Villette Park", "upper-right"],
      ["Montsouris Park", "below"],
      ["Stade de France", "right"],
      ["Bois de Boulogne", "right"],
      ["Bois de Vincennes", "right"],
    ]);
  });

  // Decision 4's frame, the one iOS checks too (`LandmarkParityTests`): the hidden Châtelet place card in 342 × 480,
  // zoomed from the fitted view anchored at Châtelet's dot, laid out at each bucket's lower edge (3.36, 4.76, 6.73).
  it("the hidden Châtelet card in 342 × 480 at 3.8×, 6× and 6.8×: exactly these landmarks, badges 3 px off every dot, labels clear of them, empty gaps (AC 9, AC 12)", () => {
    const overlaps = (p: Rect, q: Rect) =>
      p.x < q.x + q.width && q.x < p.x + p.width && p.y < q.y + q.height && q.y < p.y + p.height;
    const shown = (zoom: number, card: Frame) => {
      const v = zoomAt(fittedViewport, card, toScreen(fittedViewport, card, at("Châtelet")), zoom);
      const dot = placeSize(PLACE_DOT, v.zoom);
      const dots = map.stations.map((s) => markRect({ c: toScreen(v, card, s), diameter: dot }));
      const tracks = trackSegments(map, v, card);
      const placed = placeLabels(map, [], zoomBucket(zoom), card, measurePlace).filter((p) =>
        overlaps(landmarkAt(p, v, card).marker, { x: 0, y: 0, ...card }),
      );
      const table = sides(placed, v, card);
      placed.forEach((p, i) => {
        const { marker, label } = landmarkAt(p, v, card);
        const gap = landmarkGap(marker, label, table[i]![1]!);
        const why = `${p.name} at ${zoom}×`;
        const badge = grow(marker, LANDMARK_MARKER_HALO + LANDMARK_DOT_ROOM);
        expect(
          dots.some((d) => overlaps(d, badge)),
          why,
        ).toBe(false);
        expect(
          dots.some((d) => overlaps(d, grow(label, PLACE_DOT_CLEARANCE))),
          why,
        ).toBe(false);
        expect(
          dots.some((d) => overlaps(d, gap)),
          why,
        ).toBe(false);
        expect(
          tracks.some((t) => segmentHitsRect(t.a, t.b, grow(gap, t.halfWidth))),
          why,
        ).toBe(false);
      });
      return table;
    };
    const phone = { width: 342, height: 480 };
    expect(shown(3.8, phone)).toEqual([
      ["La Villette Park", "upper-right"],
      ["Montsouris Park", "below"],
    ]);
    expect(shown(6, phone)).toEqual([["Panthéon", "left"]]);
    expect(shown(6.8, phone)).toEqual([
      ["Louvre", "left"],
      ["Panthéon", "left"],
    ]);
    // Decision 4's other frame: 390 × 340.
    const wide = { width: 390, height: 340 };
    expect(shown(3.8, wide)).toEqual([["Montsouris Park", "below"]]);
    expect(shown(6, wide)).toEqual([["Panthéon", "left"]]);
    expect(shown(6.8, wide)).toEqual([
      ["Louvre", "left"],
      ["Panthéon", "left"],
    ]);
  });

  // The Anvers map card (spec 066 AC 1, AC 12): Sacré-Cœur's marker and its name beside it, away from the ring.
  const anversCard = (anversMapCard as unknown as Card).transit!.map!;
  const measureLabel = (kind: "station" | "place", name: string) => textBox(name, kind);
  const anvers = (frame: Frame) => {
    const target = at("Anvers");
    const v = windowViewport(target, anversCard.zoom!.half_width, frame);
    const offered = anversCard.stations.slice(1).flatMap((s) => (s.name ? [s.name] : []));
    const { served } = mapCardRoundels(map, anversCard.lines, [], v, frame, measureLabel, target, offered);
    const pinned = served.map((r) => roundelLabel(r, v, frame));
    const labels = mapCardLabels(map, [], zoomBucket(v.zoom), frame, measureLabel, target, offered, pinned, v.zoom);
    return { labels, lay: layoutViewport(zoomBucket(v.zoom), v.zoom) };
  };

  it("the Anvers map card at 390 × 340: its names, and Sacré-Cœur above its marker (AC 1, AC 12)", () => {
    const frame = { width: 390, height: 340 };
    const { labels, lay } = anvers(frame);
    expect(labels.names.map((n) => n.name)).toEqual(["Barbès–Rochechouart", "Pigalle", "La Chapelle"]);
    const table = sides(labels.places, lay, frame);
    expect(table.find(([name]) => name === "Sacré-Cœur")).toEqual(["Sacré-Cœur", "above"]);
    expect(table).toEqual([
      ["Eiffel Tower", "below"],
      ["Louvre", "left"],
      ["Notre-Dame", "lower-right"],
      ["Sacré-Cœur", "above"],
      ["Panthéon", "below"],
      ["Musée d'Orsay", "lower-right"],
      ["Luxembourg Gardens", "below"],
      ["Sainte-Chapelle", "left"],
      ["Grand Palais", "left"],
      ["Place Vendôme", "left"],
      ["Buttes-Chaumont Park", "above"],
      ["Jardin des Plantes", "right"],
      ["La Villette Park", "right"],
      ["Palais de Chaillot", "lower-right"],
      ["Montsouris Park", "left"],
      ["Stade de France", "right"],
      ["Bois de Boulogne", "left"],
      ["Bois de Vincennes", "right"],
      ["Parc des Princes", "lower-left"],
      ["Basilica of Saint-Denis", "left"],
    ]);
  });

  it("the Anvers map card: the marker keeps the ring's 16 px more, its badge 3 px off every dot, its label clear of every name and dot (AC 5)", () => {
    const frame = { width: 390, height: 340 };
    const { labels, lay } = anvers(frame);
    const ring = markRect({ c: toScreen(lay, frame, at("Anvers")), diameter: 26 });
    const grown = (r: Rect, by: number) => ({
      x: r.x - by,
      y: r.y - by,
      width: r.width + 2 * by,
      height: r.height + 2 * by,
    });
    const overlaps = (p: Rect, q: Rect) =>
      p.x < q.x + q.width && q.x < p.x + p.width && p.y < q.y + q.height && q.y < p.y + p.height;
    const names = labels.names.map((n) => labelAt(n, lay, frame));
    const dot = placeSize(PLACE_DOT, lay.zoom);
    for (const place of labels.places) {
      const { marker, label } = landmarkAt(place, lay, frame);
      expect(overlaps(grown(marker, 4), grown(ring, 16))).toBe(false);
      for (const n of names) expect(overlaps(grown(marker, 4), n)).toBe(false);
      expect(overlaps(grown(label, 4), grown(ring, 16))).toBe(false);
      for (const n of names) expect(overlaps(grown(label, 4), n)).toBe(false);
      for (const s of map.stations) {
        const c = toScreen(lay, frame, s);
        expect(overlaps(grown(marker, LANDMARK_MARKER_HALO + LANDMARK_DOT_ROOM), markRect({ c, diameter: dot }))).toBe(
          false,
        );
        expect(overlaps(label, markRect({ c, diameter: dot + 2 * PLACE_DOT_CLEARANCE }))).toBe(false);
      }
    }
  });
});

describe("a landmark fades as one unit (spec 066 decision 8, AC 14)", () => {
  /** A place card's frame (342 × 480, its 40 px fades) at 3×. */
  const faded = { ...frame, fades: placeFades };
  const view: Viewport = { zoom: 3, center: { x: 0, y: 0 } };
  /** A landmark with its marker centred on `c` (px at `view`) and an 80 × 12 name on `side`. */
  const landmark = (c: Point, side: LabelSide): MapLandmark => {
    const anchor = toUnit(view, faded, c);
    const box = labelRect(c, LANDMARK_MARKER, { width: 80, height: 12 }, side);
    return { name: "A", anchor, label: { name: "A", anchor, box: { ...box, x: box.x - c.x, y: box.y - c.y } } };
  };
  const opacity = (l: MapLandmark, fade: "place" | "station" | null, v = view) => {
    const { marker, label } = landmarkAt(l, v, faded);
    return landmarkOpacity([marker, label], faded, fade);
  };

  // A name 10 px into a 40 px fade (30 px from the edge), its marker in the clear area: both at the name's opacity, the
  // place card's straight fade (30 / 40) or the station card's feather (25 % at 20 px, so 0.625), on each side.
  it.each([
    [{ x: 171, y: 54 }, "above"], // name 30…42 from the top
    [{ x: 171, y: 426 }, "below"], // name 438…450, 30 px from the bottom
    [{ x: 122, y: 240 }, "left"], // name 30…110 from the left
    [{ x: 220, y: 240 }, "right"], // name 232…312, 30 px from the right
  ] as [Point, LabelSide][])("a name 10 px into the fade at %o (%s) sets the marker's opacity too", (c, side) => {
    const l = landmark(c, side);
    const marker = landmarkAt(l, view, faded).marker;
    expect(landmarkOpacity([marker], faded, "place")).toBe(1);
    expect(opacity(l, "place")).toBeCloseTo(0.75, 9);
    expect(opacity(l, "station")).toBeCloseTo(0.625, 9);
  });

  it("1 wholly in the clear area or without fades, 0 touching the frame's edge", () => {
    expect(opacity(landmark({ x: 171, y: 240 }, "right"), "place")).toBe(1);
    const top = landmark({ x: 171, y: 24 }, "above"); // name 0…12
    expect(opacity(top, "place")).toBe(0);
    expect(opacity(top, "station")).toBe(0);
    expect(opacity(top, null)).toBe(1);
  });

  it("a pan changes the opacity, never where the marker and name are drawn on the map", () => {
    const l = landmark({ x: 171, y: 74 }, "above"); // name 50…62, clear
    const panned = { ...view, center: { x: 0, y: 20 / pxPerUnit(faded, view.zoom) } }; // name 30…42
    expect(opacity(l, "place")).toBe(1);
    expect(opacity(l, "place", panned)).toBeCloseTo(0.75, 9);
    const before = landmarkAt(l, view, faded);
    const after = landmarkAt(l, panned, faded);
    for (const key of ["marker", "label"] as const) {
      expect(after[key].x).toBeCloseTo(before[key].x, 9);
      expect(after[key].y).toBeCloseTo(before[key].y - 20, 9);
      expect([after[key].width, after[key].height]).toEqual([before[key].width, before[key].height]);
    }
  });
});
