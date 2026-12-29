<script lang="ts">
  import type { Snippet } from "svelte";

  // Every map card's stage (spec 061 N1–N3, N6, N12, N14): one block, centred in the stage (`content-center-safe`: a
  // stage too short for it, the map at its 240 px floor, starts it at the top and scrolls, so the name row never slides
  // up under the bar), 16 px under it. The title box keeps every card's worst-case height (name row + 16 + a 44 px
  // roundel row + 24), its content bottom-aligned to the map (N10): the name row (one card-1 line at the card scale,
  // N11; the text bottom-aligned so a wrapped name grows upward), then, only on a card with badges (on both faces, so
  // nothing moves on reveal), 16 and the badge row; 24 to the map. The map: the stage's full width (out of its 24 px
  // inset), as tall as the stage leaves up to the map card's cap (`grid-rows-map-card`); its content fills the slot
  // (`absolute inset-0`) or centres itself in it. A `square` map (049's static square) is the frame's shorter side
  // (`map-square`), at the frame's bottom, the title box riding down on it (N14). The answer box: 24, one result line.
  // Every card has the same block, so the map's frame and the result line sit at the same y on all four. `group` makes
  // the title box one labelled group (a lines map's name and roundels).
  let {
    nameRow,
    badgeRow,
    map,
    answer,
    group,
    square = false,
  }: {
    nameRow?: Snippet;
    badgeRow?: Snippet;
    map: Snippet;
    answer?: Snippet;
    group?: { label: string; testid: string };
    square?: boolean;
  } = $props();
</script>

{#snippet titleBox()}
  <div
    class="flex h-map-title shrink-0 flex-col justify-end gap-4 pb-6"
    role={group ? "group" : undefined}
    aria-label={group?.label}
    data-testid={group?.testid}
  >
    <div class="flex h-map-name flex-col justify-end">{@render nameRow?.()}</div>
    {#if badgeRow}
      <div class="flex h-11 flex-wrap justify-center gap-2">{@render badgeRow()}</div>
    {/if}
  </div>
{/snippet}

<!-- min-h-0: the stage's row never grows to the map card's content, so the map shrinks in a short stage. -->
<div
  class="mx-auto grid min-h-0 w-full grid-rows-map-card content-center-safe self-stretch pb-4"
  data-testid="study.front"
>
  {#if square}
    <div class="row-span-2 flex min-h-0 flex-col justify-end">
      {@render titleBox()}
      <div class="-mx-6 flex justify-center"><div class="map-square">{@render map()}</div></div>
    </div>
  {:else}
    {@render titleBox()}
    <div class="relative -mx-6 min-h-0">{@render map()}</div>
  {/if}
  <div class="pt-6">{@render answer?.()}</div>
</div>
