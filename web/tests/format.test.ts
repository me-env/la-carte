import { describe, expect, it } from "vitest";
import { addedText, nextDueText, relative, tokenDetail } from "../src/lib/format";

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

  it("names yesterday and now in the named presentation", () => {
    expect(relative(later(-86_400), now, "named")).toBe("yesterday");
    expect(relative(later(-7200), now, "named")).toBe("2 hours ago");
    expect(relative(now, now, "named")).toBe("now");
  });

  it("writes an access token's footnote parts: created, last used or never, the expiry if any (AC 42)", () => {
    const token = { created_at: "2026-11-12T12:00:00Z", last_used_at: null, expires_at: null };
    expect(tokenDetail(token, now)).toEqual(["Created 12 Nov", "Never used"]);
    expect(
      tokenDetail({ ...token, last_used_at: later(-7200).toISOString(), expires_at: "2027-02-10T12:00:00Z" }, now),
    ).toEqual(["Created 12 Nov", "Last used 2 hours ago", "Expires 10 Feb 2027"]);
  });

  it("drops the year of a date in the current year only (web-app.md §13)", () => {
    const token = { created_at: "2025-12-31T12:00:00Z", last_used_at: null, expires_at: "2026-12-01T12:00:00Z" };
    expect(tokenDetail(token, now)).toEqual(["Created 31 Dec 2025", "Never used", "Expires 1 Dec"]);
  });
});

describe("addedText (web-app.md §14.8)", () => {
  it("says when the note was added, with the year only outside this one", () => {
    const now = new Date("2026-12-01T12:00:00Z");
    expect(addedText("2026-11-12T09:00:00Z", now)).toBe("Added 12 Nov");
    expect(addedText("2025-02-10T09:00:00Z", now)).toBe("Added 10 Feb 2025");
  });
});
