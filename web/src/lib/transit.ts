// A station card's drawing (spec 039 "Design notes"), the web port of iOS `TransitStrip.Layout`: the rows of a line
// strip, where its stroke runs, the roundel's shape, and what a screen reader hears. The server builds the strip
// (`Card.transit`); this only lays it out.

import type { NoteCard, Transit, TransitLine } from "./types";

/** The drawn sizes in px, in one place while design-lead settles them (spec 039 design notes). Row pitch (56), the
 *  dot column (36), the stroke's 24 px past an end dot and the block's 340 px are classes in `TransitCard.svelte`. */
export const metrics = {
  /** The stroke's width. */
  stroke: 6,
  /** A stop's dot, ring included, and the ring's width. */
  dot: 14,
  hiddenDot: 22,
  ring: 3.5,
  /** The strip's roundel (height); the lines card's roundels; the empty roundel's ring. */
  roundel: 36,
  linesRoundel: 44,
  emptyRing: 1.5,
  /** A roundel's width per label character beyond two ("3bis"), so the capsule fits its label. */
  capsulePerChar: 10,
};

/** One stop of a strip, top to bottom. The stroke runs above (below) its dot unless it is the strip's first (last)
 *  stop and the line ends there, i.e. that terminus has no `from` (`to`) label (AC 19). */
export interface StripRow {
  name: string;
  isHidden: boolean;
  strokeAbove: boolean;
  strokeBelow: boolean;
}

export function stripRows(transit: Transit): StripRow[] {
  const last = transit.stops.length - 1;
  return transit.stops.map((name, index) => ({
    name,
    isHidden: index === transit.hidden,
    strokeAbove: index > 0 || transit.from !== null,
    strokeBelow: index < last || transit.to !== null,
  }));
}

/** A roundel's box: a circle for one or two characters, a capsule for "3bis", "7bis". */
export function roundelSize(label: string, height: number): { width: number; height: number } {
  const extra = Math.max(0, [...label].length - 2);
  return { width: height + extra * metrics.capsulePerChar, height };
}

/** The strip's accessibility label: "Line 1, toward Château de Vincennes: Louvre–Rivoli, unknown station, …". */
export function stripLabel(transit: Transit, revealed: boolean): string {
  const toward = transit.to ?? transit.stops.at(-1) ?? "";
  const stops = transit.stops.map((name, index) => (index === transit.hidden && !revealed ? "unknown station" : name));
  return `Line ${transit.line?.line ?? ""}, toward ${toward}: ${stops.join(", ")}`;
}

/** A lines card's accessibility label: "Châtelet: 5 lines" before, "Châtelet: lines 1, 4, 7, 11, 14" after. */
export function linesLabel(station: string, lines: TransitLine[], revealed: boolean): string {
  return revealed
    ? `${station}: lines ${lines.map((line) => line.line).join(", ")}`
    : `${station}: ${lines.length} lines`;
}

/** A station card's name in the editor (AC 25): "Neighbours · 1", "Lines". */
export function angleLabel(card: Pick<NoteCard, "prompt">): string {
  const [angle = "", line] = card.prompt;
  const name = angle.charAt(0).toUpperCase() + angle.slice(1);
  return line === undefined ? name : `${name} · ${line}`;
}
