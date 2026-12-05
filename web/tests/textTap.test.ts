// Spec 044 decisions 5, 6 (ACs 15–17): which clicks on the card's text start an edit.
import { describe, expect, it } from "vitest";
import { clickEditsText, TAP_SLOP } from "../src/lib/textTap";

const tap = { editable: true, moved: 0, clickCount: 1, revealedBefore: true };

describe("clickEditsText", () => {
  it("a still click on editable text edits (AC 15)", () => {
    expect(clickEditsText(tap)).toBe(true);
  });

  it("text that isn't editable (hidden, past, person, station) never edits (ACs 16, 19)", () => {
    expect(clickEditsText({ ...tap, editable: false })).toBe(false);
  });

  it("up to 6 px of movement is still a tap; more is a selection drag (AC 17)", () => {
    expect(TAP_SLOP).toBe(6);
    expect(clickEditsText({ ...tap, moved: 6 })).toBe(true);
    expect(clickEditsText({ ...tap, moved: 6.1 })).toBe(false);
  });

  it("the second click of a double-click that revealed the card doesn't edit (AC 16)", () => {
    expect(clickEditsText({ ...tap, clickCount: 2, revealedBefore: false })).toBe(false);
    expect(clickEditsText({ ...tap, clickCount: 2, revealedBefore: true })).toBe(true);
  });
});
