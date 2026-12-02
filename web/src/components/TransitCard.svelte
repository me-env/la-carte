<script lang="ts">
  import { linesLabel, metrics, stripLabel, stripRows } from "../lib/transit";
  import type { Card } from "../lib/types";
  import LineRoundel from "./LineRoundel.svelte";

  // A station card's face (spec 039 ACs 17–22, "Design notes"). `neighbours`: the line strip in a fixed 340 px column
  // (the stroke sits at the same x on every card): the roundel heading one stroke, "↑ from" and "↓ to" in quiet text
  // at its ends, every stop's dot on it, the hidden stop as "?" until revealed (its row reserves the name's room, so
  // nothing moves). `lines`: the station's name over one roundel per line, empty until revealed.
  // The line colours are SVG attributes (data, not tokens); the SVG sizes come from `metrics`, the boxes from the
  // classes: stop rows min-h-14 (56 px), termini rows min-h-11 (44), the dot column w-9 (36).
  let { card, revealed }: { card: Card; revealed: boolean } = $props();

  const transit = $derived(card.transit!);
  const color = $derived(transit.line?.color);
</script>

<!-- The dot column of one row: the stroke above and/or below the middle, and a dot of `dot` px (none when 0). -->
{#snippet column(above: boolean, below: boolean, dot: number)}
  <div class="relative w-9 shrink-0 self-stretch" aria-hidden="true">
    <!-- crispEdges: rows of fractional height would otherwise leave a faint seam where two segments meet. -->
    <svg class="absolute inset-0 size-full overflow-visible">
      {#if above}
        <line
          x1="50%"
          x2="50%"
          y1="0"
          y2="50%"
          stroke={color}
          stroke-width={metrics.stroke}
          shape-rendering="crispEdges"
        />
      {/if}
      {#if below}
        <line
          x1="50%"
          x2="50%"
          y1="50%"
          y2="100%"
          stroke={color}
          stroke-width={metrics.stroke}
          shape-rendering="crispEdges"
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

<div class={["mx-auto w-full", transit.angle === "lines" ? "max-w-card" : "max-w-strip"]} data-testid="study.front">
  {#if transit.angle === "lines"}
    {@const name = card.fields.name ?? ""}
    <div
      class="flex flex-col items-center gap-7"
      role="group"
      aria-label={linesLabel(name, transit.lines, revealed)}
      data-testid="study.lines"
    >
      <p
        class={[
          "text-center text-card-1 font-medium tracking-title text-balance card-wrap",
          revealed ? "text-ink-receded" : "text-ink",
        ]}
        data-testid="study.lines.station"
      >
        {name}
      </p>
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
    </div>
  {:else}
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
        <div class="flex min-h-14 items-center gap-4">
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
  {/if}
</div>
