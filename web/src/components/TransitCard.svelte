<script lang="ts">
  import { linesLabel, metrics, stripLabel, stripRows } from "../lib/transit";
  import type { Card } from "../lib/types";
  import LineRoundel from "./LineRoundel.svelte";

  // A station card's face (spec 039 ACs 17–22). `neighbours`: the line strip, the roundel on top, the termini in
  // quiet text, one stroke through every stop's dot, the hidden stop as "?" until revealed (its row reserves the
  // name's room, so nothing moves). `lines`: the station's name over one roundel per line, empty until revealed.
  // The line colours are SVG attributes (data, not tokens); sizes come from `metrics` and the classes below:
  // rows min-h-14 (56 px), the dot column w-9 (36 px), the stroke's tail h-6 (24 px), the block max-w-strip.
  let { card, revealed }: { card: Card; revealed: boolean } = $props();

  const transit = $derived(card.transit!);
  const color = $derived(transit.line?.color);
</script>

<!-- The dot column of one row: the stroke above and/or below the middle, and a dot of `dot` px (none when 0). -->
{#snippet column(above: boolean, below: boolean, dot: number)}
  <div class="relative w-9 shrink-0 self-stretch" aria-hidden="true">
    <svg class="absolute inset-0 size-full overflow-visible">
      {#if above}<line x1="50%" x2="50%" y1="0" y2="50%" stroke={color} stroke-width={metrics.stroke} />{/if}
      {#if below}<line x1="50%" x2="50%" y1="50%" y2="100%" stroke={color} stroke-width={metrics.stroke} />{/if}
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

{#snippet terminus(text: string, testid: string)}
  <div class="flex items-center gap-4">
    <span class="w-9 shrink-0"></span>
    <span class="min-w-0 text-subheadline text-ink-receded" data-testid={testid}>{text}</span>
  </div>
{/snippet}

<div class={["mx-auto w-full", transit.angle === "lines" ? "max-w-card" : "max-w-strip"]} data-testid="study.front">
  {#if transit.angle === "lines"}
    {@const name = card.fields.name ?? ""}
    <div
      class="flex flex-col items-center gap-6"
      role="group"
      aria-label={linesLabel(name, transit.lines, revealed)}
      data-testid="study.lines"
    >
      <p
        class="text-center text-card-1 font-medium tracking-title text-balance card-wrap text-ink"
        data-testid="study.lines.station"
      >
        {name}
      </p>
      {#key revealed}
        <div
          class={["flex flex-wrap justify-center gap-2", revealed && "animate-fade-in"]}
          data-testid={revealed ? "study.back" : undefined}
        >
          {#each transit.lines as line (line.line)}
            <LineRoundel line={revealed ? line : null} height={metrics.linesRoundel} testid="study.lines.roundel" />
          {/each}
        </div>
      {/key}
    </div>
  {:else}
    <div role="group" aria-label={stripLabel(transit, revealed)} data-testid="study.strip">
      <div class="flex gap-4 pb-2">
        <div class="flex w-9 shrink-0 justify-center">
          <LineRoundel line={transit.line} testid="study.strip.roundel" />
        </div>
      </div>
      {#if transit.from !== null}
        {@render terminus(`↑ ${transit.from}`, "study.strip.from")}
        <div class="flex h-6">{@render column(true, true, 0)}</div>
      {/if}
      {#each stripRows(transit) as row, index (index)}
        <div class="flex min-h-14 items-center gap-4">
          {@render column(row.strokeAbove, row.strokeBelow, row.isHidden ? metrics.hiddenDot : metrics.dot)}
          {#if row.isHidden}
            <span class="grid min-w-0 py-2 text-ink">
              <span class="invisible col-start-1 row-start-1 text-card-2 font-medium" aria-hidden="true">
                {row.name}
              </span>
              <span class="col-start-1 row-start-1 self-center" data-testid="study.strip.hidden">
                {#if revealed}
                  <span class="block animate-fade-in text-card-2 font-medium" data-testid="study.back">{row.name}</span>
                {:else}
                  <span class="text-card-1 font-medium">?</span>
                {/if}
              </span>
            </span>
          {:else}
            <span class="min-w-0 py-2 text-title3 font-medium text-ink-receded" data-testid="study.strip.stop">
              {row.name}
            </span>
          {/if}
        </div>
      {/each}
      {#if transit.to !== null}
        <div class="flex h-6">{@render column(true, true, 0)}</div>
        {@render terminus(`↓ ${transit.to}`, "study.strip.to")}
      {/if}
    </div>
  {/if}
</div>
