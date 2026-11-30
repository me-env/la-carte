<script lang="ts">
  import { displayablePhoto } from "../lib/photo";
  import { directionsText, queueLabel } from "../lib/queueLabel";
  import type { Note } from "../lib/types";

  // One note in Cards (web-app.md §5, specs 014c, 028): the meta line (queue label, "N directions"), the key field
  // in ink and the other in secondary ink, one line each; a person row leads with its 44 px photo. Click opens the
  // editor; right-click or a long press opens the row's menu; Delete or Backspace deletes.
  let { note, onOpen, onMenu, onDelete }: { note: Note; onOpen: () => void; onMenu: () => void; onDelete: () => void } =
    $props();

  const isPerson = $derived(note.type === "person");
  const title = $derived(note.fields[isPerson ? "name" : "front"] ?? "");
  const subtitle = $derived(note.fields[isPerson ? "description" : "back"] ?? "");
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
      onMenu();
    }, longPress);
  }

  const endPress = () => clearTimeout(pressTimer);
</script>

{#snippet text()}
  <span class="block truncate text-ink">{title}</span>
  <span class="block truncate text-ink-secondary">{subtitle}</span>
{/snippet}

<button
  type="button"
  class="block w-full cursor-pointer rounded-row bg-surface px-4 py-3 text-left ring-1 ring-hairline focus-ring select-none hover:ring-ink/20"
  data-testid="deck.row.{note.id}"
  onclick={() => (pressed ? (pressed = false) : onOpen())}
  oncontextmenu={(event) => {
    event.preventDefault();
    endPress();
    onMenu();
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
  <span class="flex justify-between gap-4 text-footnote text-ink-secondary">
    <span data-testid="deck.row.{note.id}.due">{queueLabel(note, new Date())}</span>
    {#if directions}<span data-testid="deck.row.{note.id}.state">{directions}</span>{/if}
  </span>
  {#if isPerson}
    <span class="mt-1 flex items-center gap-3">
      {#if photo && photo !== failedPhoto}
        <img
          class="size-11 shrink-0 rounded-full bg-hairline object-cover"
          src={photo}
          alt=""
          data-testid="deck.row.{note.id}.photo"
          onerror={() => (failedPhoto = photo)}
        />
      {:else}
        <span class="size-11 shrink-0 rounded-full bg-hairline" data-testid="deck.row.{note.id}.photo"></span>
      {/if}
      <span class="min-w-0">{@render text()}</span>
    </span>
  {:else}
    {@render text()}
  {/if}
</button>
