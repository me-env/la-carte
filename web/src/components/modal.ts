import type { Attachment } from "svelte/attachments";

/** `{@attach modal(open)}`: opens the <dialog> with showModal() while `open` is true (focus trap, Esc, ::backdrop for
 *  free) and closes it after. Svelte re-runs it whenever `open` changes. */
export function modal(open: boolean): Attachment<HTMLDialogElement> {
  return (dialog) => {
    if (open && !dialog.open) dialog.showModal();
    else if (!open && dialog.open) dialog.close();
  };
}

/** A click on the backdrop lands on the <dialog> itself: that closes it, as an outside click. */
export function closeOnBackdrop(event: MouseEvent, close: () => void) {
  if (event.target === event.currentTarget) close();
}
