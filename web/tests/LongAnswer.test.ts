// Spec 042: a long answer reads like a long prompt description. A 3+ line answer under a centred question, and a
// person description revealed on a card without a photo, are left-aligned and balanced, their box shrunk to the
// widest drawn line so the column centres the block. Under a leading question, or as a caption under a photo:
// unchanged.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import PersonCard from "../src/components/PersonCard.svelte";
import Study from "../src/components/Study.svelte";
import { widestLine } from "../src/lib/cardText";
import { basicCard, personCard, settle, studyStore } from "./fakes";

const backB =
  "The shared configuration repository and build system that owns service routes, releases, and cluster settings.";
// One sentence, no spaced dash: unshaped (spec 063), so it keeps the 042 paragraph.
const descriptionP =
  "PRX (radio side), head of audio/video distribution projects, North Radio group, main scoping contact: ingest " +
  "workflow, SFTP drop to the partner portal; entry point for the named radio tech contact (compliance referent " +
  "still TBD).";

/** Lines of 25 px: the question draws `questionLines`, every other text 3 lines, widest 280.4 px. */
function layout(questionLines: number) {
  vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockImplementation(function (this: HTMLElement) {
    const lines = this.dataset.testid === "study.front" ? questionLines : 3;
    return { height: lines * 25 } as DOMRect;
  });
  vi.spyOn(window, "getComputedStyle").mockReturnValue({ lineHeight: "25px" } as CSSStyleDeclaration);
  vi.spyOn(Range.prototype, "getClientRects").mockReturnValue([
    { top: 0, bottom: 25, left: 10, right: 250 },
    { top: 25, bottom: 50, left: 10, right: 290.4 },
    { top: 50, bottom: 75, left: 10, right: 200 },
  ] as unknown as DOMRectList);
}

afterEach(() => vi.restoreAllMocks());

async function revealedBasic(front: string) {
  const setup = studyStore({ cards: [[basicCard("b", front, backB)]] });
  render(Study, { props: { store: setup.store, onDeck() {}, onAdd() {}, onSettings() {} } });
  await settle();
  await fireEvent.keyDown(window, { key: " " });
  await fireEvent.keyUp(window, { key: " " });
  await settle();
  return screen.getByTestId("study.back");
}

function revealedDescription(prompt: string[], photo: string) {
  const base = personCard("p", prompt);
  const card = { ...base, fields: { ...base.fields, photo, description: descriptionP } };
  render(PersonCard, { props: { card, revealed: true, onPhotoFailed() {} } });
  return screen.getByText((_, el) => el?.tagName === "P" && el.textContent === descriptionP);
}

describe("widestLine", () => {
  it("merges the rects of one line and returns the widest line", () => {
    const rects = [
      { top: 0, bottom: 20, left: 10, right: 100 },
      { top: 2, bottom: 18, left: 100, right: 180 }, // a nowrap span on the same line
      { top: 20, bottom: 40, left: 10, right: 150 },
    ];
    expect(widestLine(rects)).toBe(170);
  });

  it("leaves out empty rects; nothing drawn is 0", () => {
    expect(widestLine([{ top: 0, bottom: 20, left: 300, right: 300 }])).toBe(0);
    expect(widestLine([])).toBe(0);
  });
});

describe("long answer (spec 042)", () => {
  it("under a centred question: left, balanced, the box its widest line, centred (AC 1, 2)", async () => {
    layout(1);
    const back = await revealedBasic("Platform repo?");
    expect(back.className.split(" ")).toEqual(expect.arrayContaining(["text-left", "text-balance", "self-center"]));
    expect(back.style.width).toBe("281px");
  });

  it("under a leading question: the column's left edge, pretty, as before (AC 4)", async () => {
    layout(3);
    const back = await revealedBasic("Which internal tool owns the service routes and the release settings, today?");
    expect(back.className.split(" ")).toEqual(expect.arrayContaining(["text-left", "text-pretty"]));
    expect(back.className).not.toContain("self-center");
    expect(back.style.width).toBe("");
  });

  it("a 1–2 line answer stays centred and balanced, its box untouched (AC 5)", async () => {
    layout(1);
    vi.mocked(HTMLElement.prototype.getBoundingClientRect).mockReturnValue({ height: 25 } as DOMRect);
    const back = await revealedBasic("Platform repo?");
    expect(back.className.split(" ")).toEqual(expect.arrayContaining(["text-center", "text-balance"]));
    expect(back.style.width).toBe("");
  });

  it("a description revealed without a photo, 3+ lines: as the prompt, the block centred (AC 6)", () => {
    layout(3);
    const el = revealedDescription(["name"], "");
    expect(el.className.split(" ")).toEqual(expect.arrayContaining(["max-w-card", "text-left", "text-balance"]));
    expect(el.style.width).toBe("281px");
  });

  it("a description revealed without a photo, 1–2 lines: centred and balanced, its box untouched (AC 7)", () => {
    layout(3);
    vi.mocked(HTMLElement.prototype.getBoundingClientRect).mockReturnValue({ height: 50 } as DOMRect);
    const el = revealedDescription(["name"], "");
    expect(el.className.split(" ")).toEqual(expect.arrayContaining(["max-w-card", "text-center", "text-balance"]));
    expect(el.style.width).toBe("");
  });

  it("a description revealed with a photo: the caption, never measured (AC 8)", () => {
    layout(3);
    const el = revealedDescription(["name"], "https://example.com/p.jpg");
    expect(el.className.split(" ")).toEqual(
      expect.arrayContaining(["w-full", "max-w-caption", "text-center", "text-balance"]),
    );
    expect(el.style.width).toBe("");
  });
});
