// Station cards in Study (spec 039 ACs 17–20, 23): the strip and the lines card, revealed in place, no inline edit,
// the report menu as for any card. Driven through the real store and a fake api, on the contract's fixtures.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { describe, expect, it } from "vitest";
import Study from "../src/components/Study.svelte";
import type { Card } from "../src/lib/types";
import { settle, studyStore } from "./fakes";
import cardsDueStation from "./fixtures/cards-due-station.json";

const cards = cardsDueStation as Card[];
const find = (name: string, angle = "neighbours") =>
  cards.find((card) => card.fields.name === name && card.transit!.angle === angle)!;

async function shown(card: Card) {
  const setup = studyStore({ cards: [[card]] });
  render(Study, { store: setup.store, onDeck: setup.onDeck, onAdd: setup.onAdd, onSettings() {} });
  await settle();
  return setup;
}

const press = async (key: string) => {
  await fireEvent(window, new KeyboardEvent("keydown", { key, bubbles: true }));
  await fireEvent(window, new KeyboardEvent("keyup", { key, bubbles: true }));
};
const texts = (testid: string) => screen.queryAllByTestId(testid).map((el) => el.textContent?.trim());
const color = (el: Element) => el.querySelector("rect")?.getAttribute("fill") ?? null;

describe("a neighbours card", () => {
  it("shows the roundel, both termini, the stops and a '?' inside study.front (AC 17)", async () => {
    await shown(find("Châtelet"));
    const strip = screen.getByTestId("study.strip");
    expect(screen.getByTestId("study.front").contains(strip)).toBe(true);
    const stops = find("Châtelet").transit!.stops; // as the operator publishes them
    expect(strip.getAttribute("aria-label")).toBe(
      `Line 1, toward Château de Vincennes: ${stops.map((name, i) => (i === 2 ? "unknown station" : name)).join(", ")}`,
    );
    const roundel = screen.getByTestId("study.strip.roundel");
    expect([roundel.getAttribute("aria-label"), color(roundel)]).toEqual(["1", "#FFBE00"]);
    expect(roundel.querySelector("text")?.getAttribute("fill")).toBe("#000000");
    expect(texts("study.strip.from")).toEqual(["↑ La Défense"]);
    expect(texts("study.strip.to")).toEqual(["↓ Château de Vincennes"]);
    expect(texts("study.strip.stop")).toEqual(stops.filter((_, i) => i !== 2));
    expect(texts("study.strip.hidden")).toEqual(["?"]);
    expect(screen.queryByTestId("study.back")).toBeNull();
    // Every stroke and ring is drawn in the line's colour.
    const strokes = [...strip.querySelectorAll("line, circle")].map((el) => el.getAttribute("stroke"));
    expect(new Set(strokes)).toEqual(new Set(["#FFBE00"]));
  });

  it("reveals the name in place with Space; everything else stays (AC 18)", async () => {
    await shown(find("Châtelet"));
    const before = texts("study.strip.stop");
    await press(" ");
    expect(texts("study.strip.hidden")).toEqual(["Châtelet"]);
    expect(screen.getByTestId("study.back").textContent?.trim()).toBe("Châtelet");
    expect(texts("study.strip.stop")).toEqual(before);
    expect(screen.getByTestId("study.strip").getAttribute("aria-label")).toContain(", Châtelet, ");
    expect(screen.getByTestId("study.rate.good")).toBeTruthy();
  });

  it("a terminus: no `from` label, the stroke ends at the hidden dot (AC 19)", async () => {
    await shown(find("La Défense"));
    expect(screen.queryByTestId("study.strip.from")).toBeNull();
    expect(texts("study.strip.to")).toEqual(["↓ Château de Vincennes"]);
    const rows = [...screen.getByTestId("study.strip").querySelectorAll("svg:has(circle)")];
    expect(rows[0]!.querySelectorAll("line")).toHaveLength(1); // below only
    expect(rows[0]!.querySelector("line")!.getAttribute("y1")).toBe("50%");
  });

  it("the stroke runs through the `from` row and ends at the `to` label's centre line, each row's segment overlapping the row above by 1 px (no seam)", async () => {
    await shown(find("Châtelet"));
    const strokes = (testid: string) =>
      [...screen.getByTestId(testid).parentElement!.querySelectorAll("line")].map((el) => [
        el.getAttribute("y1"),
        el.getAttribute("y2"),
      ]);
    expect(strokes("study.strip.from")).toEqual([["-1", "100%"]]);
    expect(strokes("study.strip.to")).toEqual([["-1", "50%"]]);
  });

  it("a three-character label is a capsule (study-strip-bis)", async () => {
    await shown(find("Pelleport"));
    const roundel = screen.getByTestId("study.strip.roundel");
    expect([roundel.getAttribute("aria-label"), color(roundel)]).toEqual(["3bis", "#82C8E6"]);
    expect(screen.queryByTestId("study.strip.from")).toBeNull();
    expect(screen.queryByTestId("study.strip.to")).toBeNull();
  });

  it("can't be edited inline, but the report menu opens (AC 23)", async () => {
    const { store } = await shown(find("Châtelet"));
    expect(store.canEditInline).toBe(false);
    await press(" ");
    await press("e");
    expect(store.editing).toBeNull();
    expect(screen.queryByTestId("study.backField")).toBeNull();
    const card = screen.getByTestId("study.card");
    await fireEvent.click(card, { detail: 1 });
    await fireEvent.click(card, { detail: 2 });
    await fireEvent.dblClick(card, { detail: 2 });
    expect(document.querySelector("dialog[open]")).not.toBeNull();
  });
});

describe("a lines card", () => {
  it("shows the station over one empty roundel per line, filled in order on reveal (AC 20)", async () => {
    await shown(find("Montparnasse–Bienvenüe", "lines"));
    const station = screen.getByTestId("study.lines.station");
    expect(station.textContent?.trim()).toBe("Montparnasse–Bienvenüe");
    expect(station.classList.contains("text-ink")).toBe(true);
    const roundels = () => screen.getAllByTestId("study.lines.roundel");
    expect(roundels().map((el) => el.getAttribute("aria-label"))).toEqual(["?", "?", "?", "?"]);
    expect(roundels().map(color)).toEqual([null, null, null, null]);
    expect(screen.queryByTestId("study.back")).toBeNull();
    await fireEvent.click(screen.getByTestId("study.card"));
    expect(roundels().map((el) => el.getAttribute("aria-label"))).toEqual(["4", "6", "12", "13"]);
    expect(roundels().map(color)).toEqual(["#A0006E", "#82DC73", "#00643C", "#82C8E6"]);
    expect(screen.getByTestId("study.back").contains(roundels()[0]!)).toBe(true);
    // The name recedes once the answer shows, as on every card (spec 017 #17).
    expect(station.classList.contains("text-ink-receded")).toBe(true);
    expect(screen.getByTestId("study.lines").getAttribute("aria-label")).toBe(
      "Montparnasse–Bienvenüe: lines 4, 6, 12, 13",
    );
  });

  it("an empty roundel keeps its filled slot's width: a bis line's capsule, with only '?' inside (design notes)", async () => {
    const card = find("Montparnasse–Bienvenüe", "lines");
    const bis = find("Pelleport").transit!.line!; // 3bis
    await shown({ ...card, transit: { ...card.transit!, lines: [card.transit!.lines[0]!, bis] } });
    const roundels = () => screen.getAllByTestId("study.lines.roundel");
    const capsule = (el: Element) => el.classList.contains("px-2.75");
    expect(roundels().map(capsule)).toEqual([false, true]);
    expect(roundels().map((el) => el.querySelector("text")?.textContent?.trim())).toEqual(["?", "?"]);
    expect(roundels().every((el) => el.querySelector("circle") !== null)).toBe(true);
    await fireEvent.click(screen.getByTestId("study.card"));
    expect(roundels().map(capsule)).toEqual([false, true]);
    expect(roundels().map((el) => el.querySelector("text")?.textContent?.trim())).toEqual(["4", "3bis"]);
  });
});
