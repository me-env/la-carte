// jsdom has no text layout: a text's box estimated from its length and font size, close to system-ui at these sizes
// (WebKit's getBBox on the Paris fixtures: about 5.2–6.5 px a character at 13 px; semibold a little wider).
// The station map tests measure with it (spec 049 AC 24): the rules are checked, not the exact pixels.
import type { Size, TextKind } from "../src/lib/transitMap";

/** The map's font sizes in px: neighbour labels (footnote), landmarks (footnote semibold, spec 066). */
export const fontSize: Record<TextKind, number> = { station: 13, place: 13 };

export function textBox(text: string, kind: TextKind): Size {
  const size = fontSize[kind];
  const advance = size * (kind === "place" ? 0.45 : 0.42);
  return { width: Math.ceil([...text].length * advance), height: Math.ceil(size * 1.2) };
}
