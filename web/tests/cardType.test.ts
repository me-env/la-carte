// Card font options (spec 041): the stored values (an unknown one is the default) and the heavier-first-letter split
// (decision 6, ACs 4, 8, 13): words are runs of letters or digits, characters are grapheme clusters.
import { describe, expect, it } from "vitest";
import { accentSegments, applyCardTypeface, storedCardTypeface, storedFirstLetter } from "../src/lib/cardType";

/** The accented characters only. */
const accented = (text: string) => accentSegments(text).flatMap((piece) => (piece.accent ? [piece.text] : []));

describe("card font options", () => {
  it("reads the stored values; the defaults when missing or unknown (AC 12)", () => {
    const storage = (value: string | null) => ({ getItem: () => value });
    expect(storedCardTypeface(storage(null))).toBe("system");
    expect(storedCardTypeface(storage("courier"))).toBe("system");
    expect(storedCardTypeface(storage("americanTypewriter"))).toBe("americanTypewriter");
    expect([storedFirstLetter(storage(null)), storedFirstLetter(storage("YES"))]).toEqual([false, false]);
    expect(storedFirstLetter(storage("true"))).toBe(true);
  });

  it("applies American Typewriter as data-card-font; System clears it", () => {
    const root = document.createElement("html");
    const stored = new Map<string, string>();
    const storage = { setItem: (key: string, value: string) => void stored.set(key, value) };
    applyCardTypeface("americanTypewriter", storage, root);
    expect([root.dataset.cardFont, stored.get("cardFont")]).toEqual(["typewriter", "americanTypewriter"]);
    applyCardTypeface("system", storage, root);
    expect([root.hasAttribute("data-card-font"), stored.get("cardFont")]).toEqual([false, "system"]);
  });
});

describe("accentSegments", () => {
  it("accents the first character of every word of 3 characters or more", () => {
    expect(accentSegments("the cat in Paris")).toEqual([
      { text: "t", accent: true },
      { text: "he ", accent: false },
      { text: "c", accent: true },
      { text: "at in ", accent: false },
      { text: "P", accent: true },
      { text: "aris", accent: false },
    ]);
  });

  it("never accents words under 3 characters", () => {
    expect(accented("a")).toEqual([]);
    expect(accented("of")).toEqual([]);
    expect(accented("in")).toEqual([]);
    expect(accented("the")).toEqual(["t"]);
  });

  it("keeps an apostrophe between two word characters inside the word", () => {
    expect(accented("cell's")).toEqual(["c"]);
    expect(accented("l’homme")).toEqual(["l"]);
    expect(accented("cats' toys")).toEqual(["c", "t"]);
    expect(accented("'quoted'")).toEqual(["q"]);
  });

  it("splits words on anything but letters, digits and inner apostrophes; punctuation is never accented", () => {
    expect(accented("l'été, c'est 2024-25!")).toEqual(["l", "c", "2"]);
    expect(accented("— … ?!")).toEqual([]);
  });

  it("keeps accented letters whole, composed or decomposed (AC 8)", () => {
    expect(accented("été")).toEqual(["é"]);
    expect(accented("été")).toEqual(["é"]);
  });

  it("CJK without spaces is one word; emoji, flags and keycaps are never accented or cut (AC 8)", () => {
    expect(accented("東京都 — Tokyo 🗼")).toEqual(["東", "T"]);
    expect(accented("日本の首都 🇯🇵")).toEqual(["日"]);
    expect(accentSegments("🇯🇵").map((piece) => piece.text)).toEqual(["🇯🇵"]);
    expect(accented("👩‍👩‍👧 1️⃣ okay")).toEqual(["o"]);
    expect(accented("1️⃣xyz")).toEqual(["x"]);
    expect(accented("ℹ️ info")).toEqual(["i"]);
  });

  it("an emoji between letters starts a new word", () => {
    expect(accented("fly🚀now")).toEqual(["f", "n"]);
  });

  it("joins back into the text unchanged, so copying is too (AC 13)", () => {
    for (const text of ["東京 — Tokyo 🗼", "été x", "  two  spaces\nand a line ", "", "🇯🇵"]) {
      expect(
        accentSegments(text)
          .map((piece) => piece.text)
          .join(""),
      ).toBe(text);
    }
  });
});
