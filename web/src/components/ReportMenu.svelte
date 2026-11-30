<script lang="ts">
  import type { StudyStore } from "../state/study.svelte";
  import { closeOnBackdrop, modal } from "./modal";

  // The report menu (specs 015, 016): an action sheet from the bottom on a phone, a small centred menu over the card
  // from 720 px; "Other…" asks "What's wrong?" in an alert.
  let { store }: { store: StudyStore } = $props();

  const reasons = [
    { id: "wrong", title: "This is wrong" },
    { id: "drop", title: "I don't want this card" },
    { id: "doubt", title: "I doubt this is correct" },
    { id: "rephrase", title: "I want it phrased differently" },
    { id: "other", title: "Other…" },
  ] as const;

  const item =
    "flex min-h-11 w-full cursor-pointer items-center justify-center px-4 py-2.75 text-body hover:bg-ink/4 focus-ring focus-ring-inset";
  const group = "overflow-hidden rounded-alert bg-surface separators-inset";
</script>

<dialog
  class="mx-auto mb-0 w-full max-w-measure animate-sheet-in p-2 pb-6 backdrop:bg-scrim motion-reduce:animate-fade-in md:mb-auto md:max-w-alert md:p-0"
  aria-label="Report"
  {@attach modal(store.isReportMenuShown)}
  onclose={() => (store.isReportMenuShown = false)}
  onclick={(event) => closeOnBackdrop(event, () => (store.isReportMenuShown = false))}
>
  <div class="{group} shadow-alert">
    <button type="button" class={item} data-testid="study.report.ask" onclick={() => store.ask()}>
      Ask about this card
    </button>
    {#each reasons as reason (reason.id)}
      <button type="button" class={item} data-testid="study.report.{reason.id}" onclick={() => store.report(reason.id)}>
        {reason.title}
      </button>
    {/each}
  </div>
  <div class="{group} mt-2 shadow-alert">
    <button
      type="button"
      class="{item} font-semibold"
      data-testid="study.report.cancel"
      onclick={() => (store.isReportMenuShown = false)}
    >
      Cancel
    </button>
  </div>
</dialog>

<dialog
  class="w-full max-w-alert overflow-hidden rounded-alert bg-surface text-center shadow-alert backdrop:bg-scrim"
  aria-labelledby="report-comment-title"
  {@attach modal(store.isReportCommentShown)}
  onclose={() => (store.isReportCommentShown = false)}
>
  <form
    onsubmit={(event) => {
      event.preventDefault();
      store.submitComment();
    }}
  >
    <div class="px-4 pt-5 pb-4">
      <h2 id="report-comment-title" class="text-body leading-snug font-semibold">What's wrong?</h2>
      <input
        class="mt-3 min-h-11 w-full rounded-row bg-background px-4 text-left text-body ring-1 ring-hairline outline-none placeholder:text-ink-secondary focus-visible:ring-ink"
        data-testid="study.report.comment"
        aria-label="What's wrong?"
        maxlength="500"
        bind:value={store.reportComment}
      />
    </div>
    <div class="grid grid-cols-2 border-t border-hairline">
      <button
        type="button"
        class="min-h-11 cursor-pointer focus-ring focus-ring-inset"
        onclick={() => (store.isReportCommentShown = false)}
      >
        Cancel
      </button>
      <button
        type="submit"
        class="min-h-11 cursor-pointer border-l border-hairline font-semibold focus-ring focus-ring-inset disabled:cursor-default disabled:text-ink-receded"
        data-testid="study.report.send"
        disabled={!store.reportComment.trim()}
      >
        Report
      </button>
    </div>
  </form>
</dialog>
