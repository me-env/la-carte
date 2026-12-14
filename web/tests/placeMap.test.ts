// The place map's pure model (spec 051 decisions 5–7, AC 22, design notes "Size curve"): fitted transform, zoom at an
// anchor, clamping, the hit test, the reveal framing and the result text, on 051a's Paris map. The tap table is the
// one iOS checks too (same frame, same points, same answers).
import { describe, expect, it } from "vitest";
import {
  clampViewport,
  distanceKm,
  fittedViewport,
  framing,
  hitTest,
  panBy,
  PLACE_DOT,
  PLACE_MAX_ZOOM,
  PLACE_STROKE,
  placeSize,
  placeStrokes,
  resultText,
  revealLabels,
  stationNamed,
  toScreen,
  toUnit,
  visiblePlaces,
  wheelZoom,
  zoomAt,
  zoomText,
  type Viewport,
} from "../src/lib/placeMap";
import type { NetworkMap } from "../src/lib/types";
import parisNetworkMap from "./fixtures/place/paris-network-map.json";

const map = parisNetworkMap as unknown as NetworkMap;
/** A phone's map frame (390 px window, 24 px margins). */
const frame = { width: 342, height: 480 };
const at = (name: string) => stationNamed(map, name)!;
const near = (a: { x: number; y: number }, b: { x: number; y: number }) => {
  expect(a.x).toBeCloseTo(b.x, 6);
  expect(a.y).toBeCloseTo(b.y, 6);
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
    const pick = { c: { x: 140, y: 160 }, diameter: 16, size };
    const labels = revealLabels(frame, answer, pick);
    expect(labels.answer).toEqual({ x: 117, y: 193, ...size });
    // The answer's name is on the right: the pick's goes left, clear of it and of the target.
    expect(labels.pick).toEqual({ x: 68, y: 153, ...size });
    // Left and right would cover the answer's name: the next side that is clear, above the pick.
    expect(revealLabels(frame, answer, { ...pick, c: { x: 140, y: 195 } }).pick).toEqual({ x: 110, y: 169, ...size });
    // Near the right edge the answer's name goes left.
    expect(revealLabels(frame, { ...answer, c: { x: 330, y: 200 } }, null).answer.x).toBe(330 - 17 - 60);
  });
});

describe("drawing", () => {
  it("sizes follow the zoom: 1× → min, 4× → halfway, 16× → max", () => {
    expect([1, 4, 16].map((zoom) => placeSize(PLACE_DOT, zoom))).toEqual([5, 8.5, 12]);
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

  it("landmarks from 3×, minus the card's hidden ones, the later dropped on overlap", () => {
    const measure = () => ({ width: 80, height: 12 });
    expect(visiblePlaces(map, [], { zoom: 2.9, center: { x: 0, y: 0 } }, frame, measure)).toEqual([]);
    const view = { zoom: 3, center: at("Châtelet") };
    const shown = visiblePlaces(map, [], view, frame, measure).map((place) => place.name);
    expect(shown.length).toBeGreaterThan(0);
    expect(shown).toContain("Louvre");
    expect(visiblePlaces(map, ["Louvre"], view, frame, measure).map((place) => place.name)).not.toContain("Louvre");
    const rects = visiblePlaces(map, [], view, frame, measure).map((place) => place.rect);
    for (const [i, r] of rects.entries())
      for (const s of rects.slice(i + 1))
        expect(r.x < s.x + s.width && s.x < r.x + r.width && r.y < s.y + s.height && s.y < r.y + r.height).toBe(false);
  });

  it("a landmark off the frame never hides a visible one near the edge", () => {
    const measure = () => ({ width: 80, height: 12 });
    const view = { zoom: 3, center: { x: 0, y: 0 } };
    const off = toUnit(view, frame, { x: -50, y: 240 }); // label spans x -90…-10: off the frame
    const edge = toUnit(view, frame, { x: 10, y: 240 }); // label spans x -30…50: overlaps `off`'s, partly visible
    const places = [
      { name: "Off", ...off },
      { name: "Edge", ...edge },
    ];
    const edgeMap = { ...map, base: { ...map.base, places } };
    expect(visiblePlaces(edgeMap, [], view, frame, measure).map((place) => place.name)).toEqual(["Edge"]);
  });
});
