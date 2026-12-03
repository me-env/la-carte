// What Study does with a note, from the server's `next` (spec 028): in the queue now, or which calendar day it comes
// back, in the device's time zone. The port of iOS `Note.queueLabel(now:calendar:)`.

import type { Note } from "./types";

/** Days since 1970-01-01 of the calendar day `date` falls on in `timeZone`. */
function dayNumber(date: Date, timeZone: string): number {
  const parts = new Intl.DateTimeFormat("en-US", { timeZone, year: "numeric", month: "numeric", day: "numeric" })
    .formatToParts(date)
    .reduce<Record<string, number>>((all, part) => ({ ...all, [part.type]: Number(part.value) }), {});
  return Date.UTC(parts.year!, parts.month! - 1, parts.day!) / 86_400_000;
}

export function queueLabel(
  note: Pick<Note, "next" | "cards">,
  now: Date,
  timeZone = Intl.DateTimeFormat().resolvedOptions().timeZone,
): string {
  const next = note.next;
  if (!next) return "Reported";
  const readyAt = new Date(next.ready_at);
  if (readyAt <= now) return note.cards.find((card) => card.id === next.card_id)?.state === "new" ? "New" : "In queue";
  const days = dayNumber(readyAt, timeZone) - dayNumber(now, timeZone);
  if (days <= 0) return "Later today";
  if (days === 1) return "Tomorrow";
  if (days <= 13) return `In ${days} days`;
  if (days <= 59) return `In ${Math.floor(days / 7)} weeks`;
  if (days <= 364) return `In ${Math.floor(days / 30)} months`;
  return days < 730 ? "In 1 year" : `In ${Math.floor(days / 365)} years`;
}

/** The meta line's right side: "3 directions", nothing for a one-card note (spec 028); a station's cards are angles,
 *  not directions: "2 cards" (spec 039). */
export function directionsText(note: Pick<Note, "cards" | "type">): string | null {
  if (note.cards.length < 2) return null;
  return `${note.cards.length} ${note.type === "station" ? "cards" : "directions"}`;
}
