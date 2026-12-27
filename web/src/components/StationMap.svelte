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
    placeText,
    point,
    polylineData,
    type Size,
    type TextKind,
  } from "../lib/transitMap";
  import { shapeCityBase } from "../lib/geoShape";
  import type { TransitMap } from "../lib/types";

  // A station map (spec 049 "Design notes"): one inline 340 px SVG square. Bottom up: parks, roads, water (flat, shaped
  // once at the square's scale, spec 057 N6), the lines' casing then their strokes, dots (all faded over the outer
  // 40 px of screen at any drawn size, `featherShare`, by two nested masks, specs 057 N14, 061 N4), roundels,
  // neighbour labels, places; no corner credit (the Study menu and the station view carry it). `ask` lines: no strokes or roundels on the front,
  // every dot the same neutral ring; on reveal they fade in and dots on none of the lines recede. Labels come from one
  // layout per payload (`layoutMap`), measured here with `getBBox()` at 340 px whatever the drawn size, so both faces
  // have the same labels in the same places; the roundels' and places' insets are px of screen, so they follow the drawn side. Line colours are SVG attributes (data); everything else is a token class.
  let { map, revealed }: { map: TransitMap; revealed: boolean } = $props();

  const id = $props.id();
  const askLines = $derived(map.ask === "lines");
  const linesAt = $derived(linesAtStations(map));
  const strokes = $derived(mapStrokes(map));
  const colorOf = (line: string | undefined) => map.lines.find((l) => l.line === line)?.color;
  /** The base in the metro language, at the square's fixed scale (1 px a point), clipped by the server at ±1.14. */
  const unit = (m.side - 2 * m.fade) / 2;
  const base = $derived(shapeCityBase(map.base, 1 / unit));

  /** Every text the layout measures, drawn invisibly once to read its box. */
  const texts = $derived<{ kind: TextKind; text: string }[]>([
    ...map.stations.flatMap((s, i) =>
      i > 0 && s.inside && s.name !== null ? [{ kind: "station" as const, text: s.name }] : [],
    ),
    ...map.base.places.map((place) => ({ kind: "place" as const, text: placeText(place.name) })),
  ]);
  const textClass: Record<TextKind, string> = {
    station: "text-footnote",
    place: "text-caption2 font-semibold tracking-map-place",
  };
  const halo = "stroke-background";

  let measurer: SVGGElement | undefined = $state();
  let sizes: Record<string, Size> | undefined = $state();
  $effect(() => {
    if (!measurer) return;
    const elements = measurer.querySelectorAll("text");
    const boxes: Record<string, Size> = {};
    texts.forEach(({ kind, text }, i) => {
      const box = elements[i]?.getBBox();
      boxes[`${kind}:${text}`] = { width: Math.ceil(box?.width ?? 0), height: Math.ceil(box?.height ?? 0) };
    });
    sizes = boxes;
  });
  /** The square's drawn side (px): the feather and the roundels' and places' insets are px of screen (spec 061 N4, N5). */
  let drawnSide = $state(0);
  const measureSide = (el: SVGSVGElement) => {
    const measure = () => (drawnSide = el.getBoundingClientRect().width);
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  };
  const layout = $derived(
    sizes && layoutMap(map, (text, kind) => sizes![`${kind}:${text}`] ?? { width: 0, height: 0 }, drawnSide),
  );
  const showLines = $derived(!askLines || revealed);
</script>

<svg
  class="block aspect-square w-full"
  viewBox="0 0 {m.side} {m.side}"
  role="img"
  aria-label={mapLabel(map, revealed)}
  data-testid="study.map"
  {@attach measureSide}
>
  <defs>
    {#each [["h", "1", "0"], ["v", "0", "1"]] as [axis, x2, y2] (axis)}
      {@const f = featherShare(drawnSide)}
      <linearGradient id="{id}-{axis}" x1="0" y1="0" {x2} {y2}>
        {#each featherStops(f) as [offset, opacity], i (i)}
          <stop {offset} stop-color="white" stop-opacity={opacity} />
        {/each}
      </linearGradient>
      <mask id="{id}-mask-{axis}" maskUnits="userSpaceOnUse" x="0" y="0" width={m.side} height={m.side}>
        <rect width={m.side} height={m.side} fill="url(#{id}-{axis})" />
      </mask>
    {/each}
  </defs>

  <g aria-hidden="true">
    <!-- Faded: the base map, the casing, the strokes, the dots. -->
    <g mask="url(#{id}-mask-v)">
      <g mask="url(#{id}-mask-h)">
        {#each base.parks as rings, i (i)}
          <path class="fill-map-park" fill-rule="evenodd" d={pathData(rings, true)} />
        {/each}
        <!-- Roads under the water (N6): no road crosses a river. -->
        {#each map.base.roads as road, i (i)}
          <path
            class="fill-transparent stroke-map-road"
            stroke-width={m.road}
            stroke-linecap="round"
            stroke-linejoin="round"
            d={pathData([road], false)}
          />
        {/each}
        {#each base.water as rings, i (i)}
          <path class="fill-map-sea" fill-rule="evenodd" d={pathData(rings, true)} />
        {/each}
        {#if showLines}
          <g class={askLines ? "animate-fade-in" : undefined}>
            {#each map.edges as edge, i (i)}
              <path
                class="fill-transparent stroke-background"
                stroke-width={casingWidth(edge)}
                stroke-linecap="round"
                stroke-linejoin="round"
                d={polylineData(edgePolyline(map, edge))}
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
        {#each map.stations as station, i (i)}
          {#if station.inside}
            {@const c = point(station.x, station.y)}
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
      {#each layout.labels as label, i (i)}
        <text
          class={[textClass[label.kind], halo, label.kind === "place" ? "fill-ink-receded" : "fill-ink"]}
          x={label.rect.x}
          y={label.rect.y + label.rect.height / 2}
          dominant-baseline="central"
          paint-order="stroke"
          stroke-width={2 * m.halo}
          stroke-linejoin="round"
          data-testid={label.kind === "place" ? "study.map.place" : "study.map.label"}
        >
          {label.text}
        </text>
      {/each}
    {/if}
  </g>
</svg>

<!-- Each text once, invisible, for its box: in its own unscaled SVG (1 unit = 1 px, as the map at 340 px), not in the
     map, where the browser hints the text at the drawn size and the box (viewBox units) drifts with the map's width,
     the ceil'd sizes and the labels with it (QA: République lost Temple at 380 px). -->
<svg class="invisible absolute" width="0" height="0" aria-hidden="true">
  <g bind:this={measurer}>
    {#each texts as { kind, text }, i (i)}
      <text class={textClass[kind]} dominant-baseline="central">{text}</text>
    {/each}
  </g>
</svg>
