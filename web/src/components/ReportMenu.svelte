<script lang="ts">
  import type { StudyStore } from "../state/study.svelte";
  import ActionSheet, { actionItem } from "./ActionSheet.svelte";
  import { modal } from "./modal";

  // The Study menu (specs 015, 016, 046): an action sheet. On a card that can be reported, Ask and the report reasons
  // ("Other…" asks "What's wrong?" in an alert), then the app section; elsewhere the app section alone. "Send
  // Feedback" asks for the message in an alert too.
  let { store, onSettings }: { store: StudyStore; onSettings?: () => void } = $props();

  const reasons = [
    { id: "wrong", title: "This is wrong" },
    { id: "drop", title: "I don't want this card" },
    { id: "doubt", title: "I doubt this is correct" },
    { id: "rephrase", title: "I want it phrased differently" },
    { id: "other", title: "Other…" },
  ] as const;

  const alert =
    "w-full max-w-alert overflow-hidden rounded-alert bg-surface-raised text-center shadow-alert backdrop:bg-scrim";
  const field =
    "mt-3 min-h-11 w-full rounded-row bg-surface px-4 text-left text-body ring-1 ring-ink/16 outline-none focus-visible:ring-ink";
  const cancelButton = "min-h-11 cursor-pointer focus-ring focus-ring-inset";
  const sendButton =
    "min-h-11 cursor-pointer border-l border-hairline font-semibold focus-ring focus-ring-inset disabled:cursor-default disabled:text-ink-receded";
</script>

{#snippet appItems()}
  <button
    type="button"
    class={actionItem}
    data-testid="study.menu.settings"
    onclick={() => {
      store.closeReportMenu();
      onSettings?.();
    }}
  >
    Settings
  </button>
  <!-- The server's /connect page, same tab, as Settings' row. -->
  <button
    type="button"
    class={actionItem}
    data-testid="study.menu.connect"
    onclick={() => {
      store.closeReportMenu();
      location.assign("/connect");
    }}
  >
    Connect an AI App
  </button>
  <button type="button" class={actionItem} data-testid="study.menu.feedback" onclick={() => store.openFeedback()}>
    Send Feedback
  </button>
{/snippet}

<ActionSheet
  open={store.isReportMenuShown}
  label="Report"
  cancelTestid="study.report.cancel"
  onClose={() => (store.isReportMenuShown = false)}
  more={store.canReport ? appItems : undefined}
>
  {#if store.canReport}
    <button type="button" class={actionItem} data-testid="study.report.ask" onclick={() => store.ask()}>
      Ask about this card
    </button>
    {#each reasons as reason (reason.id)}
      <button
        type="button"
        class={actionItem}
        data-testid="study.report.{reason.id}"
        onclick={() => store.report(reason.id)}
      >
        {reason.title}
      </button>
    {/each}
  {:else}
    {@render appItems()}
  {/if}
</ActionSheet>

<dialog
  class={alert}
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
        class={field}
        data-testid="study.report.comment"
        aria-label="What's wrong?"
        maxlength="500"
        bind:value={store.reportComment}
      />
    </div>
    <div class="grid grid-cols-2 border-t border-hairline">
      <button type="button" class={cancelButton} onclick={() => (store.isReportCommentShown = false)}>Cancel</button>
      <button type="submit" class={sendButton} data-testid="study.report.send" disabled={!store.reportComment.trim()}>
        Report
      </button>
    </div>
  </form>
</dialog>

<dialog
  class={alert}
  aria-labelledby="feedback-title"
  aria-describedby="feedback-detail"
  {@attach modal(store.isFeedbackShown)}
  onclose={() => (store.isFeedbackShown = false)}
>
  <form
    onsubmit={(event) => {
      event.preventDefault();
      store.submitFeedback();
    }}
  >
    <div class="px-4 pt-5 pb-4">
      <h2 id="feedback-title" class="text-body leading-snug font-semibold">Send Feedback</h2>
      <p id="feedback-detail" class="mt-1 text-footnote">What's wrong or missing? It goes to the developer.</p>
      <input
        class={field}
        data-testid="study.feedback.message"
        aria-label="Feedback"
        maxlength="2000"
        bind:value={store.feedbackMessage}
      />
    </div>
    <div class="grid grid-cols-2 border-t border-hairline">
      <button type="button" class={cancelButton} onclick={() => (store.isFeedbackShown = false)}>Cancel</button>
      <button
        type="submit"
        class={sendButton}
        data-testid="study.feedback.send"
        disabled={!store.feedbackMessage.trim()}
      >
        Send
      </button>
    </div>
  </form>
</dialog>
