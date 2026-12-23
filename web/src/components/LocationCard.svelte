<script lang="ts">
  import { pinDistanceKm, resultLine } from "../lib/geoMap";
  import type { Point } from "../lib/transitMap";
  import type { AreaMap, Card, Geo } from "../lib/types";
  import GeoMap from "./GeoMap.svelte";

  // A location card's face (spec 056), in 054 revision 3's place-card layout: the name (place it) over a fixed 470 px
  // borderless map running the stage's full width (out of its 24 px inset; Study widens the stage to the whole content
  // width from md) and fading to the paper on all four sides (design notes revision 2; a short window scrolls), the pair centred in the stage and lifted 8 px (the flex-1 bands above and below);
  // the answer row hangs 24 px under the map, out of the pair's layout, so nothing moves on reveal. Place it: the
  // result line ("Right", "Close · 34 km away", "340 km away"; empty without a pin). Name it: the map alone (the marker
  // asks the question), then the name in the answer row. While the map loads a spinner, on failure "Try again"; no sea
  // until it is loaded. Study owns the pending state (the inhale; the tint under Reduce Motion).
  let {
    card,
    geo,
    revealed,
    map,
    failed,
    pin,
    onPin,
    onPinTap,
    onRetry,
  }: {
    card: Card;
    geo: Geo;
    revealed: boolean;
    map: AreaMap | undefined;
    failed: boolean;
    pin: Point | null;
    onPin: (point: Point) => void;
    onPinTap: () => void;
    onRetry: () => void;
  } = $props();

  const name = $derived(card.fields.name ?? "");
  const result = $derived(map && pin && geo.angle === "place" ? resultLine(map, pinDistanceKm(map, geo, pin)) : null);
</script>

<div class="mx-auto flex w-full flex-col self-stretch" data-testid="study.front">
  <div class="flex-1"></div>
  {#if geo.angle === "place"}
    <p
      class={[
        "mx-auto mb-6 w-full max-w-measure text-center text-card-1 font-medium tracking-title text-balance card-wrap transition-colors",
        revealed ? "text-ink-receded" : "text-ink",
      ]}
      data-testid="study.geo.name"
    >
      {name}
    </p>
  {/if}
  <div class="relative -mx-6 h-place-map shrink-0">
    <!-- Two nested masks, one per axis (no mask-composite: WebKit ignores it). -->
    <div class={["absolute inset-0 map-fade-y", map?.id === "paris" && "md:map-fade-top-long"]}>
      <div class="absolute inset-0 map-fade-x">
        {#if map}
          {#key card.id}
            <GeoMap {map} {geo} {name} {pin} {revealed} {onPin} {onPinTap} />
          {/key}
        {:else if failed}
          <div class="absolute inset-0 grid place-content-center justify-items-center gap-3 p-4 text-center">
            <p class="text-footnote text-ink-secondary">Couldn't load the map.</p>
            <button
              type="button"
              class="min-h-11 cursor-pointer rounded-row px-4 text-subheadline ring-1 ring-ink/16 focus-ring hover:bg-hairline"
              data-testid="study.geo.retry"
              onclick={(event) => {
                event.stopPropagation();
                onRetry();
              }}
            >
              Try again
            </button>
          </div>
        {:else}
          <div class="absolute inset-0 grid place-items-center" data-testid="study.geo.loading" role="status">
            <span
              class="size-6 animate-spin rounded-full border-2 border-ink-secondary border-t-transparent motion-reduce:animate-pulse-mark"
              aria-label="Loading the map"
            ></span>
          </div>
        {/if}
      </div>
    </div>
    <!-- The answer row: 24 px under the map, the same place in every revealed state. -->
    {#if revealed}
      <div
        class="absolute inset-x-0 top-full mx-auto mt-6 flex max-w-measure animate-fade-in flex-col items-center px-6 text-center"
      >
        {#if geo.angle === "place"}
          <p class="text-subheadline" data-testid="study.back">
            <span data-testid="study.geo.result">
              {#if result}<span class="text-ink">{result.ink}</span><span class="text-ink-secondary">
                  {result.secondary}
                </span>{/if}
            </span>
          </p>
        {:else}
          <p class="line-clamp-2 text-title2 text-balance card-wrap text-ink" data-testid="study.back">{name}</p>
        {/if}
      </div>
    {/if}
  </div>
  <div class="flex-1 pb-4"></div>
</div>
