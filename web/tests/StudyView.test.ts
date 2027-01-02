// Study's markup and keys (spec 034 ACs 8–14, 16, 18, 19, 21, 23), driven through the real store and a fake api.
import { cleanup, fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import Study from "../src/components/Study.svelte";
import { ApiError } from "../src/lib/api";
import { basicCard, personCard, settle, stats, studyStore } from "./fakes";

afterEach(() => vi.useRealTimers());

async function shown(init: Parameters<typeof studyStore>[0]) {
  const setup = studyStore(init);
  render(Study, { store: setup.store, onDeck: setup.onDeck, onAdd: setup.onAdd, onSettings() {} });
  await settle();
  return setup;
}

const key = (type: "keydown" | "keyup", key: string, init: KeyboardEventInit = {}) =>
  fireEvent(window, new KeyboardEvent(type, { key, bubbles: true, ...init }));
const press = async (name: string) => {
  await key("keydown", name);
  await key("keyup", name);
};
/** A phone's rating button: the label it shows, and the one it keeps invisible for its width. */
const labels = (rating: string) => {
  const [first, second] = [...screen.getByTestId(`study.rate.${rating}`).querySelectorAll(".grid > span")];
  const [shown, reserved] = first!.classList.contains("invisible") ? [second!, first!] : [first!, second!];
  return { shown: shown.textContent, reserved: reserved.textContent };
};
/** The open menu's buttons, by test id. */
const menuItems = () =>
  [...document.querySelectorAll("dialog[open] button")].map((button) => button.getAttribute("data-testid"));
/** A browser double-click: two clicks then `dblclick`, all bubbling from `el`. */
const doubleClick = async (el: Element) => {
  await fireEvent.click(el, { detail: 1 });
  await fireEvent.click(el, { detail: 2 });
  await fireEvent.dblClick(el, { detail: 2 });
};
const quickReport = [
  "study.report.ask",
  "study.report.wrong",
  "study.report.drop",
  "study.report.doubt",
  "study.report.rephrase",
  "study.report.other",
  "study.report.cancel",
];
const testids = () => [...document.querySelectorAll("[data-testid]")].map((el) => el.getAttribute("data-testid"));

describe("Study", () => {
  it("shows the question with its tier, the answer's slot reserved and invisible, and Show answer (AC 8)", async () => {
    await shown({ cards: [[basicCard("a", "serendipity", "finding something good without looking for it")]] });
    const front = screen.getByTestId("study.front");
    expect(front.textContent?.trim()).toBe("serendipity");
    expect(front.className).toContain("text-card-1");
    expect(front.className).toContain("text-center");
    expect(front.className).toContain("text-balance");
    expect(front.className).toContain("card-wrap"); // long words hyphenate or break, never clip
    expect(screen.queryByTestId("study.back")).toBeNull();
    expect(document.querySelector('[aria-hidden="true"].invisible')?.className).toContain("text-card-body");
    expect(screen.getByTestId("study.reveal").textContent).toContain("Show answer");
  });

  it("names the bar, the stage and the rating row with stable ids (render crops)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    expect(["study-bar", "study-stage", "study-rating-row"].map((id) => document.getElementById(id)?.tagName)).toEqual([
      "HEADER",
      "MAIN",
      "FOOTER",
    ]);
  });

  it("shows the counter's number in accent, only there (AC 8)", async () => {
    await shown({ cards: [[basicCard("a")]], stats: [stats({ at_risk_total: 14, at_risk_done: 6 })] });
    const counter = screen.getByTestId("study.remaining");
    expect(counter.textContent?.replace(/\s+/g, " ").trim()).toBe("8 at risk");
    expect(counter.querySelector(".text-accent")?.textContent).toBe("8");
    expect(document.querySelectorAll(".text-accent")).toHaveLength(1);
  });

  it("reveals with Space, Enter or a click; the question recedes in place (AC 9)", async () => {
    for (const reveal of [
      () => press(" "),
      () => press("Enter"),
      () => fireEvent.click(screen.getByTestId("study.card")),
    ]) {
      document.body.replaceChildren();
      await shown({ cards: [[basicCard("a")]] });
      await reveal();
      expect(screen.getByTestId("study.back").textContent?.trim()).toBe("back a");
      expect(screen.getByTestId("study.front").className).toContain("text-ink-receded");
    }
  });

  it("shows Forgot · Hard · Got it · Easy, Hard and Easy from 720 px only (AC 10)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    await press(" ");
    const row = ["again", "hard", "good", "easy"].map((r) => screen.getByTestId(`study.rate.${r}`));
    expect(row.map((b) => b.textContent?.replace(/\s+/g, " ").trim())).toEqual([
      "Forgot Hard ←1",
      "Hard 2",
      "Got it Easy →3",
      "Easy 4",
    ]);
    expect(row.map((b) => b.className.split(" ").slice(0, 2).join(" "))).toEqual([
      "inline-flex min-h-11",
      "hidden md:inline-flex",
      "inline-flex min-h-11",
      "hidden md:inline-flex",
    ]);
  });

  it("rates on keyup, ignores auto-repeat and modified keys, and relabels while ↓ is held (AC 11)", async () => {
    const { api } = await shown({ cards: [[basicCard("a"), basicCard("b")]] });
    await press("3");
    expect(api.review).not.toHaveBeenCalled(); // before reveal
    await press(" ");
    await key("keydown", "ArrowDown");
    await key("keydown", "ArrowDown", { repeat: true });
    expect(labels("again")).toEqual({ shown: "Hard", reserved: "Forgot" });
    expect(labels("good")).toEqual({ shown: "Got it", reserved: "Easy" });
    expect(api.review).not.toHaveBeenCalled();
    await key("keyup", "ArrowDown");
    await settle();
    expect(api.review).toHaveBeenCalledExactlyOnceWith("a", "hard");
    await press(" ");
    await key("keydown", "3", { metaKey: true });
    await key("keyup", "3", { metaKey: true });
    expect(api.review).toHaveBeenCalledTimes(1);
  });

  it("stacks both labels in one cell, the inactive one invisible, so a relabel never shifts the row (AC 11)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    await press(" ");
    expect(labels("again")).toEqual({ shown: "Forgot", reserved: "Hard" });
    expect(labels("good")).toEqual({ shown: "Got it", reserved: "Easy" });
    const cell = screen.getByTestId("study.rate.again").querySelector(".grid")!;
    expect(cell.className).toContain("*:col-start-1 *:row-start-1");
    await key("keydown", "ArrowUp");
    expect(labels("good")).toEqual({ shown: "Easy", reserved: "Got it" });
    expect(screen.getByTestId("study.rate.again").querySelector(".grid")).toBe(cell);
  });

  it("ignores a rating key pressed before the reveal, even when released after it (AC 11)", async () => {
    const { api } = await shown({ cards: [[basicCard("a")]] });
    await key("keydown", "3");
    await press(" ");
    await key("keyup", "3");
    await settle();
    expect(api.review).not.toHaveBeenCalled();
  });

  it("keeps a held rating key when a queue reload brings back the same card (deckChanged between down and up)", async () => {
    const { store, api } = await shown({ cards: [[basicCard("a"), basicCard("b")]] });
    await press(" ");
    await key("keydown", "3");
    store.deckChanged();
    await settle();
    await key("keyup", "3");
    await settle();
    expect(api.review).toHaveBeenCalledExactlyOnceWith("a", "good");
  });

  it("puts key caps under the controls, shown only with keys:sm: (AC 13)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    const hint = screen.getByTestId("study.reveal").querySelector("kbd")!.parentElement!;
    expect(hint.className).toContain("keys:sm:block");
    expect(hint.className.split(" ")).toContain("hidden");
  });

  it("opens the milestones popover from the counter only with a ladder (AC 14)", async () => {
    await shown({ cards: [[basicCard("a")]], stats: [stats({ reviews_total: 20, reviews_done: 12 })] });
    expect(screen.getByTestId("study.remaining").getAttribute("popovertarget")).toBe("milestones");
    expect(screen.getByTestId("study.milestones").getAttribute("popover")).toBe("auto");
    expect(screen.getByTestId("study.milestone.reviews").textContent).toContain("12/20");
  });

  it("R after reveal opens the quick report: Ask, the five reasons, Cancel; a reason reports (spec 050 #16, #17)", async () => {
    const { api } = await shown({ cards: [[basicCard("a"), basicCard("b")]] });
    await press("r");
    expect(document.querySelector("dialog[open]")).toBeNull();
    await press(" ");
    await press("r");
    const menu = document.querySelector("dialog[open]")!;
    const titles = () => [...menu.querySelectorAll("button")].map((b) => b.textContent?.trim());
    expect(titles()).toEqual([
      "Ask about this card",
      "This is wrong",
      "I don't want this card",
      "I doubt this is correct",
      "I want it phrased differently",
      "Other…",
      "Cancel",
    ]);
    expect(menuItems()).toEqual(quickReport);
    await fireEvent.click(screen.getByTestId("study.report.drop"));
    await settle();
    expect(api.reportCard).toHaveBeenCalledWith("a", "drop", undefined);
    expect(screen.getByTestId("study.reportNotice").textContent?.trim()).toBe("Reported");
  });

  it("a right-click on the revealed card opens the menu, the browser's prevented (spec 046 #22)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    await press(" ");
    expect(await fireEvent.contextMenu(screen.getByTestId("study.card"))).toBe(false);
    await settle();
    expect(menuItems()).toEqual([
      "study.report.ask",
      "study.report.reasons",
      "study.menu.settings",
      "study.menu.connect",
      "study.menu.feedback",
      "study.report.cancel",
    ]);
  });

  it("Report a problem… swaps the rows for the five reasons and Back; Back and Esc return (046 design note)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    await press(" ");
    await fireEvent.contextMenu(screen.getByTestId("study.card"));
    await fireEvent.click(screen.getByTestId("study.report.reasons"));
    await settle();
    const reasonsStep = [
      "study.report.wrong",
      "study.report.drop",
      "study.report.doubt",
      "study.report.rephrase",
      "study.report.other",
      "study.report.back",
      "study.report.cancel",
    ];
    expect(menuItems()).toEqual(reasonsStep);
    await fireEvent.click(screen.getByTestId("study.report.back"));
    await settle();
    expect(menuItems()[1]).toBe("study.report.reasons");
    // Esc on the reasons goes back, as it leaves a submenu on the Mac; on the first step it is the dialog's own close.
    await fireEvent.click(screen.getByTestId("study.report.reasons"));
    await settle();
    const sheet = document.querySelector("dialog[open]")!;
    expect(await fireEvent.keyDown(sheet, { key: "Escape" })).toBe(false);
    await settle();
    expect(menuItems()[1]).toBe("study.report.reasons");
    expect(document.activeElement).toBe(screen.getByTestId("study.report.reasons"));
    expect(await fireEvent.keyDown(sheet, { key: "Escape" })).toBe(true);
    // Reopened, the menu starts on its first step again.
    await fireEvent.click(screen.getByTestId("study.report.reasons"));
    await fireEvent.click(screen.getByTestId("study.report.cancel"));
    await fireEvent.contextMenu(screen.getByTestId("study.card"));
    expect(menuItems()[1]).toBe("study.report.reasons");
  });

  it("by key the reasons take the focus on their first row; by the pointer, the sheet does (046 bug 3)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    await press(" ");
    await fireEvent.contextMenu(screen.getByTestId("study.card")); // the keyboard's menu key: no pointerdown
    await fireEvent.click(screen.getByTestId("study.report.reasons")); // Enter on the row: a click with no pointerdown
    await settle();
    expect(document.activeElement).toBe(screen.getByTestId("study.report.wrong"));
    await fireEvent.click(screen.getByTestId("study.report.back"));
    await settle();
    expect(document.activeElement).toBe(screen.getByTestId("study.report.reasons"));
    const row = screen.getByTestId("study.report.reasons");
    await fireEvent.pointerDown(row);
    await fireEvent.click(row);
    await settle();
    expect(document.activeElement).toBe(document.querySelector("dialog[open]"));
    const back = screen.getByTestId("study.report.back");
    await fireEvent.pointerDown(back);
    await fireEvent.click(back);
    await settle();
    expect(document.activeElement).toBe(document.querySelector("dialog[open]"));
  });

  it("a right-click on the hidden card or a message opens only the app section; the card stays hidden (046 #23)", async () => {
    const appOnly = ["study.menu.settings", "study.menu.connect", "study.menu.feedback", "study.report.cancel"];
    await shown({ cards: [[basicCard("a")]] });
    await fireEvent.contextMenu(screen.getByTestId("study.front"));
    expect(menuItems()).toEqual(appOnly);
    expect(screen.queryByTestId("study.back")).toBeNull();
    cleanup();
    for (const init of [{ cards: [[]] }, { cards: [[]], stats: [stats({ total: 0 })] }]) {
      await shown(init);
      await fireEvent.contextMenu(screen.getByTestId("study.message"));
      expect(menuItems()).toEqual(appOnly);
      cleanup();
    }
  });

  it("keeps the browser's menu on a selection, a button or the open edit field (046 #24)", async () => {
    await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    await press(" ");
    expect(await fireEvent.contextMenu(screen.getByTestId("study.rate.good"))).toBe(true);
    window.getSelection()!.selectAllChildren(screen.getByTestId("study.back"));
    expect(await fireEvent.contextMenu(screen.getByTestId("study.card"))).toBe(true);
    window.getSelection()!.removeAllRanges();
    await doubleClick(screen.getByTestId("study.back"));
    expect(await fireEvent.contextMenu(screen.getByTestId("study.backField"))).toBe(true);
    expect(await fireEvent.contextMenu(screen.getByTestId("study.card"))).toBe(true);
    await settle();
    expect(document.querySelector("dialog[open]")).toBeNull();
  });

  it("a right-click on text opens the menu though the press selected a word, as WebKit does (046 #23, bug 1)", async () => {
    await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    const front = screen.getByTestId("study.front");
    await fireEvent.pointerDown(front, { button: 2 });
    window.getSelection()!.selectAllChildren(front); // the browser selects the word under the pointer
    expect(await fireEvent.contextMenu(front)).toBe(false);
    expect(menuItems()).toEqual([
      "study.menu.settings",
      "study.menu.connect",
      "study.menu.feedback",
      "study.report.cancel",
    ]);
    expect(window.getSelection()!.toString()).toBe("");
  });

  it("a selection made before the right button went down keeps the browser's menu (046 #24)", async () => {
    await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    window.getSelection()!.selectAllChildren(screen.getByTestId("study.front"));
    const card = screen.getByTestId("study.card");
    await fireEvent.pointerDown(card, { button: 2 });
    expect(await fireEvent.contextMenu(card)).toBe(true);
    expect(document.querySelector("dialog[open]")).toBeNull();
    window.getSelection()!.removeAllRanges();
  });

  it("a right-click beside the open edit field keeps the edit and opens no menu (046 #24, bug 2)", async () => {
    const { api } = await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    await press(" ");
    await doubleClick(screen.getByTestId("study.back"));
    const field = screen.getByTestId("study.backField");
    const card = screen.getByTestId("study.card");
    await fireEvent.pointerDown(card, { button: 2 });
    expect(await fireEvent.mouseDown(card, { button: 2 })).toBe(false); // focus stays in the field
    expect(await fireEvent.contextMenu(card)).toBe(true);
    await settle();
    expect(document.querySelector("dialog[open]")).toBeNull();
    expect(document.activeElement).toBe(field);
    expect(api.updateCard).not.toHaveBeenCalled();
    // A right press inside the field keeps its own behaviour; a primary press is still the tap-away.
    expect(await fireEvent.mouseDown(field, { button: 2 })).toBe(true);
    expect(await fireEvent.mouseDown(card, { button: 0 })).toBe(true);
  });

  it("opened by the pointer the menu focuses the sheet; by R, not: the browser rings its first row (046 bug 3)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    await press(" ");
    const card = screen.getByTestId("study.card");
    await fireEvent.pointerDown(card, { button: 2 });
    await fireEvent.contextMenu(card);
    expect(document.activeElement).toBe(document.querySelector("dialog[open]"));
    await fireEvent.click(screen.getByTestId("study.report.cancel"));
    await press("r");
    expect(document.querySelector("dialog[open]")).not.toBeNull();
    expect(document.activeElement).not.toBe(document.querySelector("dialog[open]")); // jsdom's showModal() focuses nothing
  });

  it("Settings closes the menu and goes to Settings (046 #26)", async () => {
    const setup = studyStore({ cards: [[]] });
    const onSettings = vi.fn();
    render(Study, { store: setup.store, onSettings });
    await settle();
    await fireEvent.contextMenu(screen.getByTestId("study.message"));
    await fireEvent.click(screen.getByTestId("study.menu.settings"));
    expect(onSettings).toHaveBeenCalledOnce();
    expect(document.querySelector("dialog[open]")).toBeNull();
  });

  it("Send Feedback: 2000 characters at most, Send off while blank, posts and says Feedback sent (046 #27)", async () => {
    const { api } = await shown({ cards: [[basicCard("a")]] });
    await fireEvent.contextMenu(screen.getByTestId("study.card"));
    await fireEvent.click(screen.getByTestId("study.menu.feedback"));
    const field = screen.getByTestId("study.feedback.message") as HTMLInputElement;
    const send = screen.getByTestId("study.feedback.send") as HTMLButtonElement;
    expect(field.maxLength).toBe(2000);
    expect(send.disabled).toBe(true);
    await fireEvent.input(field, { target: { value: "Widget is late" } });
    expect(send.disabled).toBe(false);
    await fireEvent.click(send);
    await settle();
    expect(api.sendFeedback).toHaveBeenCalledExactlyOnceWith("Widget is late");
    expect(screen.getByTestId("study.reportNotice").textContent?.trim()).toBe("Feedback sent");
  });

  it("a double-click on the hidden card only reveals; on the revealed card it opens the quick report (spec 050 #16, #22)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    const card = screen.getByTestId("study.card");
    await doubleClick(card);
    expect(screen.getByTestId("study.back")).toBeTruthy();
    expect(document.querySelector("dialog[open]")).toBeNull();
    await doubleClick(card);
    expect(menuItems()).toEqual(quickReport);
    expect(screen.queryByTestId("study.backField")).toBeNull();
  });

  it("the quick report's Other… opens What's wrong? and reports with the comment (spec 050 #17)", async () => {
    const { api } = await shown({ cards: [[basicCard("a"), basicCard("b")]] });
    await press(" ");
    await doubleClick(screen.getByTestId("study.card"));
    await fireEvent.click(screen.getByTestId("study.report.other"));
    expect(document.querySelector("dialog[open]")?.querySelector('[data-testid="study.report.comment"]')).toBeTruthy();
    await fireEvent.input(screen.getByTestId("study.report.comment"), { target: { value: "typo" } });
    await fireEvent.click(screen.getByTestId("study.report.send"));
    await settle();
    expect(api.reportCard).toHaveBeenCalledWith("a", "other", "typo");
    expect(screen.getByTestId("study.reportNotice").textContent?.trim()).toBe("Reported");
  });

  it("a right-click after a quick report opens the full menu again (spec 050 #21)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    await press(" ");
    await press("r");
    await fireEvent.click(screen.getByTestId("study.report.cancel"));
    await fireEvent.contextMenu(screen.getByTestId("study.card"));
    expect(menuItems()).toEqual([
      "study.report.ask",
      "study.report.reasons",
      "study.menu.settings",
      "study.menu.connect",
      "study.menu.feedback",
      "study.report.cancel",
    ]);
  });

  it("a single click on the revealed text opens no field and no sheet (spec 050 #18)", async () => {
    const { api } = await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    await press(" ");
    for (const id of ["study.back", "study.front"]) {
      await fireEvent.click(screen.getByTestId(id), { detail: 1 });
      expect(screen.queryByTestId("study.backField")).toBeNull();
      expect(screen.queryByTestId("study.frontField")).toBeNull();
      expect(document.querySelector("dialog[open]")).toBeNull();
    }
    expect(screen.getByTestId("study.rate.good")).toBeTruthy();
    expect(api.updateCard).not.toHaveBeenCalled();
  });

  it("a double-click on the revealed back edits it, caret at the end, no sheet; Enter saves (spec 050 #19)", async () => {
    const { api } = await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    await press(" ");
    const back = screen.getByTestId("study.back");
    expect(back.classList).toContain("cursor-text");
    await doubleClick(back);
    const field = screen.getByTestId("study.backField") as HTMLTextAreaElement;
    expect(document.activeElement).toBe(field);
    expect(field.selectionStart).toBe(4);
    expect(document.querySelector("dialog[open]")).toBeNull();
    await fireEvent.input(field, { target: { value: "luck!" } });
    await fireEvent.keyDown(field, { key: "Enter" });
    await settle();
    expect(api.updateCard).toHaveBeenCalledWith("a", "serendipity", "luck!");
  });

  it("a double-click on the revealed front edits the front (spec 050 #19)", async () => {
    await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    await press(" ");
    await doubleClick(screen.getByTestId("study.front"));
    const field = screen.getByTestId("study.frontField") as HTMLTextAreaElement;
    expect(field.value).toBe("serendipity");
    expect(document.activeElement).toBe(field);
    expect(document.querySelector("dialog[open]")).toBeNull();
  });

  it("a right-click on the revealed back edits it, the browser's menu prevented, no sheet (spec 050 #20)", async () => {
    await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    await press(" ");
    const back = screen.getByTestId("study.back");
    await fireEvent.pointerDown(back, { button: 2 });
    window.getSelection()!.selectAllChildren(back); // the word the press itself selects (WebKit)
    expect(await fireEvent.contextMenu(back)).toBe(false);
    const field = screen.getByTestId("study.backField") as HTMLTextAreaElement;
    expect(document.activeElement).toBe(field);
    expect(field.selectionStart).toBe(4);
    expect(document.querySelector("dialog[open]")).toBeNull();
  });

  it("a right-click on the revealed back with text selected before the press keeps the browser's menu (spec 050 #20)", async () => {
    await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    await press(" ");
    const back = screen.getByTestId("study.back");
    window.getSelection()!.selectAllChildren(back);
    await fireEvent.pointerDown(back, { button: 2 });
    expect(await fireEvent.contextMenu(back)).toBe(true);
    expect(screen.queryByTestId("study.backField")).toBeNull();
    expect(document.querySelector("dialog[open]")).toBeNull();
    window.getSelection()!.removeAllRanges();
  });

  it("the hidden front isn't editable text: no text cursor, and a click only reveals (spec 044 ACs 16, 19)", async () => {
    await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    const front = screen.getByTestId("study.front");
    expect(front.classList).not.toContain("cursor-text");
    expect(front.dataset.editSide).toBeUndefined();
    await fireEvent.click(front, { detail: 1 });
    expect(screen.getByTestId("study.back")).toBeTruthy();
    expect(screen.queryByTestId("study.frontField")).toBeNull();
    expect(screen.getByTestId("study.front").classList).toContain("cursor-text");
  });

  it("a person card's revealed text isn't editable: a double-click opens the quick report (spec 050 #22)", async () => {
    await shown({ cards: [[personCard("p")]] });
    await press(" ");
    expect(document.querySelector(".cursor-text, [data-edit-side]")).toBeNull();
    const text = screen.getAllByTestId("study.back")[0]!;
    await fireEvent.click(text, { detail: 1 });
    expect(document.querySelector("dialog[open]")).toBeNull();
    await doubleClick(text);
    expect(screen.queryByTestId("study.backField")).toBeNull();
    expect(menuItems()).toEqual(quickReport);
  });

  it("a double-click on the hidden front reveals and opens neither field nor sheet (spec 050 #22)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    await doubleClick(screen.getByTestId("study.front"));
    expect(screen.getByTestId("study.back")).toBeTruthy();
    expect(screen.queryByTestId("study.frontField")).toBeNull();
    expect(document.querySelector("dialog[open]")).toBeNull();
  });

  it("a double-click inside the open field keeps the edit and opens no sheet", async () => {
    await shown({ cards: [[basicCard("a")]] });
    await press(" ");
    await doubleClick(screen.getByTestId("study.back"));
    await doubleClick(screen.getByTestId("study.backField"));
    expect(screen.getByTestId("study.backField")).toBeTruthy();
    expect(document.querySelector("dialog[open]")).toBeNull();
  });

  it("Other… opens What's wrong? with Report disabled while blank (AC 16)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    await press(" ");
    await press("r");
    await fireEvent.click(screen.getByTestId("study.report.other"));
    const send = screen.getByTestId("study.report.send") as HTMLButtonElement;
    expect(send.disabled).toBe(true);
    await fireEvent.input(screen.getByTestId("study.report.comment"), { target: { value: "typo" } });
    expect(send.disabled).toBe(false);
  });

  it("E edits in place; Enter saves, Shift+Enter is a newline, Esc cancels (AC 18)", async () => {
    const { api } = await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    await press("e");
    const field = screen.getByTestId("study.frontField") as HTMLTextAreaElement;
    expect(field.value).toBe("serendipity");
    expect(field.className).toContain("text-card-1");
    const editHint = screen.getByText("Enter to save · Esc to cancel");
    expect(editHint.className).toContain("hidden"); // keys:sm:block: with a keyboard only
    expect(screen.queryByTestId("study.remaining")).toBeNull();
    await fireEvent.keyDown(field, { key: "Escape" });
    expect(screen.queryByTestId("study.frontField")).toBeNull();
    expect(screen.queryByText("Enter to save · Esc to cancel")).toBeNull();
    await press(" ");
    await press("e");
    const back = screen.getByTestId("study.backField") as HTMLTextAreaElement;
    expect(await fireEvent.keyDown(back, { key: "Enter", shiftKey: true })).toBe(true); // not prevented: a newline
    await fireEvent.input(back, { target: { value: "happy accident" } });
    await fireEvent.keyDown(back, { key: "Enter" });
    await settle();
    expect(api.updateCard).toHaveBeenCalledWith("a", "serendipity", "happy accident");
    expect(screen.getByTestId("study.back").textContent?.trim()).toBe("happy accident");
  });

  it("a failed edit restores the text and says Couldn't save the edit (AC 18)", async () => {
    const { queues } = await shown({ cards: [[basicCard("a", "serendipity", "luck")]] });
    queues.updateCard = [new ApiError("offline")];
    await press("e");
    const field = screen.getByTestId("study.frontField");
    await fireEvent.input(field, { target: { value: "x" } });
    await fireEvent.keyDown(field, { key: "Enter" });
    await settle();
    expect(screen.getByTestId("study.front").textContent?.trim()).toBe("serendipity");
    expect(screen.getByTestId("study.editError").textContent?.trim()).toBe("Couldn't save the edit");
  });

  it("shows a person card's photo with its hint, then photo → name → description (AC 15)", async () => {
    await shown({ cards: [[personCard("p")]] });
    expect(screen.getByTestId("study.photo").getAttribute("src")).toBe("https://example.com/ada.jpg");
    expect(screen.getByTestId("study.answerHint").textContent).toBe("Name and description?");
    // The answer is laid out, invisible, under the hint from the start, so the photo never moves on reveal.
    const reserved = document.querySelector('.invisible[aria-hidden="true"]')!;
    expect([...reserved.children].map((el) => el.textContent?.trim())).toEqual([
      "Ada Lovelace",
      "wrote the first program",
    ]);
    expect(screen.queryByTestId("study.back")).toBeNull();
    const photo = screen.getByTestId("study.photo");
    await press(" ");
    expect(screen.getByTestId("study.photo")).toBe(photo);
    expect(screen.queryByTestId("study.answerHint")).toBeNull();
    expect(screen.getAllByTestId("study.back").map((el) => el.textContent?.trim())).toEqual([
      "Ada Lovelace",
      "wrote the first program",
    ]);
  });

  it("All caught up, No cards yet, Can't reach your deck (AC 19)", async () => {
    await shown({ cards: [[]], stats: [stats({ next_due: new Date(Date.now() + 23.5 * 3600e3).toISOString() })] });
    expect(screen.getByTestId("study.message").textContent).toBe("All caught up");
    expect(screen.getByTestId("study.nextDue").textContent?.trim()).toBe("Next card in 23 hours");
    expect(screen.getByTestId("study.logo")).toBeTruthy();
    document.body.replaceChildren();
    await shown({ cards: [[]], stats: [stats({ total: 0 })] });
    expect(screen.getByTestId("study.message").textContent).toBe("No cards yet");
    expect(screen.getByText("Ask your agent to add some")).toBeTruthy();
    document.body.replaceChildren();
    await shown({ cards: [new ApiError("offline")] });
    expect(screen.getByTestId("study.message").textContent).toBe("Can't reach your deck");
    expect(screen.getByTestId("study.retry").getAttribute("aria-label")).toBe("Retry");
  });

  it("offline: the logo at rest, why, and retry (spec 067 AC 5)", async () => {
    await shown({ cards: [new ApiError("noConnection")] });
    const logo = screen.getByTestId("study.offlineLogo");
    expect(logo.getAttribute("aria-label")).toBe("Alfred la Carte");
    expect(logo.querySelector("svg")?.getAttribute("class")).not.toMatch(/animate/);
    expect(screen.getByTestId("study.message").textContent).toBe("No internet connection");
    expect(screen.getByTestId("study.retry")).toBeTruthy();
    document.body.replaceChildren();
    await shown({ cards: [new ApiError("failed")] });
    expect(screen.getByTestId("study.offlineLogo")).toBeTruthy();
    expect(screen.getByTestId("study.message").textContent).toBe("Can't reach your deck");
  });

  it("shows nothing for 2 s while loading, then the loading mark (spec 067 ACs 8-10)", async () => {
    vi.useFakeTimers();
    const { store } = studyStore({ cards: [() => new Promise(() => {}) as never] });
    const { container } = render(Study, { store, onDeck() {}, onAdd() {}, onSettings() {} });
    await vi.advanceTimersByTimeAsync(1_900);
    expect(screen.queryByTestId("study.loading")).toBeNull();
    expect(container.querySelector("main svg")).toBeNull();
    await vi.advanceTimersByTimeAsync(100);
    const mark = screen.getByTestId("study.loading");
    expect(mark.querySelector("svg")?.getAttribute("class")).toContain("animate-pulse-mark");
  });

  it("? opens the shortcuts sheet, which lists the phase-2 keys too (AC 21)", async () => {
    await shown({ cards: [[basicCard("a")]] });
    expect((screen.getByTestId("study.shortcuts") as HTMLDialogElement).open).toBe(false);
    await press("?");
    expect((screen.getByTestId("study.shortcuts") as HTMLDialogElement).open).toBe(true);
    expect(screen.getByTestId("study.shortcuts").textContent).toContain("New card");
  });

  it("Deck and Add (buttons, D and N) open Cards and the editor (ACs 25, 28)", async () => {
    const { onDeck, onAdd } = await shown({ cards: [[basicCard("a")]] });
    await fireEvent.click(screen.getByTestId("study.deck"));
    await fireEvent.click(screen.getByTestId("study.add"));
    await press("d");
    await press("N");
    expect(onDeck).toHaveBeenCalledTimes(2);
    expect(onAdd).toHaveBeenCalledTimes(2);
    expect(screen.getByTestId("study.deck").getAttribute("aria-label")).toBe("Cards");
    expect(screen.getByTestId("study.add").getAttribute("aria-label")).toBe("Add card");
  });

  it("D and N do nothing while a sheet is open", async () => {
    const { onDeck } = await shown({ cards: [[basicCard("a")]] });
    await press("?");
    await press("d");
    expect(onDeck).not.toHaveBeenCalled();
  });

  it("every phase-1 control has its testid and every icon button a name (AC 23)", async () => {
    await shown({ cards: [[basicCard("a")]], stats: [stats({ reviews_total: 2, reviews_done: 1 })] });
    await press(" ");
    for (const id of [
      "study.remaining",
      "study.milestones",
      "study.card",
      "study.front",
      "study.back",
      "study.rate.again",
      "study.rate.hard",
      "study.rate.good",
      "study.rate.easy",
      "study.report.ask",
      "study.report.reasons",
      "study.report.cancel",
      "study.report.comment",
      "study.report.send",
      "study.shortcuts",
    ]) {
      expect(testids()).toContain(id);
    }
    for (const button of document.querySelectorAll("button")) {
      expect(button.textContent?.trim() || button.getAttribute("aria-label")).toBeTruthy();
    }
  });
});

describe("Study: going back to a rated card (spec 038, AC 20)", () => {
  /** Shows a, b; rates a with `rating` (Got it by default) through the row. */
  async function afterRating(rating = "good") {
    const setup = await shown({ cards: [[basicCard("a"), basicCard("b")]] });
    expect(screen.queryByTestId("study.previous")).toBeNull();
    await press(" ");
    await fireEvent.click(screen.getByTestId(`study.rate.${rating}`));
    await settle();
    return setup;
  }

  it("Back appears after a rating and shows the card, revealed, with Rated Got it", async () => {
    await afterRating();
    const back = screen.getByTestId("study.previous");
    expect(back.getAttribute("aria-label")).toBe("Previous card");
    await fireEvent.click(back);
    const past = screen.getByTestId("study.pastCard");
    expect(past.className).toContain("motion-safe:animate-fade-in");
    expect(screen.getByTestId("study.front").textContent?.trim()).toBe("front a");
    expect(screen.getByTestId("study.back").textContent?.trim()).toBe("back a");
    expect(screen.getByTestId("study.rated").textContent?.trim()).toBe("Rated Got it");
    expect(screen.queryByTestId("study.card")).toBeNull();
    expect(screen.queryByTestId("study.remaining")).toBeNull();
    // Only one card was rated: nothing older, so no Back.
    expect(screen.queryByTestId("study.previous")).toBeNull();
  });

  it("B goes back; another rating's button re-rates with PUT and returns to the live card", async () => {
    const { api } = await afterRating();
    await press("b");
    expect(screen.getByTestId("study.rated").textContent?.trim()).toBe("Rated Got it");
    await fireEvent.click(screen.getByTestId("study.rate.again"));
    await settle();
    expect(api.rerate).toHaveBeenCalledWith("a", "again", "2026-11-30T12:00:00Z");
    expect(screen.queryByTestId("study.pastCard")).toBeNull();
    expect(screen.getByTestId("study.front").textContent?.trim()).toBe("front b");
    await press("B");
    expect(screen.getByTestId("study.rated").textContent?.trim()).toBe("Rated Forgot");
  });

  it("Esc and the given rating's key return to the live card without a request", async () => {
    const { api } = await afterRating();
    await press("b");
    await press("Escape");
    expect(screen.queryByTestId("study.pastCard")).toBeNull();
    expect(screen.getByTestId("study.front").textContent?.trim()).toBe("front b");
    await press("b");
    await press("3");
    expect(screen.queryByTestId("study.pastCard")).toBeNull();
    expect(api.rerate).not.toHaveBeenCalled();
    expect(api.review).toHaveBeenCalledOnce();
  });

  it("a rating key held on the past card and released after Esc rates nothing", async () => {
    const { api } = await afterRating();
    await press(" ");
    await press("b");
    await key("keydown", "1");
    await press("Escape");
    expect(screen.getByTestId("study.front").textContent?.trim()).toBe("front b");
    await key("keyup", "1");
    await settle();
    expect(api.review).toHaveBeenCalledOnce();
    expect(api.rerate).not.toHaveBeenCalled();
  });

  it("echoes the given rating: its side semibold, the others secondary", async () => {
    await afterRating();
    await press("b");
    expect(screen.getByTestId("study.rate.good").className).toContain("font-semibold");
    for (const other of ["again", "hard", "easy"]) {
      expect(screen.getByTestId(`study.rate.${other}`).className).toContain("text-ink-secondary");
    }
  });

  it("on a phone, the side echoing Hard reads Hard and keeps it", async () => {
    const { api } = await afterRating("hard");
    await press("b");
    expect(screen.getByTestId("study.rated").textContent?.trim()).toBe("Rated Hard");
    expect(labels("again").shown).toBe("Hard");
    const left = screen.getByTestId("study.rate.again").className;
    expect(left).toContain("font-semibold");
    expect(left).toContain("md:text-ink-secondary"); // from 720 px Hard has its own button
    await fireEvent.click(screen.getByTestId("study.rate.again"));
    expect(api.rerate).not.toHaveBeenCalled();
    expect(screen.queryByTestId("study.pastCard")).toBeNull();
  });

  it("from 720 px, Forgot on a card rated Hard re-rates it Forgot", async () => {
    const { api } = await afterRating("hard");
    await press("b");
    vi.stubGlobal("matchMedia", () => ({ matches: true }));
    await fireEvent.click(screen.getByTestId("study.rate.again"));
    vi.unstubAllGlobals();
    expect(api.rerate).toHaveBeenCalledWith("a", "again", "2026-11-30T12:00:00Z");
  });

  it("a failed re-rate says Couldn't change the rating on the past card", async () => {
    const { queues } = await afterRating();
    await press("b");
    queues.rerate = [new ApiError("offline")];
    await fireEvent.click(screen.getByTestId("study.rate.again"));
    await settle();
    expect(screen.getByTestId("study.pastCard")).toBeTruthy();
    expect(screen.getByTestId("study.reportNotice").textContent?.trim()).toBe("Couldn't change the rating");
  });

  it("Back stays while there is an older card, and is off while a re-rate is in flight", async () => {
    const { queues } = await shown({ cards: [[basicCard("a"), basicCard("b"), basicCard("c")]] });
    for (const rating of ["good", "again"]) {
      await press(" ");
      await fireEvent.click(screen.getByTestId(`study.rate.${rating}`));
      await settle();
    }
    await press(" "); // the live card's answer and Back side by side: distinct ids
    expect(screen.getByTestId("study.back").textContent?.trim()).toBe("back c");
    await fireEvent.click(screen.getByTestId("study.previous"));
    expect(screen.getByTestId("study.rated").textContent?.trim()).toBe("Rated Forgot");
    queues.rerate = [() => new Promise(() => {}) as never];
    await fireEvent.click(screen.getByTestId("study.rate.good"));
    expect((screen.getByTestId("study.previous") as HTMLButtonElement).disabled).toBe(true);
  });

  it("? lists B, Previous card", async () => {
    await shown({ cards: [[basicCard("a")]] });
    await press("?");
    const row = [...screen.getByTestId("study.shortcuts").querySelectorAll("li")].find((li) =>
      li.textContent?.includes("Previous card"),
    );
    expect(row?.textContent?.replace(/\s+/g, " ").trim()).toBe("Previous card B");
  });
});
