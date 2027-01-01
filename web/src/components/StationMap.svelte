<script lang="ts">
  import {
    casingWidth,
    dotDiameter,
    edgePolyline,
    featherShare,
    featherStops,
    layoutMap,
    linesAtStations,
    mapLabel,
    mapMetrics as m,
    mapStrokes,
    pathData,
    point,
    polylineData,
    type Size,
    type TextKind,
    unitOf,
  } from "../lib/transitMap";
  import { shapeCityBase } from "../lib/geoShape";
  import { LANDMARK_GLYPH } from "../lib/mapLabels";
  import LandmarkMarker from "./LandmarkMarker.svelte";
  import type { TransitMap } from "../lib/types";

  // A station map (spec 049 "Design notes"): one inline SVG square, drawn at its side on screen, 1 unit = 1 px (spec 061
  // N14: the positions scale with the side, labels, dots, strokes and roundels keep their size; 340 until measured).
  // Bottom up: parks, roads, water (flat, shaped at the square's scale, spec 057 N6), the lines' casing then their strokes,
  // landmark markers (spec 066), dots (all faded over the outer 40 px of screen at any drawn size, `featherShare`, by two
  // nested masks, specs 057 N14, 061 N4), roundels, neighbour labels, landmark labels; no corner credit (the Study menu and the station view carry it). `ask` lines: no strokes or roundels on the front,
  // every dot the same neutral ring; on reveal they fade in and dots on none of the lines recede. Labels come from one
  // layout per payload and side (`layoutMap`), measured here with `getBBox()` at 1 unit = 1 px, so both faces have the
  // same labels in the same places. Line colours are SVG attributes (data); everything else is a token class.
  let { map, revealed }: { map: TransitMap; revealed: boolean } = $props();

  const id = $props.id();
  const askLines = $derived(map.ask === "lines");
  const linesAt = $derived(linesAtStations(map));
  const colorOf = (line: string | undefined) => map.lines.find((l) => l.line === line)?.color;

  /** Every text the layout measures, drawn invisibly once to read its box. */
  const texts = $derived<{ kind: TextKind; text: string }[]>([
    ...map.stations.flatMap((s, i) =>
      i > 0 && s.inside && s.name !== null ? [{ kind: "station" as const, text: s.name }] : [],
    ),
    ...map.base.places.map((place) => ({ kind: "place" as const, text: place.name })),
  ]);
  const textClass: Record<TextKind, string> = {
    station: "text-footnote",
    place: "text-footnote font-semibold",
  };
  const halo = "stroke-background";

  let measurer: SVGGElement | undefined = $state();
  /** The boxes of `texts`, once measured: the measurer is then removed (no empty SVG left in the layout). */
  let measured: { texts: typeof texts; boxes: Record<string, Size> } | undefined = $state.raw();
  const sizes = $derived(measured?.texts === texts ? measured.boxes : undefined);
  $effect(() => {
    if (!measurer) return;
    const elements = measurer.querySelectorAll("text");
    const boxes: Record<string, Size> = {};
    texts.forEach(({ kind, text }, i) => {
      const box = elements[i]?.getBBox();
      boxes[`${kind}:${text}`] = { width: Math.ceil(box?.width ?? 0), height: Math.ceil(box?.height ?? 0) };
    });
    measured = { texts, boxes };
  });
  /** The square's drawn side (px; 0 until measured, then drawn at 340). */
  let drawnSide = $state(0);
  const side = $derived(drawnSide > 0 ? drawnSide : m.side);
  const strokes = $derived(mapStrokes(map, side));
  /** The base in the metro language, at the square's scale (1 px a point), clipped by the server at ±1.14. */
  const base = $derived(shapeCityBase(map.base, 1 / unitOf(side)));
  const measureSide = (el: SVGSVGElement) => {
    const measure = () => (drawnSide = el.getBoundingClientRect().width);
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  };
  const layout = $derived(
    sizes && layoutMap(map, (text, kind) => sizes![`${kind}:${text}`] ?? { width: 0, height: 0 }, side),
  );
  const showLines = $derived(!askLines || revealed);
</script>

<svg
  class="block aspect-square w-full"
  viewBox="0 0 {side} {side}"
  role="img"
  aria-label={mapLabel(map, revealed)}
  data-testid="study.map"
  {@attach measureSide}
>
  <defs>
    <path id="{id}-landmark" d={LANDMARK_GLYPH} />
    {#each [["h", "1", "0"], ["v", "0", "1"]] as [axis, x2, y2] (axis)}
      {@const f = featherShare(side)}
      <linearGradient id="{id}-{axis}" x1="0" y1="0" {x2} {y2}>
        {#each featherStops(f) as [offset, opacity], i (i)}
          <stop {offset} stop-color="white" stop-opacity={opacity} />
        {/each}
      </linearGradient>
      <mask id="{id}-mask-{axis}" maskUnits="userSpaceOnUse" x="0" y="0" width={side} height={side}>
        <rect width={side} height={side} fill="url(#{id}-{axis})" />
      </mask>
    {/each}
  </defs>

  <g aria-hidden="true">
    <!-- Faded: the base map, the casing, the strokes, the landmark markers, the dots. -->
    <g mask="url(#{id}-mask-v)">
      <g mask="url(#{id}-mask-h)">
        {#each base.parks as rings, i (i)}
          <path class="fill-map-park" fill-rule="evenodd" d={pathData(rings, true, side)} />
        {/each}
        <!-- Roads under the water (N6): no road crosses a river. -->
        {#each map.base.roads as road, i (i)}
          <path
            class="fill-transparent stroke-map-road"
            stroke-width={m.road}
            stroke-linecap="round"
            stroke-linejoin="round"
            d={pathData([road], false, side)}
          />
        {/each}
        {#each base.water as rings, i (i)}
          <path class="fill-map-sea" fill-rule="evenodd" d={pathData(rings, true, side)} />
        {/each}
        {#if showLines}
          <g class={askLines ? "animate-fade-in" : undefined}>
            {#each map.edges as edge, i (i)}
              <path
                class="fill-transparent stroke-background"
                stroke-width={casingWidth(edge)}
                stroke-linecap="round"
                stroke-linejoin="round"
                d={polylineData(edgePolyline(map, edge, side))}
              />
            {/each}
            {#each strokes as stroke, i (i)}
              <path
                class="fill-transparent"
                stroke={stroke.line.color}
                stroke-width={m.stroke}
                stroke-linecap={stroke.shared ? "butt" : "round"}
                stroke-linejoin="round"
                d={polylineData(stroke.points)}
                data-testid="study.map.stroke"
              />
            {/each}
          </g>
        {/if}
        {#each layout?.landmarks ?? [] as landmark (landmark.text)}
          <LandmarkMarker
            c={{ x: landmark.marker.x + landmark.marker.width / 2, y: landmark.marker.y + landmark.marker.height / 2 }}
            glyph="#{id}-landmark"
            paper="background"
            testid="study.map.placeMarker"
          />
        {/each}
        {#each map.stations as station, i (i)}
          {#if station.inside}
            {@const c = point(station.x, station.y, side)}
            {@const lines = linesAt.get(i) ?? []}
            {@const d = dotDiameter(map, i, linesAt)}
            {@const inked = i === 0 || (!askLines && lines.length > 1)}
            {@const ring = i === 0 ? m.targetRing : askLines ? m.neutralRing : m.ring}
            <circle
              class={[
                "fill-background transition-opacity",
                inked ? "stroke-ink" : askLines ? "stroke-ink-secondary" : undefined,
                askLines && revealed && i > 0 && lines.length === 0 && "opacity-30",
              ]}
              cx={c.x}
              cy={c.y}
              r={(d - ring) / 2}
              stroke={inked || askLines ? undefined : colorOf(lines[0])}
              stroke-width={ring}
            />
          {/if}
        {/each}
      </g>
    </g>

    {#if layout}
      {#if showLines}
        <g class={askLines ? "animate-fade-in" : undefined}>
          {#each layout.roundels as roundel (roundel.line.line)}
            <g data-testid="study.map.roundel">
              <rect
                x={roundel.center.x - roundel.width / 2}
                y={roundel.center.y - m.roundel / 2}
                width={roundel.width}
                height={m.roundel}
                rx={m.roundel / 2}
                fill={roundel.line.color}
              />
              <text
                class="text-caption font-semibold"
                x={roundel.center.x}
                y={roundel.center.y}
                text-anchor="middle"
                dominant-baseline="central"
                fill={roundel.line.text_color}
              >
                {roundel.line.line}
              </text>
            </g>
          {/each}
        </g>
      {/if}
      {#snippet text(kind: TextKind, value: string, rect: { x: number; y: number; height: number }, testid: string)}
        <text
          class={[textClass[kind], halo, kind === "place" ? "fill-map-landmark" : "fill-ink"]}
          x={rect.x}
          y={rect.y + rect.height / 2}
          dominant-baseline="central"
          paint-order="stroke"
          stroke-width={2 * m.halo}
          stroke-linejoin="round"
          data-testid={testid}
        >
          {value}
        </text>
      {/snippet}
      {#each layout.labels as label, i (i)}
        {@render text("station", label.text, label.rect, "study.map.label")}
      {/each}
      {#each layout.landmarks as landmark (landmark.text)}
        {#if landmark.label}
          {@render text("place", landmark.text, landmark.label, "study.map.place")}
        {/if}
      {/each}
    {/if}
  </g>
</svg>

<!-- Each text once, invisible, for its box, until measured: in its own unscaled SVG (1 unit = 1 px, as the map), not
     in the map, where the box would change with every resize while the side is measured (QA: République lost Temple
     at 380 px). -->
{#if !sizes}
  <svg class="invisible absolute" width="0" height="0" aria-hidden="true">
    <g bind:this={measurer}>
      {#each texts as { kind, text }, i (i)}
        <text class={textClass[kind]} dominant-baseline="central">{text}</text>
      {/each}
    </g>
  </svg>
{/if}
