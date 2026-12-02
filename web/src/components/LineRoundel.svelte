<script lang="ts">
  import { isCapsule, metrics } from "../lib/transit";
  import type { TransitLine } from "../lib/types";

  // A line's roundel (spec 039 "Design notes"): its label in the line's text colour on its colour, a circle, or a
  // capsule for "3bis" (11 px side padding). The box is HTML, sized by an invisible copy of the label; the colours are
  // SVG attributes, because they are data and the CSP allows no inline styles. `empty`: the lines card's roundel before
  // reveal, a plain receded ring around "?" centred in the filled roundel's box (a capsule for "bis"), so every empty
  // roundel looks the same, no "bis" is hinted, and nothing moves on reveal. Sizes: 28 (station view), 36 (strip),
  // 44 (lines card).
  let {
    line,
    empty = false,
    size = 36,
    testid,
  }: { line: TransitLine; empty?: boolean; size?: 28 | 36 | 44; testid?: string } = $props();

  const label = $derived(line.line);
  const box = { 28: "h-7 min-w-7 text-subheadline", 36: "h-9 min-w-9 text-title3", 44: "h-11 min-w-11 text-title2" };
</script>

<span
  class={["relative inline-grid shrink-0 place-items-center font-semibold", box[size], isCapsule(label) && "px-2.75"]}
  role="img"
  aria-label={empty ? "?" : label}
  data-testid={testid}
>
  <span class="invisible">{label}</span>
  <svg class="absolute inset-0 size-full overflow-visible" aria-hidden="true">
    {#if !empty}
      <rect width="100%" height="100%" rx={size / 2} fill={line.color} />
    {:else}
      <circle
        class="fill-transparent stroke-ink-receded"
        cx="50%"
        cy="50%"
        r={(size - metrics.emptyRing) / 2}
        stroke-width={metrics.emptyRing}
      />
    {/if}
    <text
      class={empty ? "fill-ink-receded" : undefined}
      x="50%"
      y="50%"
      text-anchor="middle"
      dominant-baseline="central"
      fill={empty ? undefined : line.text_color}
    >
      {empty ? "?" : label}
    </text>
  </svg>
</span>
