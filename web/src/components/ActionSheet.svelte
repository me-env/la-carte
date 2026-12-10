<script lang="ts" module>
  /** One item of an action sheet; a destructive one adds `text-destructive`. */
  export const actionItem =
    "flex min-h-11 w-full cursor-pointer items-center justify-center px-4 py-2.75 text-body hover:bg-ink/4 focus-ring focus-ring-inset";
</script>

<script lang="ts">
  import type { Snippet } from "svelte";
  import { lastInputWasPointer } from "../lib/pointer";
  import { closeOnBackdrop, modal } from "./modal";

  // A confirmation dialog's action sheet (web-app.md §5 "Report", §6 `ReportMenu`): from the bottom on a phone,
  // centred and 300 px wide from 720 px (from lg on the content pane, beside the sidebar), never anchored; the
  // items' group, then Cancel in its own. From 720 px the groups get the alert's shadow: on a dimmed dark list the
  // scrim alone doesn't lift them (§12).
  let {
    open,
    label,
    role,
    cancelTestid,
    onClose,
    children,
    more,
    onBack,
  }: {
    open: boolean;
    label: string;
    /** The items' group's role: "menu" when they are `menuitemradio`s (the Cards filter, spec 045). */
    role?: "menu";
    cancelTestid: string;
    onClose: () => void;
    children: Snippet;
    /** A second group of items, between the first and Cancel (the Study menu's app section, spec 046). */
    more?: Snippet;
    /** Set while the sheet shows a second step (the Study menu's report reasons): Esc goes back to the first step
     *  instead of closing, as Esc leaves a submenu on the Mac. Cancelling the keydown stops the dialog's close. */
    onBack?: (sheet: HTMLDialogElement) => void;
  } = $props();

  function onkeydown(event: KeyboardEvent & { currentTarget: HTMLDialogElement }) {
    if (event.key !== "Escape" || !onBack) return;
    event.preventDefault();
    onBack(event.currentTarget);
  }

  /** showModal() focuses the first item, and some browsers ring it even after a click (spec 046 bug 3): opened by
   *  the pointer, the sheet itself takes the focus, so nothing is ringed and Tab goes to the first item. Opened by a
   *  key (R), the first item keeps its ring. Runs after `modal`'s showModal(), so the two `{@attach}` lines
   *  below must stay in this order. */
  function focusSheet(dialog: HTMLDialogElement) {
    if (open && lastInputWasPointer()) dialog.focus();
  }

  const group = "overflow-hidden rounded-alert bg-surface-raised separators-inset md:shadow-alert";
</script>

<dialog
  class="mx-auto mb-0 w-full max-w-measure animate-sheet-in overflow-visible p-2 pb-6 outline-none backdrop:bg-scrim motion-reduce:animate-fade-in md:mb-auto md:max-w-alert md:p-0 lg:pane-center"
  aria-label={label}
  tabindex="-1"
  {@attach modal(open)}
  {@attach focusSheet}
  onclose={onClose}
  {onkeydown}
  onclick={(event) => closeOnBackdrop(event, onClose)}
>
  <div class={group} {role}>
    {@render children()}
  </div>
  {#if more}
    <div class="{group} mt-2">
      {@render more()}
    </div>
  {/if}
  <div class="{group} mt-2">
    <button type="button" class="{actionItem} font-semibold" data-testid={cancelTestid} onclick={onClose}>
      Cancel
    </button>
  </div>
</dialog>
