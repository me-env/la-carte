<script lang="ts">
  import type { Snippet } from "svelte";

  // Every map card's stage (spec 061 N1–N3, N6, N12, N14): one block, centred in the stage (`content-center-safe`: a
  // stage too short for it, the map at its 240 px floor, starts it at the top and scrolls, so the name row never slides
  // up under the bar), 16 px under it and, at phone width only (under `md`, the study layout's breakpoint), 6 px of
  // headroom over it (N12 amended: the bar's ink 43 px over the name's on a 390 × 844 phone, the 6 px taken from the
  // map; desktop keeps Rev 2's table). The title box keeps every card's worst-case height (name row + 16 + a 44 px
  // roundel row + 24), its content bottom-aligned to the map (N10): the name row (one card-1 line at the card scale,
  // N11; the text bottom-aligned so a wrapped name grows upward), then, only on a card with badges (on both faces, so
  // nothing moves on reveal), 16 and the badge row; 24 to the map. The map: the stage's full width (out of its 24 px
  // inset), as tall as the stage leaves up to the map card's cap (`grid-rows-map-card`); its content fills the slot
  // (`absolute inset-0`) or centres itself in it. A `square` map (049's static square) is the frame's shorter side
  // (`map-square`, the frame a size container, `map-band`): at the frame's bottom on a lines map, the title box riding
  // down on it (N14); at its top on a station ask, so a 052 card's fallback square has the network map's title and
  // frame top (nothing jumps when the map arrives). The answer box: 24, one result line.
  // Every card has the same block, so the map's frame and the result line sit at the same y on all four. `group` makes
  // the title box one labelled group (a lines map's name and roundels).
  let {
    nameRow,
    badgeRow,
    map,
    answer,
    group,
    square,
  }: {
    nameRow?: Snippet;
    badgeRow?: Snippet;
    map: Snippet;
    answer?: Snippet;
    group?: { label: string; testid: string };
    square?: "bottom" | "top";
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
  class="mx-auto grid min-h-0 w-full grid-rows-map-card content-center-safe self-stretch pt-1.5 pb-4 md:pt-0"
  data-testid="study.front"
>
  {#if square === "bottom"}
    <!-- The title box overflows the frame's top into the title row, on the square (`justify-end`). -->
    <div class="map-band row-start-2 -mx-6 flex min-h-0 flex-col items-center justify-end">
      <div class="self-stretch px-6">{@render titleBox()}</div>
      <div class="map-square">{@render map()}</div>
    </div>
  {:else if square === "top"}
    {@render titleBox()}
    <div class="map-band -mx-6 flex min-h-0 justify-center"><div class="map-square">{@render map()}</div></div>
  {:else}
    {@render titleBox()}
    <div class="relative -mx-6 min-h-0">{@render map()}</div>
  {/if}
  <div class="pt-6">{@render answer?.()}</div>
</div>
