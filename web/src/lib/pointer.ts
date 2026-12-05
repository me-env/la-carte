// Pointer facts the Study menu and the action sheets need (spec 046).

/** A press that opens the browser's context menu: the right button, or Control-click (macOS). */
export function isContextPress(event: { button: number; ctrlKey: boolean }): boolean {
  return event.button === 2 || (event.button === 0 && event.ctrlKey);
}

/** Whether the page has a text selection worth copying: Chromium leaves a range over a bare line break behind when
 *  an edit field closes. */
export function hasSelection(): boolean {
  return !!window.getSelection()?.toString().trim();
}

let pointerLast = false;
addEventListener("pointerdown", () => (pointerLast = true), true);
addEventListener("keydown", () => (pointerLast = false), true);

/** Whether the last input was a pointer press rather than a key: a sheet opened by the pointer rings nothing, as
 *  `:focus-visible` does for a click. */
export function lastInputWasPointer(): boolean {
  return pointerLast;
}
