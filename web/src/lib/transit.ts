// A station card's drawing (spec 039 "Design notes"), the web port of iOS `TransitStrip.Layout`: the rows of a line
// strip, where its stroke runs, the roundel's shape, and what a screen reader hears. The server builds the strip
// (`Card.transit`); this only lays it out.

import type { NoteCard, Transit, TransitLine } from "./types";

/** The SVG sizes in px (spec 039 "Design notes"). The box sizes are classes: rows (stops 56, termini 44), the dot
 *  column (36), the roundels (`LineRoundel`) and the block's 340 px (`max-w-strip`). */
export const metrics = {
  /** The stroke's width. */
  stroke: 6,
  /** A stop's dot, ring included, and the ring's width. */
  dot: 14,
  hiddenDot: 22,
  ring: 3.5,
  /** The lines card's empty roundel: its ring's width. */
  emptyRing: 1.5,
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

/** A roundel is a circle for one or two characters, a capsule for "3bis", "7bis". */
export function isCapsule(label: string): boolean {
  return [...label].length > 2;
}

/** The strip's accessibility label: "Line 1, toward Château de Vincennes: Louvre–Rivoli, unknown station, …".
 *  Without a `to`, the direction is the last stop, so it says "unknown station" too while that stop is the hidden one
 *  (the label never names the answer before reveal). */
export function stripLabel(transit: Transit, revealed: boolean): string {
  const stops = transit.stops.map((name, index) => (index === transit.hidden && !revealed ? "unknown station" : name));
  const toward = transit.to ?? stops.at(-1) ?? "";
  return `Line ${transit.line?.line ?? ""}, toward ${toward}: ${stops.join(", ")}`;
}

/** A lines card's accessibility label: "Châtelet: 5 lines" before, "Châtelet: lines 1, 4, 7, 11, 14" after. */
export function linesLabel(station: string, lines: TransitLine[], revealed: boolean): string {
  return revealed
    ? `${station}: lines ${lines.map((line) => line.line).join(", ")}`
    : `${station}: ${lines.length} lines`;
}

/** A place card's badge row (spec 064): while hidden, the first line and only whether there are others (never how
 *  many: the crossing would give the station away); once revealed, every line in network order. */
export function placeLines(lines: TransitLine[], revealed: boolean): { shown: TransitLine[]; more: boolean } {
  return revealed || lines.length < 2 ? { shown: lines, more: false } : { shown: lines.slice(0, 1), more: true };
}

/** A station card drawn on our OpenStreetMap base map: a map card (spec 049 decision 1) or a place card (spec 051). */
export function isMapCard(card: Pick<NoteCard, "prompt">): boolean {
  return card.prompt[0] === "map" || card.prompt[0] === "place";
}

/** The base map's credit under a mapped station (spec 049 AC 27). `Note.station.attribution` is the network data's
 *  only; the map's full notice comes with each map card, not with the note. */
export const mapCredit = "Map data © OpenStreetMap contributors (ODbL)";

/** A station card's name in the editor (AC 25): "Neighbours · 1", "Lines", "Map", "Place" (spec 051 AC 24). */
export function angleLabel(card: Pick<NoteCard, "prompt">): string {
  const [angle = "", line] = card.prompt;
  const name = angle.charAt(0).toUpperCase() + angle.slice(1);
  return line === undefined ? name : `${name} · ${line}`;
}
