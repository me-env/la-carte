// Card font options (spec 041): the card typeface (System or American Typewriter) and "Heavier first letter", both
// this browser's preferences under the iOS keys `cardFont` and `cardFirstLetter`. The typeface is set on <html> as
// `data-card-font="typewriter"` (none for System) so CSS draws it; `public/theme.js` applies the stored one before the
// CSS loads. The accent is markup: the card text renders `accentSegments` as spans only while the toggle is on.

export type CardTypeface = "system" | "americanTypewriter";

export const cardTypefaces: { value: CardTypeface; label: string }[] = [
  { value: "system", label: "System" },
  { value: "americanTypewriter", label: "American Typewriter" },
];

export const cardFontStorageKey = "cardFont";
export const firstLetterStorageKey = "cardFirstLetter";

/** The stored typeface; System when there is none or it isn't one of ours. */
export function storedCardTypeface(storage: Pick<Storage, "getItem">): CardTypeface {
  return storage.getItem(cardFontStorageKey) === "americanTypewriter" ? "americanTypewriter" : "system";
}

/** The stored toggle; off unless it is exactly "true". */
export function storedFirstLetter(storage: Pick<Storage, "getItem">): boolean {
  return storage.getItem(firstLetterStorageKey) === "true";
}

/** Stores `typeface` and applies it to `root` (<html>) at once. */
export function applyCardTypeface(typeface: CardTypeface, storage: Pick<Storage, "setItem">, root: HTMLElement) {
  storage.setItem(cardFontStorageKey, typeface);
  if (typeface === "americanTypewriter") root.dataset.cardFont = "typewriter";
  else delete root.dataset.cardFont;
}

const graphemes = new Intl.Segmenter("en", { granularity: "grapheme" });

/** A letter or digit (iOS `isLetter || isNumber`), its combining marks included; a keycap like "1️⃣" is an emoji. */
function isWordCharacter(character: string): boolean {
  return /^[\p{L}\p{N}]/u.test(character) && !/[\uFE0F\u20E3]/u.test(character);
}

/** The text cut so that each word's first character is its own `accent` piece (spec 041 decision 6). A word is a run
 *  of letters or digits; characters are grapheme clusters, so "é", flags and emoji sequences are never cut. Text
 *  without spaces (CJK) is one word. The pieces joined give back the text unchanged. */
export function accentSegments(text: string): { text: string; accent: boolean }[] {
  const pieces: { text: string; accent: boolean }[] = [];
  let inWord = false;
  for (const { segment } of graphemes.segment(text)) {
    const accent = isWordCharacter(segment) && !inWord;
    inWord = isWordCharacter(segment);
    const last = pieces.at(-1);
    if (!accent && last && !last.accent) last.text += segment;
    else pieces.push({ text: segment, accent });
  }
  return pieces;
}
