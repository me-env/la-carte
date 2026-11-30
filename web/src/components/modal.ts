import type { Attachment } from "svelte/attachments";

/** The element that had focus when each dialog opened, to give it back on close. */
const openers = new WeakMap<HTMLDialogElement, Element | null>();

/** `{@attach modal(open)}`: opens the <dialog> with showModal() while `open` is true (focus trap, Esc, ::backdrop for
 *  free) and closes it after, giving focus back. Svelte re-runs it whenever `open` changes. */
export function modal(open: boolean): Attachment<HTMLDialogElement> {
  return (dialog) => {
    if (open && !dialog.open) {
      openers.set(dialog, document.activeElement);
      dialog.showModal();
    } else if (!open) {
      if (dialog.open) dialog.close();
      returnFocus(dialog);
    }
  };
}

/** Focus goes back to what opened the dialog, or to the page when that is gone. Browsers mostly do it themselves;
 *  Linux WebKit keeps focus on the closed dialog's hidden Close button for a moment, so Space and Enter did nothing. */
function returnFocus(dialog: HTMLDialogElement) {
  const opener = openers.get(dialog);
  openers.delete(dialog);
  const focused = document.activeElement;
  if (!(focused instanceof HTMLElement) || !dialog.contains(focused)) return;
  if (opener instanceof HTMLElement && opener !== document.body && opener.isConnected) opener.focus();
  if (dialog.contains(document.activeElement)) focused.blur();
}

/** A click on the backdrop lands on the <dialog> itself: that closes it, as an outside click. */
export function closeOnBackdrop(event: MouseEvent, close: () => void) {
  if (event.target === event.currentTarget) close();
}
