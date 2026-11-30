// Spec 021's ladder: the mockup states (AC 14), the edge rows (AC 15) and the step notices (AC 16), as iOS LadderTests.
import { describe, expect, it } from "vitest";
import { isDone, Ladder } from "../src/lib/ladder";
import type { DeckStats } from "../src/lib/types";

function ladder({
  atRisk = [0, 0],
  reviews = [0, 0],
  newToday = 0,
  milestone = 15,
  dueNew = 0,
}: {
  atRisk?: [number, number];
  reviews?: [number, number];
  newToday?: number;
  milestone?: number;
  dueNew?: number;
}) {
  const stats: DeckStats = {
    total: 100,
    due: 0,
    new: 0,
    reviewed_today: 0,
    next_due: null,
    new_today: newToday,
    milestone,
    streak: 0,
    streak_start: null,
    history_start: "2026-11-30",
    history: "p",
    due_new: dueNew,
    at_risk_total: atRisk[1],
    at_risk_done: atRisk[0],
    reviews_total: reviews[1],
    reviews_done: reviews[0],
  };
  return new Ladder(stats);
}

const rows = (l: Ladder) => l.rows.map((r) => (isDone(r) ? `${r.label} ✓` : `${r.label} ${r.done}/${r.total}`));
const counter = (l: Ladder) => (l.counter ? `${l.counter.count} ${l.counter.unit}` : undefined);

describe("Ladder", () => {
  it("a backlog starts at risk", () => {
    const l = ladder({ atRisk: [6, 14], reviews: [6, 52], dueNew: 40 });
    expect(rows(l)).toEqual(["At risk 6/14"]);
    expect(counter(l)).toBe("8 at risk");
  });

  it("at risk done, then reviews", () => {
    const l = ladder({ atRisk: [14, 14], reviews: [30, 52], dueNew: 40 });
    expect(rows(l)).toEqual(["At risk ✓", "Reviews 30/52"]);
    expect(counter(l)).toBe("22 to review");
  });

  it("reviews done, then the first new step", () => {
    const l = ladder({ atRisk: [14, 14], reviews: [52, 52], newToday: 9, dueNew: 40 });
    expect(rows(l)).toEqual(["At risk ✓", "Reviews ✓", "15 new 9/15"]);
    expect(counter(l)).toBe("6 new");
  });

  it("many new shows only the highest finished step", () => {
    const l = ladder({ atRisk: [14, 14], reviews: [52, 52], newToday: 49, dueNew: 30 });
    expect(rows(l)).toEqual(["At risk ✓", "Reviews ✓", "45 new ✓", "60 new 49/60"]);
    expect(counter(l)).toBe("11 new");
    expect(l.rows.map((r) => r.kind)).toEqual(["atRisk", "reviews", "newDone", "new"]);
  });

  it("a normal day has no at-risk row", () => {
    const l = ladder({ reviews: [12, 20] });
    expect(rows(l)).toEqual(["Reviews 12/20"]);
    expect(counter(l)).toBe("8 to review");
  });

  it("no new cards waiting: the day's total and no current row", () => {
    const l = ladder({ newToday: 7 });
    expect(rows(l)).toEqual(["7 new ✓"]);
    expect(l.current).toBeUndefined();
    expect(counter(l)).toBeUndefined();
  });

  it("a finished step with new cards waiting", () => {
    const l = ladder({ newToday: 15, dueNew: 3 });
    expect(rows(l)).toEqual(["15 new ✓", "30 new 15/30"]);
    expect(counter(l)).toBe("3 new");
  });

  it("a reopened Reviews hides the steps after it", () => {
    const l = ladder({ atRisk: [14, 14], reviews: [52, 53], newToday: 20, dueNew: 10 });
    expect(rows(l)).toEqual(["At risk ✓", "Reviews 52/53"]);
    expect(counter(l)).toBe("1 to review");
  });

  it("a milestone of 0 counts as 1", () => {
    expect(rows(ladder({ newToday: 2, milestone: 0, dueNew: 1 }))).toEqual(["2 new ✓", "3 new 2/3"]);
  });

  it("notices", () => {
    const after = (a: Ladder, b: Ladder) => a.notice(b);
    expect(
      after(ladder({ atRisk: [14, 14], reviews: [14, 52] }), ladder({ atRisk: [13, 14], reviews: [13, 52] })),
    ).toBe("At risk");
    expect(
      after(ladder({ atRisk: [14, 14], reviews: [52, 52] }), ladder({ atRisk: [14, 14], reviews: [51, 52] })),
    ).toBe("Reviews");
    expect(
      after(ladder({ atRisk: [14, 14], reviews: [52, 52] }), ladder({ atRisk: [13, 14], reviews: [51, 52] })),
    ).toBe("Reviews");
    expect(after(ladder({ newToday: 15, dueNew: 5 }), ladder({ newToday: 14, dueNew: 6 }))).toBe("15 new");
    const same = ladder({ atRisk: [3, 14], reviews: [3, 52], newToday: 4, dueNew: 5 });
    expect(same.notice(same)).toBeUndefined();
  });
});
