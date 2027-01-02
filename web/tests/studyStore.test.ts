// StudyStore: the phase-1 Study criteria's logic (spec 034 ACs 7, 12, 14–20), as iOS StudyFeatureTests.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "../src/lib/api";
import { autoRefreshInterval, noticeDuration, noticeText } from "../src/state/study.svelte";
import { basicCard, personCard, reviewed, settle, stats, studyStore } from "./fakes";

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(new Date("2026-11-30T12:00:00Z"));
});
afterEach(() => vi.useRealTimers());

async function loaded(init: Parameters<typeof studyStore>[0]) {
  const setup = studyStore(init);
  setup.store.load();
  await settle();
  return setup;
}

describe("loading", () => {
  it("studies the first due card, with the ladder's counter", async () => {
    const { store, api } = await loaded({
      cards: [[basicCard("a"), basicCard("b")]],
      stats: [stats({ reviews_total: 20, reviews_done: 12 })],
    });
    expect(store.phase).toEqual({ kind: "studying" });
    expect(store.card?.id).toBe("a");
    expect(store.isRevealed).toBe(false);
    expect(store.counter).toEqual({ count: 8, unit: "to review" });
    expect(api.dueCards).toHaveBeenCalledWith(100);
  });

  it("falls back to the batch's count with no current step", async () => {
    const { store } = await loaded({ cards: [[basicCard("a"), basicCard("b")]] });
    expect(store.counter).toEqual({ count: 2, unit: "to review" });
  });

  it("is caught up with the next due date, or empty with no card at all (AC 19)", async () => {
    const caughtUp = await loaded({ cards: [[]], stats: [stats({ next_due: "2026-12-01T11:00:00Z" })] });
    expect(caughtUp.store.phase).toEqual({ kind: "caughtUp", nextDue: "2026-12-01T11:00:00Z" });
    const empty = await loaded({ cards: [[]], stats: [stats({ total: 0 })] });
    expect(empty.store.phase).toEqual({ kind: "empty" });
  });

  it("is offline on a network failure and still signed in (AC 7)", async () => {
    const { store, env } = await loaded({ cards: [new ApiError("offline")] });
    expect(store.phase).toEqual({ kind: "offline", noConnection: false });
    expect(env.onSignedOut).not.toHaveBeenCalled();
  });

  it("says why it is offline: no connection, or the server (spec 067 AC 14)", async () => {
    const noNetwork = await loaded({ cards: [new ApiError("noConnection")] });
    expect(noNetwork.store.phase).toEqual({ kind: "offline", noConnection: true });
    const serverDown = await loaded({ cards: [new ApiError("failed")] });
    expect(serverDown.store.phase).toEqual({ kind: "offline", noConnection: false });
  });

  it("signs out when the session is gone (AC 7)", async () => {
    const { store, env } = await loaded({ cards: [new ApiError("unauthorized")] });
    expect(store.phase).toEqual({ kind: "unauthorized" });
    expect(env.onSignedOut).toHaveBeenCalledOnce();
  });

  it("retry reloads", async () => {
    const { store, queues } = await loaded({ cards: [new ApiError("offline")] });
    queues.dueCards = [[basicCard("a")]];
    store.retry();
    expect(store.phase).toEqual({ kind: "loading" });
    await settle();
    expect(store.phase).toEqual({ kind: "studying" });
  });
});

describe("reveal and rate (ACs 9, 11, 12)", () => {
  it("rating before reveal does nothing", async () => {
    const { store, api } = await loaded({ cards: [[basicCard("a")]] });
    store.rate("good");
    expect(api.review).not.toHaveBeenCalled();
  });

  it("posts the review, shows the next card's question and refreshes the counter with one /stats", async () => {
    const { store, api } = await loaded({ cards: [[basicCard("a"), basicCard("b")]] });
    store.reveal();
    expect(store.isRevealed).toBe(true);
    store.rate("hard");
    store.rate("hard"); // a second press while the first is in flight
    expect(store.isReviewing).toBe(true);
    await settle();
    expect(api.review).toHaveBeenCalledExactlyOnceWith("a", "hard");
    expect(store.card?.id).toBe("b");
    expect(store.isRevealed).toBe(false);
    expect(api.stats).toHaveBeenCalledTimes(2); // the load's, then one after the rating
    expect(api.dueCards).toHaveBeenCalledTimes(1);
  });

  it("reloads the queue after the batch's last card", async () => {
    const { store, api, queues } = await loaded({ cards: [[basicCard("a")]] });
    queues.dueCards = [[]];
    store.reveal();
    store.rate("good");
    await settle();
    expect(api.dueCards).toHaveBeenCalledTimes(2);
    expect(store.phase.kind).toBe("caughtUp");
  });

  it('a failed rating is "Can\'t reach your deck"', async () => {
    const { store, queues } = await loaded({ cards: [[basicCard("a")]] });
    queues.review = [new ApiError("offline")];
    store.reveal();
    store.rate("good");
    await settle();
    expect(store.phase).toEqual({ kind: "offline", noConnection: false });
    expect(store.isReviewing).toBe(false);
  });

  it("shows the step a rating completed, for 2 s", async () => {
    const { store } = await loaded({
      cards: [[basicCard("a"), basicCard("b")]],
      stats: [stats({ reviews_total: 2, reviews_done: 1 }), stats({ reviews_total: 2, reviews_done: 2 })],
    });
    store.reveal();
    store.rate("good");
    await settle();
    expect(store.notice).toEqual({ kind: "stepDone", label: "Reviews" });
    expect(noticeText(store.notice!)).toBe("Reviews done");
    vi.advanceTimersByTime(noticeDuration);
    expect(store.notice).toBeNull();
  });

  it("no step notice on All caught up: every review is done", async () => {
    const { store, queues } = await loaded({
      cards: [[basicCard("a")]],
      stats: [stats({ reviews_total: 1, reviews_done: 0 }), stats({ reviews_total: 1, reviews_done: 1 })],
    });
    queues.dueCards = [[]];
    store.reveal();
    store.rate("good");
    await settle();
    expect(store.phase.kind).toBe("caughtUp");
    expect(store.notice).toBeNull();
  });

  it("a step notice already shown goes when the session becomes caught up", async () => {
    const { store, queues } = await loaded({
      cards: [[basicCard("a"), basicCard("b")]],
      stats: [stats({ reviews_total: 2, reviews_done: 1 }), stats({ reviews_total: 2, reviews_done: 2 })],
    });
    store.reveal();
    store.rate("good");
    await settle();
    expect(store.notice).toEqual({ kind: "stepDone", label: "Reviews" });
    queues.dueCards = [[]];
    store.refresh();
    await settle();
    expect(store.phase.kind).toBe("caughtUp");
    expect(store.notice).toBeNull();
  });

  it("a step's stats landing after the session became caught up show no notice", async () => {
    let release!: () => void;
    const { store, api, queues } = await loaded({
      cards: [[basicCard("a"), personCard("p")]],
      stats: [stats({ reviews_total: 2, reviews_done: 1 })],
    });
    api.stats.mockImplementationOnce(
      () => new Promise((resolve) => (release = () => resolve(stats({ reviews_total: 2, reviews_done: 2 })))),
    );
    store.reveal();
    store.rate("good");
    await settle();
    // The last card's photo fails and its report too: the store falls back to All caught up on its own /stats.
    queues.reportCard = [new ApiError("offline")];
    store.photoFailed("p", "https://example.com/ada.jpg", "front");
    await settle();
    expect(store.phase.kind).toBe("caughtUp");
    release();
    await settle();
    expect(store.notice).toBeNull();
  });

  it("a slow load answering after a rating doesn't bring the rated card back", async () => {
    let release!: () => void;
    const { store, api } = await loaded({ cards: [[basicCard("a"), basicCard("b")]] });
    api.dueCards.mockImplementationOnce(
      () => new Promise((resolve) => (release = () => resolve([basicCard("a"), basicCard("b")]))),
    );
    store.refresh();
    store.reveal();
    store.rate("good");
    await settle();
    release();
    await settle();
    expect(store.card?.id).toBe("b");
  });
});

describe("auto-refresh (AC 20)", () => {
  it("reloads every 30 s while caught up, empty or offline", async () => {
    const { api } = await loaded({ cards: [[]], stats: [stats({ total: 0 })] });
    vi.advanceTimersByTime(autoRefreshInterval - 1);
    expect(api.dueCards).toHaveBeenCalledTimes(1);
    vi.advanceTimersByTime(1);
    await settle();
    expect(api.dueCards).toHaveBeenCalledTimes(2);
  });

  it("reloads when the next card is due, if that's sooner", async () => {
    const { api } = await loaded({ cards: [[]], stats: [stats({ next_due: "2026-11-30T12:00:05Z" })] });
    vi.advanceTimersByTime(5_000);
    await settle();
    expect(api.dueCards).toHaveBeenCalledTimes(2);
  });

  it("doesn't poll while studying, and never swaps the visible card", async () => {
    const { store, api, queues } = await loaded({ cards: [[basicCard("a"), basicCard("b")]] });
    vi.advanceTimersByTime(autoRefreshInterval * 3);
    expect(api.dueCards).toHaveBeenCalledTimes(1);
    store.reveal();
    queues.dueCards = [[basicCard("c"), basicCard("a")]];
    store.refresh(); // the tab became visible
    await settle();
    expect(store.cards.map((card) => card.id)).toEqual(["a", "c"]);
    expect(store.isRevealed).toBe(true);
  });

  it("stops while the tab is hidden", async () => {
    const { store, api } = await loaded({ cards: [[]] });
    store.hidden();
    vi.advanceTimersByTime(autoRefreshInterval * 2);
    expect(api.dueCards).toHaveBeenCalledTimes(1);
  });

  it("is inert once stopped (signed out): a load in flight lands nowhere and nothing reloads", async () => {
    const { store, api } = await loaded({ cards: [[], [basicCard("a")]] });
    store.deckChanged(); // in flight
    store.stop();
    await settle();
    expect(store.cards).toEqual([]);
    vi.advanceTimersByTime(autoRefreshInterval * 3);
    await settle();
    expect(api.dueCards).toHaveBeenCalledTimes(2);
  });
});

describe("report and ask (ACs 16, 17)", () => {
  it("is offered only after reveal", async () => {
    const { store } = await loaded({ cards: [[basicCard("a")]] });
    store.openReportMenu();
    expect(store.isReportMenuShown).toBe(false);
    store.reveal();
    store.openReportMenu();
    expect(store.isReportMenuShown).toBe(true);
  });

  it("the double-click and R open the quick report; the right-click the full menu (spec 050 #16, #21)", async () => {
    const { store } = await loaded({ cards: [[basicCard("a")]] });
    store.reveal();
    store.openReportMenu();
    expect([store.isReportMenuShown, store.isQuickReport]).toEqual([true, true]);
    store.closeReportMenu();
    store.openMenu();
    expect([store.isReportMenuShown, store.isQuickReport]).toEqual([true, false]);
    store.closeReportMenu();
    store.openReportMenu();
    expect(store.isQuickReport).toBe(true);
  });

  it("the quick report doesn't open on a hidden card, while editing, or mid-review (spec 050 decision 2)", async () => {
    const { store, queues } = await loaded({ cards: [[basicCard("a"), basicCard("b")]] });
    store.openReportMenu();
    expect(store.isReportMenuShown).toBe(false);
    store.reveal();
    store.startEdit("back");
    store.openReportMenu();
    expect(store.isReportMenuShown).toBe(false);
    store.cancelEdit();
    queues.review = [() => new Promise(() => {}) as never];
    store.rate("good");
    store.openReportMenu();
    expect(store.isReportMenuShown).toBe(false);
  });

  it("the menu opens on its first step, not on the reasons shown last time (046 design note)", async () => {
    const { store } = await loaded({ cards: [[basicCard("a")]] });
    store.reveal();
    store.openReportMenu();
    store.isReportReasonsShown = true;
    store.closeReportMenu();
    store.openReportMenu();
    expect(store.isReportReasonsShown).toBe(false);
    store.isReportReasonsShown = true;
    store.closeReportMenu();
    store.openMenu();
    expect(store.isReportReasonsShown).toBe(false);
  });

  it("a reason posts the report, the card leaves, notice Reported", async () => {
    const { store, api } = await loaded({ cards: [[basicCard("a"), basicCard("b")]] });
    store.reveal();
    store.openReportMenu();
    store.report("wrong");
    expect(store.isReportMenuShown).toBe(false);
    await settle();
    expect(api.reportCard).toHaveBeenCalledWith("a", "wrong", undefined);
    expect(store.card?.id).toBe("b");
    expect(store.notice).toEqual({ kind: "reported" });
  });

  it("Other… asks for a comment, sent trimmed, never blank", async () => {
    const { store, api } = await loaded({ cards: [[basicCard("a"), basicCard("b")]] });
    store.reveal();
    store.openReportMenu();
    store.report("other");
    expect(store.isReportCommentShown).toBe(true);
    store.reportComment = "   ";
    store.submitComment();
    expect(api.reportCard).not.toHaveBeenCalled();
    store.reportComment = "  typo in the answer ";
    store.submitComment();
    await settle();
    expect(api.reportCard).toHaveBeenCalledWith("a", "other", "typo in the answer");
  });

  it("a failed report keeps the card and says so", async () => {
    const { store, queues } = await loaded({ cards: [[basicCard("a")]] });
    queues.reportCard = [new ApiError("offline")];
    store.reveal();
    store.report("drop");
    await settle();
    expect(store.card?.id).toBe("a");
    expect(noticeText(store.notice!)).toBe("Couldn't send the report");
  });

  it("ask copies the prompt, then opens the chosen app's page, and says Copied", async () => {
    const { store, env } = await loaded({ cards: [[basicCard("a")]] });
    store.reveal();
    store.ask();
    expect(env.copy).toHaveBeenCalledWith(expect.stringContaining("This is the card a in the Alfred la Carte"));
    expect(env.open).toHaveBeenCalledWith(expect.stringMatching(/^https:\/\/claude\.ai\/new\?q=This%20is/));
    expect(env.copy.mock.invocationCallOrder[0]!).toBeLessThan(env.open.mock.invocationCallOrder[0]!);
    await settle();
    expect(noticeText(store.notice!)).toBe("Copied");
  });

  it("ask with a rejected copy says Opened in Claude, or Couldn't copy for an app without the text in its URL", async () => {
    const { store, env } = await loaded({ cards: [[basicCard("a")]] });
    env.copy.mockRejectedValue(new Error("NotAllowedError"));
    store.reveal();
    store.ask();
    await settle();
    expect(noticeText(store.notice!)).toBe("Opened in Claude");
    env.aiApp.mockReturnValue("vibe");
    env.copy.mockImplementation(() => {
      throw new TypeError("navigator.clipboard is undefined");
    });
    store.ask();
    await settle();
    expect(env.open).toHaveBeenLastCalledWith("https://chat.mistral.ai/chat/");
    expect(noticeText(store.notice!)).toBe("Couldn't copy");
  });
});

describe("the Study menu's right-click and app section (spec 046)", () => {
  it("opens on a hidden card, caught up, empty or offline; not while editing; never reveals (046 #22, #23)", async () => {
    const studying = await loaded({ cards: [[basicCard("a")]] });
    studying.store.openMenu();
    expect(studying.store.isReportMenuShown).toBe(true);
    expect(studying.store.canReport).toBe(false); // the app section alone
    expect(studying.store.isRevealed).toBe(false);
    for (const init of [
      { cards: [[]] },
      { cards: [[]], stats: [stats({ total: 0 })] },
      { cards: [new ApiError("offline")] },
    ]) {
      const { store } = await loaded(init);
      store.openMenu();
      expect(store.isReportMenuShown).toBe(true);
    }
    const editing = await loaded({ cards: [[basicCard("a")]] });
    editing.store.reveal();
    editing.store.startEdit("back");
    editing.store.openMenu();
    expect(editing.store.isReportMenuShown).toBe(false);
  });

  it("on the revealed card it carries the card's rows (canReport) (046 #22)", async () => {
    const { store } = await loaded({ cards: [[basicCard("a")]] });
    store.reveal();
    store.openMenu();
    expect(store.isReportMenuShown).toBe(true);
    expect(store.canReport).toBe(true);
  });

  it("Send Feedback replaces the menu with its dialog; a blank message sends nothing (046 #27)", async () => {
    const { store, api } = await loaded({ cards: [[]] });
    store.openMenu();
    store.openFeedback();
    expect(store.isReportMenuShown).toBe(false);
    expect(store.isFeedbackShown).toBe(true);
    store.feedbackMessage = "   ";
    store.submitFeedback();
    expect(api.sendFeedback).not.toHaveBeenCalled();
    expect(store.isFeedbackShown).toBe(true);
  });

  it("sends the trimmed message once, says Feedback sent for 2 s and clears the text (046 #27)", async () => {
    const { store, api } = await loaded({ cards: [[basicCard("a")]] });
    store.openFeedback();
    store.feedbackMessage = "  Widget is late ";
    store.submitFeedback();
    expect(store.isFeedbackShown).toBe(false);
    expect(store.feedbackMessage).toBe("");
    await settle();
    expect(api.sendFeedback).toHaveBeenCalledExactlyOnceWith("Widget is late");
    expect(noticeText(store.notice!)).toBe("Feedback sent");
    expect(store.feedbackMessage).toBe("");
    vi.advanceTimersByTime(noticeDuration);
    expect(store.notice).toBeNull();
  });

  it("a failed send says so and keeps the text for the next try (046 #27)", async () => {
    const { store, queues } = await loaded({ cards: [[basicCard("a")]] });
    queues.sendFeedback = [new ApiError("offline")];
    store.openFeedback();
    store.feedbackMessage = "Widget is late";
    store.submitFeedback();
    await settle();
    expect(noticeText(store.notice!)).toBe("Couldn't send the feedback");
    expect(store.feedbackMessage).toBe("Widget is late");
    store.openFeedback();
    expect(store.feedbackMessage).toBe("Widget is late");
  });

  it("text typed while a send is in flight is kept, whatever the send's outcome (046 #27)", async () => {
    const { store, queues } = await loaded({ cards: [[basicCard("a")]] });
    queues.sendFeedback = [new ApiError("offline")];
    store.openFeedback();
    store.feedbackMessage = "Widget is late";
    store.submitFeedback();
    store.feedbackMessage = "Also the logo";
    await settle();
    expect(noticeText(store.notice!)).toBe("Couldn't send the feedback");
    expect(store.feedbackMessage).toBe("Also the logo");
  });
});

describe("person photos (AC 15)", () => {
  it("a broken prompt photo skips the card and files broken_photo once, silently", async () => {
    const { store, api } = await loaded({ cards: [[personCard("p"), basicCard("b")]] });
    store.photoFailed("p", "https://example.com/ada.jpg", "front");
    store.photoFailed("p", "https://example.com/ada.jpg", "front");
    await settle();
    expect(api.reportCard).toHaveBeenCalledExactlyOnceWith("p", "broken_photo", "https://example.com/ada.jpg");
    expect(store.card?.id).toBe("b");
    expect(store.notice).toBeNull();
  });

  it("a photo failing without a network neither skips nor reports the card (spec 067 AC 15)", async () => {
    const { store, api } = await loaded({ cards: [[personCard("p"), basicCard("b")]] });
    const onLine = vi.spyOn(navigator, "onLine", "get").mockReturnValue(false);
    store.photoFailed("p", "https://example.com/ada.jpg", "front");
    await settle();
    onLine.mockRestore();
    expect(api.reportCard).not.toHaveBeenCalled();
    expect(store.card?.id).toBe("p");
    expect(store.phase).toEqual({ kind: "studying" });
  });

  it("a broken answer photo keeps the card studyable", async () => {
    const { store } = await loaded({ cards: [[personCard("p", ["name"])]] });
    store.reveal();
    store.photoFailed("p", "https://example.com/ada.jpg", "back");
    await settle();
    expect(store.card?.id).toBe("p");
    expect(store.canRate).toBe(true);
  });
});

describe("inline edit (AC 18)", () => {
  it("edits the question before reveal and the answer after", async () => {
    const { store } = await loaded({ cards: [[basicCard("a", "serendipity", "luck")]] });
    store.startEdit("back");
    expect(store.editing).toBeNull();
    store.startEdit("front");
    expect(store.editing).toEqual({ side: "front", draft: "serendipity" });
    store.cancelEdit();
    store.reveal();
    store.startEdit("back");
    expect(store.editing).toEqual({ side: "back", draft: "luck" });
    expect(store.canRate).toBe(false);
  });

  it("saves trimmed text at once with PATCH /cards/{id}", async () => {
    const { store, api } = await loaded({ cards: [[basicCard("a", "serendipity", "luck")]] });
    store.reveal();
    store.startEdit("back");
    store.editing!.draft = "  happy accident \n";
    store.saveEdit();
    expect(store.card?.back).toBe("happy accident");
    await settle();
    expect(api.updateCard).toHaveBeenCalledWith("a", "serendipity", "happy accident");
    expect(store.isSavingEdit).toBe(false);
  });

  it("an unchanged or blank text just ends the edit; Esc cancels", async () => {
    const { store, api } = await loaded({ cards: [[basicCard("a", "serendipity", "luck")]] });
    store.startEdit("front");
    store.saveEdit();
    store.startEdit("front");
    store.editing!.draft = "   ";
    store.saveEdit();
    store.startEdit("front");
    store.editing!.draft = "changed";
    store.cancelEdit();
    expect(api.updateCard).not.toHaveBeenCalled();
    expect(store.card?.front).toBe("serendipity");
  });

  it("a failure restores the text with Couldn't save the edit", async () => {
    const { store, queues } = await loaded({ cards: [[basicCard("a", "serendipity", "luck")]] });
    queues.updateCard = [new ApiError("offline")];
    store.startEdit("front");
    store.editing!.draft = "serendipitous";
    store.saveEdit();
    await settle();
    expect(store.card?.front).toBe("serendipity");
    expect(store.editFailed).toBe(true);
  });

  it("person cards aren't edited inline", async () => {
    const { store } = await loaded({ cards: [[personCard("p", ["name"])]] });
    store.reveal();
    store.startEdit("back");
    expect(store.editing).toBeNull();
  });
});

describe("going back to a rated card (spec 038)", () => {
  /** Rates a then b (good, again) out of a, b, c. */
  async function rated() {
    const setup = await loaded({ cards: [[basicCard("a"), basicCard("b"), basicCard("c")]] });
    for (const rating of ["good", "again"] as const) {
      setup.store.reveal();
      setup.store.rate(rating);
      await settle();
    }
    return setup;
  }

  it("steps back newest first, then stops; Esc returns to the untouched live card, with no request (AC 20)", async () => {
    const { store, api } = await rated();
    store.reveal();
    const calls = () => [api.dueCards.mock.calls.length, api.stats.mock.calls.length, api.review.mock.calls.length];
    const before = calls();
    expect(store.hasOlder).toBe(true);
    store.back();
    expect(store.revisited).toMatchObject({ card: { id: "b" }, rating: "again" });
    store.back();
    expect(store.revisited).toMatchObject({ card: { id: "a" }, rating: "good" });
    expect(store.hasOlder).toBe(false);
    store.back();
    expect(store.revisited?.card.id).toBe("a");
    store.toLive();
    expect(store.revisited).toBeUndefined();
    expect(store.card?.id).toBe("c");
    expect(store.isRevealed).toBe(true);
    expect(store.cards.map((c) => c.id)).toEqual(["c"]);
    expect(calls()).toEqual(before);
    expect(api.rerate).not.toHaveBeenCalled();
  });

  it("has nothing to go back to before a rating", async () => {
    const { store } = await loaded({ cards: [[basicCard("a")]] });
    expect(store.hasOlder).toBe(false);
    store.back();
    expect(store.revisiting).toBeNull();
  });

  it("on a past card, the live card can't be revealed, rated, edited or reported", async () => {
    const { store, api } = await rated();
    store.back();
    store.reveal();
    expect(store.isRevealed).toBe(false);
    expect(store.canRate).toBe(false);
    store.startEdit("front");
    expect(store.editing).toBeNull();
    store.openReportMenu();
    expect(store.isReportMenuShown).toBe(false);
    expect(api.review).toHaveBeenCalledTimes(2);
  });

  it("is off while editing, rating or reporting, and while loading, offline or empty", async () => {
    const { store, queues } = await rated();
    store.startEdit("front");
    expect(store.canGoBack).toBe(false);
    store.cancelEdit();
    store.reveal();
    store.openReportMenu();
    expect(store.canGoBack).toBe(false);
    store.closeReportMenu();
    queues.review = [() => new Promise(() => {}) as never];
    store.rate("good");
    expect(store.canGoBack).toBe(false);

    const other = await rated();
    other.queues.dueCards = [new ApiError("offline")];
    other.store.retry();
    expect(other.store.hasOlder).toBe(false); // loading
    await settle();
    expect(other.store.phase.kind).toBe("offline");
    expect(other.store.hasOlder).toBe(false);
  });

  it("from All caught up shows the last rated card", async () => {
    const { store } = await loaded({ cards: [[basicCard("a")], []], stats: [stats({ next_due: null })] });
    store.reveal();
    store.rate("easy");
    await settle();
    expect(store.phase.kind).toBe("caughtUp");
    store.back();
    expect(store.revisited).toMatchObject({ card: { id: "a" }, rating: "easy" });
  });

  it("keeps a card rated twice once, with its latest rating, and at most 100 cards", async () => {
    const cards = Array.from({ length: 102 }, (_, i) => basicCard(`c${i}`));
    const { store, queues } = await loaded({ cards: [[cards[0]!]] });
    store.reveal();
    store.rate("again");
    await settle();
    queues.dueCards = [[cards[0]!]];
    store.load();
    await settle();
    store.reveal();
    store.rate("good");
    await settle();
    expect(store.history).toHaveLength(1);
    expect(store.history[0]).toMatchObject({ card: { id: "c0" }, rating: "good" });

    const many = await loaded({ cards: [cards] });
    for (let i = 0; i < 102; i++) {
      many.store.reveal();
      many.store.rate("good");
      await settle();
    }
    expect(many.store.history).toHaveLength(100);
    expect(many.store.history[0]?.card.id).toBe("c2");
  });

  it("the given rating keeps it: no request, back to the live card (AC 20)", async () => {
    const { store, api } = await rated();
    store.back();
    store.rate("again");
    expect(store.revisiting).toBeNull();
    expect(api.rerate).not.toHaveBeenCalled();
  });

  it("another rating replaces the review, then the live card and a queue reload (AC 20)", async () => {
    const { store, api, queues } = await rated();
    store.back();
    store.back();
    let answer!: (card: ReturnType<typeof basicCard>) => void;
    queues.rerate = [() => new Promise((resolve) => (answer = resolve)) as never];
    const loads = api.dueCards.mock.calls.length;
    store.rate("again");
    expect(api.rerate).toHaveBeenCalledWith("a", "again", "2026-11-30T12:00:00Z");
    expect(store.isRerating).toBe(true);
    // Nothing else while it is in flight.
    store.rate("hard");
    store.toLive();
    store.refresh();
    expect(store.canGoBack).toBe(false);
    expect(api.rerate).toHaveBeenCalledOnce();
    expect(store.revisited?.card.id).toBe("a");
    expect(api.dueCards.mock.calls.length).toBe(loads);

    answer({ ...basicCard("a"), last_review: "2026-11-30T12:00:00Z", state: "relearning" });
    await settle();
    expect(store.isRerating).toBe(false);
    expect(store.revisiting).toBeNull();
    expect(store.history.map((r) => [r.card.id, r.rating])).toEqual([
      ["a", "again"],
      ["b", "again"],
    ]);
    expect(api.dueCards.mock.calls.length).toBe(loads + 1);
    expect(store.notice).toBeNull();
  });

  it("a network failure stays on the past card with Couldn't change the rating, until the next action", async () => {
    const { store, queues } = await rated();
    store.back();
    queues.rerate = [new ApiError("offline")];
    store.rate("good");
    await settle();
    expect(store.revisited?.card.id).toBe("b");
    expect(store.notice).toEqual({ kind: "rerateFailed" });
    expect(noticeText(store.notice!)).toBe("Couldn't change the rating");
    vi.advanceTimersByTime(noticeDuration);
    expect(store.notice).toEqual({ kind: "rerateFailed" });
    queues.rerate = [reviewed("b")];
    store.rate("good");
    await settle();
    expect(store.revisiting).toBeNull();
    expect(store.history[1]?.rating).toBe("good");
  });

  it("404 or 409 drops the entry and returns to the live card with the notice", async () => {
    for (const kind of ["notFound", "conflict"] as const) {
      const { store, queues } = await rated();
      store.back();
      queues.rerate = [new ApiError(kind)];
      store.rate("good");
      await settle();
      expect(store.revisiting).toBeNull();
      expect(store.history.map((r) => r.card.id)).toEqual(["a"]);
      expect(store.notice).toEqual({ kind: "rerateFailed" });
    }
  });

  it("401 signs out and clears the history", async () => {
    const { store, queues, env } = await rated();
    store.back();
    queues.rerate = [new ApiError("unauthorized")];
    store.rate("good");
    await settle();
    expect(store.phase).toEqual({ kind: "unauthorized" });
    expect(env.onSignedOut).toHaveBeenCalledOnce();
    expect(store.history).toEqual([]);
    expect(store.revisiting).toBeNull();
  });
});
