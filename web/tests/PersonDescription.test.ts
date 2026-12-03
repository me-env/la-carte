// A person card's description follows design-system.md "Line breaking": as the question, 3+ lines lead (left, pretty);
// as a caption, centred and balanced within the photo's width. Lines break only at spaces, the text stays the same.
import { render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import PersonCard from "../src/components/PersonCard.svelte";
import { descriptionRuns } from "../src/lib/cardText";
import { personCard } from "./fakes";

const text =
  "Solutions Engineer, Field Engineering EMEA, Lyon. — SE staffed full-time on the Harbor Freight Assistant project " +
  "(Jul 2026–Feb 2027); joined Acme in Jun 2026.";

function card(prompt: string[], fields: Record<string, string> = {}) {
  const base = personCard("p", prompt);
  return { ...base, fields: { ...base.fields, description: text, ...fields } };
}

function description(prompt: string[], revealed: boolean, fields: Record<string, string> = {}) {
  render(PersonCard, { props: { card: card(prompt, fields), revealed, onPhotoFailed() {} } });
  return screen.getByText((_, el) => el?.tagName === "P" && el.textContent === text);
}

/** Makes every element measure `lines` lines of 25 px. */
function measure(lines: number) {
  vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockReturnValue({ height: lines * 25 } as DOMRect);
  vi.spyOn(window, "getComputedStyle").mockReturnValue({ lineHeight: "25px" } as CSSStyleDeclaration);
}

afterEach(() => vi.restoreAllMocks());

describe("descriptionRuns", () => {
  it("keeps dash-joined words, a spaced dash and a number with the word before", () => {
    const nowrap = descriptionRuns(text)
      .filter((run) => run.nowrap)
      .map((run) => run.text);
    expect(nowrap).toEqual(["Lyon. —", "full-time", "(Jul 2026–Feb 2027);", "Jun 2026."]);
  });

  it("joins back to the same text: copy and selection don't change", () => {
    expect(
      descriptionRuns(text)
        .map((run) => run.text)
        .join(""),
    ).toBe(text);
  });

  it("never joins across the user's newlines", () => {
    expect(descriptionRuns("CEO\n2024 — now")).toEqual([
      { text: "CEO", nowrap: false },
      { text: "\n", nowrap: false },
      { text: "2024 —", nowrap: true },
      { text: " ", nowrap: false },
      { text: "now", nowrap: false },
    ]);
  });

  it("leaves plain words free to break", () => {
    expect(descriptionRuns("Mistral CEO").every((run) => !run.nowrap)).toBe(true);
  });
});

describe("PersonCard description", () => {
  it("as a caption: centred, balanced, at least as wide as the photo (caption-fit), no hyphenation, newlines kept", () => {
    const el = description(["photo"], true);
    expect(el.className.split(" ")).toEqual(
      expect.arrayContaining(["text-center", "text-balance", "caption-fit", "whitespace-pre-line"]),
    );
    expect(el.className).not.toContain("card-wrap");
    expect([...el.querySelectorAll("span.whitespace-nowrap")].map((span) => span.textContent)).toContain(
      "(Jul 2026–Feb 2027);",
    );
  });

  it("as a caption without a photo: the card column", () => {
    const el = description(["name"], true, { photo: "" });
    expect(el.className.split(" ")).toEqual(expect.arrayContaining(["text-center", "text-balance", "max-w-card"]));
    expect(el.className).not.toContain("caption-fit");
  });

  it("as the question on 3+ lines: left-aligned with an even rag, in the card column", () => {
    measure(3);
    const el = description(["description"], false);
    expect(el.className.split(" ")).toEqual(expect.arrayContaining(["text-left", "text-pretty", "max-w-card"]));
  });

  it("as the question on 2 lines: centred and balanced", () => {
    measure(2);
    const el = description(["description"], false);
    expect(el.className.split(" ")).toEqual(expect.arrayContaining(["text-center", "text-balance"]));
  });
});
