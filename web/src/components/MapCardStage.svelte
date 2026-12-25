<script lang="ts">
  import type { Snippet } from "svelte";

  // Every map card's stage (spec 061): title, map, answer. The map is the stage's full width (out of its 24 px inset)
  // and the map card's height (`grid-rows-map-card`); the title hangs 24 px above it, the answer 24 px below it, in two
  // rows that share what the map leaves, so the map sits at the same height on every map card (the stage's centre,
  // lifted 8 px by the 16 px under the rows) and a longer title or answer never moves it. The map's own content fills
  // the slot (`absolute inset-0`) or centres itself in it.
  let { title, map, answer }: { title?: Snippet; map: Snippet; answer?: Snippet } = $props();
</script>

<!-- min-h-0: the stage's row never grows to the map card's content, so the rows shrink in a short stage. -->
<div class="mx-auto grid min-h-0 w-full grid-rows-map-card self-stretch pb-4 map-card-type" data-testid="study.front">
  <div class="self-end pb-6">{@render title?.()}</div>
  <div class="relative -mx-6 min-h-0">{@render map()}</div>
  <div class="self-start pt-6">{@render answer?.()}</div>
</div>
