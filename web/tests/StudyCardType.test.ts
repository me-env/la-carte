// Study's card text with the card font options (spec 041): the default DOM is unchanged (AC 2), the card text takes
// the card font class (AC 3), the first-letter accent is one weight step heavier in spans of the same element (ACs 4,
// 9, 11, 13), the inline field has the font but no accent (AC 10), and a change in Settings applies at once (AC 5).
import { fireEvent, render, screen } from "@testing-library/svelte";
import { flushSync } from "svelte";
import { describe, expect, it } from "vitest";
import Study from "../src/components/Study.svelte";
import { CardStyle, cardStyleKey } from "../src/state/cardStyle.svelte";
import { basicCard, personCard, settle, studyStore } from "./fakes";

function memoryStorage(initial: Record<string, string> = {}) {
  const values = new Map(Object.entries(initial));
  return {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => void values.set(key, value),
  };
}

async function shown(
  cards: NonNullable<Parameters<typeof studyStore>[0]>["cards"],
  stored: Record<string, string> = {},
) {
  const style = new CardStyle(memoryStorage(stored), document.createElement("html"));
  const setup = studyStore({ cards });
  render(Study, {
    props: { store: setup.store, onDeck() {}, onAdd() {}, onSettings() {} },
    context: new Map([[cardStyleKey, style]]),
  });
  await settle();
  return { ...setup, style };
}

const reveal = async () => {
  await fireEvent.keyDown(window, { key: " " });
  await fireEvent.keyUp(window, { key: " " });
};
/** The accented characters of an element and their classes. */
const accents = (el: HTMLElement) =>
  [...el.querySelectorAll("span.card-accent")].map((span) => [span.textContent, span.className]);

describe("Study: card font options (spec 041)", () => {
  it("with the defaults, the card text is bare text (AC 2) in the card font class (AC 3)", async () => {
    await shown([[basicCard("a", "to be or not", "a question")]]);
    const front = screen.getByTestId("study.front");
    expect(front.children).toHaveLength(0);
    expect(front.textContent?.trim()).toBe("to be or not");
    expect(front.className.split(" ")).toContain("card-type");
    await reveal();
    const back = screen.getByTestId("study.back");
    expect([back.children.length, back.className.split(" ").includes("card-type")]).toEqual([0, true]);
  });

  it("accents each word's first letter one step heavier, on question and answer, one element each (AC 4, 13)", async () => {
    await shown([[basicCard("a", "the cat's new hat", "a short question, 🗼")]], { cardFirstLetter: "true" });
    const front = screen.getByTestId("study.front");
    expect(accents(front)).toEqual([
      ["t", "font-semibold card-accent"],
      ["c", "font-semibold card-accent"],
      ["n", "font-semibold card-accent"],
      ["h", "font-semibold card-accent"],
    ]);
    expect(front.textContent?.trim()).toBe("the cat's new hat");
    await reveal();
    expect(screen.getAllByTestId("study.front")).toHaveLength(1);
    // The receded question keeps its accent: the spans take the element's colour.
    expect(front.className).toContain("text-ink-receded");
    expect(accents(front)).toHaveLength(4);
    const back = screen.getByTestId("study.back");
    expect(accents(back)).toEqual([
      ["s", "font-medium card-accent"],
      ["q", "font-medium card-accent"],
    ]);
    expect(back.textContent?.trim()).toBe("a short question, 🗼");
  });

  it("the inline field takes the card font but no accent; the accent is back after (AC 10)", async () => {
    await shown([[basicCard("a", "serendipity", "luck")]], { cardFirstLetter: "true", cardFont: "americanTypewriter" });
    await fireEvent.keyDown(window, { key: "e" });
    await fireEvent.keyUp(window, { key: "e" });
    const field = screen.getByTestId("study.frontField") as HTMLTextAreaElement;
    expect([field.className.split(" ").includes("card-type"), field.value]).toEqual([true, "serendipity"]);
    await fireEvent.keyDown(field, { key: "Escape" });
    expect(accents(screen.getByTestId("study.front"))).toEqual([["s", "font-semibold card-accent"]]);
  });

  it("a person card's name and description take the font and the accent (AC 9)", async () => {
    await shown([[personCard("p")]], { cardFirstLetter: "true" });
    await reveal();
    const [name, description] = screen.getAllByTestId("study.back");
    expect(name!.className.split(" ")).toContain("card-type");
    expect(description!.className.split(" ")).toContain("card-type");
    expect(accents(name!).map(([text]) => text)).toEqual(["A", "L"]);
    expect(accents(description!)).toEqual([
      ["w", "font-medium card-accent"],
      ["t", "font-medium card-accent"],
      ["f", "font-medium card-accent"],
      ["p", "font-medium card-accent"],
    ]);
    expect(description!.textContent?.trim()).toBe("wrote the first program");
  });

  it("turning the accent on or off applies to the shown card at once (AC 5)", async () => {
    const { style } = await shown([[basicCard("a", "hello world", "luck")]]);
    const front = () => screen.getByTestId("study.front");
    style.setFirstLetter(true);
    flushSync();
    expect(accents(front()).map(([text]) => text)).toEqual(["h", "w"]);
    style.setFirstLetter(false);
    flushSync();
    expect(front().children).toHaveLength(0);
  });
});
