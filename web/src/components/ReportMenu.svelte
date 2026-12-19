<script lang="ts">
  import { tick } from "svelte";
  import { lastInputWasPointer } from "../lib/pointer";
  import type { StudyStore } from "../state/study.svelte";
  import ActionSheet, { actionItem } from "./ActionSheet.svelte";
  import { modal } from "./modal";

  // The Study menu (specs 015, 016, 046): an action sheet. On a card that can be reported, Ask and "Report a
  // problem…", then the app section; elsewhere the app section alone. "Report a problem…" swaps the sheet's rows for
  // the five reasons and Back (the web's stand-in for iOS's native menu); "Other…" asks "What's wrong?" in an alert.
  // "Send Feedback" asks for the message in an alert too. The quick report (double-click, R; spec 050) is Ask and the
  // five reasons alone.
  let { store, onSettings }: { store: StudyStore; onSettings: () => void } = $props();

  const reasons = [
    { id: "wrong", title: "This is wrong" },
    { id: "drop", title: "I don't want this card" },
    { id: "doubt", title: "I doubt this is correct" },
    { id: "rephrase", title: "I want it phrased differently" },
    { id: "other", title: "Other…" },
  ] as const;

  /** What the sheet shows: the quick report, the card's rows then the app's, the reasons then Back, or the app's rows
   *  alone. */
  const step = $derived(
    !store.canReport ? "app" : store.isQuickReport ? "quick" : store.isReportReasonsShown ? "reasons" : "card",
  );
  /** On a station map or place card: the map data's full notice, a row of its own (spec 049 AC 26, spec 051). On a
   *  location card on the Paris map too: the same OpenStreetMap base (spec 056; Natural Earth needs no notice). */
  const mapAttribution = $derived(
    store.card?.transit?.map?.attribution ??
      store.networkMapFor(store.card)?.attribution ??
      (store.card?.geo?.map === "paris" ? store.areaMapFor(store.card)?.attribution : undefined),
  );

  /** Shows the reasons step or the first one. A key user lands on the first reason, or back on "Report a problem…";
   *  by the pointer the sheet itself takes the focus, as when it opened (ActionSheet's `focusSheet`): no ring. */
  async function showReasons(shown: boolean, sheet: HTMLDialogElement | null) {
    store.isReportReasonsShown = shown;
    await tick();
    const row = sheet?.querySelector<HTMLElement>(`[data-testid="study.report.${shown ? reasons[0].id : "reasons"}"]`);
    (lastInputWasPointer() ? sheet : row)?.focus();
  }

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
      onSettings();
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

<!-- A station map's data notice (spec 049 decision 17), on either face: it opens the ODbL page in a new tab. -->
{#snippet mapItem()}
  {#if mapAttribution}
    <a
      class="{actionItem} text-center"
      href="https://www.openstreetmap.org/copyright"
      target="_blank"
      rel="noopener"
      data-testid="study.menu.mapCredit"
      onclick={() => store.closeReportMenu()}
    >
      {mapAttribution}
    </a>
  {/if}
{/snippet}

{#snippet reasonItems()}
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
{/snippet}

{#snippet askItem()}
  <button type="button" class={actionItem} data-testid="study.report.ask" onclick={() => store.ask()}>
    Ask about this card
  </button>
{/snippet}

{#snippet backItem()}
  <button
    type="button"
    class={actionItem}
    data-testid="study.report.back"
    onclick={(event) => showReasons(false, event.currentTarget.closest("dialog"))}
  >
    Back
  </button>
{/snippet}

<ActionSheet
  open={store.isReportMenuShown}
  label="Menu"
  cancelTestid="study.report.cancel"
  onClose={() => (store.isReportMenuShown = false)}
  more={step === "card" ? appItems : step === "reasons" ? backItem : undefined}
  onBack={step === "reasons" ? (sheet) => showReasons(false, sheet) : undefined}
>
  {#if step === "quick"}
    {@render askItem()}
    {@render reasonItems()}
  {:else if step === "card"}
    {@render askItem()}
    <button
      type="button"
      class={actionItem}
      data-testid="study.report.reasons"
      onclick={(event) => showReasons(true, event.currentTarget.closest("dialog"))}
    >
      Report a problem…
    </button>
    {@render mapItem()}
  {:else if step === "reasons"}
    {@render reasonItems()}
  {:else}
    {@render mapItem()}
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
