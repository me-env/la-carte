<script lang="ts">
  import { modifierKey } from "../lib/keys";
  import IconButton from "./IconButton.svelte";
  import Kbd from "./Kbd.svelte";
  import { closeOnBackdrop, modal } from "./modal";

  // The `?` sheet: web-app.md §4's keys; from 1024 px (`wide`) also §14.10's, with this platform's modifier only.
  let { open, wide = false, onClose }: { open: boolean; wide?: boolean; onClose: () => void } = $props();

  type Row = { keys: string[]; action: string };
  const study: Row[] = [
    { keys: ["Space", "Enter"], action: "Show answer" },
    { keys: ["1", "←"], action: "Forgot" },
    { keys: ["2", "↓"], action: "Hard" },
    { keys: ["3", "→"], action: "Got it" },
    { keys: ["4", "↑"], action: "Easy" },
    { keys: ["E"], action: "Edit the card's text" },
    { keys: ["R"], action: "Report or ask about the card" },
    { keys: ["B"], action: "Previous card" },
  ];
  const modifier = modifierKey(platform());
  const rows: Row[] = $derived(
    wide
      ? [
          ...study,
          { keys: ["S"], action: "Study" },
          { keys: ["D"], action: "Cards" },
          { keys: ["/"], action: "Search the cards" },
          { keys: ["N"], action: "New card" },
          { keys: ["↑", "↓"], action: "Move in the cards list" },
          { keys: [`${modifier} S`, `${modifier} Enter`], action: "Save the card" },
          { keys: ["Esc"], action: "Back to the list, or cancel" },
          { keys: ["?"], action: "Keyboard shortcuts" },
        ]
      : [
          ...study,
          { keys: ["D"], action: "Cards" },
          { keys: ["/"], action: "Search the cards" },
          { keys: ["N"], action: "New card" },
          { keys: ["⌘ Enter", "Ctrl Enter"], action: "Save the card" },
          { keys: ["Esc"], action: "Close or cancel" },
          { keys: ["?"], action: "Keyboard shortcuts" },
        ],
  );

  /** `navigator.userAgentData` is Chromium's only (not in TypeScript's DOM types yet). */
  function platform(): string {
    const data = (navigator as Navigator & { userAgentData?: { platform: string } }).userAgentData;
    return data?.platform ?? navigator.platform;
  }
</script>

<dialog
  class="size-full animate-sheet-in bg-background backdrop:bg-scrim motion-reduce:animate-fade-in md:h-fit md:max-h-sheet-max md:max-w-measure md:rounded-sheet md:shadow-sheet"
  aria-labelledby="shortcuts-title"
  data-testid="study.shortcuts"
  {@attach modal(open)}
  onclose={onClose}
  onclick={(event) => closeOnBackdrop(event, onClose)}
>
  <div class="flex size-full flex-col safe-area md:h-auto">
    <header class="flex items-center justify-between gap-2 p-4">
      <IconButton icon="xmark" label="Close" testid="study.shortcuts.close" onclick={onClose} />
      <h2 id="shortcuts-title" class="text-body font-semibold">Keyboard shortcuts</h2>
      <span class="size-11"></span>
    </header>
    <div class="min-h-0 flex-1 overflow-y-auto px-4 pb-10">
      <ul class="separators-inset mx-auto max-w-measure overflow-hidden rounded-row bg-surface ring-1 ring-hairline">
        {#each rows as row (row.action)}
          <li class="flex min-h-11 w-full items-center justify-between gap-4 px-4 py-2.75 text-left">
            <span>{row.action}</span>
            <span class="inline-flex items-center gap-1.5 text-footnote text-ink-secondary">
              {#each row.keys as key (key)}
                <Kbd wide>{key}</Kbd>
              {/each}
            </span>
          </li>
        {/each}
      </ul>
    </div>
  </div>
</dialog>
