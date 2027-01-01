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
/** A leading answer under a centred question (spec 042): left, balanced (pretty re-wraps once the box shrinks to its
 *  widest line, balance keeps its lines), the block centred in the column (`fitToWidestLine`). */
export const centredBlockClass = "self-center text-left text-balance card-wrap";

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

/** The width of the widest drawn line, from a text's client rects (`Range.getClientRects()`): rects whose vertical
 *  middles fall inside one another's top–bottom are one line (spans of one line, e.g. a joined run). Empty rects are
 *  left out. A leading block shrinks to this width so it can be centred on its widest line (spec 042). */
export function widestLine(rects: Iterable<{ top: number; bottom: number; left: number; right: number }>): number {
  const lines: { top: number; bottom: number; left: number; right: number }[] = [];
  for (const rect of rects) {
    if (rect.right - rect.left <= 0) continue;
    const middle = (rect.top + rect.bottom) / 2;
    const line = lines.find((l) => middle >= l.top && middle <= l.bottom);
    if (!line)
      lines.push({ top: rect.top, bottom: rect.bottom, left: rect.left, right: rect.right }); // DOMRect: getters
    else {
      line.left = Math.min(line.left, rect.left);
      line.right = Math.max(line.right, rect.right);
    }
  }
  return Math.max(0, ...lines.map((line) => line.right - line.left));
}

/** Shrinks a leading block to its widest drawn line, so a centring parent centres the block, not a box wider than
 *  its text (spec 042: within 4 px of the column centre). `fit` false, or nothing drawn yet, leaves the box as laid out.
 *  Set through the CSSOM (CSP-safe, as Deck's popover): the width comes from the browser's line breaks. */
export function fitToWidestLine(el: HTMLElement, fit: boolean) {
  el.style.width = "";
  if (!fit) return;
  // Text nodes only: a range over the whole element would also return each paragraph's block box.
  const range = document.createRange();
  const rects: DOMRect[] = [];
  const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
  for (let node = walker.nextNode(); node; node = walker.nextNode()) {
    range.selectNodeContents(node);
    rects.push(...range.getClientRects());
  }
  const width = widestLine(rects);
  if (width > 0) el.style.width = `${Math.ceil(width)}px`;
}

/** A person description shaped from its own punctuation (spec 063), a port of iOS `PersonDescription`: the part before
 *  the first spaced dash (or, without one, the first sentence) is the headline, the rest is split into lines at "; "
 *  and at sentence ends. `headline` null: the description stays one paragraph (short, the writer's own line breaks,
 *  or no separator). */
export type PersonShape = { headline: string | null; details: string[] };

/** Longer than this, a first sentence isn't a role line. */
export const headlineLimit = 80;
/** Abbreviations whose period isn't a sentence end. */
const abbreviations = new Set([
  "mr", "mrs", "ms", "dr", "st", "jr", "sr", "inc", "ltd", "co", "vs", "no", "prof", "approx", "dept", "e.g", "i.e",
]); // prettier-ignore

export function personDescription(raw: string): PersonShape {
  const none = { headline: null, details: [] };
  const text = raw.trim();
  if (length(text) <= shortLimit || /[\n\r\v\f\u0085\u2028\u2029]/.test(text)) return none;
  let head: string;
  let rest: string;
  const dash = text.includes(" — ") ? " — " : text.includes(" – ") ? " – " : null;
  if (dash) {
    const at = text.indexOf(dash);
    head = text.slice(0, at);
    rest = text.slice(at + dash.length);
  } else {
    const all = sentences(text);
    if (all.length < 2) return none;
    head = all[0] ?? "";
    rest = all.slice(1).join(" ");
  }
  head = trimmedEnds(head);
  if (!head || length(head) > headlineLimit) return none;
  const details = sentences(rest)
    .flatMap((sentence) => sentence.split("; "))
    .map(trimmedEnds)
    .filter(Boolean);
  return { headline: head, details };
}

/** Splits at ". " (also "! ", "? ") followed by an uppercase letter, unless the word before is an initial or an
 *  abbreviation. Each sentence keeps its own punctuation. */
export function sentences(text: string): string[] {
  const result: string[] = [];
  let start = 0;
  for (let index = 0; index < text.length - 2; index++) {
    const char = text.charAt(index);
    if (!".!?".includes(char) || text[index + 1] !== " ") continue;
    const word = (text.slice(start, index).split(" ").filter(Boolean).pop() ?? "").toLowerCase();
    const isAbbreviation = char === "." && (length(word) === 1 || abbreviations.has(word));
    const next = String.fromCodePoint(text.codePointAt(index + 2)!);
    if (/\p{Lu}/u.test(next) && !isAbbreviation) {
      result.push(text.slice(start, index + 1));
      start = index + 2;
      index = start - 1;
    }
  }
  result.push(text.slice(start));
  return result.map((sentence) => sentence.trim()).filter(Boolean);
}

/** Trims spaces and stray punctuation at both ends (a list dash, a dangling comma or colon, a lone "-"); the writer's
 *  full stops, ellipses and inner punctuation stay. */
export function trimmedEnds(text: string): string {
  return text.replace(/^[\s,;:\-–—]+|[\s,;:\-–—]+$/gu, "");
}

/** A line as drawn: a lowercase first word gets a capital (one with a capital inside, "iOS", stays), and a line not
 *  ending in . ! ? … or : gets a full stop. Display only: the stored text and the aria-label keep the writer's text. */
export function displayed(line: string): string {
  const firstWord = line.split(/\s/)[0] ?? "";
  const first = String.fromCodePoint(line.codePointAt(0) ?? 32);
  let shown = line;
  if (/\p{Ll}/u.test(first) && !/\p{Lu}/u.test(firstWord)) shown = first.toUpperCase() + line.slice(first.length);
  const last = [...shown].pop();
  return last && !".!?…:".includes(last) ? `${shown}.` : shown;
}
