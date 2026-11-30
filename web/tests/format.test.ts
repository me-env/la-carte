import { describe, expect, it } from "vitest";
import { nextDueText, relative } from "../src/lib/format";

const now = new Date("2026-11-30T12:00:00Z");
const later = (seconds: number) => new Date(now.getTime() + seconds * 1000);

describe("format", () => {
  it("writes the largest whole unit, as iOS", () => {
    expect(relative(later(23 * 3600 + 40 * 60), now)).toBe("in 23 hours");
    expect(relative(later(90), now)).toBe("in 1 minute");
    expect(relative(later(5), now)).toBe("in 5 seconds");
    expect(relative(later(3 * 86_400), now)).toBe("in 3 days");
    expect(relative(later(-120), now)).toBe("2 minutes ago");
  });

  it("says when the next card is due", () => {
    expect(nextDueText(later(23 * 3600).toISOString(), now)).toBe("Next card in 23 hours");
  });
});
