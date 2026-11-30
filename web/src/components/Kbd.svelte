<script lang="ts">
  import type { Snippet } from "svelte";

  let { children }: { children: Snippet } = $props();
</script>

<kbd
  class="inline-block h-4.5 min-w-4.5 rounded-key px-1.25 text-center font-sans leading-4.25 ring-1 ring-ink/16 ring-inset"
>
  {@render children()}
</kbd>
