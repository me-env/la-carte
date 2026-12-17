// The geo model (spec 056 AC 22, 12, 13, 16): the same numbers as the API's reference (`geo.py`) and iOS `GeoMath`
// on the shared fixtures (`api/tests/fixtures/geo/`, copied to tests/fixtures/geo/): taps.json's (map, frame,
// viewport, tap) → unit point, lat/lon, distance and verdict text, and the cards' start views.
import { describe, expect, it } from "vitest";
import {
  clampGeo,
  distanceText,
  geoPinned,
  geoStrokes,
  geoZoomAt,
  haversineKm,
  hitsPin,
  kmPerUnit,
  locationCardLabel,
  mapLabel,
  mapName,
  pinDistanceKm,
  positionText,
  project,
  resultLine,
  revealed,
  revealViewport,
  GEO_COLUMN_WIDTH,
  GEO_FRAME_MARGIN,
  startViewport,
  unproject,
  verdict,
} from "../src/lib/geoMap";
import { placeSize, PLACE_STROKE, pxPerUnit, toScreen, toUnit, wheelZoom } from "../src/lib/placeMap";
import type { AreaMap, Card } from "../src/lib/types";
import cardsJson from "./fixtures/geo/cards.json";
import distances from "./fixtures/geo/distances.json";
import france from "./fixtures/geo/france.json";
import paris from "./fixtures/geo/paris.json";
import taps from "./fixtures/geo/taps.json";
import world from "./fixtures/geo/world.json";

const maps: Record<string, AreaMap> = { france, paris, world } as Record<string, AreaMap>;
const cards = cardsJson as unknown as Card[];
const [lyon, brest, eiffel, , tokyo] = cards.map((card) => card.geo!);
const frame = { width: 342, height: 470 };

describe("taps.json: the shared tap table", () => {
  it.each(taps.map((row, i) => [i, row] as const))("row %i: unit point, lat/lon, km and verdict", (_, row) => {
    const map = maps[row.map]!;
    const viewport = { zoom: row.viewport.zoom, center: { x: row.viewport.x, y: row.viewport.y } };
    const unit = toUnit(viewport, { width: row.frame.w, height: row.frame.h }, row.tap);
    expect(unit.x).toBeCloseTo(row.unit.x, 6);
    expect(unit.y).toBeCloseTo(row.unit.y, 6);
    const at = unproject(map, unit);
    expect(at.lat).toBeCloseTo(row.lat, 6);
    expect(at.lon).toBeCloseTo(row.lon, 6);
    const km = haversineKm(at, row.target);
    expect(km).toBeCloseTo(row.km, 3);
    expect(verdict(map, km)).toBe(row.verdict);
    expect(pinDistanceKm(map, row.target, unit)).toBeCloseTo(row.km, 3);
  });

  it("covers every map with a right, a close and a far tap", () => {
    for (const id of ["france", "paris", "world"]) {
      const texts = taps.filter((row) => row.map === id).map((row) => row.verdict);
      expect(texts).toContain("Right");
      expect(texts.some((text) => text.startsWith("Close · "))).toBe(true);
      expect(texts.some((text) => /^[\d,.]+ km away$/.test(text))).toBe(true);
    }
  });
});

describe("projection", () => {
  it("project and unproject are inverse; the name card starts on its projected target", () => {
    for (const card of cards) {
      const geo = card.geo!;
      const map = maps[geo.map]!;
      const p = project(map, geo);
      const back = unproject(map, p);
      expect(back.lat).toBeCloseTo(geo.lat, 9);
      expect(back.lon).toBeCloseTo(geo.lon, 9);
      expect(Math.max(Math.abs(p.x), Math.abs(p.y))).toBeLessThanOrEqual(1);
      if (geo.angle === "name") {
        expect(p.x).toBeCloseTo(geo.start.x, 5);
        expect(p.y).toBeCloseTo(geo.start.y, 5);
      }
    }
  });

  it("a place card's target lies 30–60 % of the way from its start centre to the view's edge (decision 7)", () => {
    for (const geo of [lyon!, eiffel!, tokyo!]) {
      const p = project(maps[geo.map]!, geo);
      const d = Math.hypot(p.x - geo.start.x, p.y - geo.start.y) / geo.start.half_width;
      expect(d).toBeGreaterThanOrEqual(0.3 - 1e-4);
      expect(d).toBeLessThanOrEqual(0.6 + 1e-4);
    }
  });

  it("half_width is start_km in units", () => {
    for (const geo of [lyon!, eiffel!, tokyo!]) {
      const map = maps[geo.map]!;
      expect(geo.start.half_width).toBeCloseTo(map.start_km / kmPerUnit(map), 5);
    }
  });
});

describe("distance and result texts (decision 9)", () => {
  it("one decimal under 10 km, whole km with a thousands separator above; rounded to one decimal first", () => {
    expect(distanceText(0.4)).toBe("0.4 km");
    expect(distanceText(0.04)).toBe("0.0 km");
    expect(distanceText(9.94)).toBe("9.9 km");
    expect(distanceText(9.96)).toBe("10 km");
    expect(distanceText(34.4)).toBe("34 km");
    expect(distanceText(1250.2)).toBe("1,250 km");
    expect(distanceText(12345.6)).toBe("12,346 km");
  });

  it("Right / Close / far, split into the ink and the secondary ink", () => {
    const map = maps.france!;
    expect(resultLine(map, 20)).toEqual({ ink: "Right", secondary: "" });
    expect(resultLine(map, 34.2)).toEqual({ ink: "Close", secondary: " · 34 km away" });
    expect(resultLine(map, 60)).toEqual({ ink: "Close", secondary: " · 60 km away" });
    expect(resultLine(map, 340)).toEqual({ ink: "", secondary: "340 km away" });
    expect(verdict(maps.paris!, 0.583)).toBe("Close · 0.6 km away");
  });
});

describe("the view (AC 12)", () => {
  it("starts at the card's start, zoom 1 / half_width", () => {
    const view = startViewport(lyon!.start, 24);
    expect(view.center).toEqual({ x: lyon!.start.x, y: lyon!.start.y });
    expect(view.zoom).toBeCloseTo(1 / lyon!.start.half_width, 9);
    expect(Math.round(view.zoom * 100)).toBe(299);
  });

  it("clamps the zoom to 1…max_zoom and the centre to −1…1, not to the fitted view", () => {
    expect(clampGeo({ zoom: 0.5, center: { x: 1.4, y: -3 } }, 24)).toEqual({ zoom: 1, center: { x: 1, y: -1 } });
    expect(clampGeo({ zoom: 200, center: { x: 0.9, y: -0.9 } }, 128)).toEqual({
      zoom: 128,
      center: { x: 0.9, y: -0.9 },
    });
    // At 1× the centre still moves (a network map's wouldn't).
    expect(clampGeo({ zoom: 1, center: { x: 0.5, y: 0.5 } }, 24).center).toEqual({ x: 0.5, y: 0.5 });
  });

  it("a pan keeps the grabbed point under the pointer; a zoom keeps the anchor's point", () => {
    const view = startViewport(lyon!.start, 24);
    const grabbed = toUnit(view, frame, { x: 100, y: 100 });
    const panned = geoPinned(frame, grabbed, { x: 140, y: 80 }, view.zoom, 24);
    const at = toScreen(panned, frame, grabbed);
    expect(at.x).toBeCloseTo(140, 6);
    expect(at.y).toBeCloseTo(80, 6);
    const anchor = { x: 50, y: 300 };
    const zoomed = geoZoomAt(view, frame, anchor, view.zoom * 2, 24);
    const still = toScreen(zoomed, frame, toUnit(view, frame, anchor));
    expect(still.x).toBeCloseTo(anchor.x, 6);
    expect(zoomed.zoom).toBeCloseTo(view.zoom * 2, 9);
  });

  it("the wheel reaches the map's own max zoom (world: 128)", () => {
    expect(wheelZoom(100, -1000, 0, false, 128)).toBe(128);
    expect(wheelZoom(100, -1000, 0, false)).toBe(16);
  });

  it("the size curve tops out at the map's max zoom", () => {
    expect(placeSize(PLACE_STROKE, 128, 128)).toBe(5);
    expect(placeSize(PLACE_STROKE, 1, 128)).toBe(2);
    expect(placeSize(PLACE_STROKE, 16, 128)).toBeCloseTo(2 + (3 * 4) / 7, 9);
  });
});

describe("the pin (AC 13, 14)", () => {
  it("is hit within 22 px of its centre", () => {
    const view = startViewport(lyon!.start, 24);
    const pin = toUnit(view, frame, { x: 200, y: 200 });
    expect(hitsPin(pin, view, frame, { x: 222, y: 200 })).toBe(true);
    expect(hitsPin(pin, view, frame, { x: 215, y: 215 })).toBe(true);
    expect(hitsPin(pin, view, frame, { x: 223, y: 200 })).toBe(false);
  });
});

describe("reveal framing (decision 9, AC 16, 17, 22)", () => {
  const map = maps.france!;
  const wide = { width: 390, height: 470 };
  const start = lyon!.start;
  const startZoom = 1 / start.half_width;
  const view = startViewport(start, 24);
  const answer = project(map, lyon!);
  const at = (eastKm: number, southKm: number) => ({
    x: answer.x + eastKm / kmPerUnit(map),
    y: answer.y + southKm / kmPerUnit(map),
  });

  it("a right pin or none: centred on the answer at the start zoom, whatever the zoom reached while hidden", () => {
    const right = toUnit(view, frame, toScreen(view, frame, { x: answer.x + 0.01, y: answer.y }));
    const marks = revealed(map, lyon!, right);
    expect(marks.pick).toBeNull();
    expect(marks.km).toBeLessThan(20);
    expect(revealViewport(wide, start, marks.answer, marks.pick, 24)).toEqual({ zoom: startZoom, center: answer });
    expect(revealed(map, lyon!, null)).toEqual({ answer, pick: null, km: null });
  });

  it("a close or far pin: both inside 44 px left / right and 64 px top / bottom, never deeper than the start zoom", () => {
    for (const [east, south] of [
      [28, -28],
      [106, -106],
      [400, 0],
      [0, 400],
      [-600, 300],
    ] as const) {
      const pin = at(east, south);
      const marks = revealed(map, lyon!, pin);
      expect(marks.pick).toEqual(pin);
      const to = revealViewport(wide, start, marks.answer, marks.pick, 24);
      expect(to.zoom).toBeLessThanOrEqual(startZoom);
      for (const p of [marks.answer, marks.pick!]) {
        const s = toScreen(to, wide, p);
        expect(s.x).toBeGreaterThanOrEqual(GEO_FRAME_MARGIN.x - 1e-6);
        expect(s.x).toBeLessThanOrEqual(wide.width - GEO_FRAME_MARGIN.x + 1e-6);
        expect(s.y).toBeGreaterThanOrEqual(GEO_FRAME_MARGIN.y - 1e-6);
        expect(s.y).toBeLessThanOrEqual(wide.height - GEO_FRAME_MARGIN.y + 1e-6);
      }
    }
  });

  it("a near pick pans to the box's centre at the start zoom; a far one zooms out to fit it", () => {
    const near = revealViewport(wide, start, answer, at(40, 0), 24);
    expect(near).toEqual({ zoom: startZoom, center: { x: answer.x + 20 / kmPerUnit(map), y: answer.y } });
    const far = revealViewport(wide, start, answer, at(400, 0), 24);
    const fit = (wide.width - 2 * GEO_FRAME_MARGIN.x) / ((400 / kmPerUnit(map)) * (Math.min(390, 470) / 2));
    expect(far.zoom).toBeCloseTo(fit, 9);
    expect(far.zoom).toBeLessThan(startZoom);
  });

  it("a pin a hair from the answer stays at the start zoom; a pin across the map stops at zoom 1", () => {
    expect(revealViewport(wide, start, answer, { x: answer.x + 0.0001, y: answer.y }, 24).zoom).toBe(startZoom);
    expect(revealViewport(wide, start, { x: -1, y: -1 }, { x: 1, y: 1 }, 24)).toEqual({
      zoom: 1,
      center: { x: 0, y: 0 },
    });
  });

  it("a window wider than the column frames the reveal as the 640 px column: the extra width only shows more map", () => {
    const desktop = { width: 1040, height: 470 };
    const column = { width: GEO_COLUMN_WIDTH, height: 470 };
    for (const east of [40, 400, 900]) {
      const desktopView = revealViewport(desktop, start, answer, at(east, 0), 24);
      expect(desktopView).toEqual(revealViewport(column, start, answer, at(east, 0), 24));
      // Same scale on screen: the 640 px column was already 470 px tall, so min(width, height) is 470 in both.
      expect(pxPerUnit(desktop, desktopView.zoom)).toBe(pxPerUnit(column, desktopView.zoom));
    }
  });

  it("the centre is clamped to the map after framing", () => {
    expect(revealViewport(wide, start, { x: 1.4, y: 0 }, null, 24).center).toEqual({ x: 1, y: 0 });
  });
});

describe("names and labels", () => {
  it("display names, the map's label (never the answer) and the editor's card names", () => {
    expect([mapName("paris"), mapName("france"), mapName("world")]).toEqual(["Paris", "France", "World"]);
    expect([mapLabel("france"), mapLabel("paris"), mapLabel("world")]).toEqual([
      "Map of France",
      "Map of Paris",
      "World map",
    ]);
    expect([locationCardLabel(["name"]), locationCardLabel(["position"])]).toEqual(["Place it", "Name it"]);
    expect(brest!.angle).toBe("name");
  });

  it("the editor's position: 4 decimals, absolute values, N / S, E / W (decision 13, AC 26)", () => {
    expect(positionText("45.7640, 4.8357")).toBe("45.7640° N, 4.8357° E");
    expect(positionText("48.3904, -4.4861")).toBe("48.3904° N, 4.4861° W");
    expect(positionText("-33.8688, 151.2093")).toBe("33.8688° S, 151.2093° E");
    expect(positionText("0.0000, -0.0000")).toBe("0.0000° N, 0.0000° E");
  });
});

describe("Paris tracks (AC 23)", () => {
  it("one casing per track and one stroke per line on it, in the lines' own colours", () => {
    const map = maps.paris!;
    const { casings, strokes } = geoStrokes(map, frame, 4);
    expect(casings).toHaveLength(map.tracks.length);
    expect(strokes).toHaveLength(map.tracks.reduce((n, track) => n + track.lines.length, 0));
    expect(new Set(strokes.map((s) => s.line.color))).toEqual(new Set(map.lines.map((l) => l.color)));
  });
});

describe("distanceText matches the API's distance_text (shared fixture)", () => {
  it.each(distances)("$km km → $text", ({ km, text }) => {
    expect(distanceText(km)).toBe(text);
  });
});
