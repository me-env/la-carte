// Opens a <dialog> with showModal() while `open` is true (focus trap, Esc, ::backdrop for free) and closes it after.
export function modal(dialog: HTMLDialogElement, open: boolean) {
  const sync = (open: boolean) => {
    if (open && !dialog.open) dialog.showModal();
    else if (!open && dialog.open) dialog.close();
  };
  sync(open);
  return { update: sync };
}

/** A click on the backdrop lands on the <dialog> itself: that closes it, as an outside click. */
export function closeOnBackdrop(event: MouseEvent, close: () => void) {
  if (event.target === event.currentTarget) close();
}
