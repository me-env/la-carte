// Soft maps everywhere (spec 057): the tall place card's clear area and slot cap (decision 2, design notes N1; ACs 2–4)
// and the city base in the metro language (decision 3; ACs 8, 9), on 051a's Paris map. iOS checks the same numbers.
import { describe, expect, it } from "vitest";
import { cityBaseCache, extent, GEO_MIN_LAKE, GEO_SHORE, shapeCityBase, zoomBucket } from "../src/lib/geoShape";
import {
  clampViewport,
  fittedViewport,
  framing,
  mapSlot,
  placeLabels,
  PLACE_FRAME_MARGIN,
  PLACE_MAX_ZOOM,
  pxPerUnit,
  stationNamed,
  tallFades,
  toScreen,
  toUnit,
  type Frame,
} from "../src/lib/placeMap";
import { mapMetrics, type Point, type Rect } from "../src/lib/transitMap";
import type { NetworkMap } from "../src/lib/types";
import parisNetworkMap from "./fixtures/place/paris-network-map.json";

const map = parisNetworkMap as unknown as NetworkMap;

/** A tall frame with 056's fades (`wide`: `md` and up, the 128 px top fade). */
const tall = (width: number, height: number, wide = false): Frame => ({
  width,
  height,
  fades: tallFades(width, wide),
});
const within = (p: Point, r: Rect, margin = 0) =>
  p.x >= r.x + margin - 1e-9 &&
  p.x <= r.x + r.width - margin + 1e-9 &&
  p.y >= r.y + margin - 1e-9 &&
  p.y <= r.y + r.height - margin + 1e-9;
const boxWithin = (box: Rect, r: Rect) =>
  within({ x: box.x, y: box.y }, r) && within({ x: box.x + box.width, y: box.y + box.height }, r);

describe("the slot cap (AC 3, design notes N1): the four worked examples", () => {
  it("1600 × 700 (fades 80 / 80, fadeX 112): s 270, width capped to 864, height uncapped, all fades nominal", () => {
    const frame = tall(1600, 700);
    expect(frame.fades).toEqual({ top: 80, right: 112, bottom: 80, left: 112 });
    const { s, slot, fades } = mapSlot(frame);
    expect(s).toBeCloseTo(270, 9);
    expect(slot.width).toBeCloseTo(864, 9);
    expect(slot.x).toBeCloseTo((1600 - 864) / 2, 9);
    expect([slot.y, slot.height]).toEqual([0, 700]);
    expect(fades).toEqual(frame.fades);
  });

  it("390 × 500 (fades 80 / 80 / 48): s 147, width uncapped, height capped to 470.4, fades stay 80", () => {
    const frame = tall(390, 500);
    expect(frame.fades).toEqual({ top: 80, right: 48, bottom: 80, left: 48 });
    const { s, slot, fades } = mapSlot(frame);
    expect(s).toBeCloseTo(147, 9);
    expect([slot.x, slot.width]).toEqual([0, 390]);
    expect(slot.height).toBeCloseTo(470.4, 9);
    expect(fades).toEqual(frame.fades);
  });

  it("390 × 440: uncapped both ways", () => {
    const { slot, fades } = mapSlot(tall(390, 440));
    expect(slot).toEqual({ x: 0, y: 0, width: 390, height: 440 });
    expect(fades).toEqual({ top: 80, right: 48, bottom: 80, left: 48 });
  });

  it("640 × 420 with the 128 px top fade: s 106, slot 339.2 × 339.2, all four fades 63.6 (0.6·s)", () => {
    const frame = tall(640, 420, true);
    expect(frame.fades).toEqual({ top: 128, right: 64, bottom: 80, left: 64 });
    const { s, slot, fades, clear } = mapSlot(frame);
    expect(s).toBeCloseTo(106, 9);
    expect(slot.width).toBeCloseTo(339.2, 9);
    expect(slot.height).toBeCloseTo(339.2, 9);
    for (const fade of Object.values(fades)) expect(fade).toBeCloseTo(63.6, 9);
    // The clear area still holds −1…1: 2·s across.
    expect(clear.width).toBeCloseTo(212, 9);
    expect(clear.height).toBeCloseTo(212, 9);
  });

  it("a frame without fades (052's square, 056's maps) is its own slot, fitted on its centre", () => {
    expect(mapSlot({ width: 340, height: 340 })).toEqual({
      s: 170,
      center: { x: 170, y: 170 },
      slot: { x: 0, y: 0, width: 340, height: 340 },
      fades: { top: 0, right: 0, bottom: 0, left: 0 },
      clear: { x: 0, y: 0, width: 340, height: 340 },
    });
  });
});

describe("the visible slot never shows past ±1.6 units (AC 3, N1.4)", () => {
  const frames = [tall(1600, 700), tall(390, 500), tall(390, 440), tall(640, 420, true), tall(1280, 700, true)];
  const zooms = [1, 1.3, 2, 4, 9, PLACE_MAX_ZOOM];
  const pans = [-3, -1, 0, 0.4, 3];

  it("at 1× and at any zoom and pan, each corner of the slot is within the base", () => {
    for (const frame of frames) {
      const { slot } = mapSlot(frame);
      const corners = [
        { x: slot.x, y: slot.y },
        { x: slot.x + slot.width, y: slot.y + slot.height },
      ];
      for (const zoom of zooms)
        for (const x of pans)
          for (const y of pans) {
            const view = clampViewport({ zoom, center: { x, y } }, frame);
            for (const corner of corners) {
              const u = toUnit(view, frame, corner);
              expect(Math.abs(u.x), `${frame.width}×${frame.height} at ${zoom}×`).toBeLessThanOrEqual(1.6 + 1e-9);
              expect(Math.abs(u.y), `${frame.width}×${frame.height} at ${zoom}×`).toBeLessThanOrEqual(1.6 + 1e-9);
            }
          }
    }
  });

  it("nothing pans at 1×: the fitted view", () => {
    for (const frame of frames)
      expect(clampViewport({ zoom: 1, center: { x: 0.5, y: -0.5 } }, frame)).toEqual(fittedViewport);
  });
});

describe("the fitted view (AC 2): every station dot in the clear area", () => {
  it.each([
    ["390 × 500", tall(390, 500)],
    ["1280 × 700, top fade 128", tall(1280, 700, true)],
  ])("%s", (_, frame) => {
    const { clear } = mapSlot(frame);
    for (const station of map.stations)
      expect(within(toScreen(fittedViewport, frame, station), clear), station.name).toBe(true);
  });
});

describe("the reveal in the clear area (AC 4): Châtelet, a far pick", () => {
  const answer = stationNamed(map, "Châtelet")!;
  const pick = stationNamed(map, "La Défense")!;
  /** A label's box: 8 px a letter, one 18 px line. */
  const measure = (name: string) => ({ width: 8 * name.length, height: 18 });

  it.each([
    ["390 × 500", tall(390, 500)],
    ["1280 × 700, top fade 128", tall(1280, 700, true)],
    ["640 × 420, top fade 128", tall(640, 420, true)],
  ])("%s: answer and pick 44 px inside it, both names inside it", (_, frame) => {
    const { clear } = mapSlot(frame);
    const view = framing(fittedViewport, frame, answer, pick);
    const [a, p] = [toScreen(view, frame, answer), toScreen(view, frame, pick)];
    expect(within(a, clear, PLACE_FRAME_MARGIN)).toBe(true);
    expect(within(p, clear, PLACE_FRAME_MARGIN)).toBe(true);
    const labels = placeLabels(map, [], view, frame, measure, {
      answer: { c: a, diameter: mapMetrics.target, size: measure(answer.name) },
      pick: { c: p, diameter: 22, size: measure(pick.name) },
    });
    expect(boxWithin(labels.answer!, clear)).toBe(true);
    expect(boxWithin(labels.pick!, clear)).toBe(true);
  });
});

describe("the city base (AC 8): the shared Paris fixture at buckets 1, 4 and 16", () => {
  // Points per unit: the 390 × 500 place card's fitted scale (s = 147) times the bucket.
  const unitsPerPt = (bucket: number) => 1 / (147 * bucket);
  const rings = (polygons: number[][][]) => polygons.flat();
  const points = (polygons: number[][][]) => rings(polygons).reduce((sum, ring) => sum + ring.length / 2, 0);

  it.each([1, 4, 16])("bucket %i: rings under 12 pt across, water and parks, change nothing", (bucket) => {
    const u = unitsPerPt(bucket);
    const big = (polygons: number[][][]) =>
      polygons.map((polygon) => polygon.filter((ring) => extent(ring) >= GEO_MIN_LAKE * u));
    const small = rings([...map.base.water, ...map.base.parks]).filter((ring) => extent(ring) < GEO_MIN_LAKE * u);
    expect(small.length).toBeGreaterThan(0);
    expect(shapeCityBase({ water: big(map.base.water), parks: big(map.base.parks) }, u, 1.6)).toEqual(
      shapeCityBase(map.base, u, 1.6),
    );
  });

  // The counts iOS must match (polygons, rings, points), water then parks.
  it.each([
    [1, [17, 25, 4080], [39, 39, 536]],
    [4, [86, 123, 14852], [242, 246, 5081]],
    [16, [117, 206, 38808], [269, 293, 15919]],
  ])("bucket %i: water %j, parks %j", (bucket, water, parks) => {
    const shaped = shapeCityBase(map.base, unitsPerPt(bucket), 1.6);
    expect([shaped.water.length, rings(shaped.water).length, points(shaped.water)]).toEqual(water);
    expect([shaped.parks.length, rings(shaped.parks).length, points(shaped.parks)]).toEqual(parks);
  });

  it("the shore's clip is the base's band inset by the shore's width (N2)", () => {
    expect(shapeCityBase(map.base, 0.002, 1.6).shoreClip).toBeCloseTo(1.6 - GEO_SHORE * 0.002, 12);
    expect(shapeCityBase(map.base, 1 / 150, 1.14).shoreClip).toBeCloseTo(1.14 - GEO_SHORE / 150, 12);
  });
});

describe("shapes rebuilt per zoom bucket only (AC 9)", () => {
  it("zooming within a half octave reuses them; crossing into the next rebuilds them once", () => {
    const frame = tall(390, 500);
    const shapes = cityBaseCache();
    const at = (zoom: number) => shapes(map.base, 1 / pxPerUnit(frame, zoomBucket(zoom)), 1.6);
    const first = at(1);
    for (const zoom of [1.05, 1.1, 1.18]) expect(at(zoom)).toBe(first);
    const next = at(1.2);
    expect(next).not.toBe(first);
    for (const zoom of [1.3, 1.5, 1.68]) expect(at(zoom)).toBe(next);
  });

  it("another base or band is shaped anew", () => {
    const shapes = cityBaseCache();
    const first = shapes(map.base, 0.005, 1.6);
    expect(shapes(map.base, 0.005, 1.14)).not.toBe(first);
    expect(shapes({ ...map.base }, 0.005, 1.14)).not.toBe(first);
  });
});
