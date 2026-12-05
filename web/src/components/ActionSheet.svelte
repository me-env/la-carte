<script lang="ts" module>
  /** One item of an action sheet; a destructive one adds `text-destructive`. */
  export const actionItem =
    "flex min-h-11 w-full cursor-pointer items-center justify-center px-4 py-2.75 text-body hover:bg-ink/4 focus-ring focus-ring-inset";
</script>

<script lang="ts">
  import type { Snippet } from "svelte";
  import { closeOnBackdrop, modal } from "./modal";

  // A confirmation dialog's action sheet (web-app.md §5 "Report", §6 `ReportMenu`): from the bottom on a phone,
  // centred and 300 px wide from 720 px, never anchored; the items' group, then Cancel in its own. From 720 px the
  // groups get the alert's shadow: on a dimmed dark list the scrim alone doesn't lift them (§12).
  let {
    open,
    label,
    role,
    cancelTestid,
    onClose,
    children,
    more,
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
  } = $props();

  const group = "overflow-hidden rounded-alert bg-surface-raised separators-inset md:shadow-alert";
</script>

<dialog
  class="mx-auto mb-0 w-full max-w-measure animate-sheet-in overflow-visible p-2 pb-6 backdrop:bg-scrim motion-reduce:animate-fade-in md:mb-auto md:max-w-alert md:p-0"
  aria-label={label}
  {@attach modal(open)}
  onclose={onClose}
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
