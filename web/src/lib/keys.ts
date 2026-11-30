// Study's keys (web-app.md §4, spec 034 AC 11). Single keys without modifiers, only when no text field has focus.
// A rating commits on the keyup of the key that started it, so auto-repeat and a held key never rate twice.

import type { Rating } from "./types";

export type Command = "reveal" | "edit" | "report" | "deck" | "add" | "shortcuts" | "escape";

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
  "?": "shortcuts",
  Escape: "escape",
};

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
