import { describe, expect, it } from "vitest";
import {
  chaikin,
  extent,
  GEO_MIN_LAKE,
  GEO_MIN_RIVER,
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
import type { AreaMap } from "../src/lib/types";

const france = franceJson as AreaMap;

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

  it("land: snapped, simplified and smoothed; collapsed rings and islands under GEO_MIN_ISLAND pt left out", () => {
    const island = [0, 0, 0.1, 0, 0.1, 0.1, 0, 0.1];
    const speck = [0, 0, 0.001, 0, 0.001, 0.001];
    const islet = [0.6, 0.6, 0.606, 0.6, 0.606, 0.606, 0.6, 0.606]; // 6 pt across
    const [ring, ...rest] = shapeLand([island, speck, islet], unitsPerPt);
    expect(rest).toEqual([]);
    expect(ring!.length).toBe(4 * 2 * 8);
    expect(extent(ring!)).toBeGreaterThan(0.05);
  });

  it("land: a staircase of one-cell steps becomes one segment before smoothing", () => {
    // A right triangle whose 100 pt hypotenuse is a staircase of 6 pt steps: 3 corners, so 3 × 8 points.
    const stairs: number[] = [];
    for (let i = 0; i <= 16; i++) stairs.push(i * 0.006, i * 0.006, (i + 1) * 0.006, i * 0.006);
    const triangle = [...stairs, 0.102, 0.102, 0, 0.102];
    const [ring] = shapeLand([triangle], unitsPerPt);
    expect(ring!.length).toBe(3 * 2 * 8);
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
