<script lang="ts">
  import type { Snippet } from "svelte";
  import { closeOnBackdrop, modal } from "./modal";

  // A route's sheet (web-app.md §6 `Sheet`): a modal <dialog>, the whole window on a phone, floating from 720 px (640
  // wide, at most 760 tall, 40 px from the window's edges) over a dimmed Study. Its open state comes from the route,
  // so Esc and an outside click only ask to close (`onClose`), which may say no (a dirty editor asks first).
  // `inline` (from 1024 px, §14.4): a pane in the content area instead, with no scrim, focus trap or animation.
  let {
    open = true,
    inline = false,
    labelledby,
    testid,
    onClose,
    children,
  }: {
    open?: boolean;
    inline?: boolean;
    labelledby: string;
    testid?: string;
    /** Not called when `inline`. */
    onClose?: () => void;
    children: Snippet;
  } = $props();

  /** A sheet opens on its title, not on its first control (§12 item 9): nothing ringed, a screen reader reads the
   *  title, Tab goes to Close. Runs after `modal`'s showModal(); a new note then moves on to its first field. */
  function focusTitle(dialog: HTMLDialogElement) {
    if (open) dialog.querySelector<HTMLElement>(`#${labelledby}`)?.focus();
  }
</script>

{#if inline}
  <section class="flex h-full min-h-0 flex-col" aria-labelledby={labelledby} data-testid={testid}>
    {@render children()}
  </section>
{:else}
  <dialog
    class="size-full animate-sheet-in bg-background backdrop:bg-scrim motion-reduce:animate-fade-in md:h-sheet md:max-h-sheet-max md:max-w-measure md:rounded-sheet md:shadow-sheet"
    aria-labelledby={labelledby}
    data-testid={testid}
    {@attach modal(open)}
    {@attach focusTitle}
    oncancel={(event) => {
      event.preventDefault();
      onClose?.();
    }}
    onclose={(event) => {
      // The browser may close it anyway (a second Esc without a user gesture): the route decides, so open it again.
      if (open) {
        (event.currentTarget as HTMLDialogElement).showModal();
        onClose?.();
      }
    }}
    onclick={(event) => closeOnBackdrop(event, () => onClose?.())}
  >
    <div class="flex size-full flex-col overflow-hidden safe-area">
      {@render children()}
    </div>
  </dialog>
{/if}
