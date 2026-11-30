<script lang="ts">
  import type { Snippet } from "svelte";

  // `wide`: the shortcuts sheet's caps, 24 px at least so single glyphs (arrows, digits) line up.
  let { wide = false, children }: { wide?: boolean; children: Snippet } = $props();
</script>

<kbd
  class={[
    "inline-block h-4.5 rounded-key px-1.25 text-center font-sans leading-4.25 ring-1 ring-ink/16 ring-inset",
    wide ? "min-w-6" : "min-w-4.5",
  ]}
>
  {@render children()}
</kbd>
