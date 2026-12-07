// Spec 050 decision 7 (ACs 19, 22): what a double-click on the live card does.
import { describe, expect, it } from "vitest";
import { cardDoubleClick } from "../src/lib/textTap";

const revealed = { revealedBefore: true, editing: false, onEditableText: false };

describe("cardDoubleClick", () => {
  it("on the revealed card outside editable text opens the quick report (AC 16)", () => {
    expect(cardDoubleClick(revealed)).toBe("report");
  });

  it("on revealed editable text edits it (AC 19)", () => {
    expect(cardDoubleClick({ ...revealed, onEditableText: true })).toBe("edit");
  });

  it("a double-click that began on the hidden card only reveals (AC 22)", () => {
    expect(cardDoubleClick({ ...revealed, revealedBefore: false })).toBeNull();
    expect(cardDoubleClick({ ...revealed, revealedBefore: false, onEditableText: true })).toBeNull();
  });

  it("during an edit it is the field's own (word selection)", () => {
    expect(cardDoubleClick({ ...revealed, editing: true })).toBeNull();
    expect(cardDoubleClick({ ...revealed, editing: true, onEditableText: true })).toBeNull();
  });
});
