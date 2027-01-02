// Station map cards in Study (spec 049 ACs 19–22, 26): the map with "?" under it, the lines card on the map, both
// revealed in place with the same layout, no inline edit, and the map data's notice in the Study menu. Driven through
// the real store and a fake api, on 049a's Châtelet payloads (the map card without 052's `zoom`: 049's map).
import { cleanup, fireEvent, render, screen } from "@testing-library/svelte";
import { describe, expect, it, vi } from "vitest";
import Study from "../src/components/Study.svelte";
import type { Card } from "../src/lib/types";
import { settle, studyStore, withoutZoom } from "./fakes";
import cardsDueStation from "./fixtures/cards-due-station.json";
import chateletLines from "./fixtures/station-map/chatelet-lines.json";
import chateletMap from "./fixtures/station-map/chatelet-map.json";

/** 049's payload, without spec 052's `zoom`: the static map (the zoomable one is StudyMapZoom.test.ts). */
const mapCard = withoutZoom(chateletMap as unknown as Card);
const linesCard = chateletLines as unknown as Card;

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
const testids = (id: string) => screen.queryAllByTestId(id);
/** Where every label and place sits: the same on both faces (AC 22). */
const placement = () =>
  ["study.map.label", "study.map.place"].flatMap((id) =>
    testids(id).map((el) => [el.textContent?.trim(), el.getAttribute("x"), el.getAttribute("y")]),
  );
const lineColours = (card: Card) => card.transit!.map!.lines.map((line) => line.color);

describe("a station map card", () => {
  it("shows the map with lines, roundels, neighbour labels and places, no corner credit, '?' under it (AC 19)", async () => {
    await shown(mapCard);
    const map = screen.getByTestId("study.map");
    expect(screen.getByTestId("study.front").contains(map)).toBe(true);
    expect(map.getAttribute("aria-label")).toMatch(/^Map around the hidden station\. Lines 1, 4, 7, 11, 14\. /);
    expect(testids("study.map.stroke").length).toBeGreaterThan(0);
    expect(testids("study.map.roundel").length).toBeGreaterThan(0);
    expect(testids("study.map.label").map((el) => el.textContent?.trim())).toContain("Pont Neuf");
    // Landmarks (spec 066): each name as is, in the landmark colour, beside a marker drawn under every dot.
    const landmarks = mapCard.transit!.map!.base.places.map((place) => place.name);
    expect(testids("study.map.place").length).toBeGreaterThan(0);
    for (const el of testids("study.map.place")) {
      expect(landmarks).toContain(el.textContent?.trim());
      expect(el.getAttribute("class")).toContain("fill-map-landmark");
    }
    const markers = testids("study.map.placeMarker");
    expect(markers.length).toBeGreaterThanOrEqual(testids("study.map.place").length);
    const firstDot = map.querySelector("circle")!;
    for (const marker of markers) {
      expect(marker.compareDocumentPosition(firstDot) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
      expect(marker.getAttribute("class")).toContain("pointer-events-none");
      expect(marker.querySelector("rect")!.getAttribute("width")).toBe("16");
      expect(marker.querySelector("use")!.getAttribute("href")).toBe(
        markers[0]!.querySelector("use")!.getAttribute("href"),
      );
    }
    // The credit lives in the Study menu and the station view only (owner, 2026-12-07).
    expect(screen.queryByTestId("study.map.credit")).toBeNull();
    // Labels have a 2 px background halo.
    const label = testids("study.map.label")[0]!;
    expect([label.getAttribute("paint-order"), label.getAttribute("stroke-width")]).toEqual(["stroke", "4"]);
    expect(label.getAttribute("class")).toContain("stroke-background");
    // Line colours are data, drawn as attributes, unaltered.
    const strokes = new Set(testids("study.map.stroke").map((el) => el.getAttribute("stroke")));
    expect([...strokes].every((colour) => lineColours(mapCard).includes(colour!))).toBe(true);
    // The asked station is named nowhere on the map, and "?" waits under it.
    const drawn = [...map.querySelectorAll("text")].filter((el) => !el.closest(".invisible"));
    expect(drawn.map((el) => el.textContent).join(" ")).not.toContain("Châtelet");
    expect(screen.getByTestId("study.map.answer").textContent).toContain("?");
    expect(screen.queryByTestId("study.back")).toBeNull();
  });

  it("reveals the name in the title's name row with Space; the map doesn't change (AC 20)", async () => {
    await shown(mapCard);
    const before = placement();
    const strokes = testids("study.map.stroke").length;
    await press(" ");
    expect(screen.getByTestId("study.back").textContent?.trim()).toBe("Châtelet");
    expect(screen.getByTestId("study.map.answer").contains(screen.getByTestId("study.back"))).toBe(true);
    expect(placement()).toEqual(before);
    expect(testids("study.map.stroke").length).toBe(strokes);
    expect(screen.getByTestId("study.map").getAttribute("aria-label")).toMatch(/^Map around Châtelet\. Lines /);
    expect(screen.getByTestId("study.rate.good")).toBeTruthy();
  });

  it("can't be edited inline; the Study menu has the map data row, opening the ODbL page in a new tab (AC 26)", async () => {
    const { store } = await shown(mapCard);
    expect(store.canEditInline).toBe(false);
    await press(" ");
    await press("e");
    expect(store.editing).toBeNull();
    store.openMenu();
    await settle();
    const row = screen.getByTestId("study.menu.mapCredit");
    expect(row.textContent?.trim()).toBe(mapCard.transit!.map!.attribution);
    expect([row.getAttribute("href"), row.getAttribute("target"), row.getAttribute("rel")]).toEqual([
      "https://www.openstreetmap.org/copyright",
      "_blank",
      "noopener",
    ]);
    expect(screen.getByTestId("study.report.reasons")).toBeTruthy();
    await fireEvent.click(row);
    expect(store.isReportMenuShown).toBe(false);
  });

  it("has the map data row on the front too, before the card can be reported", async () => {
    const { store } = await shown(mapCard);
    store.openMenu();
    await settle();
    expect(screen.queryByTestId("study.report.reasons")).toBeNull();
    expect(screen.getByTestId("study.menu.mapCredit")).toBeTruthy();
  });

  it("the quick report has no map data row (spec 050 decision 1)", async () => {
    const { store } = await shown(mapCard);
    await press(" ");
    store.openReportMenu();
    await settle();
    expect(screen.getByTestId("study.report.wrong")).toBeTruthy();
    expect(screen.queryByTestId("study.menu.mapCredit")).toBeNull();
  });

  it("a strip card's menu has no map data row", async () => {
    const { store } = await shown((cardsDueStation as Card[])[0]!);
    await press(" ");
    store.openMenu();
    await settle();
    expect(screen.getByTestId("study.report.reasons")).toBeTruthy();
    expect(screen.queryByTestId("study.menu.mapCredit")).toBeNull();
  });
});

describe("a map card without its map", () => {
  it("falls back to its text sides, the answer on reveal (as iOS)", async () => {
    const card = { ...mapCard, transit: { ...mapCard.transit!, map: null } };
    await shown(card);
    expect(screen.queryByTestId("study.map")).toBeNull();
    expect(screen.getByTestId("study.front").textContent).toContain(card.front);
    expect(screen.queryByTestId("study.back")).toBeNull();
    await press(" ");
    expect(screen.getByTestId("study.back").textContent?.trim()).toBe(card.back);
  });
});

describe("a lines map card", () => {
  it("shows the map without strokes, roundels or line colours, the name and one '?' per line under it (AC 21)", async () => {
    await shown(linesCard);
    const map = screen.getByTestId("study.map");
    expect(map.getAttribute("aria-label")).toMatch(/^Map around Châtelet\. Next to: /);
    expect(testids("study.map.stroke")).toEqual([]);
    expect(testids("study.map.roundel")).toEqual([]);
    const colours = [...map.querySelectorAll("[stroke], [fill]")].flatMap((el) => [
      el.getAttribute("stroke"),
      el.getAttribute("fill"),
    ]);
    expect(colours.filter((c) => c && lineColours(linesCard).includes(c))).toEqual([]);
    // Every dot but the target is the same neutral ring.
    const dots = [...map.querySelectorAll("circle")];
    expect(new Set(dots.slice(1).map((el) => el.getAttribute("class")))).toEqual(
      new Set(["fill-background transition-opacity stroke-ink-secondary"]),
    );
    expect(screen.getByTestId("study.lines.station").textContent?.trim()).toBe("Châtelet");
    expect(testids("study.lines.roundel").map((el) => el.getAttribute("aria-label"))).toEqual([
      "?",
      "?",
      "?",
      "?",
      "?",
    ]);
    expect(screen.getByTestId("study.front").contains(screen.getByTestId("study.lines"))).toBe(true);
  });

  it("draws the lines and fills the roundels on reveal; labels and places don't move (AC 22)", async () => {
    await shown(linesCard);
    const before = placement();
    await fireEvent.click(screen.getByTestId("study.card"));
    expect(testids("study.map.stroke").length).toBeGreaterThan(0);
    expect(testids("study.map.roundel").length).toBeGreaterThan(0);
    expect(placement()).toEqual(before);
    expect(testids("study.lines.roundel").map((el) => el.getAttribute("aria-label"))).toEqual([
      "1",
      "4",
      "7",
      "11",
      "14",
    ]);
    expect(screen.getByTestId("study.back").contains(testids("study.lines.roundel")[0]!)).toBe(true);
    expect(screen.getByTestId("study.map").getAttribute("aria-label")).toMatch(
      /^Map around Châtelet\. Lines 1, 4, 7, 11, 14\. Next to: /,
    );
    // Dots on none of the drawn lines recede.
    expect(screen.getByTestId("study.map").querySelectorAll("circle.opacity-30").length).toBeGreaterThan(0);
  });

  // Spec 061 N1–N3, N10: one stage for every map card, a fixed block: the title box (its content bottom-aligned to the
  // map), the map, the answer box. The 049 square is the frame's shorter side (`map-square` in a `map-band` frame).
  // Asking the lines, it sits at the frame's bottom with the title box on it (N14), so the title hugs it; the name and
  // its roundels 16 under it, one labelled group. Asking the station, it sits at the frame's top under the title row,
  // where 052's network map starts (nothing jumps when it loads); "?" (then the name) is in the name row and there is
  // no badge row. The answer box is empty on both. The same on both faces (ACs 5, 11, 12).
  it.each([
    ["the station", mapCard, "study.map.answer", null],
    ["the lines", linesCard, "study.lines.station", "study.lines.roundel"],
  ])(
    "asking %s: title box, map, answer box in the map card's stage, before and after reveal",
    async (_, card, name, badge) => {
      await shown(card);
      const check = () => {
        const square = screen.getByTestId("study.map").parentElement!;
        expect(square.classList.contains("map-square")).toBe(true);
        const band = square.parentElement!;
        expect(band.classList.contains("map-band")).toBe(true);
        const stage = screen.getByTestId("study.front");
        expect(stage.classList.contains("grid-rows-map-card")).toBe(true);
        expect(stage.classList.contains("content-center-safe")).toBe(true);
        let title: HTMLElement;
        if (badge) {
          // Bottom: the band in the map row, the title box in it above the square.
          const [only, answer] = [...stage.children] as HTMLElement[];
          expect(stage.childElementCount).toBe(2);
          expect(only).toBe(band);
          expect(band.classList.contains("row-start-2")).toBe(true);
          expect(band.classList.contains("justify-end")).toBe(true);
          expect(band.lastElementChild).toBe(square);
          title = band.firstElementChild!.firstElementChild as HTMLElement;
          expect(answer!.classList.contains("pt-6")).toBe(true);
          expect(answer!.childElementCount).toBe(0);
        } else {
          // Top: title box, band, answer box, as the network map's.
          const [first, middle, answer] = [...stage.children] as HTMLElement[];
          expect(stage.childElementCount).toBe(3);
          expect(middle).toBe(band);
          expect(band.classList.contains("justify-end")).toBe(false);
          title = first!;
          expect(answer!.classList.contains("pt-6")).toBe(true);
          expect(answer!.childElementCount).toBe(0);
        }
        expect(title!.classList.contains("h-map-title")).toBe(true);
        expect(title!.classList.contains("justify-end")).toBe(true);
        expect(title!.classList.contains("gap-4")).toBe(true);
        expect(title!.classList.contains("pb-6")).toBe(true);
        const [nameRow, badgeRow] = [...title!.children] as HTMLElement[];
        expect(title!.childElementCount).toBe(badge ? 2 : 1);
        expect(nameRow!.classList.contains("h-map-name")).toBe(true);
        expect(nameRow!.classList.contains("justify-end")).toBe(true);
        expect(nameRow!.contains(screen.getByTestId(name))).toBe(true);
        if (badge) {
          expect(badgeRow!.classList.contains("h-11")).toBe(true);
          expect(badgeRow!.contains(screen.getAllByTestId(badge)[0]!)).toBe(true);
        }
        if (badge) expect(title!.getAttribute("data-testid")).toBe("study.lines");
      };
      check();
      await press(" ");
      check();
    },
  );

  it('asking the station: the name replaces the "?" in the name row, in ink, cross-fading (spec 061 N3)', async () => {
    await shown(mapCard);
    await press(" ");
    const cell = screen.getByTestId("study.map.answer");
    expect(cell.classList.contains("text-card-1")).toBe(true);
    expect(cell.classList.contains("text-ink")).toBe(true);
    const [question, back] = [...cell.children] as HTMLElement[];
    expect(question!.textContent).toBe("?");
    expect(question!.classList.contains("opacity-0")).toBe(true);
    expect(question!.classList.contains("motion-safe:animate-fade-out")).toBe(true);
    expect(back).toBe(screen.getByTestId("study.back"));
    expect(back!.classList.contains("motion-safe:animate-fade-in")).toBe(true);
  });
});

// QA (large screens): at 380 px the browser hinted the measured texts at the drawn scale, their boxes drifted by a
// fraction of a pixel, rounded up into other sizes and République lost Temple. The texts are now measured outside the
// map, unscaled, so the layout is the same at any drawn width. Here a text in the map measures as the browser's did.
describe("the station map's labels at another drawn size", () => {
  async function placementAt(scale: number) {
    const proto = SVGElement.prototype as SVGGraphicsElement; // where setup.ts measures, for want of jsdom layout
    const { getBBox } = proto;
    const spy = vi.spyOn(proto, "getBBox").mockImplementation(function (this: SVGGraphicsElement) {
      const box = getBBox.call(this);
      const hinted = this.closest("[data-testid='study.map']") !== null;
      return { ...box, width: hinted ? box.width * (1 + (scale - 1) / 100) : box.width } as DOMRect;
    });
    await shown(mapCard);
    const result = placement();
    spy.mockRestore();
    cleanup();
    return result;
  }

  it("places the same labels in the same places at 340 and 380 px", async () => {
    const at340 = await placementAt(1);
    expect(at340.length).toBeGreaterThan(0);
    expect(await placementAt(380 / 340)).toEqual(at340);
  });

  it("removes the measuring SVG once the texts are measured (no 0 px SVG beside the map)", async () => {
    await shown(mapCard);
    const map = screen.getByTestId("study.map");
    expect(map.querySelectorAll("[data-testid='study.map.label']").length).toBeGreaterThan(0);
    expect(map.parentElement!.querySelectorAll(":scope > svg")).toHaveLength(1);
  });
});

describe("the base in the metro language (spec 057 AC 7)", () => {
  it("parks, roads, then flat water over them (no shore); all of it and the dots faded over 40 px (AC 7; N6, N14; 061)", async () => {
    await shown(mapCard);
    const map = screen.getByTestId("study.map");
    const horizontal = map.querySelector(":scope > g > g[mask] > g[mask]")!;
    const [park, road, water] = ["path.fill-map-park", "path.stroke-map-road", "path.fill-map-sea"].map((selector) =>
      horizontal.querySelector(selector)!,
    );
    expect(park!.compareDocumentPosition(road!) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(road!.compareDocumentPosition(water!) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(map.querySelector(".stroke-map-coast")).toBeNull();
    expect(map.querySelector(".fill-map-water")).toBeNull();
    expect(map.querySelector("path.fill-map-park[class*='stroke-']")).toBeNull();
    // The dots are in the masked group (N7); the roundels and labels are not.
    expect(horizontal.querySelectorAll("circle").length).toBeGreaterThan(0);
    expect(map.querySelectorAll(":scope > g > circle")).toHaveLength(0);
    for (const el of screen.getAllByTestId("study.map.roundel")) expect(el.closest("[mask]")).toBeNull();
    // Three stops each side (N14): 0 at the edge, 0.25 at 20 px, 1 at 40 px (spec 061).
    const f = 40 / 340;
    const stops = [...map.querySelectorAll("linearGradient")[0]!.querySelectorAll("stop")];
    expect(
      stops.map((stop) => [Number(stop.getAttribute("offset")), Number(stop.getAttribute("stop-opacity"))]),
    ).toEqual([
      [0, 0],
      [f / 2, 0.25],
      [f, 1],
      [1 - f, 1],
      [1 - f / 2, 0.25],
      [1, 0],
    ]);
  });
});

// Spec 061 N4: the 049 square's feather is 40 px of screen at any drawn size, not 40 of its 340 viewBox.
describe("the station map's feather", () => {
  it.each([340, 259])("drawn %d px: the masks' gradients fade over 40 px", async (drawn) => {
    const real = Element.prototype.getBoundingClientRect;
    const spy = vi.spyOn(Element.prototype, "getBoundingClientRect").mockImplementation(function (this: Element) {
      if (this.getAttribute("data-testid") !== "study.map") return real.call(this);
      return { x: 0, y: 0, left: 0, top: 0, width: drawn, height: drawn, right: drawn, bottom: drawn, toJSON() {} };
    });
    await shown(mapCard);
    const f = 40 / drawn;
    for (const gradient of screen.getByTestId("study.map").querySelectorAll("linearGradient"))
      expect([...gradient.querySelectorAll("stop")].map((stop) => Number(stop.getAttribute("offset")))).toEqual([
        0,
        f / 2,
        f,
        1 - f,
        1 - f / 2,
        1,
      ]);
    spy.mockRestore();
  });
});
