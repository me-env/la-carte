import { describe, expect, it } from "vitest";
import {
  chaikin,
  extent,
  GEO_GRID,
  GEO_MIN_LAKE,
  GEO_MIN_RIVER,
  GEO_SMOOTHING,
  joinLines,
  lineLength,
  shapeLake,
  shapeLand,
  shapeLines,
  simplify,
  snapRing,
  zoomBucket,
} from "../src/lib/geoShape";
import franceJson from "./fixtures/geo/france.json";
import worldJson from "./fixtures/geo/world.json";
import cardsJson from "./fixtures/geo/cards.json";
import { startViewport } from "../src/lib/geoMap";
import { pxPerUnit } from "../src/lib/placeMap";
import type { AreaMap, Card } from "../src/lib/types";

const france = franceJson as AreaMap;
const world = worldJson as AreaMap;
const tokyo = (cardsJson as unknown as Card[]).find((card) => card.geo?.map === "world");

/** A ring's points as a set of "x,y" strings (start and direction don't matter). */
const pointSet = (flat: number[]) => new Set(flat.flatMap((_, i) => (i % 2 ? [] : [`${flat[i]},${flat[i + 1]}`])));
const rotated = (flat: number[], by: number) => [...flat.slice(2 * by), ...flat.slice(0, 2 * by)];
const reversed = (flat: number[]) =>
  flat.flatMap((_, i) => (i % 2 ? [] : [flat[flat.length - 2 - i]!, flat[flat.length - 1 - i]!]));
const cellsFlat = (cells: [number, number][]) => cells.flat();

describe("zoomBucket", () => {
  it("rounds the zoom to a half octave", () => {
    expect(zoomBucket(1)).toBe(1);
    expect(zoomBucket(1.1)).toBe(1);
    expect(zoomBucket(1.3)).toBeCloseTo(Math.SQRT2);
    expect(zoomBucket(3)).toBeCloseTo(2 * Math.SQRT2);
    expect(zoomBucket(3.9)).toBe(4);
  });
});

describe("measures", () => {
  it("extent is the larger side of the box; length sums the segments", () => {
    expect(extent([0, 0, 3, 1, 1, 2])).toBe(3);
    expect(lineLength([0, 0, 3, 4, 3, 10])).toBe(11);
  });
});

describe("joinLines", () => {
  it("chains fragments whose ends meet, turning a fragment round when needed", () => {
    const joined = joinLines([
      [2, 0, 3, 0],
      [0, 0, 1, 0, 2, 0],
      [4, 0, 3, 0], // backwards
      [10, 10, 11, 11], // apart
    ]);
    expect(joined).toHaveLength(2);
    const long = joined.find((line) => line.length > 4)!;
    expect([long, reversed(long)]).toContainEqual([0, 0, 1, 0, 2, 0, 3, 0, 4, 0]);
    expect(joined).toContainEqual([10, 10, 11, 11]);
  });

  it("joins France's border fragments into far fewer lines, keeping every point", () => {
    const joined = joinLines(france.borders);
    expect(joined.length).toBeLessThan(france.borders.length / 4);
    const points = (lines: number[][]) => lines.reduce((sum, flat) => sum + flat.length / 2, 0);
    // Each join drops the one shared point.
    expect(points(joined)).toBe(points(france.borders) - (france.borders.length - joined.length));
  });
});

describe("simplify", () => {
  it("drops points within the tolerance, keeps the ends and the far ones", () => {
    expect(simplify([0, 0, 1, 0.1, 2, -0.1, 3, 0], 0.5)).toEqual([0, 0, 3, 0]);
    expect(simplify([0, 0, 1, 2, 2, 0], 0.5)).toEqual([0, 0, 1, 2, 2, 0]);
    expect(simplify([0, 0, 1, 1], 5)).toEqual([0, 0, 1, 1]);
  });
});

describe("chaikin", () => {
  it("an open line: each segment's quarter points, the ends kept", () => {
    expect(chaikin([0, 0, 4, 0, 4, 4], false, 1)).toEqual([0, 0, 1, 0, 3, 0, 4, 1, 4, 3, 4, 4]);
  });

  it("a closed ring: twice the points per pass, the same set whatever the start or direction", () => {
    const square = [0, 0, 4, 0, 4, 4, 0, 4];
    const once = chaikin(square, true, 1);
    expect(once).toHaveLength(16);
    expect(chaikin(square, true, 3)).toHaveLength(8 * 8);
    expect(pointSet(chaikin(rotated(square, 1), true, 3))).toEqual(pointSet(chaikin(square, true, 3)));
    expect(pointSet(chaikin(reversed(square), true, 3))).toEqual(pointSet(chaikin(square, true, 3)));
  });
});

describe("snapRing", () => {
  it("snaps to the grid and drops repeats", () => {
    expect(snapRing([0.1, 0, 0.2, 0.1, 10.2, 0, 10, 9.8, 0, 10.1], 1)).toEqual([
      [0, 0],
      [10, 0],
      [10, 10],
      [0, 10],
    ]);
  });

  it("folds spikes back, also across the ring's start", () => {
    const square = [0, 0, 10, 0, 10, 10, 0, 10];
    const spiked = [0, 0, 5, 0, 5, -3, 5, 0, 10, 0, 10, 10, 0, 10];
    expect(snapRing(spiked, 1)).toEqual(snapRing(square, 1));
    for (let by = 0; by < 7; by++)
      expect(pointSet(cellsFlat(snapRing(rotated(spiked, by), 1)))).toEqual(pointSet(square));
  });

  it("thins a one-cell staircase and drops points on a straight run, keeps real corners", () => {
    const stairs = [0, 0, 2, 0, 3, 0, 3, 1, 4, 1, 4, 2, 5, 2, 5, 3, 6, 3, 6, 10, 0, 10];
    expect(snapRing(stairs, 1)).toEqual([
      [0, 0],
      [3, 0],
      [6, 3],
      [6, 10],
      [0, 10],
    ]);
  });

  it("is empty when the ring collapses", () => {
    expect(snapRing([0, 0, 0.2, 0, 0.2, 0.2], 1)).toEqual([]);
    expect(snapRing([0, 0, 3, 0, 0, 0], 1)).toEqual([]);
  });

  it("a ring comes out the same whatever its start and direction", () => {
    const ring = france.land.map((polygon) => polygon[0]!).sort((a, b) => b.length - a.length)[0]!;
    const grid = 0.004;
    const expected = pointSet(cellsFlat(snapRing(ring, grid)));
    expect(expected.size).toBeGreaterThan(20);
    for (const by of [1, 17, 300]) expect(pointSet(cellsFlat(snapRing(rotated(ring, by), grid)))).toEqual(expected);
    expect(pointSet(cellsFlat(snapRing(reversed(ring), grid)))).toEqual(expected);
  });
});

describe("shaping for the zoom", () => {
  const unitsPerPt = 0.001;

  it("land: snapped and smoothed, then its flattest points thinned; a ring the snap collapses left out", () => {
    const speck = [0, 0, 0.001, 0, 0.001, 0.001];
    const islet = [0.6, 0.6, 0.606, 0.6, 0.606, 0.606, 0.6, 0.606]; // 6 pt across: still 4 cells, kept
    expect(shapeLand([speck, islet], unitsPerPt)).toHaveLength(1);
    // France's mainland at about its start (0.004 units a point).
    const mainland = france.land.map((polygon) => polygon[0]!).sort((a, b) => b.length - a.length)[0]!;
    const [shaped] = shapeLand([mainland], 0.004 / GEO_GRID);
    const grid = 0.004;
    const smooth = chaikin(
      snapRing(mainland, grid).flatMap(([x, y]) => [x * grid, y * grid]),
      true,
      GEO_SMOOTHING,
    );
    // Only points of the smoothed ring, under half of them, its size unchanged.
    const all = pointSet(smooth);
    expect([...pointSet(shaped!)].every((p) => all.has(p))).toBe(true);
    expect(shaped!.length).toBeLessThan(smooth.length / 2);
    expect(extent(shaped!)).toBeCloseTo(extent(smooth), 9);
  });

  it(`land: an island GEO_MIN_ISLAND pt across or more is kept even when the snap collapses it`, () => {
    const sliver = [0, 0, 0.03, 0, 0.03, 0.001, 0, 0.001]; // 30 × 1 pt: one row of cells
    const splinter = [0, 0, 0.008, 0, 0.008, 0.001, 0, 0.001]; // 8 × 1 pt
    expect(snapRing(sliver, GEO_GRID * unitsPerPt)).toEqual([]);
    const shaped = shapeLand([sliver, splinter], unitsPerPt);
    expect(shaped).toHaveLength(1);
    expect(extent(shaped[0]!)).toBeGreaterThan(0.02);
  });

  it("land: Japan's main islands survive at Tokyo's start, phone and desktop, and at every zoom in", () => {
    // Rings by their bounds (lon, lat): Hokkaido, Honshu, Shikoku, Kyushu.
    const islands = {
      hokkaido: [139.8, 145.8, 41.4, 45.5],
      honshu: [130.9, 142, 33.5, 41.5],
      shikoku: [132, 134.7, 32.8, 34.4],
      kyushu: [129.6, 132, 31, 33.9],
    };
    const ring = ([west, east, south, north]: number[]) =>
      world.land.find((polygon) => {
        const flat = polygon[0]!;
        const lons = flat.filter((_, i) => i % 2 === 0).map((x) => x * world.deg_per_unit);
        const lats = flat.filter((_, i) => i % 2 === 1).map((y) => -y * world.deg_per_unit);
        const near = (a: number, b: number) => Math.abs(a - b) < 0.1;
        return (
          near(Math.min(...lons), west!) &&
          near(Math.max(...lons), east!) &&
          near(Math.min(...lats), south!) &&
          near(Math.max(...lats), north!)
        );
      })!;
    const start = startViewport(tokyo!.geo!.start, world.max_zoom);
    for (const frame of [
      { width: 342, height: 470 },
      { width: 390, height: 560 },
      { width: 1040, height: 700 },
    ])
      for (let zoom = start.zoom; zoom <= world.max_zoom; zoom *= Math.SQRT2) {
        const unitsPerPt = 1 / pxPerUnit(frame, zoomBucket(zoom));
        for (const [name, bounds] of Object.entries(islands))
          expect(shapeLand(ring(bounds), unitsPerPt), `${name} at ${frame.width} px, zoom ${zoom}`).toHaveLength(1);
      }
  });

  it("lines: river pieces shorter than GEO_MIN_RIVER pt dropped, the rest simplified and smoothed", () => {
    const short = [0, 0, (GEO_MIN_RIVER - 1) * unitsPerPt, 0];
    const long = [0, 0, 0.02, 0.001, 0.04, 0, 0.06, 0.03];
    const shaped = shapeLines([short, long], unitsPerPt, GEO_MIN_RIVER);
    expect(shaped).toHaveLength(1);
    // The 1 pt wobble is gone: 3 points, smoothed three times (3 → 6 → 12 → 24 points).
    expect(shaped[0]).toHaveLength(48);
    expect(shaped[0]!.slice(0, 2)).toEqual([0, 0]);
    expect(shaped[0]!.slice(-2)).toEqual([0.06, 0.03]);
  });

  it("lakes: rings under GEO_MIN_LAKE pt across dropped", () => {
    const pond = [0, 0, (GEO_MIN_LAKE - 1) * unitsPerPt, 0, 0, (GEO_MIN_LAKE - 1) * unitsPerPt];
    const lake = [0, 0, 0.05, 0, 0.05, 0.05, 0, 0.05];
    expect(shapeLake([lake, pond], unitsPerPt)).toHaveLength(1);
  });
});
