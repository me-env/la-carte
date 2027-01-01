<script lang="ts">
  import { resultText } from "../lib/placeMap";
  import { linesLabel, metrics, placeLines, stripLabel, stripRows } from "../lib/transit";
  import { mapLabel } from "../lib/transitMap";
  import type { Card, NetworkMap } from "../lib/types";
  import AskedName from "./AskedName.svelte";
  import LineRoundel from "./LineRoundel.svelte";
  import MapCardStage from "./MapCardStage.svelte";
  import PlaceMap from "./PlaceMap.svelte";
  import StationMap from "./StationMap.svelte";

  // A station card's face (spec 039 ACs 17–22, "Design notes"). `neighbours`: the line strip in a fixed 340 px column
  // (the stroke sits at the same x on every card): the roundel heading one stroke, "↑ from" and "↓ to" in quiet text
  // at its ends, every stop's dot on it, the hidden stop as "?" until revealed (its row reserves the name's room, so
  // nothing moves). `lines`: the station's name over one roundel per line, empty until revealed.
  // The line colours are SVG attributes (data, not tokens); the SVG sizes come from `metrics`, the boxes from the
  // classes: stop rows min-h-14 (56 px; 48 from md, so a 5-stop strip fits Study's 600 px column), termini rows
  // min-h-11 (44), the dot column w-9 (36). The map cards share one stage (`MapCardStage`, spec 061): title, map,
  // answer. `map` (spec 049): either question on a small map of the area; asking the lines, the name and its roundels in
  // the title, asking the station, the "?" (then the name) in the title's name row; no inline edit (CardFace), the Study
  // menu carries the map's attribution. A map card without its `map` falls back to the card's text sides. `place` (spec
  // 051): the name and its filled roundels, the network's map at the stage's full width, fading to the paper on all sides
  // (specs 057, 061), the result line's row under it (reserved on both faces); while the map loads a spinner, on failure
  // "Try again". A tap on a dot answers at once (it never pends). A `map` card asking for the station with `map.zoom`
  // (spec 052): once the network's map is loaded, the place map in the map card's frame, started on the card's window, a
  // tap on it reveals; until then (or on failure, or without `zoom`) 049's static map.
  let {
    card,
    revealed,
    place,
  }: {
    card: Card;
    revealed: boolean;
    /** The card's network map (a place card's, or a station map card's with `zoom`) and a place card's pick, from
     *  Study's store. */
    place?: {
      map: NetworkMap | undefined;
      failed: boolean;
      pick: string | null;
      onSelect: (name: string) => void;
      onRetry: () => void;
      /** A tap on a station map card's map. */
      onReveal: () => void;
    };
  } = $props();

  const transit = $derived(card.transit!);
  const color = $derived(transit.line?.color);
  const name = $derived(card.fields.name ?? "");
</script>

<!-- The dot column of one row: the stroke above and/or below the middle, and a dot of `dot` px (none when 0). -->
{#snippet column(above: boolean, below: boolean, dot: number)}
  <div class="relative w-9 shrink-0 self-stretch" aria-hidden="true">
    <!-- One segment per row: from 1 px into the row above (so two rows never leave a seam at any pixel ratio) or the
         middle, down to the bottom or the middle. -->
    <svg class="absolute inset-0 size-full overflow-visible">
      {#if above || below}
        <line
          x1="50%"
          x2="50%"
          y1={above ? "-1" : "50%"}
          y2={below ? "100%" : "50%"}
          stroke={color}
          stroke-width={metrics.stroke}
        />
      {/if}
      {#if dot > 0}
        <circle
          class="fill-background"
          cx="50%"
          cy="50%"
          r={(dot - metrics.ring) / 2}
          stroke={color}
          stroke-width={metrics.ring}
        />
      {/if}
    </svg>
  </div>
{/snippet}

<!-- A terminus row: the stroke through the whole `from` row; into the `to` row, down to its label's centre line. -->
{#snippet terminus(text: string, below: boolean, testid: string)}
  <div class="flex min-h-11 items-center gap-4">
    {@render column(true, below, 0)}
    <span class="min-w-0 py-1 text-subheadline text-ink-receded" data-testid={testid}>{text}</span>
  </div>
{/snippet}

<!-- The lines card's block: the station's name over one roundel per line, 28 px apart (039). -->
{#snippet linesBlock()}
  <div
    class="flex flex-col items-center gap-7"
    role="group"
    aria-label={linesLabel(name, transit.lines, revealed)}
    data-testid="study.lines"
  >
    {@render linesName()}
    {@render linesRoundels()}
  </div>
{/snippet}

{#snippet linesName()}
  <p
    class={[
      "text-center text-card-1 font-medium tracking-title text-balance card-wrap",
      revealed ? "text-ink-receded" : "text-ink",
    ]}
    data-testid="study.lines.station"
  >
    {name}
  </p>
{/snippet}

<!-- A place card's "and other lines" mark (spec 064 design note): a bare "+", no ring or fill, so it never reads as a
     roundel; title 3 (iOS's size; the note's text-xl is not a token here), a 28 px box centred on the 44 px roundel's middle. -->
{#snippet moreLines(testid?: string)}
  <span
    class="grid size-7 place-items-center text-title3 font-semibold text-ink-receded"
    role="img"
    aria-label="and other lines"
    data-testid={testid}
  >
    +
  </span>
{/snippet}

{#snippet linesRoundels()}
  {#key revealed}
    <div
      class={["flex flex-wrap justify-center gap-2", revealed && "animate-fade-in"]}
      data-testid={revealed ? "study.back" : undefined}
    >
      <!-- Before reveal every roundel is the same 44 px circle, centred in the filled roundel's slot (a capsule
             for "bis"), so nothing moves on reveal. -->
      {#each transit.lines as line (line.line)}
        <LineRoundel {line} empty={!revealed} size={44} testid="study.lines.roundel" />
      {/each}
    </div>
  {/key}
{/snippet}

<!-- A station map's question in the title's name row (spec 061 N3): "?", then the name in ink, cross-fading in the same
     cell (a plain swap under Reduce Motion). -->
{#snippet stationName()}
  <AskedName {name} {revealed} testid="study.map.answer" />
{/snippet}

{#if transit.angle === "place" && transit.place && place}
  {@const station = transit.place}
  {@const result = place.map && revealed ? resultText(place.map, station.station, place.pick) : ""}
  <MapCardStage>
    {#snippet nameRow()}
      <p
        class={[
          "text-center text-card-1 font-medium tracking-title text-balance card-wrap transition-colors",
          revealed ? "text-ink-receded" : "text-ink",
        ]}
        data-testid="study.place.station"
      >
        {name}
      </p>
    {/snippet}
    {#snippet badgeRow()}
      <!-- Spec 064: hidden, the first line and a bare "+" when there are others; revealed, every line. Both rows share
           one grid cell and cross-fade on opacity (nothing slides); a single line shows the same row on both faces. -->
      {@const front = placeLines(transit.lines, false)}
      {@const row = placeLines(transit.lines, revealed)}
      <div class="grid" role="group" aria-label="Lines">
        {#if revealed && front.more}
          <div
            class="col-start-1 row-start-1 flex animate-fade-out flex-wrap items-center justify-center gap-2 opacity-0"
            aria-hidden="true"
          >
            {#each front.shown as line (line.line)}
              <LineRoundel {line} size={44} />
            {/each}
            {@render moreLines()}
          </div>
        {/if}
        <div
          class={[
            "col-start-1 row-start-1 flex flex-wrap items-center justify-center gap-2",
            revealed && front.more && "animate-fade-in",
          ]}
        >
          {#each row.shown as line (line.line)}
            <LineRoundel {line} size={44} testid="study.lines.roundel" />
          {/each}
          {#if row.more}
            {@render moreLines("study.lines.more")}
          {/if}
        </div>
      </div>
    {/snippet}
    {#snippet map()}
      <!-- No border: the map fades into the paper (`edge="place"`), so the card's tint shows through it. -->
      {#if place.map}
        {#key card.id}
          <PlaceMap
            map={place.map}
            station={station.station}
            hiddenPlaces={station.hidden_places}
            pick={place.pick}
            {revealed}
            onSelect={place.onSelect}
            edge="place"
          />
        {/key}
      {:else if place.failed}
        <div class="absolute inset-0 grid place-content-center justify-items-center gap-3 p-4 text-center">
          <p class="text-footnote text-ink-secondary">Couldn't load the map.</p>
          <button
            type="button"
            class="min-h-11 cursor-pointer rounded-row px-4 text-subheadline ring-1 ring-ink/16 focus-ring hover:bg-hairline"
            data-testid="study.place.retry"
            onclick={(event) => {
              event.stopPropagation();
              place.onRetry();
            }}
          >
            Try again
          </button>
        </div>
      {:else}
        <div class="absolute inset-0 grid place-items-center" data-testid="study.place.loading" role="status">
          <span
            class="size-6 animate-spin rounded-full border-2 border-ink-secondary border-t-transparent motion-reduce:animate-pulse-mark"
            aria-label="Loading the map"
          ></span>
        </div>
      {/if}
    {/snippet}
    {#snippet answer()}
      <!-- One line, reserved on both faces, so nothing moves on reveal: "Right", "You picked …", or empty. -->
      <p class="grid text-center text-subheadline" data-testid={revealed ? "study.back" : undefined}>
        <span class="invisible col-start-1 row-start-1" aria-hidden="true">Right</span>
        {#if revealed}
          <span
            class={["col-start-1 row-start-1 animate-fade-in", result === "Right" ? "text-ink" : "text-ink-secondary"]}
            data-testid="study.place.result"
          >
            {result}
          </span>
        {/if}
      </p>
    {/snippet}
  </MapCardStage>
{:else if transit.angle === "map" && transit.map}
  <!-- A station map (spec 049): the lines ask titled by the name and its roundels (filled on reveal); the station ask
       with the "?", then the name, under the map. -->
  {@const stationMap = transit.map}
  {@const zoom = stationMap.ask === "station" ? stationMap.zoom : null}
  {@const network = zoom ? place?.map : undefined}
  {@const target = stationMap.stations[0]?.name ?? null}
  {@const onNetwork = !!(zoom && network && target !== null && network.stations.some((s) => s.name === target))}
  <MapCardStage
    square={onNetwork ? undefined : stationMap.ask === "lines" ? "bottom" : "top"}
    nameRow={stationMap.ask === "lines" ? linesName : stationName}
    badgeRow={stationMap.ask === "lines" ? linesRoundels : undefined}
    group={stationMap.ask === "lines"
      ? { label: linesLabel(name, transit.lines, revealed), testid: "study.lines" }
      : undefined}
  >
    {#snippet map()}
      {#if zoom && network && onNetwork}
        <!-- 052: the network's map in the map card's frame, no border: its drawing fades over its outer 40 px
             (`edge="station"`). -->
        {#key card.id}
          <PlaceMap
            map={network}
            hiddenPlaces={zoom.hidden_places}
            {target}
            halfWidth={zoom.half_width}
            names={stationMap.stations.slice(1).flatMap((s) => (s.name === null ? [] : [s.name]))}
            lines={stationMap.lines}
            frozen={revealed}
            onmaptap={place?.onReveal}
            testid="study.map"
            label={mapLabel(stationMap, revealed)}
            edge="station"
          />
        {/key}
      {:else}
        <!-- 049's static square (`square`): the frame's shorter side; a lines map's bottom-aligned, the title on it (061
             N10, N14), a station ask's (052's fallback included) at the frame's top, where the network map's starts. -->
        <StationMap map={stationMap} {revealed} />
      {/if}
    {/snippet}
  </MapCardStage>
{:else}
  <div
    class={["mx-auto w-full", transit.angle === "neighbours" ? "max-w-strip" : "max-w-card"]}
    data-testid="study.front"
  >
    {#if transit.angle === "lines"}
      {@render linesBlock()}
    {:else if transit.angle === "neighbours"}
      <div role="group" aria-label={stripLabel(transit, revealed)} data-testid="study.strip">
        <!-- With a `from`, the stroke starts at the roundel's bottom edge; without, 8 px lower, at the first dot. -->
        <div class={["flex w-9 justify-center", transit.from === null && "pb-2"]}>
          {#if transit.line}
            <LineRoundel line={transit.line} testid="study.strip.roundel" />
          {/if}
        </div>
        {#if transit.from !== null}
          {@render terminus(`↑ ${transit.from}`, true, "study.strip.from")}
        {/if}
        {#each stripRows(transit) as row, index (index)}
          <div class="flex min-h-14 items-center gap-4 md:min-h-12">
            {@render column(row.strokeAbove, row.strokeBelow, row.isHidden ? metrics.hiddenDot : metrics.dot)}
            {#if row.isHidden}
              <!-- "?" and the name share one cell, so the row has the larger one's size before and after. On reveal they
                 cross-fade: the name fades in while a copy of "?" fades out over it. -->
              <span class="grid min-w-0 py-2 font-medium text-ink">
                <span class="invisible col-start-1 row-start-1 text-card-3" aria-hidden="true">{row.name}</span>
                <span class="invisible col-start-1 row-start-1 text-card-1" aria-hidden="true">?</span>
                {#if revealed}
                  <span
                    class="col-start-1 row-start-1 animate-fade-out self-center text-card-1 opacity-0"
                    aria-hidden="true"
                  >
                    ?
                  </span>
                {/if}
                <span class="col-start-1 row-start-1 self-center" data-testid="study.strip.hidden">
                  {#if revealed}
                    <span class="block animate-fade-in text-card-3" data-testid="study.back">{row.name}</span>
                  {:else}
                    <span class="text-card-1">?</span>
                  {/if}
                </span>
              </span>
            {:else}
              <span class="min-w-0 py-2 text-title3 text-ink-receded" data-testid="study.strip.stop">{row.name}</span>
            {/if}
          </div>
        {/each}
        {#if transit.to !== null}
          {@render terminus(`↓ ${transit.to}`, false, "study.strip.to")}
        {/if}
      </div>
    {:else}
      <!-- A map card the server sent no map for: its plain-text sides, read-only (iOS `stationWithoutStrip`). The back
         is laid out before reveal, so nothing moves. -->
      <div class="flex flex-col items-center gap-4 text-center font-medium">
        <p class={["text-card-3 text-balance card-wrap", revealed ? "text-ink-receded" : "text-ink"]}>{card.front}</p>
        <p
          class={["text-card-3 text-balance card-wrap text-ink", !revealed && "invisible"]}
          aria-hidden={!revealed}
          data-testid={revealed ? "study.back" : undefined}
        >
          {card.back}
        </p>
      </div>
    {/if}
  </div>
{/if}
