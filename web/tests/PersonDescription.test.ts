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
  return screen.getByText((_, el) => el?.tagName === "P" && el.textContent === (fields.description ?? text));
}

/** Makes every element measure `lines` lines of 25 px. */
function measure(lines: number) {
  vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockReturnValue({ height: lines * 25 } as DOMRect);
  vi.spyOn(window, "getComputedStyle").mockReturnValue({ lineHeight: "25px" } as CSSStyleDeclaration);
}

afterEach(() => vi.restoreAllMocks());

describe("descriptionRuns", () => {
  it("keeps dash-joined words, a spaced dash and a number with the word before", () => {
    const joined = descriptionRuns(text)
      .filter((run) => run.joined)
      .map((run) => run.text);
    expect(joined).toEqual(["Lyon. —", "full-time", "(Jul 2026–Feb 2027);", "Jun 2026."]);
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
      { text: "CEO", joined: false },
      { text: "\n", joined: false },
      { text: "2024 —", joined: true },
      { text: " ", joined: false },
      { text: "now", joined: false },
    ]);
  });

  it("leaves plain words free to break", () => {
    expect(descriptionRuns("Mistral CEO").every((run) => !run.joined)).toBe(true);
  });

  it("joins a long dash chain into one run, unchanged (laid out as an inline block that can still wrap)", () => {
    const chain = "Board 2019 – 2020 – 2021 – 2022 – 2023 – 2024";
    expect(descriptionRuns(chain)).toEqual([{ text: chain, joined: true }]);
  });

  it('leaves a no-break space to the browser: "10\u00a0km" joins back unchanged', () => {
    const nbsp = "Ran 10\u00a0km";
    const runs = descriptionRuns(nbsp);
    expect(runs.map((run) => run.text).join("")).toBe(nbsp);
    expect(runs.find((run) => run.text === "\u00a0")).toEqual({ text: "\u00a0", joined: false });
  });
});

describe("PersonCard description", () => {
  it("as a caption: centred, balanced, the caption width within its column, no hyphenation, newlines kept", () => {
    const el = description(["photo"], true);
    expect(el.className.split(" ")).toEqual(
      expect.arrayContaining(["text-center", "text-balance", "w-full", "max-w-caption", "whitespace-pre-line"]),
    );
    expect(el.className).not.toContain("card-wrap");
    expect([...el.querySelectorAll("span.inline-block")].map((span) => span.textContent)).toContain(
      "(Jul 2026–Feb 2027);",
    );
  });

  it("a joined run wider than the column wraps inside instead of overflowing: an inline block capped at the line", () => {
    const chain = "2019 – 2020 – 2021 – 2022 – 2023 – 2024 – 2025 – 2026 – 2027 – 2028 – 2029 – 2030";
    const el = description(["photo"], true, { description: chain });
    const span = el.querySelector("span.inline-block")!;
    expect(span.textContent).toBe(chain);
    expect(span.className.split(" ")).toEqual(expect.arrayContaining(["inline-block", "max-w-full"]));
    expect(el.querySelector(".whitespace-nowrap")).toBeNull();
  });

  it("as a caption, the description is never measured", () => {
    const spy = vi.spyOn(HTMLElement.prototype, "getBoundingClientRect");
    description(["photo"], true);
    expect(spy).not.toHaveBeenCalled();
  });

  it("as a caption without a photo: the card column", () => {
    const el = description(["name"], true, { photo: "" });
    expect(el.className.split(" ")).toEqual(expect.arrayContaining(["text-center", "text-balance", "max-w-card"]));
    expect(el.className).not.toContain("max-w-caption");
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
