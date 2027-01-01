// A station card's layout model (spec 039 AC 19) and labels (ACs 17, 20, 25), against the contract's fixtures.
import { describe, expect, it } from "vitest";
import { angleLabel, isCapsule, isMapCard, linesLabel, placeLines, stripLabel, stripRows } from "../src/lib/transit";
import type { Card, TransitLine } from "../src/lib/types";
import cardsDueStation from "./fixtures/cards-due-station.json";

const cards = cardsDueStation as Card[];
const byName = (name: string, angle = "neighbours") =>
  cards.find((card) => card.fields.name === name && card.transit!.angle === angle)!.transit!;
const strokes = (name: string) => stripRows(byName(name)).map((row) => [row.strokeAbove, row.strokeBelow]);

describe("stripRows (AC 19)", () => {
  it("a middle stop: the stroke runs through every dot and on to both termini", () => {
    const rows = stripRows(byName("Châtelet"));
    expect(rows.map((row) => row.name)).toEqual(byName("Châtelet").stops);
    expect(rows.map((row) => row.isHidden)).toEqual([false, false, true, false, false]);
    expect(strokes("Châtelet").every(([above, below]) => above && below)).toBe(true);
  });

  it("a first terminus (no `from`): nothing above the first dot", () => {
    expect(strokes("La Défense")).toEqual([
      [false, true],
      [true, true],
      [true, true],
    ]);
    expect(stripRows(byName("La Défense"))[0]!.isHidden).toBe(true);
  });

  it("a last terminus in the strip (no `to`): nothing below the last dot", () => {
    expect(strokes("Les Agnettes").at(-1)).toEqual([true, false]);
    expect(strokes("Les Agnettes")[0]).toEqual([true, true]);
  });

  it("both termini in the strip: the stroke starts and ends at the dots", () => {
    expect(strokes("Pelleport")).toEqual([
      [false, true],
      [true, true],
      [true, true],
      [true, false],
    ]);
  });
});

describe("labels", () => {
  it("a roundel is a circle up to two characters, a capsule beyond", () => {
    expect(["1", "14", "3bis", "7bis"].map(isCapsule)).toEqual([false, false, true, true]);
  });

  it("the strip reads its line, direction and stops, the hidden one as unknown until revealed (AC 17)", () => {
    // Names come from the fixture: the API copies them as operators publish them.
    const transit = byName("Châtelet");
    const [a, b, , d, e] = transit.stops;
    expect(stripLabel(transit, false)).toBe(
      `Line 1, toward Château de Vincennes: ${a}, ${b}, unknown station, ${d}, ${e}`,
    );
    expect(stripLabel(transit, true)).toContain(`${b}, Châtelet, ${d}`);
    expect(stripLabel(byName("Pelleport"), false)).toMatch(/^Line 3bis, toward Porte des Lilas: /);
  });

  it("the strip never names the hidden stop before reveal, even as its direction (AC 17)", () => {
    // The hidden stop is the line's last terminus: no `to`, so the direction is that stop.
    const lastHidden = byName("Château de Vincennes");
    expect([lastHidden.to, lastHidden.hidden]).toEqual([null, lastHidden.stops.length - 1]);
    const last = "Château de Vincennes";
    expect(stripLabel(lastHidden, false)).toMatch(/^Line 1, toward unknown station: /);
    expect(stripLabel(lastHidden, false)).not.toContain(last);
    expect(stripLabel(lastHidden, true).startsWith(`Line 1, toward ${last}: `)).toBe(true);
    expect(stripLabel(lastHidden, true).endsWith(`, ${last}`)).toBe(true);
    // The hidden stop is the first terminus (no `from`): the direction is the other end.
    const firstHidden = { ...byName("La Défense"), to: null };
    const [, b, c] = firstHidden.stops;
    expect(stripLabel(firstHidden, false)).toBe(`Line 1, toward ${c}: unknown station, ${b}, ${c}`);
  });

  it("the lines card says how many lines, then which (AC 20)", () => {
    const lines = byName("Montparnasse–Bienvenüe", "lines").lines;
    expect(linesLabel("Montparnasse–Bienvenüe", lines, false)).toBe("Montparnasse–Bienvenüe: 4 lines");
    expect(linesLabel("Montparnasse–Bienvenüe", lines, true)).toBe("Montparnasse–Bienvenüe: lines 4, 6, 12, 13");
  });

  it("names a station's cards by angle (AC 25)", () => {
    expect(angleLabel({ prompt: ["neighbours", "1"] })).toBe("Neighbours · 1");
    expect(angleLabel({ prompt: ["lines"] })).toBe("Lines");
    expect(angleLabel({ prompt: ["map"] })).toBe("Map");
    expect(angleLabel({ prompt: ["place"] })).toBe("Place"); // spec 051 AC 24
  });

  it("knows a card drawn on our map by its prompt (spec 049 AC 27, spec 051)", () => {
    expect([["map"], ["place"], ["lines"], ["neighbours", "1"]].map((prompt) => isMapCard({ prompt }))).toEqual([
      true,
      true,
      false,
      false,
    ]);
  });
});

describe("placeLines (spec 064 AC 10)", () => {
  const lines = (...names: string[]): TransitLine[] =>
    names.map((line) => ({ line, color: "#000000", text_color: "#FFFFFF" }));
  const shown = (row: { shown: TransitLine[]; more: boolean }) => [row.shown.map((line) => line.line), row.more];

  it("hidden: the first line and a yes/no for the others, the same for 2 and 5 lines", () => {
    expect(shown(placeLines(lines("1", "4"), false))).toEqual([["1"], true]);
    expect(shown(placeLines(lines("1", "4", "7", "11", "14"), false))).toEqual([["1"], true]);
  });

  it("revealed: every line in order, no mark", () => {
    expect(shown(placeLines(lines("1", "4"), true))).toEqual([["1", "4"], false]);
    expect(shown(placeLines(lines("1", "4", "7", "11", "14"), true))).toEqual([["1", "4", "7", "11", "14"], false]);
  });

  it("one line: the roundel only, on both faces", () => {
    expect(shown(placeLines(lines("7"), false))).toEqual([["7"], false]);
    expect(shown(placeLines(lines("7"), true))).toEqual([["7"], false]);
  });
});
