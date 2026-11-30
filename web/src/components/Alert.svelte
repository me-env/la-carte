<script lang="ts">
  import { modal } from "./modal";

  // The system alert's shape (web-app.md §5 "Alerts", §6 `Alert`): a 300 px <dialog>, a title, an optional message,
  // Cancel and a destructive action. Focus starts on Cancel; Esc cancels.
  let {
    open,
    title,
    message,
    cancel,
    confirm,
    testid,
    onCancel,
    onConfirm,
  }: {
    open: boolean;
    title: string;
    message?: string;
    cancel: string;
    confirm: string;
    /** The two buttons' data-testid. */
    testid: { cancel: string; confirm: string };
    onCancel: () => void;
    onConfirm: () => void;
  } = $props();

  const id = $props.id();
  let cancelButton = $state<HTMLButtonElement>();

  // After showModal (a template effect, so it runs first): Cancel, the safe default (HIG), has the focus.
  $effect(() => {
    if (open) cancelButton?.focus();
  });
</script>

<dialog
  class="w-full max-w-alert overflow-hidden rounded-alert bg-surface-raised text-center shadow-alert backdrop:bg-scrim"
  role="alertdialog"
  aria-labelledby="{id}-title"
  {@attach modal(open)}
  oncancel={(event) => {
    event.preventDefault();
    onCancel();
  }}
>
  <div class="px-4 pt-5 pb-4">
    <h2 id="{id}-title" class="text-body leading-snug font-semibold">{title}</h2>
    {#if message}<p class="mt-1 text-footnote">{message}</p>{/if}
  </div>
  <div class="grid grid-cols-2 border-t border-hairline">
    <button
      type="button"
      class="min-h-11 cursor-pointer focus-ring focus-ring-inset"
      data-testid={testid.cancel}
      bind:this={cancelButton}
      onclick={onCancel}
    >
      {cancel}
    </button>
    <button
      type="button"
      class="min-h-11 cursor-pointer border-l border-hairline font-semibold text-destructive focus-ring focus-ring-inset"
      data-testid={testid.confirm}
      onclick={onConfirm}
    >
      {confirm}
    </button>
  </div>
</dialog>
