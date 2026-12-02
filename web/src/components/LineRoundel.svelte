<script lang="ts">
  import { metrics, roundelSize } from "../lib/transit";
  import type { TransitLine } from "../lib/types";

  // A line's roundel (spec 039): its label in the line's text colour on its colour, a circle or a capsule ("3bis").
  // SVG attributes, because the colours are data and the CSP allows no inline styles. `line` null: the lines card's
  // empty roundel, a receded ring around "?".
  let {
    line,
    height = metrics.roundel,
    testid,
  }: { line: TransitLine | null; height?: number; testid?: string } = $props();

  const label = $derived(line?.line ?? "?");
  const size = $derived(roundelSize(label, height));
  const inset = metrics.emptyRing / 2;
</script>

<svg
  class="shrink-0"
  width={size.width}
  height={size.height}
  viewBox="0 0 {size.width} {size.height}"
  role="img"
  aria-label={label}
  data-testid={testid}
>
  {#if line}
    <rect width={size.width} height={size.height} rx={size.height / 2} fill={line.color} />
  {:else}
    <rect
      class="fill-transparent stroke-ink-receded"
      x={inset}
      y={inset}
      width={size.width - 2 * inset}
      height={size.height - 2 * inset}
      rx={size.height / 2 - inset}
      stroke-width={metrics.emptyRing}
    />
  {/if}
  <text
    class={["text-body font-semibold", !line && "fill-ink-receded"]}
    x="50%"
    y="50%"
    text-anchor="middle"
    dominant-baseline="central"
    fill={line?.text_color}
  >
    {label}
  </text>
</svg>
