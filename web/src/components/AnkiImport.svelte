<script lang="ts">
  import {
    confirmLabel,
    count,
    doneText,
    fileSize,
    leftOutRows,
    notImportedRows,
    splitExtension,
    willImportNote,
    type AnkiImportStore,
  } from "../state/ankiImport.svelte";
  import Chevron from "./Chevron.svelte";
  import Icon from "./Icon.svelte";
  import IconButton from "./IconButton.svelte";
  import Sheet from "./Sheet.svelte";

  // Import from Anki (spec 053 "Design notes"): the Settings sub-page at /app/settings/import. Choose a file, read the
  // API's dry-run report, import once. Pushed sheet on a phone; at `wide` (from 1024 px, §14.9) the pane that replaces
  // Settings, which also takes a dropped file. Each state change moves focus to what changed (its title or the alert).
  let {
    store,
    wide = false,
    onBack,
    onOpenCards,
  }: { store: AnkiImportStore; wide?: boolean; onBack: () => void; onOpenCards: () => void } = $props();

  const groupTitle = "mx-4 mt-6 mb-2 text-body font-semibold outline-none";
  const groupBox = "separators-inset overflow-hidden rounded-row bg-surface";
  const group = `${groupBox} ring-1 ring-hairline`;
  const row = "flex w-full items-center justify-between gap-4 px-4 py-2.75 text-left";
  const cell = `${row} min-h-11`;
  const action = `${cell} cursor-pointer focus-ring focus-ring-inset hover:bg-ink/4`;
  const footnote = "mx-4 mt-2 text-footnote text-pretty text-ink-secondary";
  const alert = "mx-4 mt-2 text-footnote font-medium text-ink outline-none";
  const value = "shrink-0 text-ink-secondary tabular-nums";
  const spinner =
    "size-4 shrink-0 animate-spin rounded-full border-2 border-current border-t-transparent motion-reduce:animate-pulse-mark";
  const fade = "animate-fade-in motion-reduce:animate-none";

  /** Preview's hidden input, opened by "Choose Another". */
  let input = $state<HTMLInputElement>();
  /** A file is dragged over the pane (`wide` only). */
  let dragging = $state(false);

  const reading = $derived(store.phase === "reading");
  const importing = $derived(store.phase === "importing");
  /** The report has notes to import: the confirm bar shows under the scrolling report. */
  const confirmable = $derived(
    (store.phase === "preview" || importing) && store.file !== null && (store.report?.notes.imported ?? 0) > 0,
  );
  /** The picker group (or the chosen file's) draws the drop ring. */
  const pickerGroup = $derived([groupBox, "mt-4", dragging ? "ring-2 ring-ink ring-inset" : "ring-1 ring-hairline"]);

  const focus = (element: HTMLElement) => element.focus();

  function picked(event: Event) {
    const field = event.currentTarget as HTMLInputElement;
    const file = field.files?.[0];
    field.value = ""; // the same file chosen again is a change too
    if (file) void store.choose(file);
  }

  function dragOver(event: DragEvent) {
    if (!wide || !store.canChoose || !event.dataTransfer?.types.includes("Files")) return;
    event.preventDefault();
    dragging = true;
  }

  function dragLeave(event: DragEvent) {
    if (!(event.currentTarget as HTMLElement).contains(event.relatedTarget as Node | null)) dragging = false;
  }

  /** One file; extra files are ignored. */
  function drop(event: DragEvent) {
    if (!wide) return;
    event.preventDefault();
    dragging = false;
    const file = event.dataTransfer?.files[0];
    if (file) void store.choose(file);
  }
</script>

<!-- The file's name, cut in the middle so its extension stays ("French voca….apkg"). -->
{#snippet fileName(name: string)}
  {@const [stem, extension] = splitExtension(name)}
  <span class="flex min-w-0"><span class="truncate">{stem}</span><span class="shrink-0">{extension}</span></span>
{/snippet}

<Sheet inline={wide} labelledby="import-title" onClose={onBack}>
  {#if wide}
    <header class="flex h-13 shrink-0 items-center gap-2 border-b border-hairline pr-4 pl-4">
      <button
        type="button"
        class="inline-flex h-11 shrink-0 cursor-pointer items-center gap-1 rounded-thumb px-2 text-subheadline text-ink-secondary focus-ring hover:text-ink keys:h-8"
        data-testid="import.back"
        onclick={onBack}
      >
        <Icon name="back" size="size-4.5" stroke={1.7} />Settings
      </button>
      <h2 id="import-title" class="flex-1 truncate text-subheadline font-semibold outline-none" tabindex="-1">
        Import from Anki
      </h2>
    </header>
  {:else}
    <header class="flex items-center justify-between gap-2 p-4">
      <IconButton icon="back" label="Settings" testid="import.back" onclick={onBack} />
      <h2 id="import-title" class="text-body font-semibold outline-none" tabindex="-1">Import from Anki</h2>
      <span class="size-11 shrink-0"></span><!-- keeps the title centred -->
    </header>
  {/if}
  <div
    class={["min-h-0 flex-1 overflow-y-auto pb-10", wide ? "px-6" : "px-4"]}
    role="presentation"
    ondragover={dragOver}
    ondragleave={dragLeave}
    ondrop={drop}
  >
    <div class={["max-w-measure", !wide && "mx-auto"]}>
      {#if store.phase === "done" && store.report}
        {@const done = doneText(store.report)}
        <div class={["mt-10 grid justify-items-center gap-2 text-center", fade]} data-testid="import.done">
          <h3 class="text-title3 font-semibold outline-none" tabindex="-1" {@attach focus}>{done.title}</h3>
          <p class="text-subheadline text-balance text-ink-secondary">{done.detail}</p>
        </div>
        <div class="{group} mt-8">
          <button type="button" class={action} data-testid="import.openCards" onclick={onOpenCards}>
            Open Cards<Chevron />
          </button>
          <button type="button" class={action} data-testid="import.again" onclick={() => store.reset()}>
            Import Another File
          </button>
        </div>
      {:else if (store.phase === "preview" || importing) && store.report && store.file}
        {@const report = store.report}
        {@const skipped = notImportedRows(report)}
        {@const leftOut = leftOutRows(report)}
        <div class={fade} data-testid="import.report">
          <div class={pickerGroup}>
            <div class={cell}>
              <div class="min-w-0">
                {@render fileName(store.file.name)}
                <small class="block text-footnote text-ink-secondary">{fileSize(store.file.size)}</small>
              </div>
              <button
                type="button"
                class="-mr-4 min-h-11 shrink-0 cursor-pointer rounded-row px-4 text-body text-ink focus-ring hover:bg-hairline disabled:cursor-default disabled:text-ink-receded disabled:hover:bg-transparent"
                data-testid="import.change"
                disabled={importing}
                onclick={() => input?.click()}
              >
                Choose Another
              </button>
              <input
                bind:this={input}
                type="file"
                accept=".apkg,.colpkg"
                class="sr-only"
                tabindex="-1"
                aria-hidden="true"
                data-testid="import.file"
                disabled={importing}
                onchange={picked}
              />
            </div>
          </div>

          {#if report.notes.imported === 0}
            <p class="{footnote} outline-none" tabindex="-1" data-testid="import.nothing" {@attach focus}>
              {willImportNote(report)}
            </p>
          {:else}
            <h3 class={groupTitle} tabindex="-1" {@attach focus}>Will Import</h3>
            <div class={group}>
              <div class={cell}>Notes<span class={value}>{count(report.notes.imported)}</span></div>
              <div class={cell}>Cards<span class={value}>{count(report.cards.imported)}</span></div>
            </div>
            {#if report.scheduling_included}
              <p class={footnote}>{willImportNote(report)}</p>
            {:else}
              <p class="mx-4 mt-2 text-footnote text-pretty text-ink" data-testid="import.noSchedule">
                {willImportNote(report)}
              </p>
            {/if}
          {/if}

          {#if skipped.length > 0}
            <h3 class={groupTitle}>Not Imported</h3>
            <div class={group}>
              {#each skipped as row (row.label)}
                <div class={cell}>{row.label}<span class={value}>{row.value}</span></div>
              {/each}
            </div>
          {/if}

          {#if leftOut.length > 0}
            <h3 class={groupTitle}>Left Out</h3>
            <div class={group}>
              {#each leftOut as row (row.label)}
                <div class={cell}>{row.label}<span class={value}>{row.value}</span></div>
              {/each}
            </div>
          {/if}

          {#if report.samples.length > 0}
            <h3 class={groupTitle}>Examples</h3>
            <div class={group}>
              {#each report.samples.slice(0, 5) as sample, index (index)}
                <div class={cell} data-testid="import.sample">
                  <div class="min-w-0">
                    <span class="block truncate">{sample.front}</span>
                    <span class="block truncate text-ink-secondary">{sample.back}</span>
                  </div>
                  {#if sample.directions.length > 1}
                    <span class={value}>{sample.directions.length} cards</span>
                  {/if}
                </div>
              {/each}
            </div>
          {/if}
        </div>
      {:else}
        <div class={pickerGroup}>
          <label
            class={[
              row,
              "min-h-cell-two-line", // reading's two lines don't move what's below
              "focus-within:outline-2 focus-within:-outline-offset-2 focus-within:outline-ink",
              reading ? "cursor-default" : "cursor-pointer hover:bg-ink/4",
            ]}
            aria-busy={reading}
          >
            <input
              type="file"
              accept=".apkg,.colpkg"
              class="sr-only"
              data-testid="import.file"
              disabled={reading}
              onchange={picked}
            />
            {#if reading && store.file}
              <div class="min-w-0">
                {@render fileName(store.file.name)}
                <small class="block text-footnote text-ink-secondary">Reading… Large files can take a minute.</small>
              </div>
              <span class="{spinner} text-ink-secondary" aria-hidden="true"></span>
            {:else}
              Choose File…
            {/if}
          </label>
        </div>
        {#if store.error}
          <p class={alert} role="alert" tabindex="-1" data-testid="import.error" {@attach focus}>{store.error}</p>
        {:else}
          <p class={footnote}>An .apkg or .colpkg file exported from Anki.</p>
        {/if}

        <h3 class={groupTitle}>In Anki</h3>
        <ol class="mx-4 grid list-decimal gap-1.5 pl-5 text-subheadline text-pretty text-ink-secondary">
          <li>Choose <span class="text-ink">File › Export</span>.</li>
          <li>
            Pick <span class="text-ink">Anki Deck Package</span> (one deck) or
            <span class="text-ink">Anki Collection Package</span> (everything).
          </li>
          <li>
            Tick <span class="text-ink">Include scheduling information</span>. Untick
            <span class="text-ink">Include media</span>.
          </li>
          <li>Export, then choose the file here.</li>
        </ol>
        <p class={footnote}>Cloze notes, images, audio and tags don't come over yet. The report shows what will.</p>
      {/if}
    </div>
  </div>
  {#if confirmable && store.report}
    <!-- The confirm bar (macOS/iOS sheet pattern): always in view, whatever the report's length. -->
    <div class={["shrink-0 border-t border-hairline bg-surface pt-3 pb-4", wide ? "px-6" : "px-4"]}>
      <div class={["max-w-measure", !wide && "mx-auto"]}>
        <button
          type="button"
          class={[
            "flex h-11 w-full items-center justify-center gap-2 rounded-row bg-ink text-body font-semibold text-background focus-ring",
            importing ? "cursor-default" : "cursor-pointer hover:bg-ink/85",
          ]}
          disabled={importing}
          aria-busy={importing}
          data-testid="import.confirm"
          onclick={() => store.confirm()}
        >
          {#if importing}
            <span class={spinner} aria-hidden="true"></span>Importing…
          {:else}
            {confirmLabel(store.report)}
          {/if}
        </button>
        {#if store.importError}
          <p class={alert} role="alert" tabindex="-1" data-testid="import.error" {@attach focus}>
            {store.importError}
          </p>
        {:else}
          <p class="mx-4 mt-2 text-center text-footnote text-ink-secondary">
            Nothing changes in your deck until you import.
          </p>
        {/if}
      </div>
    </div>
  {/if}
</Sheet>
