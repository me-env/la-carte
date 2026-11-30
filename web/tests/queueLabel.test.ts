// Spec 028's label table (AC 9), with a fixed clock in Europe/Paris; spec 034 AC 25's meta line.
import { describe, expect, it } from "vitest";
import { directionsText, queueLabel } from "../src/lib/queueLabel";
import type { Note } from "../src/lib/types";
import { note } from "./fakes";

const zone = "Europe/Paris";

/** A one-card note whose next card is ready at `readyAt`, in `state`. */
function ready(readyAt: string, state: Note["cards"][number]["state"] = "review"): Note {
  const value = note("n", {}, [[["front"], ["back"]]]);
  return { ...value, cards: [{ ...value.cards[0]!, state }], next: { card_id: "n-c0", ready_at: readyAt } };
}

const label = (readyAt: string, now: string, state?: Note["cards"][number]["state"]) =>
  queueLabel(ready(readyAt, state), new Date(now), zone);

describe("queueLabel (spec 028)", () => {
  it("says Reported when every card is held", () => {
    expect(queueLabel({ ...ready("2026-11-30T10:00:00Z"), next: null }, new Date(), zone)).toBe("Reported");
  });

  it("says New or In queue when the next card is ready", () => {
    expect(label("2026-11-30T09:00:00Z", "2026-11-30T10:00:00Z", "new")).toBe("New");
    expect(label("2026-11-30T10:00:00Z", "2026-11-30T10:00:00Z", "review")).toBe("In queue");
  });

  it("counts calendar days in the device's zone", () => {
    // 23:30 → 00:30 the next day (Paris, UTC+1 in November).
    expect(label("2026-11-30T23:30:00Z", "2026-11-30T22:30:00Z")).toBe("Tomorrow");
    // 00:10 → 23:50 the same day.
    expect(label("2026-11-30T22:50:00Z", "2026-11-29T23:10:00Z")).toBe("Later today");
    const day = (days: number) => new Date(Date.parse("2026-11-30T11:00:00Z") + days * 86_400_000).toISOString();
    const now = "2026-11-30T10:00:00Z";
    expect(label(day(3), now)).toBe("In 3 days");
    expect(label(day(13), now)).toBe("In 13 days");
    expect(label(day(20), now)).toBe("In 2 weeks");
    expect(label(day(125), now)).toBe("In 4 months");
    expect(label(day(400), now)).toBe("In 1 year");
    expect(label(day(800), now)).toBe("In 2 years");
  });

  it("a buried new card shows its time, not New", () => {
    expect(label("2026-11-30T15:00:00Z", "2026-11-30T10:00:00Z", "new")).toBe("Later today");
  });

  it("says N directions for 2+ cards, nothing for one", () => {
    expect(directionsText(note("a"))).toBe("2 directions");
    expect(directionsText(note("b", {}, [[["front"], ["back"]]]))).toBeNull();
  });
});
