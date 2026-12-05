// A click on the revealed card's text edits it (spec 044 decisions 5, 6).

/** How far (CSS px) the pointer may move between pointerdown and click for the click to still be a tap: further is
 *  a text selection or a touch drift, which keeps the text as it is. */
export const TAP_SLOP = 6;

export interface TextClick {
  /** The text is the revealed, live (not past) card's, and the card can be edited inline. */
  editable: boolean;
  /** Distance (CSS px) from the card's pointerdown to the click. */
  moved: number;
  /** `MouseEvent.detail`: 1 for a click, 2 for the second click of a double-click. */
  clickCount: number;
  /** Whether the card was already revealed when this click sequence began. */
  revealedBefore: boolean;
}

/** Whether a click on the card's text starts an edit. The second click of a double-click that began on the hidden
 *  card only finishes the reveal. */
export function clickEditsText({ editable, moved, clickCount, revealedBefore }: TextClick): boolean {
  return editable && moved <= TAP_SLOP && (clickCount < 2 || revealedBefore);
}
