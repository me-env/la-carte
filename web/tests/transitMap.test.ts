// The station map's layout (spec 049 ACs 22–24, design notes): strokes, roundels, neighbour labels and places, on
// the real payloads 049a commits (api/tests/fixtures/station-map/). Text is measured by `textBox` (no layout in jsdom),
// so these check the rules, not iOS's exact pixels.
import { describe, expect, it } from "vitest";
import {
  LANDMARK_DOT_ROOM,
  LANDMARK_MARKER,
  LANDMARK_MARKER_HALO,
  PLACE_DOT_CLEARANCE,
  labelRect,
  landmarkGap,
  landmarkSides,
  segmentHitsRect,
} from "../src/lib/mapLabels";
import {
  casingWidth,
  featherShare,
  clip,
  dotDiameter,
  edgePolyline,
  layoutMap,
  linesAtStations,
  mapLabel,
  mapMetrics,
  mapStrokes,
  point,
  stationLines,
  type MapLayout,
  type Point,
  type Rect,
} from "../src/lib/transitMap";
import type { Card, TransitMap } from "../src/lib/types";
import chateletLines from "./fixtures/station-map/chatelet-lines.json";
import chateletMap from "./fixtures/station-map/chatelet-map.json";
import grandsBoulevards from "./fixtures/station-map/grands-boulevards-map.json";
import laDefense from "./fixtures/station-map/la-defense-map.json";
import republique from "./fixtures/station-map/republique-map.json";
import sentier from "./fixtures/station-map/sentier-map.json";
import { textBox } from "./textBox";

const mapOf = (card: unknown) => (card as Card).transit!.map!;
const fixtures: [string, TransitMap][] = [
  ["Châtelet map", mapOf(chateletMap)],
  ["Châtelet lines", mapOf(chateletLines)],
  ["La Défense", mapOf(laDefense)],
  ["Grands Boulevards", mapOf(grandsBoulevards)],
  ["République", mapOf(republique)],
  ["Sentier", mapOf(sentier)],
];

const { side, fade } = mapMetrics;
const grow = (r: Rect, d: number): Rect => ({
  x: r.x - d,
  y: r.y - d,
  width: r.width + 2 * d,
  height: r.height + 2 * d,
});
const overlap = (r: Rect, s: Rect) =>
  r.x < s.x + s.width && s.x < r.x + r.width && r.y < s.y + s.height && s.y < r.y + r.height;
const within = (outer: Rect, r: Rect) =>
  r.x >= outer.x &&
  r.y >= outer.y &&
  r.x + r.width <= outer.x + outer.width &&
  r.y + r.height <= outer.y + outer.height;
const distance = (p: Point, r: Rect) =>
  Math.hypot(Math.max(r.x - p.x, 0, p.x - (r.x + r.width)), Math.max(r.y - p.y, 0, p.y - (r.y + r.height)));
const roundelRect = (r: MapLayout["roundels"][number]): Rect => ({
  x: r.center.x - r.width / 2,
  y: r.center.y - mapMetrics.roundel / 2,
  width: r.width,
  height: mapMetrics.roundel,
});
function dots(map: TransitMap) {
  const at = linesAtStations(map);
  return map.stations.flatMap((s, index) => {
    if (!s.inside) return [];
    const c = point(s.x, s.y);
    const r = dotDiameter(map, index, at) / 2;
    return [{ index, name: s.name, c, rect: { x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r } }];
  });
}
/** The distance from a point to a polyline. */
function toPolyline(p: Point, points: Point[]): number {
  let best = Infinity;
  for (let i = 1; i < points.length; i++) {
    const [a, b] = [points[i - 1]!, points[i]!];
    const [dx, dy] = [b.x - a.x, b.y - a.y];
    const t = Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy || 1)));
    best = Math.min(best, Math.hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy)));
  }
  return best;
}

describe.each(fixtures)("%s layout (AC 24)", (_, map) => {
  const layout = layoutMap(map, textBox);
  const neighbours = layout.labels;
  const places = layout.landmarks;
  /** Every landmark's marker and label. */
  const placeBoxes = places.flatMap((l) => [l.marker, l.label]);

  it("is deterministic: the same payload gives the same layout", () => {
    expect(layoutMap(map, textBox)).toEqual(layout);
  });

  it("names only the payload's named neighbours, each once, never the asked station", () => {
    const named = map.stations.slice(1).flatMap((s) => (s.inside && s.name ? [s.name] : []));
    const texts = neighbours.map((l) => l.text);
    expect(new Set(texts).size).toBe(texts.length);
    for (const text of texts) expect(named).toContain(text);
    expect(layout.labels.map((l) => l.text)).not.toContain(map.stations[0]!.name);
  });

  it("keeps station names' text boxes, landmark markers and labels 24 px inside the square, roundels 40 px (spec 061 N5; spec 066 AC 11)", () => {
    const square = { x: 0, y: 0, width: side, height: side };
    for (const label of neighbours) expect(within(grow(square, -24), label.rect)).toBe(true);
    for (const rect of placeBoxes) expect(within(grow(square, -24), rect)).toBe(true);
    for (const roundel of layout.roundels) expect(within(grow(square, -40), roundelRect(roundel))).toBe(true);
  });

  it("overlaps nothing: labels and markers 4 px apart (a label and its own marker 4 px), roundels 6 px from each other", () => {
    const labels = [...layout.labels.map((l) => l.rect), ...placeBoxes];
    const roundels = layout.roundels.map(roundelRect);
    labels.forEach((r, i) => {
      for (const other of labels.slice(i + 1)) expect(overlap(grow(r, 3.999), other)).toBe(false);
      for (const roundel of roundels) expect(overlap(grow(r, 4), roundel)).toBe(false);
    });
    roundels.forEach((r, i) => {
      for (const other of roundels.slice(i + 1)) expect(overlap(grow(r, 6), other)).toBe(false);
    });
  });

  it("covers no dot but its own, and each neighbour label is clearly its own dot's (anchor, ring, row, target ring)", () => {
    const all = dots(map);
    for (const label of neighbours) {
      const own = all.find((d) => d.name === label.text)!;
      const rect = label.rect;
      const mine = distance(own.c, rect);
      const ownRing = mine - own.rect.width / 2;
      const anchor = {
        x: Math.min(Math.max(own.c.x, rect.x), rect.x + rect.width),
        y: Math.min(Math.max(own.c.y, rect.y), rect.y + rect.height),
      };
      for (const dot of all.filter((d) => d !== own)) {
        expect(overlap(grow(dot.rect, 4), rect)).toBe(false);
        const ring = distance(dot.c, rect) - dot.rect.width / 2;
        if (dot.index === 0) {
          expect(ring).toBeGreaterThanOrEqual(ownRing + 12);
          continue;
        }
        const far = Math.hypot(dot.c.x - anchor.x, dot.c.y - anchor.y);
        expect(far).toBeGreaterThan(mine + 4);
        expect(far).toBeGreaterThanOrEqual(2 * mine);
        expect(ring).toBeGreaterThan(ownRing + 1);
        if (dot.c.y > rect.y && dot.c.y < rect.y + rect.height) {
          const reach = 12 + dot.rect.width / 2;
          expect(dot.c.x < rect.x - reach || dot.c.x > rect.x + rect.width + reach).toBe(true);
        }
      }
    }
    // A landmark's badge keeps LANDMARK_DOT_ROOM from every dot, its label PLACE_DOT_CLEARANCE (spec 066 decision 4).
    for (const { marker, label } of places) {
      for (const dot of all) {
        expect(overlap(grow(marker, LANDMARK_MARKER_HALO + LANDMARK_DOT_ROOM), dot.rect)).toBe(false);
        expect(overlap(grow(label, PLACE_DOT_CLEARANCE), dot.rect)).toBe(false);
      }
    }
    for (const roundel of layout.roundels) {
      for (const dot of all) expect(overlap(grow(dot.rect, 4), roundelRect(roundel))).toBe(false);
    }
  });

  it("no dot and no track between a landmark's name and its badge (spec 066 decision 6, AC 7a)", () => {
    const all = dots(map);
    const tracks = map.edges.flatMap((edge) => {
      const points = edgePolyline(map, edge);
      return points.slice(1).map((b, i) => ({ a: points[i]!, b, halfWidth: casingWidth(edge) / 2 }));
    });
    for (const { marker, label } of places) {
      const c = { x: marker.x + marker.width / 2, y: marker.y + marker.height / 2 };
      const size = { width: label.width, height: label.height };
      const side = landmarkSides.find((s) => {
        const r = labelRect(c, LANDMARK_MARKER, size, s);
        return Math.abs(r.x - label.x) < 1e-6 && Math.abs(r.y - label.y) < 1e-6;
      })!;
      const gap = landmarkGap(marker, label, side);
      for (const dot of all) expect(overlap(gap, dot.rect)).toBe(false);
      for (const t of tracks) expect(segmentHitsRect(t.a, t.b, grow(gap, t.halfWidth))).toBe(false);
    }
  });

  it("keeps neighbour labels off the target's row and column, unless their own dot sits between", () => {
    const target = point(0, 0);
    const band = mapMetrics.target / 2 + mapMetrics.labelClearance;
    const row = { x: target.x - 75, y: target.y - band, width: 150, height: 2 * band };
    const column = { x: target.x - band, y: target.y - 40, width: 2 * band, height: 80 };
    for (const label of neighbours) {
      const own = dots(map).find((d) => d.name === label.text)!;
      const [r, { c }] = [label.rect, own];
      const radius = own.rect.width / 2;
      const beyondX = c.x > target.x ? r.x >= c.x + radius : r.x + r.width <= c.x - radius;
      const beyondY = c.y > target.y ? r.y >= c.y + radius : r.y + r.height <= c.y - radius;
      if (overlap(r, row) || overlap(r, column)) expect(beyondX || beyondY).toBe(true);
    }
  });

  it("runs no line through a label's first or last letter: another line's stroke stays out of either end, its own out of the letters' body", () => {
    // QA 049: line 7 ran flush through the final "i" of Louvre–Rivoli, its centre just past the box. A line is its
    // stroke: each end (`labelEnd` × the height) is widened by half a stroke either side; the label's own lines only
    // count inside the body (without the top and bottom `labelEndInset` × the height). Exact (Liang–Barsky), unsampled.
    const strokes = mapStrokes(map);
    for (const label of neighbours) {
      const own = dots(map).find((d) => d.name === label.text)!.index;
      const { x, y, width, height } = label.rect;
      const end = mapMetrics.labelEnd * height;
      const zones = (trim: number) =>
        [x, x + width - end].map((left) => ({
          x: left - mapMetrics.stroke / 2,
          y: y + trim,
          width: end + mapMetrics.stroke,
          height: height - 2 * trim,
        }));
      for (const stroke of strokes) {
        const edge = map.edges[stroke.edge]!;
        const mine = edge.a === own || edge.b === own;
        for (const zone of zones(mine ? mapMetrics.labelEndInset * height : 0)) {
          for (let i = 1; i < stroke.points.length; i++) {
            const through = clip(stroke.points[i - 1]!, stroke.points[i]!, zone) !== null;
            expect(through, `line ${stroke.line.line} through an end of ${label.text}`).toBe(false);
          }
        }
      }
    }
  });

  it("keeps landmark markers 16 px at 1× and the asked ring's 16 px more room (spec 066 AC 2, AC 5)", () => {
    const ring = dots(map).find((d) => d.index === 0)!.rect;
    for (const { marker, label } of places) {
      expect([marker.width, marker.height]).toEqual([16, 16]);
      expect(overlap(grow(marker, 4), grow(ring, 16))).toBe(false);
      expect(overlap(grow(label, 4), grow(ring, 16))).toBe(false);
    }
  });

  it("puts each roundel on its line's stroke, its whole box inside the square inset by the feather (spec 061 N5); one per line", () => {
    const strokes = mapStrokes(map);
    expect(new Set(layout.roundels.map((r) => r.line.line)).size).toBe(layout.roundels.length);
    for (const roundel of layout.roundels) {
      const own = strokes.filter((s) => s.line.line === roundel.line.line);
      expect(Math.min(...own.map((s) => toPolyline(roundel.center, s.points)))).toBeLessThan(0.5);
      const { x, y, width, height } = roundelRect(roundel);
      const { feather } = mapMetrics;
      expect(Math.min(x, y, side - x - width, side - y - height)).toBeGreaterThanOrEqual(feather);
    }
  });

  it("never drops a roundel of the asked station's lines, and places them first (spec 057 N11)", () => {
    const drawn = layout.roundels.map((r) => r.line.line);
    const served = stationLines(map).map((line) => line.line);
    expect(drawn.slice(0, served.length)).toEqual(served);
  });

  it("keeps every roundel a badge's width from the target ring (33 px from its centre) and off every label (N11)", () => {
    const target = point(0, 0);
    for (const roundel of layout.roundels) {
      expect(distance(target, roundelRect(roundel))).toBeGreaterThanOrEqual(33);
      for (const label of layout.labels) expect(overlap(roundelRect(roundel), label.rect)).toBe(false);
      for (const rect of placeBoxes) {
        expect(overlap(roundelRect(roundel), rect)).toBe(false);
      }
    }
  });
});

describe.each(fixtures)("%s layout at a drawn side (spec 061 N5, N14: 1 unit = 1 px)", (_, map) => {
  /** The nearest edge of a box, in px of a square `drawn` px wide. */
  const edgePx = (r: Rect, drawn: number) => Math.min(r.x, r.y, drawn - r.x - r.width, drawn - r.y - r.height);

  // 246.1 / 286.1: the lines map card's square at 1280 × 800 / 900 (QA 061 R3: Pont Neuf 17.8 px from the edge).
  it.each([246.1, 259, 286.1, 300, 340, 390, 402, 640])(
    "keeps roundels 40 px, places and station names' text boxes 24 px from each edge, drawn at %s px",
    (drawn) => {
      const layout = layoutMap(map, textBox, drawn);
      for (const roundel of layout.roundels) expect(edgePx(roundelRect(roundel), drawn)).toBeGreaterThanOrEqual(39.999);
      for (const place of layout.landmarks) {
        for (const rect of [place.marker, ...(place.label ? [place.label] : [])]) {
          expect(edgePx(rect, drawn)).toBeGreaterThanOrEqual(23.999);
        }
      }
      for (const name of layout.labels) {
        expect(edgePx(name.rect, drawn)).toBeGreaterThanOrEqual(23.999);
      }
    },
  );

  it.each([259, 390, 402, 640])("scales the positions, not the sizes, drawn at %i px", (drawn) => {
    const layout = layoutMap(map, textBox, drawn);
    for (const label of layout.labels) {
      const size = textBox(label.text, "station");
      expect([label.rect.width, label.rect.height]).toEqual([size.width, size.height]);
    }
    for (const { text, marker, label } of layout.landmarks) {
      expect([marker.width, marker.height]).toEqual([16, 16]);
      expect([label.width, label.height]).toEqual(Object.values(textBox(text, "place")));
    }
    for (const roundel of layout.roundels) expect(roundelRect(roundel).height).toBe(mapMetrics.roundel);
    const ratio = (drawn - 2 * fade) / (side - 2 * fade);
    for (const s of map.stations) {
      const big = point(s.x, s.y, drawn);
      const small = point(s.x, s.y);
      expect(big.x - drawn / 2).toBeCloseTo((small.x - side / 2) * ratio, 9);
      expect(big.y - drawn / 2).toBeCloseTo((small.y - side / 2) * ratio, 9);
    }
  });

  it("drawn at 340 px, or not measured yet, is the 340 layout", () => {
    expect(layoutMap(map, textBox, 340)).toEqual(layoutMap(map, textBox));
    expect(layoutMap(map, textBox, 0)).toEqual(layoutMap(map, textBox));
  });
});

describe("the labels at the bigger squares (spec 061 N14: 390 px web phone, 402 px iPhone 17 Pro)", () => {
  // The same rules at every side; a bigger square spreads the stations, so more labels fit. Landmarks (spec 066): only those
  // drawn whole, badge 3 px off every dot, name clear of them, nothing between the two.
  const names = (card: unknown, drawn: number) => {
    const layout = layoutMap(mapOf(card), textBox, drawn);
    return [...layout.labels.map((l) => l.text), ...layout.landmarks.map((l) => l.text)];
  };
  const chatelet = ["Pont Neuf", "Cité", "Les Halles", "Pont Marie", "Pyramides"];
  const chateletPlaces = ["Louvre", "Notre-Dame", "Sainte-Chapelle"];
  const chateletLinesPlaces = ["Louvre", "Sainte-Chapelle"];

  it.each([
    ["Châtelet map", chateletMap, 390, [...chatelet, ...chateletPlaces]],
    ["Châtelet map", chateletMap, 402, [...chatelet, ...chateletPlaces]],
    ["Châtelet lines", chateletLines, 390, ["Hôtel de Ville", ...chatelet, ...chateletLinesPlaces]],
    ["Châtelet lines", chateletLines, 402, ["Hôtel de Ville", ...chatelet, ...chateletLinesPlaces]],
    ["La Défense", laDefense, 390, ["Pont de Neuilly"]],
    ["La Défense", laDefense, 402, ["Pont de Neuilly"]],
    ["Grands Boulevards", grandsBoulevards, 390, ["Bonne Nouvelle", "Opéra"]],
    ["Grands Boulevards", grandsBoulevards, 402, ["Bonne Nouvelle", "Opéra"]],
    [
      "République",
      republique,
      390,
      ["Temple", "Jacques Bonsergent", "Filles du Calvaire", "Arts et Métiers", "Goncourt", "Parmentier"],
    ],
    [
      "République",
      republique,
      402,
      ["Temple", "Jacques Bonsergent", "Oberkampf", "Filles du Calvaire", "Arts et Métiers", "Goncourt", "Parmentier"],
    ],
    ["Sentier", sentier, 390, ["Bourse", "Arts et Métiers", "Louvre"]],
    ["Sentier", sentier, 402, ["Bourse", "Arts et Métiers", "Quatre-Septembre", "Louvre"]],
  ])("%s at %i px", (_, card, drawn, expected) => {
    expect(names(card, drawn)).toEqual(expected);
  });
});

describe("the edge roundels on the 049 fixtures (spec 057 N12, AC 14)", () => {
  const lines = (card: unknown) => layoutMap(mapOf(card), textBox).roundels.map((r) => r.line.line);
  const at = (card: unknown, line: string) => {
    const r = layoutMap(mapOf(card), textBox).roundels.find((r) => r.line.line === line)!;
    return [Math.round(r.center.x), Math.round(r.center.y)];
  };

  it("equal N12's lists, in placement order", () => {
    // Spec 061 N5: a roundel's whole box inside the square inset 40, so Châtelet's 10, Grands Boulevards' 5 and
    // République's 7 find no place and are dropped.
    expect(lines(chateletMap)).toEqual(["1", "4", "7", "11", "14", "3"]);
    expect(lines(chateletLines)).toEqual(["1", "4", "7", "11", "14"]);
    expect(lines(laDefense)).toEqual(["1"]);
    // 3 on both by the onward fallback (spec 061 N5): it crosses, and no 12 / 24 / 36 px step fits.
    expect(lines(grandsBoulevards)).toEqual(["8", "9", "1", "3", "4", "7", "11", "12", "14"]);
    expect(lines(republique)).toEqual(["3", "5", "8", "9", "11", "2", "4"]);
    expect(lines(sentier)).toEqual(["3", "1", "4", "5", "7", "8", "9", "11", "14"]);
  });

  it("Sentier's 3 slides off the target ring to (98, 148); République's 2 sits at (255, 59)", () => {
    expect(at(sentier, "3")).toEqual([98, 148]);
    expect(at(republique, "2")).toEqual([255, 59]);
  });
});

describe("busy stations keep their names (the label revision, real tracks)", () => {
  const named = (card: unknown, kind: "station" | "place") => {
    const layout = layoutMap(mapOf(card), textBox);
    return kind === "station" ? layout.labels.map((l) => l.text) : layout.landmarks.map((l) => l.text);
  };

  // Louvre–Rivoli has no slot left: line 7 runs between it and its dot, through its last letter (QA 049).
  it("Châtelet names six of its seven neighbours, all but Louvre–Rivoli, and marks Sainte-Chapelle and the Louvre", () => {
    expect(named(chateletMap, "station").sort()).toEqual(
      ["Cité", "Hôtel de Ville", "Les Halles", "Pont Marie", "Pont Neuf", "Pyramides"].sort(),
    );
    expect(named(chateletMap, "place")).toEqual(expect.arrayContaining(["Sainte-Chapelle", "Louvre"]));
  });

  it("Châtelet's lines map names the same six neighbours", () => {
    expect(named(chateletLines, "station").sort()).toEqual(named(chateletMap, "station").sort());
  });

  // Spec 061 N5: a station name's text box 24 px from the square's edge, so République's Parmentier and Grands
  // Boulevards' Opéra (in the fade's outer part) are dropped; a landmark's marker too (spec 066 AC 11), so Grands
  // Boulevards' Louvre (y 0.96) is. Pompidou Centre's marker is on a dot (spec 066 decision 4).
  it("République names five of its eight neighbours, Temple off the target's row, and no landmark", () => {
    const names = named(republique, "station");
    expect(names).toHaveLength(5);
    expect(names).toEqual(expect.arrayContaining(["Temple", "Arts et Métiers", "Filles du Calvaire", "Goncourt"]));
    expect(named(republique, "place")).toEqual([]);
  });

  it("Grands Boulevards names Bonne Nouvelle, and no landmark", () => {
    expect(named(grandsBoulevards, "station")).toEqual(["Bonne Nouvelle"]);
    expect(named(grandsBoulevards, "place")).toEqual([]);
  });

  // Spec 057 N12: Sentier's 3, clear of the target ring, takes Bourse's slot (a served roundel beats a name).
  it("Sentier names Arts et Métiers and the Louvre", () => {
    expect(named(sentier, "station")).toEqual(["Arts et Métiers"]);
    expect(named(sentier, "place")).toEqual(["Louvre"]);
  });

  it("La Défense names Pont de Neuilly, never Esplanade de La Défense (it gives the answer away)", () => {
    expect(named(laDefense, "station")).toEqual(["Pont de Neuilly"]);
  });
});

describe("landmarks on the static square (spec 066 decision 3, AC 11)", () => {
  const withPlaces = (card: unknown, places: { name: string; x: number; y: number }[]): TransitMap => {
    const map = mapOf(card);
    return { ...map, base: { ...map.base, places } };
  };

  it("drops a marker whose box would leave the square inset by 24, keeps one just inside", () => {
    // 150 px per unit at 340: x −0.93 puts the marker's left edge at 22.5 px, x −0.9 at 27.
    const map = withPlaces(laDefense, [
      { name: "Out", x: -0.93, y: 0.5 },
      { name: "In", x: -0.9, y: -0.5 },
    ]);
    expect(layoutMap(map, textBox).landmarks.map((l) => l.text)).toEqual(["In"]);
  });

  it("a label side leaving the inset square is invalid: the label stays inside it", () => {
    const map = withPlaces(laDefense, [{ name: "In", x: -0.9, y: -0.5 }]);
    const [landmark] = layoutMap(map, textBox).landmarks;
    const square = { x: 0, y: 0, width: side, height: side };
    // Its left (the second side) would leave the square.
    expect(landmark!.label.x).toBeGreaterThan(landmark!.marker.x);
    expect(within(grow(square, -24), landmark!.label)).toBe(true);
  });

  it("drops a marker on a dot (spec 066 decision 4), and a later marker too close to an earlier one", () => {
    const map = mapOf(laDefense);
    // Every inside dot but the target's: no marker on one is drawn.
    const onDots = map.stations
      .slice(1)
      .filter((s) => s.inside)
      .map((s, i) => ({ name: `D${i}`, x: s.x, y: s.y }));
    expect(onDots.length).toBeGreaterThan(0);
    expect(layoutMap(withPlaces(laDefense, onDots), textBox).landmarks).toEqual([]);
    // Two markers 10 px apart: the second is dropped (16 + 4 needed), the first kept.
    const first = { name: "In", x: -0.9, y: -0.5 };
    const pair = [first, { name: "Later", x: first.x + 10 / 150, y: first.y }];
    expect(layoutMap(withPlaces(laDefense, pair), textBox).landmarks.map((l) => l.text)).toEqual(["In"]);
  });
});

describe("the asked station's roundels (critic: République lost 8 and 9, Châtelet 11)", () => {
  const roundels = (card: unknown) => layoutMap(mapOf(card), textBox).roundels;

  it("République: 3, 5, 8, 9 and 11 all get a roundel, placed before every other line's", () => {
    const lines = roundels(republique).map((r) => r.line.line);
    expect(lines.slice(0, 5)).toEqual(["3", "5", "8", "9", "11"]);
  });

  it("Châtelet: 1, 4, 7, 11 and 14 all get a roundel, on the station map and the lines map", () => {
    expect(
      roundels(chateletMap)
        .map((r) => r.line.line)
        .slice(0, 5),
    ).toEqual(["1", "4", "7", "11", "14"]);
    expect(roundels(chateletLines).map((r) => r.line.line)).toEqual(["1", "4", "7", "11", "14"]);
  });

  it("République's 8 slides past its blocked crossings along the line, through its dots, onto a later edge", () => {
    const map = mapOf(republique);
    const eight = roundels(republique).find((r) => r.line.line === "8")!;
    const on = mapStrokes(map).filter((s) => s.line.line === "8" && toPolyline(eight.center, s.points) < 0.5);
    // On an edge between two dots: none of its crossings, which all lie on an edge to an outside station.
    expect(on.map((s) => map.edges[s.edge]!).every((e) => map.stations[e.a]!.inside && map.stations[e.b]!.inside)).toBe(
      true,
    );
    expect(on.length).toBeGreaterThan(0);
  });

  it("on a shared 8/9 track each line's roundel sits on its own stroke, not between both", () => {
    const map = mapOf(grandsBoulevards);
    const strokes = mapStrokes(map);
    for (const roundel of roundels(grandsBoulevards).filter((r) => ["8", "9"].includes(r.line.line))) {
      const near = (line: string) =>
        Math.min(...strokes.filter((s) => s.line.line === line).map((s) => toPolyline(roundel.center, s.points)));
      const other = roundel.line.line === "8" ? "9" : "8";
      expect(near(roundel.line.line)).toBeLessThan(0.5);
      expect(near(other)).toBeGreaterThan(near(roundel.line.line));
    }
  });
});

describe("the station map's geometry", () => {
  it("draws a shared edge's lines side by side, 5 px apart, centred on the track (AC 23)", () => {
    const map = mapOf(grandsBoulevards);
    const edge = map.edges.findIndex((e) => e.lines.join() === "8,9");
    expect(edge).toBeGreaterThanOrEqual(0);
    const [eight, nine] = mapStrokes(map).filter((s) => s.edge === edge);
    expect([eight!.line.line, nine!.line.line, eight!.shared]).toEqual(["8", "9", true]);
    const track = edgePolyline(map, map.edges[edge]!);
    track.forEach((p, i) => {
      const [a, b] = [eight!.points[i]!, nine!.points[i]!];
      expect(Math.hypot(a.x - b.x, a.y - b.y)).toBeCloseTo(mapMetrics.stroke, 5);
      expect((a.x + b.x) / 2).toBeCloseTo(p.x, 5);
      expect((a.y + b.y) / 2).toBeCloseTo(p.y, 5);
    });
    const single = mapStrokes(map).find((s) => map.edges[s.edge]!.lines.length === 1)!;
    expect(single.shared).toBe(false);
  });

  it("finds where a segment enters and leaves a rect (Liang–Barsky, as iOS)", () => {
    const rect = { x: 20, y: 20, width: 300, height: 300 };
    expect(clip({ x: 0, y: 170 }, { x: 170, y: 170 }, rect)).toEqual([20 / 170, 1]);
    expect(clip({ x: 170, y: 170 }, { x: 170, y: 400 }, rect)).toEqual([0, 150 / 230]);
    expect(clip({ x: 0, y: 0 }, { x: 10, y: 400 }, rect)).toBeNull();
    expect(clip({ x: 0, y: 10 }, { x: 400, y: 10 }, rect)).toBeNull();
  });

  it("continues an outside end past the square only when it lies in the 340 px square (Châtelet's line 7 smear)", () => {
    const map = mapOf(chateletMap);
    const limit = 1 + fade / ((side - 2 * fade) / 2);
    for (const edge of map.edges) {
      const points = edgePolyline(map, edge);
      const ends = [map.stations[edge.a]!, map.stations[edge.b]!];
      const inSquare = ends.filter((s) => !s.inside && Math.max(Math.abs(s.x), Math.abs(s.y)) <= limit).length;
      expect(points.length).toBe(2 + edge.points.length / 2 + inSquare);
    }
    // Line 7 toward Jussieu: its outside end lies beyond the square, so no continuation runs back along the bottom.
    const jussieu = map.edges.find((e) => e.lines.includes("7") && !map.stations[e.b]!.inside)!;
    expect(edgePolyline(map, jussieu)).toHaveLength(2 + jussieu.points.length / 2);
  });

  it("runs an edge to an outside station on past the square", () => {
    const map = mapOf(laDefense);
    const edge = map.edges.find((e) => !map.stations[e.b]!.inside || !map.stations[e.a]!.inside)!;
    const points = edgePolyline(map, edge);
    const outside = map.stations[edge.b]!.inside ? points[0]! : points.at(-1)!;
    expect(outside.x < 0 || outside.x > side || outside.y < 0 || outside.y > side).toBe(true);
  });

  it("places the asked station at the centre, 150 px per unit", () => {
    expect(point(0, 0)).toEqual({ x: 170, y: 170 });
    expect(point(-1, 1)).toEqual({ x: fade, y: side - fade });
  });

  it("sizes dots: the target 26, an interchange 14 on a station map, every other dot 12 on a lines map", () => {
    const map = mapOf(chateletMap);
    const at = linesAtStations(map);
    const interchange = map.stations.findIndex((s, i) => i > 0 && s.inside && (at.get(i)?.length ?? 0) > 1);
    expect(dotDiameter(map, 0, at)).toBe(26);
    expect(dotDiameter(map, interchange, at)).toBe(14);
    const lines = mapOf(chateletLines);
    const linesAt = linesAtStations(lines);
    const sizes = lines.stations.flatMap((s, i) => (i > 0 && s.inside ? [dotDiameter(lines, i, linesAt)] : []));
    expect(new Set(sizes)).toEqual(new Set([12]));
  });
});

describe("the map's accessibility label", () => {
  it("hides the station and names its lines on a station map; names it once revealed", () => {
    const map = mapOf(chateletMap);
    expect(stationLines(map).map((l) => l.line)).toEqual(["1", "4", "7", "11", "14"]);
    const front = mapLabel(map, false);
    expect(front).toMatch(/^Map around the hidden station\. Lines 1, 4, 7, 11, 14\. Next to: Hôtel de Ville, /);
    expect(front).toContain("Near: Louvre, Notre-Dame, Pompidou Centre, Sainte-Chapelle");
    expect(front).not.toContain("Châtelet");
    expect(mapLabel(map, true)).toMatch(/^Map around Châtelet\. Lines 1, 4, 7, 11, 14\. Next to: /);
  });

  it("names the station but not its lines on a lines map, until revealed", () => {
    const map = mapOf(chateletLines);
    expect(mapLabel(map, false)).toMatch(/^Map around Châtelet\. Next to: /);
    expect(mapLabel(map, false)).not.toContain("Lines");
    expect(mapLabel(map, true)).toMatch(/^Map around Châtelet\. Lines 1, 4, 7, 11, 14\. Next to: /);
  });

  it("leaves out an empty 'Near'", () => {
    expect(mapLabel(mapOf(laDefense), true)).toBe("Map around La Défense. Lines 1. Next to: Pont de Neuilly");
  });
});

describe("featherShare (spec 061 N4)", () => {
  it("is 40 px of the drawn side at any size, the square's 340 until measured, at most half", () => {
    expect(featherShare(340)).toBeCloseTo(40 / 340, 12);
    expect(featherShare(259)).toBeCloseTo(40 / 259, 12);
    expect(featherShare(640)).toBeCloseTo(40 / 640, 12);
    expect(featherShare(0)).toBeCloseTo(40 / 340, 12);
    expect(featherShare(60)).toBe(0.5);
  });
});
