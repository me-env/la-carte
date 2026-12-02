// A station card's layout model (spec 039 AC 19) and labels (ACs 17, 20, 25), against the contract's fixtures.
import { describe, expect, it } from "vitest";
import { angleLabel, linesLabel, roundelSize, stripLabel, stripRows } from "../src/lib/transit";
import type { Card } from "../src/lib/types";
import cardsDueStation from "./fixtures/cards-due-station.json";

const cards = cardsDueStation as Card[];
const byName = (name: string, angle = "neighbours") =>
  cards.find((card) => card.fields.name === name && card.transit!.angle === angle)!.transit!;
const strokes = (name: string) => stripRows(byName(name)).map((row) => [row.strokeAbove, row.strokeBelow]);

describe("stripRows (AC 19)", () => {
  it("a middle stop: the stroke runs through every dot and on to both termini", () => {
    const rows = stripRows(byName("Châtelet"));
    expect(rows.map((row) => row.name)).toEqual([
      "Palais Royal–Musée du Louvre",
      "Louvre–Rivoli",
      "Châtelet",
      "Hôtel de Ville",
      "Saint-Paul",
    ]);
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
    expect(roundelSize("1", 36)).toEqual({ width: 36, height: 36 });
    expect(roundelSize("14", 44)).toEqual({ width: 44, height: 44 });
    expect(roundelSize("3bis", 36).width).toBeGreaterThan(36);
  });

  it("the strip reads its line, direction and stops, the hidden one as unknown until revealed (AC 17)", () => {
    const transit = byName("Châtelet");
    expect(stripLabel(transit, false)).toBe(
      "Line 1, toward Château de Vincennes: Palais Royal–Musée du Louvre, Louvre–Rivoli, unknown station, " +
        "Hôtel de Ville, Saint-Paul",
    );
    expect(stripLabel(transit, true)).toContain("Louvre–Rivoli, Châtelet, Hôtel de Ville");
    expect(stripLabel(byName("Pelleport"), false)).toMatch(/^Line 3bis, toward Porte des Lilas: /);
  });

  it("the lines card says how many lines, then which (AC 20)", () => {
    const lines = byName("République", "lines").lines;
    expect(linesLabel("République", lines, false)).toBe("République: 5 lines");
    expect(linesLabel("République", lines, true)).toBe("République: lines 3, 5, 8, 9, 11");
  });

  it("names a station's cards by angle (AC 25)", () => {
    expect(angleLabel({ prompt: ["neighbours", "1"] })).toBe("Neighbours · 1");
    expect(angleLabel({ prompt: ["lines"] })).toBe("Lines");
  });
});
