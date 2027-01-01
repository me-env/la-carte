// A person card's description follows design-system.md "Line breaking": as the question, 3+ lines lead (left, balanced);
// as a caption, centred and balanced within the photo's width. Lines break only at spaces, the text stays the same.
import { cleanup, render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import PersonCard from "../src/components/PersonCard.svelte";
import { descriptionRuns, paragraphs } from "../src/lib/cardText";
import { personCard } from "./fakes";

const text =
  "Solutions Engineer, Field Engineering EMEA, Lyon. — SE staffed full-time on the Harbor Freight Assistant project " +
  "(Jul 2026–Feb 2027); joined Acme in Jun 2026.";

/** No spaced dash and one sentence: no shape (spec 063), so today's 042 layout. */
const unshaped =
  "Solutions Engineer in Field Engineering EMEA, staffed full-time on the Harbor Freight Assistant project " +
  "(Jul 2026–Feb 2027); joined Acme in Jun 2026.";

function card(prompt: string[], fields: Record<string, string> = {}) {
  const base = personCard("p", prompt);
  return { ...base, fields: { ...base.fields, description: unshaped, ...fields } };
}

function description(prompt: string[], revealed: boolean, fields: Record<string, string> = {}) {
  render(PersonCard, { props: { card: card(prompt, fields), revealed, onPhotoFailed() {} } });
  return screen.getByText((_, el) => el?.tagName === "P" && el.textContent === (fields.description ?? unshaped));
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

  it("never joins a chain longer than the cap: it wraps normally", () => {
    const chain = "Board 2019 – 2020 – 2021 – 2022 – 2023 – 2024";
    const runs = descriptionRuns(chain);
    expect(runs.every((run) => !run.joined)).toBe(true);
    expect(runs.map((run) => run.text).join("")).toBe(chain);
  });

  it("caps a joined run at 3 words and 24 characters", () => {
    expect(descriptionRuns("Lyon 2019 – 2020").filter((run) => run.joined)).toEqual([]);
    expect(descriptionRuns("in 2019 – now").filter((run) => run.joined)).toEqual([{ text: "in 2019 –", joined: true }]);
    const long = "Harbor-Freight-Assistant-Project";
    expect(descriptionRuns(long)).toEqual([{ text: long, joined: false }]);
  });

  it("leaves a phone number to wrap normally", () => {
    expect(descriptionRuns("line +33 1 23 45 67 89").every((run) => !run.joined)).toBe(true);
  });

  it('leaves a no-break space to the browser: "10\u00a0km" joins back unchanged', () => {
    const nbsp = "Ran 10\u00a0km";
    const runs = descriptionRuns(nbsp);
    expect(runs.map((run) => run.text).join("")).toBe(nbsp);
    expect(runs.find((run) => run.text === "\u00a0")).toEqual({ text: "\u00a0", joined: false });
  });
});

describe("paragraphs", () => {
  it("splits after each newline and joins back to the same text", () => {
    expect(paragraphs("CEO\n\n2024 — now")).toEqual(["CEO\n", "\n", "2024 — now"]);
    expect(paragraphs("Mistral CEO")).toEqual(["Mistral CEO"]);
    expect(paragraphs("")).toEqual([""]);
  });
});

describe("PersonCard description", () => {
  it("one block per paragraph, so each is balanced; the copied text keeps the newlines", () => {
    const multi = "Head of Design at Northwind, Berlin.\nPreviously led the mobile team at Contoso (2019–2023).";
    const el = description(["photo"], true, { description: multi });
    expect([...el.children].map((child) => [child.className, child.textContent])).toEqual([
      ["block", "Head of Design at Northwind, Berlin.\n"],
      ["block", "Previously led the mobile team at Contoso (2019–2023)."],
    ]);
  });

  it("as a caption: centred, balanced, the caption width within its column, no hyphenation, newlines kept", () => {
    const el = description(["photo"], true);
    expect(el.className.split(" ")).toEqual(
      expect.arrayContaining(["text-center", "text-balance", "w-full", "max-w-caption", "whitespace-pre-line"]),
    );
    expect(el.className).not.toContain("card-wrap");
    expect([...el.querySelectorAll("span.whitespace-nowrap")].map((span) => span.textContent)).toContain(
      "(Jul 2026–Feb 2027);",
    );
  });

  it("a long chain has no nowrap span, so it wraps inside the column", () => {
    const chain = "2019 - 2020 - 2021 - 2022 - 2023 - 2024 - 2025 - 2026 - 2027 - 2028 - 2029 - 2030"; // " – " would shape (063)
    const el = description(["photo"], true, { description: chain });
    expect(el.textContent).toBe(chain);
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

  it("as the question on 3+ lines: left-aligned and balanced, in the card column", () => {
    measure(3);
    const el = description(["description"], false);
    expect(el.className.split(" ")).toEqual(expect.arrayContaining(["text-left", "text-balance", "max-w-card"]));
  });

  it("as the question on 2 lines: centred and balanced", () => {
    measure(2);
    const el = description(["description"], false);
    expect(el.className.split(" ")).toEqual(expect.arrayContaining(["text-center", "text-balance"]));
  });
});

// Spec 063: a description with a role line is shaped, centred, one block per line; screen readers get the raw text.
describe("PersonCard shaped description", () => {
  const raw = "Staff Engineer, Payments, Oslo — works on the ledger; runs the on-call rota";

  function shaped(prompt: string[], revealed: boolean, fields: Record<string, string> = {}) {
    render(PersonCard, {
      props: { card: card(prompt, { description: raw, ...fields }), revealed, onPhotoFailed() {} },
    });
    const lines = [...document.querySelectorAll("[aria-hidden='true'] > span.block")] as HTMLElement[];
    return { lines, text: lines.map((line) => line.textContent?.replace(/\s+/g, " ").trim()) };
  }

  it("draws the headline and each detail as a sentence on its own line", () => {
    expect(shaped(["photo"], true).text).toEqual([
      "Staff Engineer, Payments, Oslo.",
      "Works on the ledger.",
      "Runs the on-call rota.",
    ]);
  });

  it("as the question: a medium card-3 headline over card-body details, centred, details within the caption", () => {
    const { lines } = shaped(["description"], false);
    expect(lines[0]!.className.split(" ")).toEqual(expect.arrayContaining(["text-card-3", "font-medium"]));
    expect(lines[1]!.className.split(" ")).toEqual(
      expect.arrayContaining(["text-card-body", "font-normal", "max-w-caption"]),
    );
    expect(lines[0]!.closest("[data-testid='study.front']")!.className).toContain("text-center");
  });

  it("as the answer: a regular card-body headline over card-caption details, with or without a photo", () => {
    for (const fields of [{}, { photo: "" }] as Record<string, string>[]) {
      const { lines } = shaped(["name"], true, fields);
      expect(lines[0]!.className.split(" ")).toEqual(expect.arrayContaining(["text-card-body", "font-normal"]));
      expect(lines[1]!.className.split(" ")).toEqual(expect.arrayContaining(["text-card-caption", "max-w-caption"]));
      cleanup();
    }
  });

  it("screen readers read the raw string once; the shaped lines are hidden from them", () => {
    shaped(["description"], false);
    const front = screen.getByTestId("study.front");
    expect(front.querySelector(".sr-only")!.textContent).toBe(raw);
    expect(front.querySelector("[aria-hidden='true']")!.textContent).toContain("Works on the ledger.");
  });

  it("recedes when revealed as the prompt", () => {
    shaped(["description"], true);
    expect(screen.getByTestId("study.front").className).toContain("text-ink-receded");
  });

  it("the hint sits 40 px below a shaped prompt, 16 px below an unshaped one", () => {
    shaped(["description"], false);
    expect(screen.getByTestId("study.answerHint").className).toContain("mt-6");
    cleanup();
    render(PersonCard, { props: { card: card(["description"]), revealed: false, onPhotoFailed() {} } });
    expect(screen.getByTestId("study.answerHint").className).not.toContain("mt-6");
  });

  it("an unshaped description keeps the 042 paragraph", () => {
    const el = description(["description"], false);
    expect(el.querySelector(".sr-only")).toBeNull();
  });
});
