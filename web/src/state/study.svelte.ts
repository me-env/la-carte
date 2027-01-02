// Study (spec 001 and the specs it grew), the web port of iOS `StudyFeature`: the queue of due cards, reveal, rate,
// the ladder (021), reports and Ask AI (015, 016), inline edit (010), broken photos (014d / 015), auto-refresh (018)
// going back to a rated card to change its rating (038), place cards' picks and network maps (051), and location
// cards' pins and area maps (056).
// The API decides everything about scheduling; this only shows what it serves.

import { ApiError, type Api } from "../lib/api";
import { aiLink, askNotice, askText, type AIApp } from "../lib/askAI";
import { Ladder } from "../lib/ladder";
import { PLACE_CONFIRM_DELAY } from "../lib/placeMap";
import type { Point } from "../lib/transitMap";
import type { AreaMap, Card, NetworkMap, Rating, ReportReason } from "../lib/types";

export type Phase =
  | { kind: "loading" }
  | { kind: "studying" }
  | { kind: "caughtUp"; nextDue: string | null }
  | { kind: "empty" }
  /** `noConnection`: the browser has no usable network ("No internet connection"); otherwise the server couldn't be
   *  reached ("Can't reach your deck"; spec 067 decision 3). */
  | { kind: "offline"; noConnection: boolean }
  | { kind: "unauthorized" };

export type Notice =
  | { kind: "reported" }
  | { kind: "failed" }
  /** A re-rate (038) failed; like `failed`, it stays until the next action. */
  | { kind: "rerateFailed" }
  /** After "Ask about this card": "Copied", "Opened in Claude", "Couldn't copy" (askNotice). */
  | { kind: "asked"; text: string }
  /** Send Feedback (spec 046): "Feedback sent"; a failure, like `failed`, stays until the next action. */
  | { kind: "feedbackSent" }
  | { kind: "feedbackFailed" }
  /** A ladder step a rating just completed: its label ("At risk", "15 new"). */
  | { kind: "stepDone"; label: string };

export type Side = "front" | "back";

/** A card rated this session (038): the card as the review returned it, and the rating it now has. */
export interface Rated {
  card: Card;
  rating: Rating;
}

/** The rating row's titles, for "Rated Got it". */
export const ratingTitle: Record<Rating, string> = { again: "Forgot", hard: "Hard", good: "Got it", easy: "Easy" };

/** How many rated cards Back can reach (038 decision 1). */
export const historyLimit = 100;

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
    case "rerateFailed":
      return "Couldn't change the rating";
    case "asked":
      return notice.text;
    case "feedbackSent":
      return "Feedback sent";
    case "feedbackFailed":
      return "Couldn't send the feedback";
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
  /** The menu shows the five report reasons instead of its rows ("Report a problem…", spec 046 design note). */
  isReportReasonsShown = $state(false);
  /** The menu shows the quick report: Ask and the five reasons, nothing else (the double-click and R, spec 050). */
  isQuickReport = $state(false);
  isReportCommentShown = $state(false);
  reportComment = $state("");
  isFeedbackShown = $state(false);
  /** Kept after a failed send, for the next try. */
  feedbackMessage = $state("");
  /** The cards rated this session, oldest first, each once (its latest rating). */
  history = $state.raw<Rated[]>([]);
  /** The index in `history` of the past card shown; null = the live card (or caught up). */
  revisiting = $state<number | null>(null);
  isRerating = $state(false);
  /** Network maps for place cards and station map cards, by `Transit.place.version` or `Transit.map.zoom.version`
   *  (spec 051 decision 4, spec 052 decision 8): fetched once each. */
  networkMaps = $state.raw<Record<string, NetworkMap>>({});
  networkMapFailed = $state(false);
  /** Area maps for location cards, by `Geo.version` (spec 056 decision 11): fetched once each. */
  areaMaps = $state.raw<Record<string, AreaMap>>({});
  areaMapFailed = $state(false);

  /** A location card's pin (unit point) and when it was dropped or moved; it belongs to one card and stays, once
   *  revealed, as the confirmed pick (spec 056 decision 8). */
  private pin = $state<{ cardId: string; point: Point; at: number } | null>(null);
  // eslint-disable-next-line svelte/prefer-svelte-reactivity -- bookkeeping, never rendered
  private areaMapsInFlight = new Set<string>();

  /** A place card's pick: the dot tapped, which revealed the card; it belongs to one card. */
  private pick = $state<{ cardId: string; name: string } | null>(null);
  // eslint-disable-next-line svelte/prefer-svelte-reactivity -- bookkeeping, never rendered
  private mapsInFlight = new Set<string>();

  /** Cards whose broken photo was reported this session: sent once, and never served again. */
  // eslint-disable-next-line svelte/prefer-svelte-reactivity -- bookkeeping, never rendered
  private reportedBrokenPhotos = new Set<string>();
  /** Each load / ladder fetch gets a number; an answer whose number isn't the latest is dropped (a cancel). */
  private loadId = 0;
  private ladderId = 0;
  private noticeTimer: ReturnType<typeof setTimeout> | undefined;
  private refreshTimer: ReturnType<typeof setTimeout> | undefined;

  constructor(
    private readonly api: Pick<
      Api,
      | "dueCards"
      | "stats"
      | "review"
      | "rerate"
      | "updateCard"
      | "reportCard"
      | "sendFeedback"
      | "networkMap"
      | "areaMap"
    >,
    private readonly env: StudyEnvironment,
  ) {}

  get card(): Card | undefined {
    return this.cards[0];
  }

  /** The rating buttons and keys work on the live card. */
  get canRate(): boolean {
    return (
      this.phase.kind === "studying" &&
      this.isRevealed &&
      this.editing === null &&
      !this.isReviewing &&
      this.revisiting === null
    );
  }

  /** The past card shown instead of the live one, if any. */
  get revisited(): Rated | undefined {
    return this.revisiting === null ? undefined : this.history[this.revisiting];
  }

  /** There is an older rated card to go back to: Back is shown. */
  get hasOlder(): boolean {
    if (this.revisiting !== null) return this.revisiting > 0;
    return this.history.length > 0 && (this.phase.kind === "studying" || this.phase.kind === "caughtUp");
  }

  /** Back works: an older card, and nothing under way on the live card. */
  get canGoBack(): boolean {
    if (!this.hasOlder || this.isRerating) return false;
    if (this.revisiting !== null) return true;
    return (
      this.editing === null &&
      !this.isSavingEdit &&
      !this.isReviewing &&
      !this.isReportMenuShown &&
      !this.isReportCommentShown
    );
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

  /** The station picked on the live place card (spec 051): tapping it revealed the card. */
  get placePick(): string | null {
    return this.pick !== null && this.pick.cardId === this.card?.id ? this.pick.name : null;
  }

  /** The pin on the live location card: dropped while hidden, the confirmed pick once revealed (spec 056). */
  get geoPin(): Point | null {
    return this.pin !== null && this.pin.cardId === this.card?.id ? this.pin.point : null;
  }

  /** A location card's pin is dropped, not yet confirmed: the screen inhales (the place tint under Reduce Motion). */
  get isPlacePending(): boolean {
    return this.geoPin !== null && !this.isRevealed && this.revisiting === null;
  }

  /** The area map a location card is drawn on, once loaded. */
  areaMapFor(card: Card | undefined): AreaMap | undefined {
    const version = card?.geo?.version;
    return version === undefined ? undefined : this.areaMaps[version];
  }

  /** The network map a place card or a station map card is drawn on, once loaded. */
  networkMapFor(card: Card | undefined): NetworkMap | undefined {
    const version = networkMapOf(card)?.version;
    return version === undefined ? undefined : this.networkMaps[version];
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
    if (this.isReviewing || this.isRerating || this.editing || this.isSavingEdit) return this.armAutoRefresh();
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
        this.loadMaps();
        if (cards.length > 0) this.phase = { kind: "studying" };
        else if (stats.total === 0) this.phase = { kind: "empty" };
        else this.caughtUp(stats.next_due);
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
    if (step && this.phase.kind !== "caughtUp") this.show({ kind: "stepDone", label: step });
  }

  /** All caught up says every review is done: no "<step> done" on it, whichever reply lands first. */
  private caughtUp(nextDue: string | null) {
    this.phase = { kind: "caughtUp", nextDue };
    if (this.notice?.kind === "stepDone") this.notice = null;
  }

  private failed(error: unknown) {
    this.isReviewing = false;
    if (error instanceof ApiError && error.kind === "unauthorized") {
      this.phase = { kind: "unauthorized" };
      this.history = [];
      this.revisiting = null;
      this.stopAutoRefresh();
      this.env.onSignedOut();
      return;
    }
    this.phase = { kind: "offline", noConnection: error instanceof ApiError && error.kind === "noConnection" };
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

  // ---------- Network maps (spec 051) and area maps (spec 056) ----------

  /** The maps of the shown, live and next card. */
  private loadMaps() {
    this.loadNetworkMaps();
    this.loadAreaMaps();
  }

  /** Fetches the map of the shown, live and next place or station map card when it isn't cached or on its way
   *  (051 AC 21, 052 AC 12). */
  private loadNetworkMaps() {
    for (const card of [this.revisited?.card, this.cards[0], this.cards[1]]) {
      const place = networkMapOf(card);
      if (!place || place.version in this.networkMaps || this.mapsInFlight.has(place.version)) continue;
      const version = place.version;
      this.mapsInFlight.add(version);
      this.networkMapFailed = false;
      this.api.networkMap(place.network_id).then(
        (map) => {
          this.mapsInFlight.delete(version);
          this.networkMaps = { ...this.networkMaps, [version]: map };
        },
        () => {
          this.mapsInFlight.delete(version);
          this.networkMapFailed = true;
        },
      );
    }
  }

  /** "Try again" under a map that failed to load. */
  retryNetworkMap() {
    this.loadNetworkMaps();
  }

  /** Fetches the area map of the shown, live and next location card when it isn't cached or on its way (AC 21). */
  private loadAreaMaps() {
    for (const card of [this.revisited?.card, this.cards[0], this.cards[1]]) {
      const geo = card?.geo;
      if (!geo || geo.version in this.areaMaps || this.areaMapsInFlight.has(geo.version)) continue;
      const version = geo.version;
      this.areaMapsInFlight.add(version);
      this.areaMapFailed = false;
      this.api.areaMap(geo.map).then(
        (map) => {
          this.areaMapsInFlight.delete(version);
          this.areaMaps = { ...this.areaMaps, [version]: map };
        },
        () => {
          this.areaMapsInFlight.delete(version);
          this.areaMapFailed = true;
        },
      );
    }
  }

  /** "Try again" under an area map that failed to load. */
  retryAreaMap() {
    this.loadAreaMaps();
  }

  // ---------- Studying ----------

  /** A tap on a place card's dot (decision 7): picks it and reveals at once. Choosing among drawn dots is hard to
   *  misclick, so there's no confirming tap (owner, 2026-12-17); only a free pin asks for one. */
  selectPlace(name: string) {
    const card = this.card;
    if (
      !card ||
      card.transit?.angle !== "place" ||
      this.phase.kind !== "studying" ||
      this.isRevealed ||
      this.editing ||
      this.isReviewing ||
      this.revisiting !== null
    )
      return;
    this.pick = { cardId: card.id, name };
    this.reveal();
  }

  /** Whether the live card is a hidden location card asking to place it, with nothing else under way. */
  private get canPin(): boolean {
    return (
      this.card?.geo?.angle === "place" &&
      this.phase.kind === "studying" &&
      !this.isRevealed &&
      !this.editing &&
      !this.isReviewing &&
      this.revisiting === null
    );
  }

  /** A tap on a hidden place-it map, off the pin (decision 8): drops the pin there, or moves it. No request. */
  pinAt(point: Point) {
    if (this.canPin) this.pin = { cardId: this.card!.id, point, at: Date.now() };
  }

  /** A tap on the pin: confirms it (the reveal) at least `PLACE_CONFIRM_DELAY` after it was dropped or moved; a quick
   *  double tap does nothing. */
  confirmPin() {
    if (!this.canPin || this.geoPin === null) return;
    if (Date.now() - this.pin!.at >= PLACE_CONFIRM_DELAY) this.reveal();
  }

  /** With a place card's selection, the reveal confirms it (the pick stays for the result). */
  reveal() {
    if (this.phase.kind !== "studying" || this.editing || this.revisiting !== null) return;
    this.isRevealed = true;
  }

  /** On a past card this keeps or changes its rating (`rerate`). */
  rate(rating: Rating) {
    if (this.revisiting !== null) return this.rerate(this.revisiting, rating);
    const card = this.card;
    if (!this.canRate || !card) return;
    this.isReviewing = true;
    this.editFailed = false;
    this.notice = null;
    this.loadId++; // a load in flight may predate the review and would bring the rated card back
    this.api.review(card.id, rating).then(
      (reviewed) => {
        this.isReviewing = false;
        this.remember({ card: reviewed, rating });
        this.isRevealed = false;
        this.pick = null;
        this.pin = null;
        this.cards = this.cards.filter((c) => c.id !== card.id);
        this.loadMaps();
        if (this.cards.length === 0) this.fetchQueue(true);
        else this.fetchLadder(true);
      },
      (error) => this.failed(error),
    );
  }

  /** A card rated again this session keeps only its latest entry: only a card's latest review can be replaced. */
  private remember(rated: Rated) {
    const others = this.history.filter((entry) => entry.card.id !== rated.card.id);
    this.history = [...others, rated].slice(-historyLimit);
  }

  // ---------- Going back (038) ----------

  /** B / Back: one card further back. */
  back() {
    if (!this.canGoBack) return;
    this.revisiting = (this.revisiting ?? this.history.length) - 1;
    this.notice = null;
    this.editFailed = false;
    this.loadMaps();
  }

  /** Esc: back to the live card. */
  toLive() {
    if (this.revisiting !== null && !this.isRerating) this.revisiting = null;
  }

  /** The given rating keeps it (no request); another one replaces the review, then the queue reloads. */
  private rerate(index: number, rating: Rating) {
    const entry = this.history[index];
    if (this.isRerating || !entry) return;
    if (rating === entry.rating) return this.toLive();
    const reviewedAt = entry.card.last_review;
    if (!reviewedAt) return; // never: a reviewed card has one
    this.isRerating = true;
    this.notice = null;
    this.api.rerate(entry.card.id, rating, reviewedAt).then(
      (card) => {
        this.isRerating = false;
        this.history = this.history.map((rated) => (rated.card.id === entry.card.id ? { card, rating } : rated));
        this.revisiting = null;
        this.fetchQueue(false);
      },
      (error) => {
        this.isRerating = false;
        if (error instanceof ApiError && error.kind === "unauthorized") return this.failed(error);
        if (error instanceof ApiError && (error.kind === "notFound" || error.kind === "conflict")) {
          this.history = this.history.filter((rated) => rated.card.id !== entry.card.id);
          this.revisiting = null;
        }
        this.notice = { kind: "rerateFailed" };
      },
    );
  }

  // ---------- Notices ----------

  private show(notice: Notice) {
    this.notice = notice;
    clearTimeout(this.noticeTimer);
    this.noticeTimer = setTimeout(() => {
      const kind = this.notice?.kind;
      if (kind !== "failed" && kind !== "rerateFailed" && kind !== "feedbackFailed") this.notice = null;
    }, noticeDuration);
  }

  // ---------- The Study menu: report, Ask AI, and the app section (specs 015, 016, 046) ----------

  /** The double-click and R: the quick report (spec 050), so only on a card that can be reported. */
  openReportMenu() {
    if (this.canReport) this.showMenu(true);
  }

  /** The right-click (spec 046): whatever Study shows, except during an edit; the card's rows only if `canReport`. */
  openMenu() {
    if (this.editing === null) this.showMenu(false);
  }

  /** The menu always opens on its first step, not on the reasons it showed last time. */
  private showMenu(quick: boolean) {
    this.isQuickReport = quick;
    this.isReportReasonsShown = false;
    this.isReportMenuShown = true;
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
        this.pick = null;
        this.pin = null;
        this.cards = this.cards.filter((c) => c.id !== card.id);
        this.loadMaps();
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

  /** "Send Feedback" in the menu: its dialog replaces the menu. */
  openFeedback() {
    this.isReportMenuShown = false;
    this.isFeedbackShown = true;
  }

  submitFeedback() {
    const message = this.feedbackMessage.trim();
    if (!message) return;
    this.isFeedbackShown = false;
    this.notice = null;
    // Cleared now, so text typed while this one is in flight isn't lost; a failure puts it back for the next try.
    this.feedbackMessage = "";
    this.api.sendFeedback(message).then(
      () => this.show({ kind: "feedbackSent" }),
      () => {
        if (!this.feedbackMessage) this.feedbackMessage = message;
        this.notice = { kind: "feedbackFailed" };
      },
    );
  }

  /** A photo on the card couldn't load: a broken prompt can't be asked, so the card is skipped; reported once.
   *  Without a network the photo isn't broken: the card stays, unreported (spec 067 decision 5). */
  photoFailed(cardId: string, url: string, side: Side) {
    if (!navigator.onLine) return;
    if (side === "front" && this.card?.id === cardId) {
      this.cards = this.cards.slice(1);
      this.isRevealed = false;
      this.loadMaps();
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
            this.caughtUp(stats.next_due);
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
    if (
      !card ||
      this.phase.kind !== "studying" ||
      this.revisiting !== null ||
      this.editing ||
      this.isSavingEdit ||
      !this.canEditInline
    )
      return;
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

/** The network map a card is drawn on: a place card's (051), or a station map card's with `zoom` (052). */
function networkMapOf(card: Card | undefined): { network_id: string; version: string } | undefined {
  return card?.transit?.place ?? card?.transit?.map?.zoom ?? undefined;
}
