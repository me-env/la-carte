// Card text size and alignment (spec 017), a port of iOS `CardText`. The tier comes from character counts, so it
// never changes with the width or while editing; the axis comes from rendered lines (1–2 centred, 3+ leading).

export const shortLimit = 24;
export const longLimit = 60;

export type Tier = "card-1" | "card-2" | "card-3" | "card-body";

/** The classes the script chooses; written out whole so Tailwind generates them. */
export const tierClass: Record<Tier, string> = {
  "card-1": "text-card-1",
  "card-2": "text-card-2",
  "card-3": "text-card-3",
  "card-body": "text-card-body",
};
/** One axis per paragraph: 1–2 lines centred and balanced, 3+ leading and pretty. */
export const centredClass = "text-center text-balance card-wrap";
export const leadingClass = "text-left text-pretty card-wrap";

const segmenter = new Intl.Segmenter("en", { granularity: "grapheme" });

/** Characters as a reader counts them (grapheme clusters, as Swift's `count`). */
function length(text: string): number {
  return [...segmenter.segment(text)].length;
}

/** More than `longLimit` characters or a line break, surrounding whitespace not counted. */
export function isLong(text: string): boolean {
  const trimmed = text.trim();
  return length(trimmed) > longLimit || /[\n\r]/.test(trimmed);
}

function isShort(text: string): boolean {
  return !isLong(text) && length(text.trim()) <= shortLimit;
}

/** The question depends only on itself: it's shown before the answer, so it must not hint at it. */
export function promptTier(prompt: string): Tier {
  if (isLong(prompt)) return "card-3";
  return isShort(prompt) ? "card-1" : "card-2";
}

/** A tier below the question: a short answer is `card-3` (medium under a leading question), else `card-body`. */
export function answerTier(answer: string): Tier {
  return isShort(answer) ? "card-3" : "card-body";
}

/** Answers are regular; only a short (`card-3`) answer under a leading question is medium (web-app.md §11 #4). */
export function answerWeight(answer: string, questionLeads: boolean): "font-medium" | "font-normal" {
  return questionLeads && answerTier(answer) === "card-3" ? "font-medium" : "font-normal";
}

/** Rendered lines of a block from its height and its line height (both in px). */
export function lineCount(height: number, lineHeight: number): number {
  return lineHeight > 0 ? Math.round(height / lineHeight) : 1;
}

/** 3+ lines lead. One axis per card (#16): under a leading question the answer leads too. */
export function leads(lines: number): boolean {
  return lines >= 3;
}

/** What a person card asks to recall, from its answer fields: "Name and description?" (spec 014d). */
export function answerHint(answer: string[], fields: Record<string, string>): string {
  const shown = answer.filter((name) => fields[name]);
  const list = new Intl.ListFormat("en", { type: "conjunction" }).format(shown);
  return `${list.charAt(0).toUpperCase()}${list.slice(1)}?`;
}

/** The paragraphs of a text, each keeping its trailing newline, so they join back to it ("a\n\nb" → "a\n", "\n", "b").
 *  Each one is its own block: Chromium balances only up to a forced break, and leaves the lines after it greedy. */
export function paragraphs(text: string): string[] {
  return text.split(/(?<=\n)/);
}

/** The longest joined run: a small local pair, never a chain long enough to drop to the next line whole. */
export const joinedRunLimit = { words: 3, characters: 24 };

/** A person description in runs (design-system.md "Line breaking"): lines break only at spaces, never before a dash or
 *  a number ("Lyon. —", "Feb 2027") and never inside a word with a dash ("full-time", "2026–Feb"). A `joined` run is
 *  short (`joinedRunLimit`) and laid out `whitespace-nowrap`; a longer chain ("2016 – 2017 – … – 2026", a phone
 *  number) is not joined and wraps normally. Only plain spaces join: a no-break space ("10 km") or a newline stays its
 *  own run, the browser already keeps or breaks it. The text is unchanged: runs join back to it. */
export function descriptionRuns(text: string): { text: string; joined: boolean }[] {
  const runs: { text: string; joined: boolean }[] = [];
  let group: string[] = []; // words and the plain spaces that join them
  const push = (part: string) => runs.push({ text: part, joined: / |\S\p{Pd}|\p{Pd}\S/u.test(part) });
  const end = () => {
    const joined = group.join("");
    const words = group.filter((part) => part.trim()).length;
    if (words <= joinedRunLimit.words && length(joined) <= joinedRunLimit.characters) {
      if (joined) push(joined);
    } else group.forEach((part) => runs.push({ text: part, joined: false }));
    group = [];
  };
  const parts = text.split(/(\s+)/);
  parts.forEach((part, index) => {
    const isSpace = index % 2 === 1;
    if (!isSpace) group.push(part);
    else if (/^ +$/.test(part) && group.length && /^[\p{Pd}\d]/u.test(parts[index + 1] ?? "")) group.push(part);
    else {
      end();
      runs.push({ text: part, joined: false });
    }
  });
  end();
  return runs;
}
