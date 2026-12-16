<script lang="ts">
  import { tick, type Snippet } from "svelte";
  import { isShortcut } from "../lib/keys";
  import type { Note, NoteType } from "../lib/types";
  import { filterNames, type DeckStore } from "../state/deck.svelte";
  import ActionSheet, { actionItem } from "./ActionSheet.svelte";
  import Icon from "./Icon.svelte";
  import IconButton from "./IconButton.svelte";
  import NoteRow from "./NoteRow.svelte";
  import Sheet from "./Sheet.svelte";

  // Cards (web-app.md §5, specs 002, 009a, 014c, 028): the sheet at /app/cards. Close, Settings, Add, the title, the search
  // field (always visible; `/` focuses it) and the type filter beside it (spec 045), one row per note, newest first, and the "9 notes · 14 cards" footnote.
  // `wide` (from 1024 px, §14.7): the list pane (toolbar, search, rows) and the detail pane beside it; the selected
  // row is the route's note; ↑ ↓ move the selection, Enter edits, Esc clears it; right-click opens a menu at the pointer.
  let {
    store,
    open,
    wide = false,
    selected = null,
    detail,
    onClose,
    onOpenNote,
    onAdd,
    onSettings,
    onMove,
    onEdit,
    onClearSelection,
  }: {
    store: DeckStore;
    /** False while the editor is on top: the sheet stays mounted (and scrolled) under it. */
    open: boolean;
    wide?: boolean;
    /** The note open in the detail pane (wide). */
    selected?: string | null;
    /** The detail pane's content (wide): the editor; without it, "No card selected". */
    detail?: Snippet;
    /** Below 1024 px only, as `onSettings`. */
    onClose?: () => void;
    onOpenNote: (id: string) => void;
    onAdd: () => void;
    onSettings?: () => void;
    /** ↑ or ↓ selected this note (wide): the route changes without a new history entry. */
    onMove?: (id: string) => void;
    /** Enter on a row (wide): open it and focus its first field. */
    onEdit?: (id: string) => void;
    /** Esc on a row (wide). */
    onClearSelection?: () => void;
  } = $props();

  let search = $state<HTMLInputElement>();
  let list = $state<HTMLUListElement>();
  let menuPopover = $state<HTMLElement>();
  /** The note whose menu (Edit, Delete) is open. */
  let menu = $state<Note | null>(null);
  let filterButton = $state<HTMLButtonElement>();
  let filterPopover = $state<HTMLElement>();
  /** The filter's menu is open: an action sheet; when wide, a popover under the button. */
  let filterOpen = $state(false);
  /** The filter's options, null is All (spec 045 decision 3). */
  const filterOptions: (NoteType | null)[] = [null, "basic", "person", "station", "location"];

  export function focusSearch() {
    search?.focus();
  }

  export function focusRow(id: string) {
    list?.querySelector<HTMLElement>(`[data-testid="deck.row.${id}"]`)?.focus();
  }

  /** A row's menu: the action sheet; when wide, a popover whose top-left corner is at the pointer (kept on screen).
   *  A manual popover: Safari and macOS Chrome fire `contextmenu` on mousedown, and light dismiss would close it on
   *  that same click's pointerup. It closes on Esc, a pointerdown outside it, or an item. */
  async function openMenu(note: Note, event: MouseEvent) {
    menu = note;
    if (!wide) return;
    await tick();
    const popover = menuPopover;
    if (!popover?.showPopover) return;
    if (!popover.matches(":popover-open")) popover.showPopover();
    popover.style.left = `${Math.min(event.clientX, innerWidth - popover.offsetWidth - 8)}px`;
    popover.style.top = `${Math.min(event.clientY, innerHeight - popover.offsetHeight - 8)}px`;
    popover.querySelector("button")?.focus();
  }

  function closeMenu() {
    menu = null;
    if (menuPopover?.matches(":popover-open")) menuPopover.hidePopover();
  }

  /** The filter's popover (wide) is manual, as the row menu: it closes on Esc, a pointerdown outside it, or a choice;
   *  focus then goes back to the button. */
  async function openFilter() {
    filterOpen = true;
    if (!wide) return;
    await tick();
    const popover = filterPopover;
    const button = filterButton;
    if (!popover?.showPopover || !button) return;
    if (!popover.matches(":popover-open")) popover.showPopover();
    const anchor = button.getBoundingClientRect();
    popover.style.left = `${Math.max(8, anchor.right - popover.offsetWidth)}px`;
    popover.style.top = `${anchor.bottom + 4}px`;
    popover.querySelector<HTMLElement>('[aria-checked="true"]')?.focus();
  }

  function closeFilter() {
    filterOpen = false;
    if (filterPopover?.matches(":popover-open")) filterPopover.hidePopover();
    filterButton?.focus();
  }

  function pickFilter(type: NoteType | null) {
    closeFilter();
    store.setFilter(type);
  }

  /** A menu item: the menu closes first (it reads `menu`, so the note is passed in). */
  function fromMenu(note: Note, action: (id: string) => void) {
    closeMenu();
    action(note.id);
  }

  function onpointerdown(event: PointerEvent) {
    const target = event.target as Node;
    if (wide && menu && !menuPopover?.contains(target)) closeMenu();
    if (wide && filterOpen && !filterPopover?.contains(target) && !filterButton?.contains(target)) closeFilter();
  }

  function onkeydown(event: KeyboardEvent) {
    if (wide && filterOpen && event.key === "Escape") {
      event.preventDefault();
      closeFilter();
      return;
    }
    if (wide && menu && event.key === "Escape") {
      // Esc closes the menu and focus goes back to its row.
      event.preventDefault();
      const id = menu.id;
      closeMenu();
      focusRow(id);
      return;
    }
    if (!open || wide || menu || filterOpen || !isShortcut(event)) return;
    if (event.key === "/") {
      event.preventDefault();
      search?.focus();
    } else if (event.key === "n" || event.key === "N") {
      event.preventDefault();
      onAdd();
    }
  }

  /** The list's keys when wide, on a focused row: ↑ ↓ move focus and selection, Enter edits, Esc clears. Focus follows
   *  the selection only once it moved: a dirty editor may ask first, and "Keep editing" leaves both where they were. */
  async function onListKeydown(event: KeyboardEvent) {
    if (!wide || !list || event.metaKey || event.ctrlKey || event.altKey) return;
    const rows = [...list.querySelectorAll<HTMLElement>(":scope > li > button")];
    const index = rows.indexOf(event.target as HTMLElement);
    const note = store.notes[index];
    if (!note) return;
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      const next = index + (event.key === "ArrowDown" ? 1 : -1);
      const nextNote = store.notes[next];
      if (!nextNote) return;
      onMove?.(nextNote.id);
      await tick();
      if (selected === nextNote.id) focusRow(nextNote.id);
    } else if (event.key === "Enter") {
      event.preventDefault();
      onEdit?.(note.id);
    } else if (event.key === "Escape") {
      event.preventDefault();
      onClearSelection?.();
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

<svelte:window {onkeydown} {onpointerdown} />

{#snippet searchField()}
  <div class={["flex items-center", wide ? "mx-3 mt-3 mb-2 shrink-0 gap-1" : "my-4 gap-2"]}>
    {@render searchInput()}
    <button
      bind:this={filterButton}
      type="button"
      class={[
        "grid size-11 shrink-0 cursor-pointer place-items-center text-ink focus-ring",
        wide ? "rounded-thumb hover:bg-ink/6 keys:size-8" : "rounded-full hover:bg-hairline",
      ]}
      aria-label={store.filterLabel}
      title={store.filterLabel}
      aria-haspopup="menu"
      aria-expanded={filterOpen}
      data-testid="deck.filter"
      onclick={() => (filterOpen ? closeFilter() : openFilter())}
    >
      <Icon
        name={store.filter ? "filterFill" : "filter"}
        size={wide ? "size-4.5" : undefined}
        stroke={wide ? 1.7 : undefined}
      />
    </button>
  </div>
{/snippet}

{#snippet searchInput()}
  <label
    class={wide
      ? "flex h-11 min-w-0 flex-1 items-center gap-2 rounded-thumb bg-ink/5 px-2.5 text-ink-secondary focus-within:outline-2 focus-within:outline-ink keys:h-8"
      : "flex min-h-11 min-w-0 flex-1 items-center gap-2 rounded-row bg-surface px-4 text-ink-secondary ring-1 ring-hairline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-ink"}
  >
    <Icon name="search" size={wide ? "size-4" : "size-4.25"} stroke={1.8} />
    <input
      bind:this={search}
      class={[
        "min-w-0 flex-1 bg-transparent text-ink outline-none placeholder:text-ink-secondary",
        wide && "text-subheadline",
      ]}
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
        class={[
          "grid shrink-0 cursor-pointer place-items-center rounded-full text-ink-secondary focus-ring hover:text-ink",
          wide ? "-mr-1.5 size-8" : "-mr-3.5 size-11",
        ]}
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
{/snippet}

{#snippet notes()}
  {#if store.deleteFailed}
    <p class="mb-4 text-center text-footnote text-balance text-ink-secondary" role="alert" data-testid="deck.error">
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
      {#if store.message.action}
        <button
          type="button"
          class="min-h-11 cursor-pointer rounded-row px-4 text-body font-semibold text-ink focus-ring hover:bg-hairline"
          data-testid={store.message.action.testid}
          onclick={() => store.setFilter(null)}
        >
          {store.message.action.label}
        </button>
      {/if}
    </div>
  {:else if store.phase === "loaded"}
    <!-- The list's keys (wide) belong to the focused row's button; they bubble up here. -->
    <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
    <ul bind:this={list} class={["grid grid-cols-1", !wide && "gap-2"]} onkeydown={onListKeydown}>
      {#each store.notes as note (note.id)}
        <li>
          <NoteRow
            {note}
            {wide}
            selected={note.id === selected}
            onOpen={() => onOpenNote(note.id)}
            onMenu={(event) => openMenu(note, event)}
            onDelete={() => store.delete(note.id)}
          />
        </li>
      {/each}
    </ul>
    {#if !wide}
      <p class="mt-6 text-center text-footnote text-ink-secondary" data-testid="deck.count">{store.countText}</p>
    {/if}
  {/if}
{/snippet}

{#snippet menuItems(item: string)}
  {#if menu}
    {@const note = menu}
    <button type="button" class={item} data-testid="deck.row.{note.id}.edit" onclick={() => fromMenu(note, onOpenNote)}>
      Edit
    </button>
    <button
      type="button"
      class="{item} text-destructive"
      data-testid="deck.row.{note.id}.delete"
      onclick={() => fromMenu(note, (id) => store.delete(id))}
    >
      Delete
    </button>
  {/if}
{/snippet}

{#snippet filterItems(item: string, check: string)}
  {#each filterOptions as type (type ?? "all")}
    <button
      type="button"
      role="menuitemradio"
      aria-checked={store.filter === type}
      class={item}
      data-testid="deck.filter.{type ?? 'all'}"
      onclick={() => pickFilter(type)}
    >
      <span class={[check, store.filter !== type && "invisible"]}>
        <Icon name="checkmark" size="size-4" stroke={2} />
      </span>
      {type ? filterNames[type] : "All"}
    </button>
  {/each}
{/snippet}

{#if wide}
  <Sheet inline labelledby="deck-title">
    <div class="grid min-h-0 flex-1 split-list">
      <div class="flex min-h-0 flex-col border-r border-hairline">
        <header class="flex h-13 shrink-0 items-center gap-2 border-b border-hairline pr-2 pl-4">
          <h1 id="deck-title" class="text-subheadline font-semibold outline-none" tabindex="-1">Cards</h1>
          <span class="flex-1 truncate text-footnote text-ink-secondary" data-testid="deck.count">
            {store.phase === "loaded" && !store.message ? store.countText : ""}
          </span>
          <button
            type="button"
            class="grid size-11 shrink-0 cursor-pointer place-items-center rounded-thumb text-ink focus-ring hover:bg-ink/6 keys:size-8"
            aria-label="New card"
            title="New card"
            data-testid="deck.add"
            onclick={onAdd}
          >
            <Icon name="plus" size="size-4.5" stroke={1.7} />
          </button>
        </header>
        {@render searchField()}
        <div class="min-h-0 flex-1 overflow-y-auto px-2 pb-4">
          {@render notes()}
        </div>
      </div>
      {#if detail}
        {@render detail()}
      {:else}
        <div class="grid place-items-center text-subheadline text-ink-secondary" data-testid="deck.detail.empty">
          No card selected
        </div>
      {/if}
    </div>
  </Sheet>

  <div
    bind:this={menuPopover}
    popover="manual"
    class="inset-auto m-0 min-w-40 rounded-row bg-surface-raised p-1 text-ink shadow-popover"
    aria-label="Card"
    ontoggle={(event) => {
      if (event.newState === "closed") menu = null;
    }}
  >
    {@render menuItems(
      "flex h-11 w-full cursor-pointer items-center rounded-thumb px-2.5 text-subheadline hover:bg-ink/6 focus-ring keys:h-7",
    )}
  </div>

  <div
    bind:this={filterPopover}
    popover="manual"
    role="menu"
    class="inset-auto m-0 min-w-40 rounded-row bg-surface-raised p-1 text-ink shadow-popover"
    aria-label="Filter"
    ontoggle={(event) => {
      if (event.newState === "closed") filterOpen = false;
    }}
  >
    {@render filterItems(
      "flex h-11 w-full cursor-pointer items-center gap-2 rounded-thumb px-2.5 text-subheadline hover:bg-ink/6 focus-ring keys:h-7",
      "shrink-0",
    )}
  </div>
{:else}
  <Sheet {open} labelledby="deck-title" {onClose}>
    <header class="flex items-center justify-between gap-2 p-4">
      <IconButton icon="xmark" label="Close" testid="deck.close" onclick={() => onClose?.()} />
      <div class="flex">
        <IconButton icon="gear" label="Settings" testid="deck.settings" onclick={() => onSettings?.()} />
        <IconButton icon="plus" label="Add card" testid="deck.add" onclick={onAdd} />
      </div>
    </header>
    <div class="min-h-0 flex-1 overflow-y-auto px-4 pb-10">
      <div class="mx-auto max-w-measure">
        <h1 id="deck-title" class="text-title font-bold tracking-title outline-none" tabindex="-1">Cards</h1>
        {@render searchField()}
        {@render notes()}
      </div>
    </div>
  </Sheet>

  <ActionSheet open={menu !== null} label="Card" cancelTestid="deck.menu.cancel" onClose={() => (menu = null)}>
    {@render menuItems(actionItem)}
  </ActionSheet>

  <ActionSheet open={filterOpen} label="Filter" role="menu" cancelTestid="deck.filter.cancel" onClose={closeFilter}>
    {@render filterItems(`${actionItem} relative`, "absolute right-4")}
  </ActionSheet>
{/if}
