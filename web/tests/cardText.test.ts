// Spec 017: the tier from characters (≤ 24, 25–60, longer or a line break), the axis from rendered lines.
import { describe, expect, it } from "vitest";
import {
  answerHint,
  answerTier,
  answerWeight,
  displayed,
  isLong,
  leads,
  lineCount,
  personDescription,
  promptTier,
} from "../src/lib/cardText";

describe("cardText", () => {
  it("tiers the question by length", () => {
    expect(promptTier("serendipity")).toBe("card-1");
    expect(promptTier("x".repeat(24))).toBe("card-1");
    expect(promptTier("x".repeat(25))).toBe("card-2");
    expect(promptTier("x".repeat(60))).toBe("card-2");
    expect(promptTier("x".repeat(61))).toBe("card-3");
    expect(promptTier("two\nlines")).toBe("card-3");
  });

  it("ignores surrounding whitespace and counts what a reader sees", () => {
    expect(promptTier(`  ${"x".repeat(24)}\n `)).toBe("card-1");
    expect(promptTier("👩‍👩‍👧‍👦".repeat(24))).toBe("card-1");
    expect(isLong("a\nb")).toBe(true);
  });

  it("puts the answer a tier below", () => {
    expect(answerTier("memory")).toBe("card-3");
    expect(answerTier("finding something good without looking for it")).toBe("card-body");
  });

  it("keeps answers regular, medium only for a short answer under a leading question", () => {
    const long = "finding something good without looking for it";
    expect(answerWeight("memory", true)).toBe("font-medium");
    expect(answerWeight("memory", false)).toBe("font-normal");
    expect(answerWeight(long, true)).toBe("font-normal");
    expect(answerWeight(long, false)).toBe("font-normal");
  });

  it("leads from three rendered lines", () => {
    expect(lineCount(39, 39)).toBe(1);
    expect(lineCount(78.2, 39.1)).toBe(2);
    expect(lineCount(117, 39)).toBe(3);
    expect(leads(2)).toBe(false);
    expect(leads(3)).toBe(true);
  });

  it("writes a person card's hint", () => {
    expect(answerHint(["name", "description"], { name: "Ada", description: "x" })).toBe("Name and description?");
    expect(answerHint(["photo", "description"], { photo: "https://e/x.jpg", description: "" })).toBe("Photo?");
  });
});

// Spec 063: the same cases as iOS `PersonDescriptionTests`. The shape comes from the writer's punctuation, the words
// are never changed.
describe("personDescription", () => {
  it("a spaced dash splits the headline from the details", () => {
    const shape = personDescription(
      "Head of Platform, Northern Europe, Copenhagen. — Previously ran developer relations " +
        "at Contoso (2019–2024); joined Fabrikam in Sep 2025.",
    );
    expect(shape.headline).toBe("Head of Platform, Northern Europe, Copenhagen.");
    expect(shape.details).toEqual([
      "Previously ran developer relations at Contoso (2019–2024)",
      "joined Fabrikam in Sep 2025.",
    ]);
  });

  it("semicolons and sentences become lines; a colon doesn't split", () => {
    const shape = personDescription(
      "Staff Engineer, Payments, Oslo. — Works on the ledger: refunds, payouts and " +
        "reconciliation; runs the on-call rota. Mentors two new hires.",
    );
    expect(shape.details).toEqual([
      "Works on the ledger: refunds, payouts and reconciliation",
      "runs the on-call rota.",
      "Mentors two new hires.",
    ]);
  });

  it("without a dash, the first sentence is the headline", () => {
    const shape = personDescription("Product designer at Northwind, Lisbon. Leads the onboarding redesign.");
    expect(shape.headline).toBe("Product designer at Northwind, Lisbon.");
    expect(shape.details).toEqual(["Leads the onboarding redesign."]);
  });

  it("an en dash counts like an em dash", () => {
    expect(personDescription("Audio lead, North Radio – runs the morning desk").headline).toBe(
      "Audio lead, North Radio",
    );
  });

  it("short, single-sentence or multi-line text stays one paragraph", () => {
    expect(personDescription("Pastry chef, Lyon.").headline).toBeNull();
    expect(
      personDescription("runs the bakery on the corner of Elm Street and sings in the choir every Sunday").headline,
    ).toBeNull();
    expect(personDescription("Head of Sales, Oslo.\nAsk about the Q3 plan.").headline).toBeNull();
  });

  it("abbreviations and initials don't end a sentence", () => {
    expect(personDescription("Works with Dr. Moreau at St. Anne hospital in Lyon").headline).toBeNull();
    expect(personDescription("Reports to J. Smith on the platform team, Berlin").headline).toBeNull();
  });

  it("a first sentence over 80 characters is no headline", () => {
    const first = "word ".repeat(20) + "end.";
    expect(personDescription(`${first} Second sentence here.`).headline).toBeNull();
  });

  it("only the separators are dropped", () => {
    const shape = personDescription("Chef, Lyon — bakes bread, cakes, etc.; teaches classes...");
    expect(shape.headline).toBe("Chef, Lyon");
    expect(shape.details).toEqual(["bakes bread, cakes, etc.", "teaches classes..."]);
  });

  it("stray punctuation at line ends is dropped", () => {
    const shape = personDescription(
      "Designer, Studio North: — - leads the brand work,; -; Projects: ; mentors juniors -",
    );
    expect(shape.headline).toBe("Designer, Studio North");
    expect(shape.details).toEqual(["leads the brand work", "Projects", "mentors juniors"]);
    expect(shape.details.map(displayed)).toEqual(["Leads the brand work.", "Projects.", "Mentors juniors."]);
  });

  it("a headline of only punctuation is no headline", () => {
    expect(personDescription(":, — runs the bakery on the corner of Elm Street").headline).toBeNull();
  });

  it("inner punctuation and ranges stay; a spaced hyphen never splits", () => {
    const shape = personDescription("Analyst, Oslo — covers 2019 - 2024: rates, FX; e-mail first");
    expect(shape.details).toEqual(["covers 2019 - 2024: rates, FX", "e-mail first"]);
    expect(personDescription("Board member 2019 - 2024 at the Oslo rowing club").headline).toBeNull();
  });

  it("lines are drawn as sentences", () => {
    expect(displayed("also mentors two new hires.")).toBe("Also mentors two new hires.");
    expect(displayed("runs the on-call rota")).toBe("Runs the on-call rota.");
    expect(displayed("iOS lead")).toBe("iOS lead.");
    expect(displayed("(2019–2024) contractor?")).toBe("(2019–2024) contractor?");
    expect(displayed("teaches classes...")).toBe("Teaches classes...");
  });
});
