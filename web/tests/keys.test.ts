// Spec 034 AC 11: the keys, keyup commit, auto-repeat ignored, held-arrow relabel, no modifiers, not in text fields.
import { describe, expect, it } from "vitest";
import {
  commandFor,
  isSaveKey,
  isShortcut,
  modifierKey,
  navCommandFor,
  ratingFor,
  RatingKeys,
  zoomFor,
} from "../src/lib/keys";

const event = (
  key: string,
  init: Partial<{ ctrlKey: boolean; metaKey: boolean; altKey: boolean }> = {},
  target: EventTarget | null = document.body,
) => ({
  key,
  ctrlKey: false,
  metaKey: false,
  altKey: false,
  target,
  ...init,
});

describe("keys", () => {
  it("maps digits and arrows to the four ratings", () => {
    expect(["1", "ArrowLeft", "2", "ArrowDown", "3", "ArrowRight", "4", "ArrowUp"].map(ratingFor)).toEqual([
      "again",
      "again",
      "hard",
      "hard",
      "good",
      "good",
      "easy",
      "easy",
    ]);
    expect(ratingFor("5")).toBeUndefined();
    expect(ratingFor("toString")).toBeUndefined();
  });

  it("maps Space, Enter, E, R, D, N, B, ? and Esc", () => {
    expect([" ", "Enter", "e", "R", "d", "D", "n", "N", "b", "B", "?", "Escape"].map(commandFor)).toEqual([
      "reveal",
      "reveal",
      "edit",
      "report",
      "deck",
      "deck",
      "add",
      "add",
      "back",
      "back",
      "shortcuts",
      "escape",
    ]);
    expect(commandFor("x")).toBeUndefined();
  });

  it("maps + and = to zoom in, - to zoom out (spec 051 AC 12), nothing else", () => {
    expect(["+", "=", "-", "_", "0", "toString"].map(zoomFor)).toEqual([
      "zoomIn",
      "zoomIn",
      "zoomOut",
      undefined,
      undefined,
      undefined,
    ]);
  });

  it("ignores modified keys and keys typed in a text field", () => {
    expect(isShortcut(event("3"))).toBe(true);
    expect(isShortcut(event("3", { metaKey: true }))).toBe(false);
    expect(isShortcut(event("3", { ctrlKey: true }))).toBe(false);
    expect(isShortcut(event("3", { altKey: true }))).toBe(false);
    const field = document.createElement("textarea");
    expect(isShortcut(event("3", {}, field))).toBe(false);
    expect(isShortcut(event("Escape", {}, field))).toBe(true);
  });

  it("leaves Space and Enter on a focused button to the browser", () => {
    const button = document.createElement("button");
    expect(isShortcut(event(" ", {}, button))).toBe(false);
    expect(isShortcut(event("3", {}, button))).toBe(true);
  });

  it("ignores focus left inside a closed dialog (Linux WebKit, right after Esc)", () => {
    const dialog = document.createElement("dialog");
    const close = document.createElement("button");
    dialog.append(close);
    expect(isShortcut(event(" ", {}, close))).toBe(true);
    expect(isShortcut(event("Enter", {}, close))).toBe(true);
    dialog.open = true;
    expect(isShortcut(event(" ", {}, close))).toBe(false);
  });

  it("commits on the keyup of the key that started, once", () => {
    const keys = new RatingKeys();
    expect(keys.press("3", false)).toBe(true);
    expect(keys.press("3", true)).toBe(true); // auto-repeat
    expect(keys.press("1", false)).toBe(true); // another key while one is held doesn't take over
    expect(keys.release("1")).toBeUndefined();
    expect(keys.release("3")).toBe("good");
    expect(keys.release("3")).toBeUndefined();
  });

  it("relabels while ↓ or ↑ is held", () => {
    const keys = new RatingKeys();
    keys.press("ArrowDown", false);
    expect(keys.heldArrow).toBe("hard");
    keys.release("ArrowDown");
    keys.press("ArrowUp", false);
    expect(keys.heldArrow).toBe("easy");
    keys.reset();
    expect(keys.heldArrow).toBeNull();
  });
});

describe("desktop keys (web-app.md §14.10, AC 57-58)", () => {
  it("S, D, N and / go to Study, Cards, a new card and the search", () => {
    expect(["s", "S", "d", "D", "n", "N", "/"].map(navCommandFor)).toEqual([
      "study",
      "study",
      "cards",
      "cards",
      "add",
      "add",
      "search",
    ]);
    expect(navCommandFor("x")).toBeUndefined();
    expect(navCommandFor("toString")).toBeUndefined();
  });

  it("⌘/Ctrl+Enter saves at any width; ⌘/Ctrl+S only when wide", () => {
    const key = (key: string, mods: { metaKey?: boolean; ctrlKey?: boolean } = {}) => ({
      key,
      metaKey: false,
      ctrlKey: false,
      ...mods,
    });
    expect(isSaveKey(key("Enter", { metaKey: true }), false)).toBe(true);
    expect(isSaveKey(key("Enter", { ctrlKey: true }), true)).toBe(true);
    expect(isSaveKey(key("s", { metaKey: true }), true)).toBe(true);
    expect(isSaveKey(key("S", { ctrlKey: true }), true)).toBe(true);
    expect(isSaveKey(key("s", { metaKey: true }), false)).toBe(false);
    expect(isSaveKey(key("s"), true)).toBe(false);
    expect(isSaveKey(key("Enter"), true)).toBe(false);
  });

  it("names ⌘ on Apple platforms and Ctrl elsewhere", () => {
    expect(["MacIntel", "macOS", "iPad", "iPhone"].map(modifierKey)).toEqual(["⌘", "⌘", "⌘", "⌘"]);
    expect(["Win32", "Windows", "Linux x86_64", "Chrome OS", ""].map(modifierKey)).toEqual([
      "Ctrl",
      "Ctrl",
      "Ctrl",
      "Ctrl",
      "Ctrl",
    ]);
  });
});
