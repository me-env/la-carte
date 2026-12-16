<script lang="ts">
  import { mapName } from "../lib/geoMap";
  import { displayablePhoto } from "../lib/photo";
  import { directionsText, queueLabel } from "../lib/queueLabel";
  import type { Note } from "../lib/types";

  // One note in Cards (web-app.md §5, specs 014c, 028): the meta line (queue label, "N directions"), the key field
  // in ink and the other in secondary ink, one line each (a station: its name, then its network, spec 039); a person
  // row leads with its 44 px photo. Click opens the editor; right-click or a long press opens the row's menu; Delete
  // or Backspace deletes. `wide` (from 1024 px, §14.7): a list-pane row, no box, the queue label beside the key field,
  // a 36 px photo; `selected` is the open note.
  let {
    note,
    wide = false,
    selected = false,
    onOpen,
    onMenu,
    onDelete,
  }: {
    note: Note;
    wide?: boolean;
    selected?: boolean;
    onOpen: () => void;
    onMenu: (event: MouseEvent | PointerEvent) => void;
    onDelete: () => void;
  } = $props();

  const isPerson = $derived(note.type === "person");
  /** The key field, then the other: front and back; a person's name and description; a station's name and network; a
   *  location's name and its map's display name (spec 056). */
  const [titleField, subtitleField] = $derived(
    (
      {
        basic: ["front", "back"],
        person: ["name", "description"],
        station: ["name", "network"],
        location: ["name", "map"],
      } as const
    )[note.type],
  );
  const title = $derived(note.fields[titleField] ?? "");
  const subtitle = $derived(
    note.type === "location" ? mapName(note.fields.map ?? "") : (note.fields[subtitleField] ?? ""),
  );
  const directions = $derived(directionsText(note));
  const photo = $derived(displayablePhoto(note.fields.photo, location.origin));
  /** The photo URL that failed to load: the placeholder until the note's photo changes. */
  let failedPhoto = $state<string | null>(null);

  /** A long press on a touch screen opens the menu, and the click that ends it doesn't open the editor. */
  const longPress = 500;
  let pressTimer: ReturnType<typeof setTimeout> | undefined;
  let pressed = false;

  function onpointerdown(event: PointerEvent) {
    pressed = false;
    if (event.pointerType !== "touch") return;
    pressTimer = setTimeout(() => {
      pressed = true;
      onMenu(event);
    }, longPress);
  }

  const endPress = () => clearTimeout(pressTimer);
</script>

{#snippet photoView(size: string)}
  {#if photo && photo !== failedPhoto}
    <img
      class="{size} shrink-0 rounded-full bg-hairline object-cover"
      src={photo}
      alt=""
      data-testid="deck.row.{note.id}.photo"
      onerror={() => (failedPhoto = photo)}
    />
  {:else}
    <span class="{size} shrink-0 rounded-full bg-hairline" data-testid="deck.row.{note.id}.photo"></span>
  {/if}
{/snippet}

{#snippet text()}
  <span class="block truncate text-ink">{title}</span>
  <span class="block truncate text-ink-secondary">{subtitle}</span>
{/snippet}

<button
  type="button"
  class={wide
    ? [
        "flex w-full cursor-pointer items-center gap-3 rounded-thumb px-3 py-2 text-left focus-ring select-none",
        selected ? "bg-ink/7" : "hover:bg-ink/4",
      ]
    : "block w-full cursor-pointer rounded-row bg-surface px-4 py-3 text-left ring-1 ring-hairline focus-ring select-none hover:ring-ink/20"}
  aria-current={wide && selected ? "true" : undefined}
  data-testid="deck.row.{note.id}"
  onclick={() => (pressed ? (pressed = false) : onOpen())}
  oncontextmenu={(event) => {
    event.preventDefault();
    endPress();
    onMenu(event);
  }}
  onkeydown={(event) => {
    if (event.key !== "Delete" && event.key !== "Backspace") return;
    event.preventDefault();
    onDelete();
  }}
  {onpointerdown}
  onpointerup={endPress}
  onpointercancel={endPress}
  onpointerleave={endPress}
>
  {#if wide}
    {#if isPerson}{@render photoView("size-9")}{/if}
    <span class="min-w-0 flex-1">
      <span class="flex items-baseline gap-3">
        <span class="min-w-0 flex-1 truncate text-subheadline font-medium text-ink">{title}</span>
        <span class="shrink-0 text-footnote text-ink-secondary" data-testid="deck.row.{note.id}.due">
          {queueLabel(note, new Date())}
        </span>
      </span>
      <span class="block truncate text-subheadline text-ink-secondary">{subtitle}</span>
    </span>
  {:else}
    <span class="flex justify-between gap-4 text-footnote text-ink-secondary">
      <span data-testid="deck.row.{note.id}.due">{queueLabel(note, new Date())}</span>
      {#if directions}<span data-testid="deck.row.{note.id}.state">{directions}</span>{/if}
    </span>
    {#if isPerson}
      <span class="mt-1 flex items-center gap-3">
        {@render photoView("size-11")}
        <span class="min-w-0">{@render text()}</span>
      </span>
    {:else}
      {@render text()}
    {/if}
  {/if}
</button>
