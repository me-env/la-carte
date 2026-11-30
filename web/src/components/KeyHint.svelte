<script lang="ts">
  import type { Snippet } from "svelte";
  import Kbd from "./Kbd.svelte";

  // A key cap under the control it triggers: only with a keyboard and a fine pointer, from 600 px (keys:sm:).
  let { children }: { children: Snippet } = $props();
</script>

<span class="hidden text-footnote text-ink-secondary keys:sm:block" aria-hidden="true">
  <Kbd>{@render children()}</Kbd>
</span>
