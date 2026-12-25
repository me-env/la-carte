<script lang="ts">
  import {
    answerTier,
    answerWeight,
    centredBlockClass,
    centredClass,
    fitToWidestLine,
    leadingClass,
    leads,
    lineCount,
    promptTier,
    tierClass,
  } from "../lib/cardText";
  import { cardDoubleClick } from "../lib/textTap";
  import type { Card } from "../lib/types";
  import { getCardStyle } from "../state/cardStyle.svelte";
  import { text, type Side, type StudyStore } from "../state/study.svelte";
  import CardText from "./CardText.svelte";
  import LocationCard from "./LocationCard.svelte";
  import PersonCard from "./PersonCard.svelte";
  import TransitCard from "./TransitCard.svelte";

  // The card (spec 017; web-app.md §5): the question, and the answer in a slot reserved before reveal so the question
  // never moves. Tier from characters, axis from rendered lines. Click reveals; on the revealed card a double-click on
  // the text edits it and elsewhere opens the quick report (spec 050; a right-click on the text edits too, in Study).
  // A `past` card (spec 038) shows revealed, fades in, and takes no clicks: it can't be edited or reported.
  let { store, past }: { store: StudyStore; past?: Card } = $props();

  const cardStyle = getCardStyle();
  const card = $derived(past ?? store.card!);
  const revealed = $derived(past !== undefined || store.isRevealed);
  const editing = $derived(past ? null : store.editing);
  /** Revealed text a double-click or right-click edits (spec 050): `cursor-text` and `data-edit-side`. */
  const textEditable = $derived(!past && store.isRevealed && store.canEditInline);
  const question = $derived(text(card, "front"));
  const answer = $derived(text(card, "back"));
  const questionTier = $derived(tierClass[promptTier(question)]);
  const answerTierClass = $derived(tierClass[answerTier(answer)]);

  let questionEl = $state<HTMLElement>();
  let answerEl = $state<HTMLElement>();
  let questionLines = $state(1);
  let answerLines = $state(1);
  const questionLeads = $derived(leads(questionLines));
  const answerLeads = $derived(questionLeads || leads(answerLines));
  /** A leading answer under a centred question is a block centred on its widest line (spec 042); under a leading
   *  question it keeps the column's left edge (#16). */
  const answerCentredBlock = $derived(answerLeads && !questionLeads);

  function lines(el: HTMLElement | undefined): number {
    if (!el) return 1;
    return lineCount(el.getBoundingClientRect().height, parseFloat(getComputedStyle(el).lineHeight));
  }

  // Re-measured when the card, its text, its font (spec 041) or the window changes.
  $effect(() => {
    void [question, answer, questionEl, answerEl, cardStyle?.typeface, cardStyle?.firstLetter];
    const measure = () => {
      questionLines = lines(questionEl);
      answerLines = lines(answerEl);
    };
    measure();
    const observer = new ResizeObserver(measure);
    if (questionEl) observer.observe(questionEl.parentElement!);
    return () => observer.disconnect();
  });

  // After the classes above apply: the centred block's box is its widest line, re-fitted as the lines change.
  $effect(() => {
    void [answer, cardStyle?.typeface, cardStyle?.firstLetter];
    const el = answerEl;
    if (!el) return;
    const fit = () => fitToWidestLine(el, answerCentredBlock);
    fit();
    const observer = new ResizeObserver(fit);
    observer.observe(el.parentElement!);
    return () => observer.disconnect();
  });

  /** Whether the card was already revealed when this click sequence began: a double-click on a hidden answer is two
   *  clicks, the first of which reveals, so it must not also edit or report. */
  let revealedBefore = false;

  /** A place card reveals by confirming a dot or "Show answer" only (spec 051 decision 8): a click elsewhere is nothing.
   *  So does a location card (spec 056), on both angles. */
  const isPlace = $derived(card.transit?.angle === "place" || !!card.geo);
  /** The cards on the map cards' stage (spec 061): place, location, and a station map card with its map. */
  const isMapCard = $derived(isPlace || (card.transit?.angle === "map" && !!card.transit.map));

  function onclick(event: MouseEvent) {
    if (past) return;
    if (event.detail <= 1) revealedBefore = store.isRevealed;
    if (!isPlace) store.reveal();
  }

  function ondblclick(event: MouseEvent) {
    if (past) return;
    const editText = (event.target as Element).closest<HTMLElement>("[data-edit-side]");
    const onEditableText = editText !== null;
    const action = cardDoubleClick({ revealedBefore, editing: store.editing !== null, onEditableText });
    if (action === "edit" && editText) store.startEdit(editText.dataset.editSide as Side);
    else if (action === "report") store.openReportMenu();
  }

  function onFieldKey(event: KeyboardEvent) {
    if (event.key === "Enter" && !event.shiftKey) {
      event.preventDefault();
      store.saveEdit();
    } else if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      store.cancelEdit();
    }
  }

  function focus(node: HTMLTextAreaElement) {
    node.focus();
    node.setSelectionRange(node.value.length, node.value.length);
  }
</script>

{#snippet field(side: Side, classes: string)}
  <textarea
    class="{classes} field-sizing-content w-full resize-none bg-transparent outline-none"
    data-testid={side === "front" ? "study.frontField" : "study.backField"}
    aria-label={side === "front" ? "Front" : "Back"}
    rows="1"
    bind:value={store.editing!.draft}
    onkeydown={onFieldKey}
    onblur={() => store.saveEdit()}
    {@attach focus}></textarea>
{/snippet}

<!-- The card's keys are Study's (Space, Enter, E, R): the click and double-click are the pointer's shortcuts. -->
<!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_noninteractive_element_interactions -->
<main
  id="study-stage"
  class={[
    "stage-box grid min-h-0 flex-1 grid-cols-1 items-center-safe overflow-y-auto px-6",
    // §15: the gap from the card's ink to the rating row's labels is at least 2× the card's largest inner gap. A map
    // card (spec 061) keeps just that, the same on all four so their maps line up: 32 + the row's 16 = 2 × its 24 px
    // gap.
    isMapCard ? "md:pb-8" : "md:pb-16 lg:pb-24",
    past && "motion-safe:animate-fade-in",
  ]}
  data-testid={past ? "study.pastCard" : "study.card"}
  {onclick}
  {ondblclick}
>
  {#if card.type === "person"}
    {#key card.id}
      <PersonCard
        {card}
        {revealed}
        onPhotoFailed={(url, side) => {
          if (!past) store.photoFailed(card.id, url, side);
        }}
      />
    {/key}
  {:else if card.type === "location" && card.geo}
    <LocationCard
      {card}
      geo={card.geo}
      {revealed}
      map={store.areaMapFor(card)}
      failed={store.areaMapFailed}
      pin={past ? null : store.geoPin}
      onPin={(point) => store.pinAt(point)}
      onPinTap={() => store.confirmPin()}
      onRetry={() => store.retryAreaMap()}
    />
  {:else if card.transit}
    <!-- A station card (spec 039): no inline edit (AC 23: canEditInline is basic only); the report menu stays. -->
    <TransitCard
      {card}
      {revealed}
      place={{
        map: store.networkMapFor(card),
        failed: store.networkMapFailed,
        pick: past ? null : store.placePick,
        onSelect: (name) => store.selectPlace(name),
        onRetry: () => store.retryNetworkMap(),
        onReveal: () => store.reveal(),
      }}
    />
  {:else}
    {@const questionClasses = [
      "card-type font-medium tracking-title transition-colors",
      questionTier,
      questionLeads ? leadingClass : centredClass,
      revealed ? "text-ink-receded" : "text-ink",
    ].join(" ")}
    {@const answerWeightClass = answerWeight(answer, questionLeads)}
    {@const answerClasses = ["card-type", answerTierClass, answerWeightClass].join(" ")}
    <!-- Only the drawn answer is a centred block: its edit field keeps the column's width and alignment. -->
    {@const answerTextClasses = `${answerClasses} ${answerCentredBlock ? centredBlockClass : answerLeads ? leadingClass : centredClass}`}
    <div class="mx-auto flex w-full max-w-card flex-col gap-6">
      {#if editing?.side === "front"}
        {@render field("front", questionClasses)}
      {:else}
        <p
          bind:this={questionEl}
          class={[questionClasses, textEditable && "cursor-text"]}
          data-testid="study.front"
          data-edit-side={textEditable ? "front" : undefined}
        >
          <CardText text={question} weight="font-medium" />
        </p>
      {/if}
      {#if editing?.side === "back"}
        {@render field("back", `${answerClasses} ${answerLeads ? leadingClass : centredClass} text-ink`)}
      {:else if revealed}
        <p
          bind:this={answerEl}
          class={[answerTextClasses, "animate-fade-in text-ink", textEditable && "cursor-text"]}
          data-testid="study.back"
          data-edit-side={textEditable ? "back" : undefined}
        >
          <CardText text={answer} weight={answerWeightClass} />
        </p>
      {:else}
        <p bind:this={answerEl} class="{answerTextClasses} invisible" aria-hidden="true">
          <CardText text={answer} weight={answerWeightClass} />
        </p>
      {/if}
    </div>
  {/if}
</main>
