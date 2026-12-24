// Soft maps everywhere (spec 057): the tall place card's fades and clear area (decision 2, design notes N4, N8; ACs 2–4)
// and the city base in the metro language (decision 3; ACs 8, 9), on 051a's Paris map. iOS checks the same numbers.
import { describe, expect, it } from "vitest";
import { cityBaseCache, extent, GEO_MIN_LAKE, shapeCityBase, zoomBucket } from "../src/lib/geoShape";
import {
  clampViewport,
  fittedViewport,
  framing,
  mapSlot,
  placeLabels,
  PLACE_BASE_CLEAR,
  PLACE_BASE_REACH,
  PLACE_FADE_FRACTION,
  PLACE_FADE_MIN,
  PLACE_MAX_ZOOM,
  pxPerUnit,
  revealMargin,
  stationNamed,
  tallFades,
  toScreen,
  toUnit,
  visiblePlaces,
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

describe("the frame's fades and scale (AC 3, design notes N4, N8: no slot cap)", () => {
  it.each([
    ["1600 × 700", tall(1600, 700), [80, 112, 80, 112], 270],
    ["390 × 500", tall(390, 500), [80, 48, 80, 48], 147],
    ["390 × 440", tall(390, 440), [79.2, 48, 79.2, 48], 140.8],
    ["640 × 420 on md (top would be 128)", tall(640, 420, true), [75.6, 64, 75.6, 64], 134.4],
    ["640 × 273 on md", tall(640, 273, true), [49.14, 64, 49.14, 64], 87.36],
  ])("%s: fades %j, s %d, the clear area the whole frame inset by them", (_, frame, [top, right, bottom, left], s) => {
    const slot = mapSlot(frame);
    expect(slot.s).toBeCloseTo(s, 9);
    expect(slot.fades.top).toBeCloseTo(top!, 9);
    expect(slot.fades.right).toBeCloseTo(right!, 9);
    expect(slot.fades.bottom).toBeCloseTo(bottom!, 9);
    expect(slot.fades.left).toBeCloseTo(left!, 9);
    expect(slot.clear.x).toBeCloseTo(left!, 9);
    expect(slot.clear.y).toBeCloseTo(top!, 9);
    expect(slot.clear.width).toBeCloseTo(frame.width - left! - right!, 9);
    expect(slot.clear.height).toBeCloseTo(frame.height - top! - bottom!, 9);
  });

  it("640 × 273 on md: the reveal margin is 43.68", () => {
    expect(revealMargin(mapSlot(tall(640, 273, true)).clear)).toBeCloseTo(43.68, 9);
  });

  it("a top or bottom fade never shrinks under 24 px, and a tall frame keeps 80 / 80", () => {
    expect(PLACE_FADE_FRACTION).toBe(0.18);
    expect(PLACE_FADE_MIN).toBe(24);
    // 1600 × 130: 0.18 · 130 = 23.4, so 24.
    const { fades } = mapSlot(tall(1600, 130));
    expect([fades.top, fades.bottom]).toEqual([24, 24]);
    expect(mapSlot(tall(390, 445)).fades.top).toBe(80);
  });

  it("a frame without fades (052's square, 056's maps) is its own clear area, fitted on its centre", () => {
    expect(mapSlot({ width: 340, height: 340 })).toEqual({
      s: 170,
      center: { x: 170, y: 170 },
      fades: { top: 0, right: 0, bottom: 0, left: 0 },
      clear: { x: 0, y: 0, width: 340, height: 340 },
    });
  });

  it("the base fades to the paper from ±1.2 to ±1.6 units (N8)", () => {
    expect([PLACE_BASE_CLEAR, PLACE_BASE_REACH]).toEqual([1.2, 1.6]);
  });
});

describe("the pan clamp on the whole frame (AC 3, N8)", () => {
  const frames = [tall(1600, 700), tall(390, 500), tall(640, 273, true)];

  it("at any zoom and pan the frame shows nothing it doesn't show at 1×", () => {
    for (const frame of frames) {
      const corners = [
        { x: 0, y: 0 },
        { x: frame.width, y: frame.height },
      ];
      const at1 = corners.map((c) => toUnit(fittedViewport, frame, c));
      for (const zoom of [1.3, 4, PLACE_MAX_ZOOM])
        for (const x of [-3, 0, 3])
          for (const y of [-3, 0, 3]) {
            const view = clampViewport({ zoom, center: { x, y } }, frame);
            const [lo, hi] = corners.map((c) => toUnit(view, frame, c)) as [Point, Point];
            expect(lo.x).toBeGreaterThanOrEqual(at1[0]!.x - 1e-9);
            expect(lo.y).toBeGreaterThanOrEqual(at1[0]!.y - 1e-9);
            expect(hi.x).toBeLessThanOrEqual(at1[1]!.x + 1e-9);
            expect(hi.y).toBeLessThanOrEqual(at1[1]!.y + 1e-9);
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
    ["1280 × 700 on md (fades 126 / 80 / 112)", tall(1280, 700, true)],
    ["640 × 273 on md (fades 49.14 / 49.14 / 64)", tall(640, 273, true)],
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
    ["390 × 500", tall(390, 500), 44],
    ["1280 × 700 on md", tall(1280, 700, true), 44],
    ["640 × 420 on md", tall(640, 420, true), 44],
    ["640 × 273 on md", tall(640, 273, true), 43.68],
  ])("%s: answer and pick the reveal margin inside it, zoom ≥ 1, both names inside it", (_, frame, m) => {
    const { clear } = mapSlot(frame);
    expect(revealMargin(clear)).toBeCloseTo(m, 9);
    const view = framing(fittedViewport, frame, answer, pick);
    expect(view.zoom).toBeGreaterThanOrEqual(1);
    const [a, p] = [toScreen(view, frame, answer), toScreen(view, frame, pick)];
    expect(within(a, clear, m - 1e-9)).toBe(true);
    expect(within(p, clear, m - 1e-9)).toBe(true);
    const labels = placeLabels(map, [], view, frame, measure, {
      answer: { c: a, diameter: mapMetrics.target, size: measure(answer.name) },
      pick: { c: p, diameter: 22, size: measure(pick.name) },
    });
    expect(boxWithin(labels.answer!, clear)).toBe(true);
    expect(boxWithin(labels.pick!, clear)).toBe(true);
  });

  it("640 × 273 on md: a near pick (0.02 units) zooms in past 1×, answer and pick ≥ 20 px apart", () => {
    const frame = tall(640, 273, true);
    const near = { x: answer.x + 0.02, y: answer.y };
    const view = framing(fittedViewport, frame, answer, near);
    expect(view.zoom).toBeGreaterThan(1);
    const [a, p] = [toScreen(view, frame, answer), toScreen(view, frame, near)];
    expect(Math.hypot(a.x - p.x, a.y - p.y)).toBeGreaterThanOrEqual(20);
  });
});

describe("landmarks in the fades (N10): inside the frame inset by 24 px, not the clear area", () => {
  const frame = tall(390, 500);
  const place = map.base.places[0]!;
  const alone = { ...map, stations: [], base: { ...map.base, places: [place] } } as NetworkMap;
  const size = { width: 60, height: 12 };
  /** The landmarks kept with the place's centre drawn at `at`, at 4× (unclamped: only the label rule is tested). */
  const keptAt = (at: Point) => {
    const { s: k, center: c } = mapSlot(frame);
    const view = { zoom: 4, center: { x: place.x - (at.x - c.x) / (4 * k), y: place.y - (at.y - c.y) / (4 * k) } };
    return visiblePlaces(alone, [], view, frame, () => size);
  };

  it("kept in the top fade (centre 40 px down, its box 34 px from the edge), dropped 23 px from it", () => {
    expect(mapSlot(frame).fades.top).toBe(80);
    expect(keptAt({ x: 195, y: 40 }).map((p) => p.name)).toEqual([place.name]);
    expect(keptAt({ x: 195, y: 6 + PLACE_FADE_MIN - 1 })).toEqual([]);
  });

  it("kept in a side fade (centre 60 px in, box 30 px from the edge)", () => {
    expect(keptAt({ x: 60, y: 250 }).map((p) => p.name)).toEqual([place.name]);
    expect(keptAt({ x: 30 + PLACE_FADE_MIN - 1, y: 250 })).toEqual([]);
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
    expect(shapeCityBase({ water: big(map.base.water), parks: big(map.base.parks) }, u)).toEqual(
      shapeCityBase(map.base, u),
    );
  });

  // The counts iOS must match (polygons, rings, points), water then parks.
  it.each([
    [1, [17, 25, 4080], [39, 39, 536]],
    [4, [86, 123, 14852], [242, 246, 5081]],
    [16, [117, 206, 38808], [269, 293, 15919]],
  ])("bucket %i: water %j, parks %j", (bucket, water, parks) => {
    const shaped = shapeCityBase(map.base, unitsPerPt(bucket));
    expect([shaped.water.length, rings(shaped.water).length, points(shaped.water)]).toEqual(water);
    expect([shaped.parks.length, rings(shaped.parks).length, points(shaped.parks)]).toEqual(parks);
  });
});

describe("shapes rebuilt per zoom bucket only (AC 9)", () => {
  it("zooming within a half octave reuses them; crossing into the next rebuilds them once", () => {
    const frame = tall(390, 500);
    const shapes = cityBaseCache();
    const at = (zoom: number) => shapes(map.base, 1 / pxPerUnit(frame, zoomBucket(zoom)));
    const first = at(1);
    for (const zoom of [1.05, 1.1, 1.18]) expect(at(zoom)).toBe(first);
    const next = at(1.2);
    expect(next).not.toBe(first);
    for (const zoom of [1.3, 1.5, 1.68]) expect(at(zoom)).toBe(next);
  });

  it("another base is shaped anew", () => {
    const shapes = cityBaseCache();
    const first = shapes(map.base, 0.005);
    expect(shapes({ ...map.base }, 0.005)).not.toBe(first);
  });
});
