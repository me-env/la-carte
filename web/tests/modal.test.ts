// A closed sheet, alert or action sheet gives focus back (Linux WebKit kept it on the hidden Close button).
import { afterEach, describe, expect, it } from "vitest";
import { modal } from "../src/components/modal";

function setup() {
  const opener = document.createElement("button");
  const dialog = document.createElement("dialog");
  const close = document.createElement("button");
  dialog.append(close);
  document.body.append(opener, dialog);
  return { opener, dialog, close };
}

describe("modal", () => {
  afterEach(() => document.body.replaceChildren());

  it("gives focus back to the element that opened it", () => {
    const { opener, dialog, close } = setup();
    opener.focus();
    modal(true)(dialog);
    close.focus();
    modal(false)(dialog);
    expect(dialog.open).toBe(false);
    expect(document.activeElement).toBe(opener);
  });

  it("gives it back after the browser closed it (Esc), when focus stayed inside", () => {
    const { opener, dialog, close } = setup();
    opener.focus();
    modal(true)(dialog);
    close.focus();
    dialog.close();
    modal(false)(dialog);
    expect(document.activeElement).toBe(opener);
  });

  it("falls back to the page when the opener is gone", () => {
    const { opener, dialog, close } = setup();
    opener.focus();
    modal(true)(dialog);
    close.focus();
    opener.remove();
    modal(false)(dialog);
    expect(document.activeElement).toBe(document.body);
  });

  it("leaves focus alone when it already left the dialog", () => {
    const { opener, dialog, close } = setup();
    const other = document.createElement("button");
    document.body.append(other);
    opener.focus();
    modal(true)(dialog);
    close.focus();
    dialog.close();
    other.focus();
    modal(false)(dialog);
    expect(document.activeElement).toBe(other);
  });
});
