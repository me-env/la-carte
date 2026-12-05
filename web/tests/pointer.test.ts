// The context press and the last input's kind (spec 046 bugs 1 and 3).
import { fireEvent } from "@testing-library/svelte";
import { describe, expect, it } from "vitest";
import { hasSelection, isContextPress, lastInputWasPointer } from "../src/lib/pointer";

describe("pointer", () => {
  it("a context press is the right button or, on the Mac, Control-click", () => {
    expect(isContextPress({ button: 2, ctrlKey: false }, true)).toBe(true);
    expect(isContextPress({ button: 0, ctrlKey: true }, true)).toBe(true);
    expect(isContextPress({ button: 0, ctrlKey: false }, true)).toBe(false);
    expect(isContextPress({ button: 1, ctrlKey: false }, true)).toBe(false);
  });

  it("Control-click is no context press on Windows or Linux", () => {
    expect(isContextPress({ button: 0, ctrlKey: true }, false)).toBe(false);
    expect(isContextPress({ button: 2, ctrlKey: false }, false)).toBe(true);
  });

  it("a selection of only whitespace is no selection (Chromium leaves one when an edit field closes)", () => {
    const p = document.body.appendChild(document.createElement("p"));
    p.textContent = "\n";
    window.getSelection()!.selectAllChildren(p);
    expect(hasSelection()).toBe(false);
    p.textContent = "luck";
    window.getSelection()!.selectAllChildren(p);
    expect(hasSelection()).toBe(true);
    window.getSelection()!.removeAllRanges();
    p.remove();
  });

  it("remembers whether the last input was a pointer press or a key", async () => {
    await fireEvent.pointerDown(document.body);
    expect(lastInputWasPointer()).toBe(true);
    await fireEvent.keyDown(document.body, { key: "r" });
    expect(lastInputWasPointer()).toBe(false);
  });
});
