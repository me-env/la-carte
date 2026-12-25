<script lang="ts">
  import type { Snippet } from "svelte";

  // Every map card's stage (spec 061 N1–N3, N6): one block of fixed heights, centred in the stage
  // (`content-center-safe`: a stage too short for it, the map at its 240 px floor, starts it at the top and scrolls, so
  // the name row never slides up under the bar) and lifted 8 px by the 16 px under it. The title box: the name row (one
  // card-1 line, the text bottom-aligned so a wrapped name grows upward), 16, the badge row (one 44 px roundel row, kept
  // when empty), 24. The map: the stage's full width (out of its 24 px inset), the map card's height
  // (`grid-rows-map-card`); its content fills the slot (`absolute inset-0`) or centres itself in it. The answer box: 24,
  // one result line. Every card has the same block, so the name, the badges, the map and the result line sit at the
  // same y on all four. `group` makes the title box one labelled group (a lines map's name and roundels).
  let {
    nameRow,
    badgeRow,
    map,
    answer,
    group,
  }: {
    nameRow?: Snippet;
    badgeRow?: Snippet;
    map: Snippet;
    answer?: Snippet;
    group?: { label: string; testid: string };
  } = $props();
</script>

<!-- min-h-0: the stage's row never grows to the map card's content, so the map shrinks in a short stage. -->
<div
  class="mx-auto grid min-h-0 w-full grid-rows-map-card content-center-safe self-stretch pb-4 map-card-type"
  data-testid="study.front"
>
  <div
    class="flex flex-col pb-6"
    role={group ? "group" : undefined}
    aria-label={group?.label}
    data-testid={group?.testid}
  >
    <div class="flex h-map-name flex-col justify-end">{@render nameRow?.()}</div>
    <div class="mt-4 flex h-11 flex-wrap justify-center gap-2">{@render badgeRow?.()}</div>
  </div>
  <div class="relative -mx-6 min-h-0">{@render map()}</div>
  <div class="pt-6">{@render answer?.()}</div>
</div>
