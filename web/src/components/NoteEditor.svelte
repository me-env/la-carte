<script lang="ts">
  import { noteFields, type NoteType } from "../lib/types";
  import { fieldLabels, fieldPlaceholders, type EditorStore } from "../state/editor.svelte";
  import Alert from "./Alert.svelte";
  import Icon from "./Icon.svelte";
  import IconButton from "./IconButton.svelte";
  import Segmented from "./Segmented.svelte";
  import Sheet from "./Sheet.svelte";

  // The note editor (web-app.md §5, specs 014c, 027, 009b): the sheet at /app/cards/new and /app/cards/<id>. Close,
  // the title, Save (disabled until valid; ⌘/Ctrl+Enter); Basic | Person for a new note; the fields in one group;
  // an https photo's 88 px preview; the directions as checkmark rows; "Delete card" for an existing note.
  // Closing (the close button, Esc) asks "Discard changes?" first when there are changes; `onLeave` leaves the route.
  let { store, onLeave }: { store: EditorStore; onLeave: () => void } = $props();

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
    if (event.key !== "Enter" || !(event.metaKey || event.ctrlKey) || store.isDiscardShown) return;
    event.preventDefault();
    store.save();
  }
</script>

<svelte:window
  {onkeydown}
  onbeforeunload={(event) => {
    if (store.isDirty) event.preventDefault();
  }}
/>

<Sheet labelledby="editor-title" onClose={close}>
  <header class="flex items-center justify-between gap-2 p-4">
    <IconButton icon="xmark" label="Close" testid="editor.close" onclick={close} />
    <h2 id="editor-title" class="text-body font-semibold outline-none" tabindex="-1">{store.title}</h2>
    {#if store.phase === "notFound" || store.phase === "offline"}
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
  <div class="min-h-0 flex-1 overflow-y-auto px-4 pb-10">
    <div class="mx-auto max-w-measure">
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
        {#if !store.note}
          <Segmented
            options={types}
            value={store.type}
            label="Type"
            testid="editor.type"
            class="mx-auto my-4 w-55 grid-cols-2"
            onChange={(type) => store.setType(type)}
          />
        {/if}

        {#if store.type === "person" && store.photoPreview}
          {#if failedPhoto === store.photoPreview}
            <div class="mx-auto mt-4 size-22 rounded-full bg-hairline" data-testid="editor.photoPreview"></div>
          {:else}
            <img
              class="mx-auto mt-4 size-22 rounded-full bg-hairline object-cover"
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
                "flex min-h-11 w-full cursor-pointer items-center justify-between gap-4 px-4 py-2.75 text-left focus-ring focus-ring-inset hover:bg-ink/4 disabled:cursor-default disabled:hover:bg-transparent",
                unavailable && "text-ink-secondary",
              ]}
              disabled={unavailable}
              data-testid="editor.direction.{row.id}"
              onclick={() => store.toggle(row)}
            >
              <span>{row.label}</span>
              {#if isOn}<Icon name="checkmark" />{/if}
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
        {#if store.error}
          <p class="mx-4 mt-2 text-footnote text-ink" role="alert" data-testid="editor.error">{store.error}</p>
        {/if}

        {#if store.note}
          <div class="mt-10 overflow-hidden rounded-row bg-surface ring-1 ring-hairline">
            <button
              type="button"
              class="flex min-h-11 w-full cursor-pointer items-center px-4 py-2.75 text-left text-destructive focus-ring focus-ring-inset hover:bg-ink/4"
              data-testid="editor.delete"
              onclick={() => store.delete()}
            >
              Delete card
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
  onCancel={() => (store.isDiscardShown = false)}
  onConfirm={() => {
    store.isDiscardShown = false;
    onLeave();
  }}
/>
