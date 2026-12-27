<script lang="ts">
  import { pinDistanceKm, resultLine } from "../lib/geoMap";
  import type { Point } from "../lib/transitMap";
  import type { AreaMap, Card, Geo } from "../lib/types";
  import AskedName from "./AskedName.svelte";
  import GeoMap from "./GeoMap.svelte";
  import MapCardStage from "./MapCardStage.svelte";

  // A location card's face (spec 056) on the map cards' stage (`MapCardStage`, spec 061): the name (place it) or "?"
  // (name it, then the name, cross-fading; a plain swap under Reduce Motion) in the title's name row, over a borderless
  // map in the study column and fading to the paper over 40 px on all four sides, the result line under it, reserved
  // so nothing moves on reveal ("Right", "Close · 34 km away", "340 km away"; empty without a pin). While the map loads
  // a spinner, on failure "Try again"; no sea until it is loaded. Study owns the pending state (the inhale; the tint
  // under Reduce Motion).
  let {
    card,
    geo,
    revealed,
    map: areaMap,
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
  const result = $derived(
    areaMap && pin && geo.angle === "place" ? resultLine(areaMap, pinDistanceKm(areaMap, geo, pin)) : null,
  );
</script>

<MapCardStage nameRow={geo.angle === "place" ? placeName : askName} {answer}>
  {#snippet map()}
    <!-- Two nested masks, one per axis (no mask-composite: WebKit ignores it). -->
    <div class="absolute inset-0 map-fade-y">
      <div class="absolute inset-0 map-fade-x">
        {#if areaMap}
          {#key card.id}
            <GeoMap map={areaMap} {geo} {name} {pin} {revealed} {onPin} {onPinTap} />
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
  {/snippet}
</MapCardStage>

{#snippet placeName()}
  <p
    class={[
      "text-center text-card-1 font-medium tracking-title text-balance card-wrap transition-colors",
      revealed ? "text-ink-receded" : "text-ink",
    ]}
    data-testid="study.geo.name"
  >
    {name}
  </p>
{/snippet}

<!-- Name it: "?", then the name in ink in the same cell. -->
{#snippet askName()}
  <AskedName {name} {revealed} />
{/snippet}

<!-- Place it: the result line, the same place in every revealed state. -->
{#snippet answer()}
  {#if revealed && geo.angle === "place"}
    <p class="animate-fade-in text-center text-subheadline" data-testid="study.back">
      <span data-testid="study.geo.result">
        {#if result}<span class="text-ink">{result.ink}</span><span class="text-ink-secondary">
            {result.secondary}
          </span>{/if}
      </span>
    </p>
  {/if}
{/snippet}
