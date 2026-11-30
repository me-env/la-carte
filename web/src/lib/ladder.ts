// The day's milestone ladder (spec 021), a port of iOS `Ladder`: `/stats` arranged as the counter, the milestones
// popover's rows and the step notices. Display only: it never changes what is served.

import type { DeckStats } from "./types";

export type StepKind = "atRisk" | "reviews" | "newDone" | "new";

export interface Step {
  kind: StepKind;
  label: string;
  done: number;
  total: number;
}

export const isDone = (step: Step) => step.done >= step.total;

export class Ladder {
  /** Every step of the day, done or not, in ladder order. */
  readonly steps: Step[] = [];
  private readonly newToday: number;
  private readonly milestone: number;
  private readonly dueNew: number;

  constructor(stats: DeckStats) {
    const milestone = Math.max(stats.milestone, 1);
    const finished = Math.floor(stats.new_today / milestone) * milestone;
    const next = finished + milestone;
    if (stats.at_risk_total > 0) {
      this.steps.push({ kind: "atRisk", label: "At risk", done: stats.at_risk_done, total: stats.at_risk_total });
    }
    if (stats.reviews_total > 0) {
      this.steps.push({ kind: "reviews", label: "Reviews", done: stats.reviews_done, total: stats.reviews_total });
    }
    if (stats.due_new > 0) {
      if (finished > 0) this.steps.push({ kind: "newDone", label: `${finished} new`, done: finished, total: finished });
      this.steps.push({ kind: "new", label: `${next} new`, done: stats.new_today, total: next });
    } else if (stats.new_today > 0) {
      const today = stats.new_today;
      this.steps.push({ kind: "newDone", label: `${today} new`, done: today, total: today });
    }
    this.newToday = stats.new_today;
    this.milestone = milestone;
    this.dueNew = stats.due_new;
  }

  /** The first step that isn't done. */
  get current(): Step | undefined {
    return this.steps.find((step) => !isDone(step));
  }

  /** The popover's rows: every step up to the current one (a reopened "Reviews" hides the steps after it). */
  get rows(): Step[] {
    const index = this.steps.findIndex((step) => !isDone(step));
    return index < 0 ? this.steps : this.steps.slice(0, index + 1);
  }

  /** What is left of the current step; undefined when every step is done (Study falls back to the batch's count). */
  get counter(): { count: number; unit: string } | undefined {
    const current = this.current;
    if (!current) return undefined;
    const left = current.total - current.done;
    switch (current.kind) {
      case "atRisk":
        return { count: left, unit: "at risk" };
      case "reviews":
        return { count: left, unit: "to review" };
      default:
        return { count: Math.min(left, this.dueNew), unit: "new" };
    }
  }

  /** The label of the step a rating completed, going from `previous` to this ladder; first match wins. */
  notice(previous: Ladder): string | undefined {
    const step = (ladder: Ladder, kind: StepKind) => ladder.steps.find((s) => s.kind === kind);
    if (Math.floor(this.newToday / this.milestone) > Math.floor(previous.newToday / this.milestone)) {
      return `${Math.floor(this.newToday / this.milestone) * this.milestone} new`;
    }
    for (const kind of ["reviews", "atRisk"] as const) {
      const before = step(previous, kind);
      const after = step(this, kind);
      if (before && !isDone(before) && after && isDone(after)) return after.label;
    }
    return undefined;
  }
}
