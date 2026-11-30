// Study (spec 001 and the specs it grew), the web port of iOS `StudyFeature`: the queue of due cards, reveal, rate,
// the ladder (021), reports and Ask AI (015, 016), inline edit (010), broken photos (014d / 015) and auto-refresh (018).
// The API decides everything about scheduling; this only shows what it serves.

import { ApiError, type Api } from "../lib/api";
import { aiLink, askNotice, askText, type AIApp } from "../lib/askAI";
import { Ladder } from "../lib/ladder";
import type { Card, Rating, ReportReason } from "../lib/types";

export type Phase =
  | { kind: "loading" }
  | { kind: "studying" }
  | { kind: "caughtUp"; nextDue: string | null }
  | { kind: "empty" }
  | { kind: "offline" }
  | { kind: "unauthorized" };

export type Notice =
  | { kind: "reported" }
  | { kind: "failed" }
  /** After "Ask about this card": "Copied", "Opened in Claude", "Couldn't copy" (askNotice). */
  | { kind: "asked"; text: string }
  /** A ladder step a rating just completed: its label ("At risk", "15 new"). */
  | { kind: "stepDone"; label: string };

export type Side = "front" | "back";

export interface StudyEnvironment {
  /** No credential left (the refresh answered 401): the app shows sign-in with "You were signed out." */
  onSignedOut(): void;
  /** The AI app picked in Settings. */
  aiApp(): AIApp;
  copy(text: string): Promise<void>;
  open(url: string): void;
}

/** How long a notice stays (iOS: 2 s). */
export const noticeDuration = 2_000;
/** How often Study checks for new cards while there is nothing to study (spec 018). */
export const autoRefreshInterval = 30_000;

export const noticeText = (notice: Notice): string => {
  switch (notice.kind) {
    case "reported":
      return "Reported";
    case "failed":
      return "Couldn't send the report";
    case "asked":
      return notice.text;
    case "stepDone":
      return `${notice.label} done`;
  }
};

export class StudyStore {
  cards = $state<Card[]>([]);
  phase = $state<Phase>({ kind: "loading" });
  isRevealed = $state(false);
  isReviewing = $state(false);
  /** The day's steps from the last `/stats`; null until the first load answers. */
  ladder = $state.raw<Ladder | null>(null);
  notice = $state<Notice | null>(null);
  editing = $state<{ side: Side; draft: string } | null>(null);
  isSavingEdit = $state(false);
  editFailed = $state(false);
  isReportMenuShown = $state(false);
  isReportCommentShown = $state(false);
  reportComment = $state("");

  /** Cards whose broken photo was reported this session: sent once, and never served again. */
  // eslint-disable-next-line svelte/prefer-svelte-reactivity -- bookkeeping, never rendered
  private reportedBrokenPhotos = new Set<string>();
  /** Each load / ladder fetch gets a number; an answer whose number isn't the latest is dropped (a cancel). */
  private loadId = 0;
  private ladderId = 0;
  private noticeTimer: ReturnType<typeof setTimeout> | undefined;
  private refreshTimer: ReturnType<typeof setTimeout> | undefined;

  constructor(
    private readonly api: Pick<Api, "dueCards" | "stats" | "review" | "updateCard" | "reportCard">,
    private readonly env: StudyEnvironment,
  ) {}

  get card(): Card | undefined {
    return this.cards[0];
  }

  /** The rating buttons and keys work. */
  get canRate(): boolean {
    return this.phase.kind === "studying" && this.isRevealed && this.editing === null && !this.isReviewing;
  }

  /** The report menu is offered exactly when the card can be rated. */
  get canReport(): boolean {
    return this.canRate;
  }

  /** Inline edit needs one text field on each side; person cards use the note editor. */
  get canEditInline(): boolean {
    const card = this.card;
    if (!card) return false;
    return (
      card.type === "basic" &&
      card.prompt.length === 1 &&
      card.answer.length === 1 &&
      !card.prompt.includes("photo") &&
      !card.answer.includes("photo")
    );
  }

  /** "8 at risk", "22 to review", "6 new": the ladder's current step, else the loaded batch. */
  get counter(): { count: number; unit: string } {
    return this.ladder?.counter ?? { count: this.cards.length, unit: "to review" };
  }

  // ---------- Loading ----------

  load() {
    this.fetchQueue(false);
  }

  retry() {
    this.phase = { kind: "loading" };
    this.stopAutoRefresh();
    this.fetchQueue(false);
  }

  /** The tab became visible, or the auto-refresh timer fired: reload unless a rating or an edit is under way. */
  refresh() {
    if (this.isReviewing || this.editing || this.isSavingEdit) return this.armAutoRefresh();
    this.fetchQueue(false);
  }

  hidden() {
    this.stopAutoRefresh();
  }

  /** Signed out: the store is dropped. A load still in flight is ignored and no reload is scheduled. */
  stop() {
    this.loadId++;
    this.stopAutoRefresh();
  }

  /** A note was added, edited or deleted in Cards or the editor: the queue reloads (iOS `deckChanged`). The visible
   *  card stays first while the server still serves it, with its new text. */
  deckChanged() {
    this.fetchQueue(false);
  }

  private fetchQueue(afterRating: boolean) {
    const id = ++this.loadId;
    this.ladderId++;
    Promise.all([this.api.dueCards(100), this.api.stats()]).then(
      ([cards, stats]) => {
        if (id !== this.loadId) return;
        this.updateLadder(new Ladder(stats), afterRating);
        // The report may not have landed yet (or failed): a skipped card must not come back.
        const visible = this.card?.id;
        cards = cards.filter((card) => card.id === visible || !this.reportedBrokenPhotos.has(card.id));
        // Never yank the visible card: while the server still serves it, it stays first.
        const index = cards.findIndex((card) => card.id === visible);
        if (index > 0) cards.unshift(...cards.splice(index, 1));
        if (cards[0]?.id !== visible) this.isRevealed = false;
        this.cards = cards;
        if (cards.length > 0) this.phase = { kind: "studying" };
        else this.phase = stats.total === 0 ? { kind: "empty" } : { kind: "caughtUp", nextDue: stats.next_due };
        this.armAutoRefresh();
      },
      (error) => {
        if (id === this.loadId) this.failed(error);
      },
    );
  }

  /** Only the latest stats land; after a rating, a step it completed shows its notice (spec 021). */
  private fetchLadder(afterRating: boolean) {
    const id = ++this.ladderId;
    this.api.stats().then(
      (stats) => {
        if (id === this.ladderId) this.updateLadder(new Ladder(stats), afterRating);
      },
      () => {},
    );
  }

  private updateLadder(ladder: Ladder, afterRating: boolean) {
    const step = afterRating && this.ladder ? ladder.notice(this.ladder) : undefined;
    this.ladder = ladder;
    if (step) this.show({ kind: "stepDone", label: step });
  }

  private failed(error: unknown) {
    this.isReviewing = false;
    if (error instanceof ApiError && error.kind === "unauthorized") {
      this.phase = { kind: "unauthorized" };
      this.stopAutoRefresh();
      this.env.onSignedOut();
      return;
    }
    this.phase = { kind: "offline" };
    this.armAutoRefresh();
  }

  /** One quiet reload when the next card is due (1–30 s away), or every 30 s while there is nothing to study. */
  private armAutoRefresh() {
    this.stopAutoRefresh();
    let delay: number;
    const phase = this.phase;
    if (phase.kind === "caughtUp" && phase.nextDue) {
      const untilDue = Date.parse(phase.nextDue) - Date.now();
      delay = Math.min(Math.max(untilDue, 1_000), autoRefreshInterval);
    } else if (phase.kind === "caughtUp" || phase.kind === "empty" || phase.kind === "offline") {
      delay = autoRefreshInterval;
    } else {
      return;
    }
    this.refreshTimer = setTimeout(() => this.refresh(), delay);
  }

  private stopAutoRefresh() {
    clearTimeout(this.refreshTimer);
    this.refreshTimer = undefined;
  }

  // ---------- Studying ----------

  reveal() {
    if (this.phase.kind !== "studying" || this.editing) return;
    this.isRevealed = true;
  }

  rate(rating: Rating) {
    const card = this.card;
    if (!this.canRate || !card) return;
    this.isReviewing = true;
    this.editFailed = false;
    this.notice = null;
    this.loadId++; // a load in flight may predate the review and would bring the rated card back
    this.api.review(card.id, rating).then(
      () => {
        this.isReviewing = false;
        this.isRevealed = false;
        this.cards = this.cards.filter((c) => c.id !== card.id);
        if (this.cards.length === 0) this.fetchQueue(true);
        else this.fetchLadder(true);
      },
      (error) => this.failed(error),
    );
  }

  // ---------- Notices ----------

  private show(notice: Notice) {
    this.notice = notice;
    clearTimeout(this.noticeTimer);
    this.noticeTimer = setTimeout(() => {
      if (this.notice?.kind !== "failed") this.notice = null;
    }, noticeDuration);
  }

  // ---------- Report and Ask AI ----------

  openReportMenu() {
    if (this.canReport) this.isReportMenuShown = true;
  }

  closeReportMenu() {
    this.isReportMenuShown = false;
    this.isReportCommentShown = false;
  }

  /** A reason from the menu; "Other…" asks for a comment first. */
  report(reason: Exclude<ReportReason, "broken_photo">) {
    if (reason === "other") {
      this.reportComment = "";
      this.isReportMenuShown = false;
      this.isReportCommentShown = true;
      return;
    }
    this.send(reason);
  }

  submitComment() {
    const comment = this.reportComment.trim();
    if (!comment) return;
    this.isReportCommentShown = false;
    this.send("other", comment);
  }

  /** Sent as a rating would: it blocks the buttons and refresh until it's answered. */
  private send(reason: ReportReason, comment?: string) {
    const card = this.card;
    if (!this.canReport || !card) return;
    this.isReportMenuShown = false;
    this.isReviewing = true;
    this.editFailed = false;
    this.notice = null;
    this.loadId++;
    this.api.reportCard(card.id, reason, comment).then(
      () => {
        this.isReviewing = false;
        this.isRevealed = false;
        this.cards = this.cards.filter((c) => c.id !== card.id);
        this.show({ kind: "reported" });
        // The API holds the card: the counter drops it, without a step notice.
        if (this.cards.length === 0) this.fetchQueue(false);
        else this.fetchLadder(false);
      },
      () => {
        this.isReviewing = false;
        this.notice = { kind: "failed" };
      },
    );
  }

  /** Copies the card for an AI app and opens the app's page (spec 016). */
  ask() {
    const card = this.card;
    if (!this.canReport || !card) return;
    this.isReportMenuShown = false;
    const app = this.env.aiApp();
    const text = askText(card);
    const url = aiLink(app, text);
    // Copy first, then open, both in the click's handler; a copy that throws (no clipboard) counts as rejected.
    const copied = new Promise<void>((resolve) => resolve(this.env.copy(text))).then(
      () => true,
      () => false,
    );
    if (url) this.env.open(url);
    copied.then((ok) => this.show({ kind: "asked", text: askNotice(app, ok) }));
  }

  /** A photo on the card couldn't load: a broken prompt can't be asked, so the card is skipped; reported once. */
  photoFailed(cardId: string, url: string, side: Side) {
    if (side === "front" && this.card?.id === cardId) {
      this.cards = this.cards.slice(1);
      this.isRevealed = false;
    }
    if (this.reportedBrokenPhotos.has(cardId)) {
      if (this.cards.length === 0 && this.phase.kind === "studying") this.fetchQueue(false);
      return;
    }
    this.reportedBrokenPhotos.add(cardId);
    // Until the report lands the API still serves this card instead of its sibling: the refetch waits for it.
    if (this.cards.length === 0 && this.phase.kind === "studying") this.phase = { kind: "loading" };
    this.api.reportCard(cardId, "broken_photo", url.slice(0, 500)).then(
      () => {
        if (this.cards.length === 0 && this.phase.kind === "loading") this.fetchQueue(false);
        else this.fetchLadder(false);
      },
      () => {
        // Not held by the API, so it may come back on the next load; refetching now would only loop on it.
        this.reportedBrokenPhotos.delete(cardId);
        if (this.cards.length !== 0 || this.phase.kind !== "loading") return;
        const id = ++this.loadId;
        this.api.stats().then(
          (stats) => {
            if (id !== this.loadId) return;
            this.ladder = new Ladder(stats);
            this.phase = { kind: "caughtUp", nextDue: stats.next_due };
            this.armAutoRefresh();
          },
          (error) => {
            if (id === this.loadId) this.failed(error);
          },
        );
      },
    );
  }

  // ---------- Inline edit (spec 010) ----------

  /** The question before reveal, the answer after. */
  startEdit(side: Side) {
    const card = this.card;
    if (!card || this.phase.kind !== "studying" || this.editing || this.isSavingEdit || !this.canEditInline) return;
    if (side === "back" && !this.isRevealed) return;
    this.editing = { side, draft: text(card, side) };
    this.editFailed = false;
    this.notice = null;
    this.loadId++; // a new list could replace the card under the user's fingers
  }

  cancelEdit() {
    this.editing = null;
  }

  /** Saves optimistically: the trimmed text shows at once and the server's card replaces it. Idempotent. */
  saveEdit() {
    const editing = this.editing;
    const previous = this.card;
    if (!editing || !previous) return;
    this.editing = null;
    const value = editing.draft.trim();
    if (!value || value === text(previous, editing.side)) return;
    const edited = withText(previous, editing.side, value);
    this.cards = [edited, ...this.cards.slice(1)];
    this.isSavingEdit = true;
    this.api.updateCard(edited.id, text(edited, "front"), text(edited, "back")).then(
      (card) => {
        this.isSavingEdit = false;
        if (this.card?.id === card.id) this.cards = [card, ...this.cards.slice(1)];
      },
      () => {
        this.isSavingEdit = false;
        if (this.card?.id !== previous.id) return;
        this.cards = [previous, ...this.cards.slice(1)];
        this.editFailed = true;
      },
    );
  }
}

/** The prompt (front) or answer (back) text of a card with one text field per side. */
export function text(card: Card, side: Side): string {
  return card.fields[textField(card, side)] ?? "";
}

/** The field shown on a side; a basic note's fields are named "front" and "back". */
function textField(card: Card, side: Side): string {
  return (side === "front" ? card.prompt[0] : card.answer[0]) ?? side;
}

/** Updates the note's field and the card's rendered side together, as the server would. */
function withText(card: Card, side: Side, value: string): Card {
  return { ...card, fields: { ...card.fields, [textField(card, side)]: value }, [side]: value };
}
