<script lang="ts">
  import { addedText } from "../lib/format";
  import { locationCardLabel, mapName, positionText } from "../lib/geoMap";
  import { angleLabel, isMapCard, mapCredit } from "../lib/transit";
  import { isSaveKey } from "../lib/keys";
  import { noteFields, type NoteType } from "../lib/types";
  import { fieldLabels, fieldPlaceholders, type EditorStore } from "../state/editor.svelte";
  import Alert from "./Alert.svelte";
  import Icon from "./Icon.svelte";
  import IconButton from "./IconButton.svelte";
  import LineRoundel from "./LineRoundel.svelte";
  import Segmented from "./Segmented.svelte";
  import Sheet from "./Sheet.svelte";

  // The note editor (web-app.md §5, specs 014c, 027, 009b): the sheet at /app/cards/new and /app/cards/<id>. Close,
  // the title, Save (disabled until valid; ⌘/Ctrl+Enter); Basic | Person for a new note; the fields in one group;
  // an https photo's 88 px preview; the directions as checkmark rows; "Delete card" for an existing note ("Delete station" for a station).
  // Closing (the close button, Esc) asks "Discard changes?" first when there are changes; `onLeave` leaves the route.
  // `wide` (from 1024 px, §14.8): the detail pane beside the list: Revert and Save in the toolbar, no Close, the form
  // left-aligned, "Added <date>" beside Delete; ⌘/Ctrl+S saves too, and Esc in a field goes back to the list (`onEscape`).
  // A station (spec 039 AC 25) is read-only: its name, network, lines, cards and data attribution; no Save, Delete stays.
  // So is a location (spec 056 AC 26): its name, map, position and cards ("Place it", "Name it").
  let {
    store,
    wide = false,
    onLeave,
    onStay,
    onEscape,
    onClearSelection,
  }: {
    store: EditorStore;
    wide?: boolean;
    onLeave: () => void;
    /** "Keep editing": the editor stays where it is. */
    onStay?: () => void;
    onEscape?: () => void;
    /** Esc anywhere else in the pane, or with nothing focused (wide): leave the note, asking first if dirty. */
    onClearSelection?: () => void;
  } = $props();

  let body = $state<HTMLElement>();

  export function focusField() {
    body?.querySelector<HTMLElement>("textarea, input")?.focus();
  }

  const types: { value: NoteType; label: string }[] = [
    { value: "basic", label: "Basic" },
    { value: "person", label: "Person" },
  ];
  /** The preview URL that failed to load: the placeholder and "Couldn't load this photo" until it changes. */
  let failedPhoto = $state<string | null>(null);

  /** A new note starts typing in its first field, as on iOS (again after Basic | Person). After a microtask: the
   *  sheet's showModal and its focus on the title have run by then. */
  function focusFirstField(group: HTMLElement) {
    void store.type;
    if (!store.note) queueMicrotask(() => group.querySelector("textarea")?.focus());
  }

  function close() {
    if (store.requestClose()) onLeave();
  }

  function onkeydown(event: KeyboardEvent) {
    if (wide && event.key === "Escape") return onPaneEscape(event);
    if (!isSaveKey(event, wide)) return;
    event.preventDefault(); // even when it can't save: ⌘S never opens the browser's Save dialog
    if (store.isDiscardShown) return;
    // While a save runs the key queues one more (the store saves again only if something is left to save).
    if (!wide || store.canSaveChanges || store.isSaving) store.save();
  }

  /** Esc not taken by a field, a row or the search: on the pane's toolbar, form or nothing focused, it leaves. */
  function onPaneEscape(event: KeyboardEvent) {
    const target = event.target as Element;
    const inPane = target === document.body || target.closest("section[aria-labelledby='editor-title']");
    if (event.defaultPrevented || store.isDiscardShown || !inPane) return;
    event.preventDefault();
    onClearSelection?.();
  }

  /** Esc in a field when wide: back to the selected row (the browser's own Esc on a field does nothing useful). */
  function onFieldKeydown(event: KeyboardEvent) {
    if (!wide || event.key !== "Escape" || !(event.target as Element).matches("input, textarea")) return;
    event.preventDefault();
    onEscape?.();
  }

  const button =
    "inline-flex h-11 cursor-pointer items-center rounded-thumb px-3 text-subheadline font-medium focus-ring keys:h-8";
  // A station deletes the station note with all its cards (spec 039 user story), so it says so.
  const deleteLabel = $derived(
    store.note?.type === "station"
      ? "Delete station"
      : store.note?.type === "location"
        ? "Delete place"
        : "Delete card",
  );
</script>

<svelte:window
  {onkeydown}
  onbeforeunload={(event) => {
    if (store.isDirty) event.preventDefault();
  }}
/>

{#snippet station()}
  <div data-testid="editor.station">
    <div class="separators-inset mt-4 overflow-hidden rounded-row bg-surface ring-1 ring-hairline">
      {#each noteFields.station as name (name)}
        <div class="grid min-h-11 gap-0.5 px-4 py-2.75">
          <span class="text-footnote text-ink-secondary">{fieldLabels[name]}</span>
          <span class="text-ink">{store.fields[name]}</span>
        </div>
      {/each}
    </div>
    <h3 class="mx-4 mt-6 mb-2 text-body font-semibold">Lines</h3>
    <div class="flex flex-wrap gap-2 px-4" data-testid="editor.station.lines">
      {#each store.note?.station?.lines ?? [] as line (line.line)}
        <LineRoundel {line} size={28} />
      {/each}
    </div>
    <h3 class="mx-4 mt-6 mb-2 text-body font-semibold">Cards</h3>
    <div
      class="separators-inset overflow-hidden rounded-row bg-surface ring-1 ring-hairline"
      data-testid="editor.station.cards"
    >
      {#each store.note?.cards ?? [] as card (card.id)}
        <div class={["flex items-center px-4", wide ? "min-h-10 py-2" : "min-h-11 py-2.75"]}>{angleLabel(card)}</div>
      {/each}
    </div>
    <p class="mx-4 mt-2 text-footnote text-ink-secondary" data-testid="editor.station.attribution">
      <span class="block">{store.note?.station?.attribution}</span>
      {#if store.note?.cards.some(isMapCard)}
        <!-- Drawn on a map (spec 049 AC 27): the base map's credit too. -->
        <span class="block">{mapCredit}</span>
      {/if}
    </p>
  </div>
{/snippet}

{#snippet location()}
  <div data-testid="editor.location">
    <div class="separators-inset mt-4 overflow-hidden rounded-row bg-surface ring-1 ring-hairline">
      {#each [["name", store.fields.name], ["map", mapName(store.fields.map ?? "")], ["position", positionText(store.fields.position ?? "")]] as [field, value] (field)}
        <div
          class="grid min-h-11 gap-0.5 px-4 py-2.75"
          data-testid={field === "name" ? undefined : `editor.location.${field}`}
        >
          <span class="text-footnote text-ink-secondary">{fieldLabels[field!]}</span>
          <span class="text-ink">{value}</span>
        </div>
      {/each}
    </div>
    <h3 class="mx-4 mt-6 mb-2 text-body font-semibold">Cards</h3>
    <div class="separators-inset overflow-hidden rounded-row bg-surface ring-1 ring-hairline">
      {#each store.note?.cards ?? [] as card (card.id)}
        <div
          class={["flex items-center px-4", wide ? "min-h-10 py-2" : "min-h-11 py-2.75"]}
          data-testid="editor.location.cards"
        >
          {locationCardLabel(card.prompt)}
        </div>
      {/each}
    </div>
  </div>
{/snippet}

<Sheet inline={wide} labelledby="editor-title" onClose={close}>
  {#if wide}
    <header class="flex h-13 shrink-0 items-center justify-between gap-2 border-b border-hairline px-6">
      <h2 id="editor-title" class="truncate text-subheadline font-semibold outline-none" tabindex="-1">
        {store.title}
      </h2>
      {#if store.phase === "editing" && !store.isReadOnly}
        <div class="flex shrink-0 items-center gap-2">
          {#if store.isDirty}
            <button
              type="button"
              class="{button} text-ink-secondary hover:bg-ink/4 hover:text-ink"
              data-testid="editor.revert"
              onclick={() => store.revert()}
            >
              Revert
            </button>
          {/if}
          <button
            type="button"
            class={[
              button,
              store.canSaveChanges
                ? "bg-ink text-background hover:bg-ink/85"
                : "cursor-default text-ink-secondary ring-1 ring-ink/16 ring-inset",
            ]}
            disabled={!store.canSaveChanges}
            data-testid="editor.save"
            onclick={() => store.save()}
          >
            Save
          </button>
        </div>
      {/if}
    </header>
  {:else}
    <header class="flex items-center justify-between gap-2 p-4">
      <IconButton icon="xmark" label="Close" testid="editor.close" onclick={close} />
      <h2 id="editor-title" class="text-body font-semibold outline-none" tabindex="-1">{store.title}</h2>
      {#if store.phase === "notFound" || store.phase === "offline" || store.isReadOnly}
        <span class="size-11 shrink-0"></span><!-- no Save: keeps the title centred -->
      {:else}
        <IconButton
          icon="checkmark"
          label="Save"
          testid="editor.save"
          disabled={!store.canSave}
          onclick={() => store.save()}
        />
      {/if}
    </header>
  {/if}
  <!-- Esc from a field inside (wide) bubbles up here. -->
  <!-- svelte-ignore a11y_no_static_element_interactions -->
  <div
    bind:this={body}
    class={["min-h-0 flex-1 overflow-y-auto pb-10", wide ? "px-6" : "px-4"]}
    onkeydown={onFieldKeydown}
  >
    <div class={["max-w-measure", !wide && "mx-auto"]}>
      {#if store.phase === "notFound" || store.phase === "offline"}
        <div class="mt-16 grid justify-items-center gap-2 text-center">
          <p class="text-title3 font-semibold" data-testid="editor.message">
            {store.phase === "notFound" ? "Couldn't load this card" : "Can't reach your deck"}
          </p>
          {#if store.phase === "offline"}
            <IconButton icon="retry" label="Retry" testid="editor.retry" onclick={() => store.load()} />
          {/if}
        </div>
      {:else if store.phase === "editing"}
        {#if store.note?.type === "location"}
          {@render location()}
        {:else if store.isReadOnly}
          {@render station()}
        {:else}
          {#if !store.note}
            <Segmented
              options={types}
              value={store.type}
              label="Type"
              testid="editor.type"
              class={wide ? "my-4 w-55 grid-cols-2" : "mx-auto my-4 w-55 grid-cols-2"}
              onChange={(type) => store.setType(type)}
            />
          {/if}

          {#if store.type === "person" && store.photoPreview}
            {#if failedPhoto === store.photoPreview}
              <div
                class={["size-22 rounded-full bg-hairline", wide ? "mt-6" : "mx-auto mt-4"]}
                data-testid="editor.photoPreview"
              ></div>
            {:else}
              <img
                class={["size-22 rounded-full bg-hairline object-cover", wide ? "mt-6" : "mx-auto mt-4"]}
                src={store.photoPreview}
                alt=""
                data-testid="editor.photoPreview"
                onerror={() => (failedPhoto = store.photoPreview)}
              />
            {/if}
          {/if}

          <div
            class="separators-inset mt-4 overflow-hidden rounded-row bg-surface ring-1 ring-hairline"
            {@attach focusFirstField}
          >
            {#each noteFields[store.type] as name (name)}
              <label class="grid min-h-11 w-full gap-0.5 px-4 py-2.75 text-left">
                <span class="text-footnote text-ink-secondary">{fieldLabels[name]}</span>
                {#if name === "photo"}
                  <input
                    class="min-h-6 bg-transparent text-ellipsis text-ink outline-none placeholder:text-ink-secondary"
                    type="url"
                    autocomplete="off"
                    placeholder={fieldPlaceholders[name]}
                    data-testid="editor.photo"
                    value={store.fields.photo}
                    oninput={(event) => store.setField("photo", event.currentTarget.value)}
                  />
                {:else}
                  <textarea
                    class="field-sizing-content min-h-6 resize-none bg-transparent text-ink outline-none placeholder:text-ink-secondary"
                    rows="1"
                    placeholder={fieldPlaceholders[name]}
                    data-testid="editor.{name}"
                    value={store.fields[name]}
                    oninput={(event) => store.setField(name, event.currentTarget.value)}></textarea>
                {/if}
              </label>
            {/each}
          </div>
          {#if failedPhoto !== null && failedPhoto === store.photoPreview}
            <p class="mx-4 mt-2 text-footnote text-ink-secondary">Couldn't load this photo</p>
          {/if}

          <h3 class="mx-4 mt-6 mb-2 text-body font-semibold">Directions</h3>
          <div class="separators-inset overflow-hidden rounded-row bg-surface ring-1 ring-hairline">
            {#each store.catalog as row (row.id)}
              {@const isOn = store.on.includes(row.id)}
              {@const unavailable = store.isUnavailable(row)}
              <button
                type="button"
                role="checkbox"
                aria-checked={isOn}
                class={[
                  "flex w-full cursor-pointer items-center justify-between gap-4 px-4 text-left focus-ring focus-ring-inset hover:bg-ink/4 disabled:cursor-default disabled:hover:bg-transparent",
                  wide ? "min-h-10 py-2" : "min-h-11 py-2.75",
                  unavailable && "text-ink-secondary",
                ]}
                disabled={unavailable}
                data-testid="editor.direction.{row.id}"
                onclick={() => store.toggle(row)}
              >
                <span>{row.label}</span>
                {#if isOn}<Icon name="checkmark" size={wide ? "size-4.5" : undefined} />{/if}
              </button>
            {/each}
          </div>
          {#if store.on.length === 0}
            <p class="mx-4 mt-2 text-footnote text-ink-secondary" data-testid="editor.directionsHint">
              Choose at least one direction
            </p>
          {:else}
            <p class="mx-4 mt-2 text-footnote text-ink-secondary">
              {store.type === "person"
                ? "Each direction is its own card: it shows that field and asks for the rest."
                : "Each direction is its own card."}
            </p>
          {/if}
        {/if}
        {#if store.error}
          <p class="mx-4 mt-2 text-footnote text-ink" role="alert" data-testid="editor.error">{store.error}</p>
        {/if}

        {#if store.note && wide}
          <div class="mt-10 flex items-center justify-between px-4">
            <span class="text-footnote text-ink-secondary">{addedText(store.note.created_at, new Date())}</span>
            <button
              type="button"
              class="{button} -mr-3 text-destructive hover:bg-ink/4"
              data-testid="editor.delete"
              onclick={() => store.delete()}
            >
              {deleteLabel}
            </button>
          </div>
        {:else if store.note}
          <div class="mt-10 overflow-hidden rounded-row bg-surface ring-1 ring-hairline">
            <button
              type="button"
              class="flex min-h-11 w-full cursor-pointer items-center px-4 py-2.75 text-left text-destructive focus-ring focus-ring-inset hover:bg-ink/4"
              data-testid="editor.delete"
              onclick={() => store.delete()}
            >
              {deleteLabel}
            </button>
          </div>
        {/if}
      {/if}
    </div>
  </div>
</Sheet>

<Alert
  open={store.isDiscardShown}
  title="Discard changes?"
  cancel="Keep editing"
  confirm="Discard"
  testid={{ cancel: "editor.keepEditing", confirm: "editor.discard" }}
  onCancel={() => {
    store.isDiscardShown = false;
    onStay?.();
  }}
  onConfirm={() => {
    store.isDiscardShown = false;
    onLeave();
  }}
/>
