// Study's keys (web-app.md §4, spec 034 AC 11). Single keys without modifiers, only when no text field has focus.
// A rating commits on the keyup of the key that started it, so auto-repeat and a held key never rate twice.

import type { Rating } from "./types";

export type Command = "reveal" | "edit" | "report" | "deck" | "add" | "back" | "shortcuts" | "escape";

const ratingKeys: Record<string, Rating> = {
  "1": "again",
  ArrowLeft: "again",
  "2": "hard",
  ArrowDown: "hard",
  "3": "good",
  ArrowRight: "good",
  "4": "easy",
  ArrowUp: "easy",
};

const commands: Record<string, Command> = {
  " ": "reveal",
  Enter: "reveal",
  e: "edit",
  E: "edit",
  r: "report",
  R: "report",
  d: "deck",
  D: "deck",
  n: "add",
  N: "add",
  b: "back",
  B: "back",
  "?": "shortcuts",
  Escape: "escape",
};

/** A hidden place card's map zooms with `+` (or `=`, the same key unshifted) and `-` (spec 051). */
const zoomKeys: Record<string, "zoomIn" | "zoomOut"> = { "+": "zoomIn", "=": "zoomIn", "-": "zoomOut" };

export function zoomFor(key: string): "zoomIn" | "zoomOut" | undefined {
  return Object.hasOwn(zoomKeys, key) ? zoomKeys[key] : undefined;
}

export function ratingFor(key: string): Rating | undefined {
  return Object.hasOwn(ratingKeys, key) ? ratingKeys[key] : undefined;
}

export function commandFor(key: string): Command | undefined {
  return Object.hasOwn(commands, key) ? commands[key] : undefined;
}

interface KeyLike {
  key: string;
  ctrlKey: boolean;
  metaKey: boolean;
  altKey: boolean;
  target: EventTarget | null;
}

function isTextField(target: EventTarget | null): boolean {
  if (!(target instanceof Element)) return false;
  return target.matches("input, textarea, select, [contenteditable]:not([contenteditable='false'])");
}

/** Whether Study should look at this key at all. Escape always (it closes an edit too). Space and Enter on a
 *  focused button or link are the browser's own activation. */
export function isShortcut(event: KeyLike): boolean {
  if (event.ctrlKey || event.metaKey || event.altKey) return false;
  if (event.key === "Escape") return true;
  // Linux WebKit leaves focus on a closed sheet's hidden Close button for a moment: that focus counts as none.
  const target = event.target instanceof Element && event.target.closest("dialog:not([open])") ? null : event.target;
  if (isTextField(target)) return false;
  if ((event.key === " " || event.key === "Enter") && target instanceof Element) {
    if (target.closest("button, a, summary")) return false;
  }
  return true;
}

/** The sidebar's keys from 1024 px (web-app.md §14.10): S Study, D Cards, N New card, / search the cards. */
export type NavCommand = "study" | "cards" | "add" | "search";

const navCommands: Record<string, NavCommand> = {
  s: "study",
  S: "study",
  d: "cards",
  D: "cards",
  n: "add",
  N: "add",
  "/": "search",
};

export function navCommandFor(key: string): NavCommand | undefined {
  return Object.hasOwn(navCommands, key) ? navCommands[key] : undefined;
}

/** Save in the note editor: ⌘/Ctrl+Enter, and from 1024 px ⌘/Ctrl+S too (instead of the browser's Save Page). */
export function isSaveKey(event: Pick<KeyLike, "key" | "ctrlKey" | "metaKey">, wide: boolean): boolean {
  if (!(event.metaKey || event.ctrlKey)) return false;
  return event.key === "Enter" || (wide && (event.key === "s" || event.key === "S"));
}

/** The browser's platform name. `navigator.userAgentData` is Chromium's only (not in TypeScript's DOM types yet). */
export function platform(): string {
  const data = (navigator as Navigator & { userAgentData?: { platform: string } }).userAgentData;
  return data?.platform ?? navigator.platform;
}

/** The modifier the shortcuts sheet names from 1024 px: ⌘ on Apple platforms, Ctrl elsewhere. */
export function modifierKey(platform: string): "⌘" | "Ctrl" {
  return /mac|iphone|ipad|ios/i.test(platform) ? "⌘" : "Ctrl";
}

/** Tracks the rating key held down: `press` on keydown, `release` on keyup returns the rating to commit. */
export class RatingKeys {
  held: string | null = null;

  /** The relabel a held arrow asks for below 720 px: ↓ reads "Hard", ↑ reads "Easy" (019 #6). */
  get heldArrow(): Rating | null {
    if (this.held === "ArrowDown") return "hard";
    if (this.held === "ArrowUp") return "easy";
    return null;
  }

  press(key: string, repeat: boolean): boolean {
    if (!ratingFor(key)) return false;
    if (!repeat && this.held === null) this.held = key;
    return true;
  }

  release(key: string): Rating | undefined {
    if (key !== this.held) return undefined;
    this.held = null;
    return ratingFor(key);
  }

  reset() {
    this.held = null;
  }
}
