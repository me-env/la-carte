<script lang="ts">
  import { onMount, tick } from "svelte";
  import { nextDueText } from "../lib/format";
  import { holdAt, letGo } from "../lib/inhale";
  import { commandFor, isShortcut, RatingKeys } from "../lib/keys";
  import { hasSelection, isContextPress } from "../lib/pointer";
  import type { Rating } from "../lib/types";
  import { noticeText, ratingTitle, type Side, type StudyStore } from "../state/study.svelte";
  import CardFace from "./CardFace.svelte";
  import Counter from "./Counter.svelte";
  import IconButton from "./IconButton.svelte";
  import Logo from "./Logo.svelte";
  import RatingRow from "./RatingRow.svelte";
  import ReportMenu from "./ReportMenu.svelte";
  import Shortcuts from "./Shortcuts.svelte";

  // Study (web-app.md §5): the bar (Deck, the counter or a notice, Add), the card, the rating row, in the phone's
  // composition, moved into a centred 640 px column from 720 px, 600–720 tall as the window allows (§15). Deck and Add
  // (and D, N) open the sheets' routes.
  // From 1024 px the sidebar has Cards and New card: App passes neither, and the bar keeps only its middle slot.
  // Back (and B) shows the cards rated this session, newest first; Esc returns to the live card (spec 038). Its id is
  // `study.previous`: `study.back` is the answer's. A right-click on the card or the centred message opens the Study
  // menu (spec 046).
  let {
    store,
    wide = false,
    onDeck,
    onAdd,
    onSettings,
  }: {
    store: StudyStore;
    wide?: boolean;
    onDeck?: () => void;
    onAdd?: () => void;
    onSettings: () => void;
  } = $props();

  const ratingKeys = new RatingKeys();
  let heldArrow = $state<Rating | null>(null);
  let shortcutsOpen = $state(false);
  /** A location card's map runs the full content width (spec 056 design notes revision 1): from md the column drops
   *  its 640 px measure and takes the window's height, the bar keeping the measure. */
  const shown = $derived(store.revisited ? store.revisited.card : store.card);
  const geoCard = $derived(!!shown?.geo);
  /** Spec 057 N4: on `md` and up the place card takes the location cards' stage height, keeping the column's width. */
  const placeCard = $derived(shown?.transit?.angle === "place");
  /** Loading shows nothing for 0.5 s, then the loading mark (009c #4). */
  let showLoadingMark = $state(false);

  onMount(() => store.load());

  // Pending: Inhale (spec 056): while a location card's pin waits for its confirming tap the app root draws in about
  // the pin (`lib/inhale.ts`); a moved pin re-targets it, and so does the end of a pan, pinch, wheel or key zoom (never
  // during one: the screen mustn't shift under the finger). Confirming releases it, anything else cancels it.
  // Haptics where the platform has them (Android): light on drop and move, firmer on confirm.
  const app = document.getElementById("app");
  let held = false;
  let retargetTimer = 0;

  /** The dropped pin on screen, at its centre. A document query is safe: Study draws one card's map at a time, so at
   *  most one pin is in the page, and it's read after `tick()` (or a settled gesture), once drawn where the map put it. */
  function holdOnPin() {
    const mark = document.querySelector('[data-testid="study.geo.pin"]');
    if (!app || !held || !mark) return;
    const box = mark.getBoundingClientRect();
    holdAt(app, { x: box.left + box.width / 2, y: box.top + box.height / 2 });
  }

  /** Re-targets once a gesture has settled. */
  function retargetAfter(ms: number) {
    if (!held) return;
    clearTimeout(retargetTimer);
    retargetTimer = window.setTimeout(holdOnPin, ms);
  }

  $effect(() => {
    if (store.isPlacePending) {
      void store.geoPin; // a moved pin re-targets
      held = true;
      navigator.vibrate?.(10);
      void tick().then(holdOnPin);
    } else if (held) {
      held = false;
      const confirmed = store.isRevealed;
      if (app) letGo(app, confirmed);
      if (confirmed) navigator.vibrate?.(18);
    }
  });

  $effect(() => () => {
    clearTimeout(retargetTimer);
    if (held && app) letGo(app, false);
  });

  $effect(() => {
    showLoadingMark = false;
    if (store.phase.kind !== "loading") return;
    const timer = setTimeout(() => (showLoadingMark = true), 500);
    return () => clearTimeout(timer);
  });

  // A new card, a reveal or going back or forward drops a held key, so its keyup can't rate another card
  // (a key pressed before the reveal never holds, so dropping on reveal loses nothing). The id is derived: a queue
  // reload replaces the cards array, and with the same card first it must not drop the key.
  const cardId = $derived(store.card?.id);
  $effect(() => {
    void [cardId, store.isRevealed, store.revisiting];
    ratingKeys.reset();
    heldArrow = null;
  });

  /** A sheet, popover or menu has the keys while it is open (the Cards and editor sheets too). */
  function isOverlayOpen(): boolean {
    return (
      shortcutsOpen ||
      store.isReportMenuShown ||
      store.isReportCommentShown ||
      store.isFeedbackShown ||
      !!document.querySelector("dialog[open], :popover-open")
    );
  }

  function onkeydown(event: KeyboardEvent) {
    if (!isShortcut(event) || isOverlayOpen()) return;
    // A rating key before the reveal is nothing: it neither rates nor holds (so its keyup can't rate after a reveal).
    if ((store.isRevealed || store.revisited) && ratingKeys.press(event.key, event.repeat)) {
      event.preventDefault();
      heldArrow = ratingKeys.heldArrow;
      return;
    }
    switch (commandFor(event.key)) {
      case "reveal":
        event.preventDefault();
        store.reveal();
        break;
      case "edit":
        event.preventDefault();
        store.startEdit(store.isRevealed ? "back" : "front");
        break;
      case "report":
        event.preventDefault();
        store.openReportMenu();
        break;
      case "deck":
        if (!onDeck) break;
        event.preventDefault();
        onDeck();
        break;
      case "add":
        if (!onAdd) break;
        event.preventDefault();
        onAdd();
        break;
      case "back":
        event.preventDefault();
        store.back();
        break;
      case "shortcuts":
        event.preventDefault();
        shortcutsOpen = true;
        break;
      case "escape":
        store.cancelEdit();
        store.toLive();
        break;
    }
  }

  function onkeyup(event: KeyboardEvent) {
    retargetAfter(300); // a `+` / `-` zoom animates for 250 ms
    const rating = ratingKeys.release(event.key);
    heldArrow = ratingKeys.heldArrow;
    if (rating) store.rate(rating);
  }

  /** What the context press found when its button went down; null when the menu comes from the keyboard. By
   *  `contextmenu`, Safari and Chrome on the Mac have selected the word under the pointer, and the press
   *  may have moved focus: the state at button-down decides. */
  let contextPress: { selected: boolean; editing: boolean } | null = null;

  function onpointerdown(event: PointerEvent) {
    contextPress = isContextPress(event) ? { selected: hasSelection(), editing: store.editing !== null } : null;
  }

  /** A context press never ends an edit (the field's blur saves it): its mousedown keeps the focus where it is. */
  function onmousedown(event: MouseEvent) {
    if (store.editing === null || !isContextPress(event)) return;
    if (!(event.target as Element).closest("input, textarea")) event.preventDefault();
  }

  /** The browser's own menu stays where it is useful: a selection (Copy), a link, a button, a field, an edit. On the
   *  revealed card's editable text the press edits it (spec 050 decision 7); elsewhere it opens the Study menu. */
  function oncontextmenu(event: MouseEvent) {
    const press = contextPress;
    contextPress = null;
    if (press?.selected ?? hasSelection()) return;
    const target = event.target as Element;
    if (target.closest("a, button, input, textarea")) return;
    if (press?.editing || store.editing !== null) return;
    event.preventDefault();
    window.getSelection()?.removeAllRanges(); // the word the press itself selected
    const editText = target.closest<HTMLElement>("[data-edit-side]");
    if (editText) store.startEdit(editText.dataset.editSide as Side);
    else store.openMenu();
  }

  function onvisibilitychange() {
    if (document.visibilityState === "visible") store.refresh();
    else store.hidden();
  }
</script>

<svelte:window
  {onkeydown}
  {onkeyup}
  {onpointerdown}
  {onmousedown}
  onpointerup={() => retargetAfter(0)}
  onpointercancel={() => retargetAfter(0)}
  onwheel={() => retargetAfter(150)}
/>
<svelte:document {onvisibilitychange} />

{#snippet message(title: string, detail?: string)}
  <h1 class="text-card-1 font-medium tracking-title" data-testid="study.message">{title}</h1>
  {#if detail}<p class="text-subheadline text-ink-secondary">{detail}</p>{/if}
{/snippet}

<!-- On a place or location card the screen is the card's paper. While a location card's pin waits (spec 056) the app
     root inhales (above); under Reduce Motion the paper takes the place tint instead (`place-pending`). -->
<div
  class={[
    "h-dvh md:grid md:place-items-center",
    !store.revisited &&
      (store.card?.transit?.angle === "place" || store.card?.geo) &&
      "bg-place-paper transition-colors",
    store.isPlacePending && "place-pending",
  ]}
>
  <div
    class={[
      "flex h-dvh flex-col safe-area md:max-h-dvh md:w-full",
      geoCard ? "md:h-dvh" : placeCard ? "md:h-dvh md:max-w-measure" : "md:h-study md:max-w-measure",
    ]}
  >
    <header id="study-bar" class="flex w-full max-w-measure items-center justify-between gap-2 self-center p-4 lg:py-6">
      {#if onDeck}
        <IconButton icon="list" label="Cards" testid="study.deck" onclick={onDeck} />
      {:else}
        <span class="size-11 shrink-0"></span>
      {/if}
      <!-- The slot is 44 px whatever it holds, so the card never moves when a notice replaces the counter. Back sits
           at its left, balanced by a spacer at its right so the text stays centred. -->
      <div class="flex min-h-11 min-w-0 items-center justify-center gap-2">
        {#if store.hasOlder}
          <IconButton
            icon="uturnBackward"
            label="Previous card"
            testid="study.previous"
            disabled={store.isRerating}
            onclick={() => store.back()}
          />
        {/if}
        {#if store.editing !== null}
          <!-- With a keyboard only: on touch the on-screen keyboard says it, as on iOS. -->
          <p class="hidden text-subheadline text-ink-secondary keys:sm:block">Enter to save · Esc to cancel</p>
        {:else if store.phase.kind === "studying" && store.editFailed}
          <p class="text-center text-subheadline text-ink-secondary" data-testid="study.editError" role="status">
            Couldn't save the edit
          </p>
        {:else if store.notice}
          <p
            class="text-center text-subheadline text-ink-secondary"
            data-testid={store.notice.kind === "stepDone" ? "study.milestoneNotice" : "study.reportNotice"}
            role="status"
          >
            {noticeText(store.notice)}
          </p>
        {:else if store.revisited}
          <p class="text-center text-subheadline text-ink-secondary" data-testid="study.rated">
            Rated {ratingTitle[store.revisited.rating]}
          </p>
        {:else if store.phase.kind === "studying" && store.cards.length > 0}
          <Counter count={store.counter.count} unit={store.counter.unit} ladder={store.ladder} />
        {/if}
        {#if store.hasOlder}<span class="size-11 shrink-0"></span>{/if}
      </div>
      {#if onAdd}
        <IconButton icon="plus" label="Add card" testid="study.add" onclick={onAdd} />
      {:else}
        <span class="size-11 shrink-0"></span>
      {/if}
    </header>

    <!-- The study area: the card or the centred message, whichever shows. `contents`: no box of its own. -->
    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <div class="contents" {oncontextmenu}>
      {#if store.revisited}
        {#key store.revisiting}
          <CardFace {store} past={store.revisited.card} />
        {/key}
      {:else if store.phase.kind === "studying" && store.card}
        <CardFace {store} />
      {:else}
        <main id="study-stage" class="grid min-h-0 flex-1 place-items-center overflow-y-auto px-6 md:pb-16 lg:pb-24">
          <div class="mb-12 grid justify-items-center gap-6 text-center">
            {#if store.phase.kind === "caughtUp"}
              <div data-testid="study.logo"><Logo variant="launch" class="size-16" /></div>
              <h1 class="text-card-1 font-medium tracking-title" data-testid="study.message">All caught up</h1>
              {#if store.phase.nextDue}
                <p class="text-subheadline text-ink-secondary" data-testid="study.nextDue">
                  {nextDueText(store.phase.nextDue, new Date())}
                </p>
              {/if}
            {:else if store.phase.kind === "empty"}
              {@render message("No cards yet", "Ask your agent to add some")}
            {:else if store.phase.kind === "offline"}
              {@render message("Can't reach your deck")}
              <IconButton icon="retry" label="Retry" testid="study.retry" onclick={() => store.retry()} />
            {:else if store.phase.kind === "loading" && showLoadingMark}
              <Logo variant="loading" class="size-16" />
            {/if}
          </div>
        </main>
      {/if}
    </div>

    {#if store.revisited}
      <RatingRow
        revealed
        {heldArrow}
        given={store.revisited.rating}
        onReveal={() => {}}
        onRate={(rating) => store.rate(rating)}
      />
    {:else if store.phase.kind === "studying" && store.card}
      <RatingRow
        revealed={store.isRevealed}
        {heldArrow}
        onReveal={() => store.reveal()}
        onRate={(rating) => store.rate(rating)}
      />
    {:else}
      <footer class="min-h-dock"></footer>
    {/if}
  </div>
</div>

<ReportMenu {store} {onSettings} />
<Shortcuts open={shortcutsOpen} {wide} onClose={() => (shortcutsOpen = false)} />
