<script lang="ts">
  import { isShortcut } from "../lib/keys";
  import type { Note } from "../lib/types";
  import type { DeckStore } from "../state/deck.svelte";
  import ActionSheet, { actionItem } from "./ActionSheet.svelte";
  import Icon from "./Icon.svelte";
  import IconButton from "./IconButton.svelte";
  import NoteRow from "./NoteRow.svelte";
  import Sheet from "./Sheet.svelte";

  // Cards (web-app.md §5, specs 002, 009a, 014c, 028): the sheet at /app/cards. Close, Settings, Add, the title, the search
  // field (always visible; `/` focuses it), one row per note, newest first, and the "9 notes · 14 cards" footnote.
  let {
    store,
    open,
    onClose,
    onOpenNote,
    onAdd,
    onSettings,
  }: {
    store: DeckStore;
    /** False while the editor is on top: the sheet stays mounted (and scrolled) under it. */
    open: boolean;
    onClose: () => void;
    onOpenNote: (id: string) => void;
    onAdd: () => void;
    onSettings: () => void;
  } = $props();

  let search = $state<HTMLInputElement>();
  /** The note whose menu (Edit, Delete) is open. */
  let menu = $state<Note | null>(null);

  /** A menu item: the menu closes first (it reads `menu`, so the note is passed in). */
  function fromMenu(note: Note, action: (id: string) => void) {
    menu = null;
    action(note.id);
  }

  function onkeydown(event: KeyboardEvent) {
    if (!open || menu || !isShortcut(event)) return;
    if (event.key === "/") {
      event.preventDefault();
      search?.focus();
    } else if (event.key === "n" || event.key === "N") {
      event.preventDefault();
      onAdd();
    }
  }

  function clearSearch() {
    store.clearSearch();
    search?.focus();
  }

  /** Esc empties a non-empty search (as the browsers' own clear does); an empty one lets Esc close the sheet. */
  function onSearchKeydown(event: KeyboardEvent) {
    if (event.key !== "Escape" || !store.query) return;
    event.preventDefault();
    clearSearch();
  }
</script>

<svelte:window {onkeydown} />

<Sheet {open} labelledby="deck-title" {onClose}>
  <header class="flex items-center justify-between gap-2 p-4">
    <IconButton icon="xmark" label="Close" testid="deck.close" onclick={onClose} />
    <div class="flex">
      <IconButton icon="gear" label="Settings" testid="deck.settings" onclick={onSettings} />
      <IconButton icon="plus" label="Add card" testid="deck.add" onclick={onAdd} />
    </div>
  </header>
  <div class="min-h-0 flex-1 overflow-y-auto px-4 pb-10">
    <div class="mx-auto max-w-measure">
      <h1 id="deck-title" class="text-title font-bold tracking-title outline-none" tabindex="-1">Cards</h1>
      <label
        class="my-4 flex min-h-11 items-center gap-2 rounded-row bg-surface px-4 text-ink-secondary ring-1 ring-hairline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-ink"
      >
        <Icon name="search" size="size-4.25" stroke={1.8} />
        <input
          bind:this={search}
          class="min-w-0 flex-1 bg-transparent text-ink outline-none placeholder:text-ink-secondary"
          type="search"
          placeholder="Search"
          aria-label="Search"
          autocomplete="off"
          data-testid="deck.search"
          value={store.query}
          oninput={(event) => store.search(event.currentTarget.value)}
          onkeydown={onSearchKeydown}
        />
        {#if store.query}
          <button
            type="button"
            class="-mr-3.5 grid size-11 shrink-0 cursor-pointer place-items-center rounded-full text-ink-secondary focus-ring hover:text-ink"
            aria-label="Clear search"
            data-testid="deck.search.clear"
            onclick={clearSearch}
          >
            <Icon name="xmarkCircleFill" size="size-4.25" stroke={2.25} /><!-- 1.6 at 17 px -->
          </button>
        {:else}
          <kbd
            class="hidden rounded-key px-1.25 font-sans text-footnote ring-1 ring-hairline ring-inset keys:sm:inline"
            aria-hidden="true"
          >
            /
          </kbd>
        {/if}
      </label>

      {#if store.deleteFailed}
        <p class="mb-4 text-center text-footnote text-ink-secondary" role="alert" data-testid="deck.error">
          Couldn't delete the card. Try again.
        </p>
      {/if}

      {#if store.message}
        <div class="mt-16 grid justify-items-center gap-2 text-center">
          <h2 class="text-title3 font-semibold" data-testid="deck.message">{store.message.title}</h2>
          {#if store.message.detail}
            <p class="text-subheadline text-ink-secondary">{store.message.detail}</p>
          {/if}
          {#if store.phase === "offline"}
            <IconButton icon="retry" label="Retry" testid="deck.retry" onclick={() => store.retry()} />
          {/if}
        </div>
      {:else if store.phase === "loaded"}
        <ul class="grid grid-cols-1 gap-2">
          {#each store.notes as note (note.id)}
            <li>
              <NoteRow
                {note}
                onOpen={() => onOpenNote(note.id)}
                onMenu={() => (menu = note)}
                onDelete={() => store.delete(note.id)}
              />
            </li>
          {/each}
        </ul>
        <p class="mt-6 text-center text-footnote text-ink-secondary" data-testid="deck.count">{store.countText}</p>
      {/if}
    </div>
  </div>
</Sheet>

<ActionSheet open={menu !== null} label="Card" cancelTestid="deck.menu.cancel" onClose={() => (menu = null)}>
  {#if menu}
    {@const note = menu}
    <button
      type="button"
      class={actionItem}
      data-testid="deck.row.{note.id}.edit"
      onclick={() => fromMenu(note, onOpenNote)}
    >
      Edit
    </button>
    <button
      type="button"
      class="{actionItem} text-destructive"
      data-testid="deck.row.{note.id}.delete"
      onclick={() => fromMenu(note, (id) => store.delete(id))}
    >
      Delete
    </button>
  {/if}
</ActionSheet>
