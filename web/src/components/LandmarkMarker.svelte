<script lang="ts">
  import { LANDMARK_MARKER, LANDMARK_MARKER_CORNER, LANDMARK_MARKER_HALO } from "../lib/mapLabels";
  import type { Point } from "../lib/transitMap";

  // A landmark's marker (spec 066 "Design"): an ochre rounded square centred on the landmark's point, the same size at
  // every zoom, on a paper halo (a stroke under the fill), holding the map's one columns glyph: `glyph` is the `#id` of
  // the `<path>` the map defines once (`LANDMARK_GLYPH`); never a tap target. `opacity`: its label's too, the edge fades'
  // lowest over both (spec 066 decision 8).
  let {
    c,
    glyph,
    paper,
    testid,
    opacity = 1,
  }: { c: Point; glyph: string; paper: "background" | "place"; testid: string; opacity?: number } = $props();

  const d = LANDMARK_MARKER;
  const colours = {
    background: { halo: "stroke-background", glyph: "fill-background" },
    place: { halo: "stroke-place-paper", glyph: "fill-place-paper" },
  };
</script>

<g class="pointer-events-none" transform="translate({c.x} {c.y})" {opacity} data-testid={testid}>
  <rect
    class={["fill-map-landmark", colours[paper].halo]}
    x={-d / 2}
    y={-d / 2}
    width={d}
    height={d}
    rx={LANDMARK_MARKER_CORNER}
    stroke-width={2 * LANDMARK_MARKER_HALO}
    paint-order="stroke"
  />
  <use class={colours[paper].glyph} href={glyph} />
</g>
