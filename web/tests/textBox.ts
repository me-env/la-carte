// jsdom has no text layout: a text's box estimated from its length and font size, close to system-ui at these sizes.
// The station map tests measure with it (spec 049 AC 24): the rules are checked, not the exact pixels.
import type { Size, TextKind } from "../src/lib/transitMap";

/** The map's font sizes in px: neighbour labels (footnote), places (caption2, 0.6 px tracking), the credit. */
export const fontSize: Record<TextKind, number> = { station: 13, place: 11, credit: 9 };

export function textBox(text: string, kind: TextKind): Size {
  const size = fontSize[kind];
  const advance = size * (kind === "place" ? 0.68 : 0.55) + (kind === "place" ? 0.6 : 0);
  return { width: Math.ceil([...text].length * advance), height: Math.ceil(size * 1.2) };
}
