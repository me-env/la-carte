// Spec 017: the tier from characters (≤ 24, 25–60, longer or a line break), the axis from rendered lines.
import { describe, expect, it } from "vitest";
import { answerHint, answerTier, answerWeight, isLong, leads, lineCount, promptTier } from "../src/lib/cardText";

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
