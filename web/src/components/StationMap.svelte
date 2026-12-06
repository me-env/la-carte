<script lang="ts">
  import {
    casingWidth,
    dotDiameter,
    edgePolyline,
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
  import type { TransitMap } from "../lib/types";

  // A station map (spec 049 "Design notes"): one inline 340 px SVG square. Bottom up: parks, water, roads, the lines'
  // casing then their strokes (all faded over the outer 20 px by one mask), dots, roundels, neighbour labels, places,
  // the corner credit. `ask` lines: no strokes or roundels on the front, every dot the same neutral ring; on reveal
  // they fade in and dots on none of the lines recede. Labels come from one layout per payload (`layoutMap`), measured
  // here with `getBBox()`, so both faces have the same labels in the same places. Line colours are SVG attributes
  // (data); everything else is a token class.
  let { map, revealed }: { map: TransitMap; revealed: boolean } = $props();

  const id = $props.id();
  const askLines = $derived(map.ask === "lines");
  const linesAt = $derived(linesAtStations(map));
  const strokes = $derived(mapStrokes(map));
  const colorOf = (line: string | undefined) => map.lines.find((l) => l.line === line)?.color;

  /** Every text the layout measures, drawn invisibly once to read its box. */
  const texts = $derived<{ kind: TextKind; text: string }[]>([
    { kind: "credit", text: map.credit },
    ...map.stations.flatMap((s, i) =>
      i > 0 && s.inside && s.name !== null ? [{ kind: "station" as const, text: s.name }] : [],
    ),
    ...map.base.places.map((place) => ({ kind: "place" as const, text: placeText(place.name) })),
  ]);
  const textClass: Record<TextKind, string> = {
    station: "text-footnote",
    place: "text-caption2 font-semibold tracking-map-place",
    credit: "text-map-credit",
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
  const layout = $derived(
    sizes && layoutMap(map, (text, kind) => sizes![`${kind}:${text}`] ?? { width: 0, height: 0 }),
  );
  const showLines = $derived(!askLines || revealed);
</script>

<svg
  class="block aspect-square w-full"
  viewBox="0 0 {m.side} {m.side}"
  role="img"
  aria-label={mapLabel(map, revealed)}
  data-testid="study.map"
>
  <defs>
    {#each [["h", "1", "0"], ["v", "0", "1"]] as [axis, x2, y2] (axis)}
      {@const f = m.fade / m.side}
      <linearGradient id="{id}-{axis}" x1="0" y1="0" {x2} {y2}>
        <stop offset="0" stop-color="black" />
        <stop offset={f} stop-color="white" />
        <stop offset={1 - f} stop-color="white" />
        <stop offset="1" stop-color="black" />
      </linearGradient>
      <mask id="{id}-mask-{axis}" maskUnits="userSpaceOnUse" x="0" y="0" width={m.side} height={m.side}>
        <rect width={m.side} height={m.side} fill="url(#{id}-{axis})" />
      </mask>
    {/each}
  </defs>

  <g aria-hidden="true">
    <!-- Faded: the base map, the casing, the strokes. -->
    <g mask="url(#{id}-mask-v)">
      <g mask="url(#{id}-mask-h)">
        {#each map.base.parks as rings, i (i)}
          <path class="fill-map-park" fill-rule="evenodd" d={pathData(rings, true)} />
        {/each}
        {#each map.base.water as rings, i (i)}
          <path class="fill-map-water" fill-rule="evenodd" d={pathData(rings, true)} />
        {/each}
        {#each map.base.roads as road, i (i)}
          <path
            class="fill-transparent stroke-map-road"
            stroke-width={m.road}
            stroke-linecap="round"
            stroke-linejoin="round"
            d={pathData([road], false)}
          />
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
      </g>
    </g>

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
      <text
        class={[textClass.credit, halo, "fill-ink-secondary"]}
        x={layout.credit.x}
        y={layout.credit.y + layout.credit.height / 2}
        dominant-baseline="central"
        paint-order="stroke"
        stroke-width={2 * m.halo}
        stroke-linejoin="round"
        data-testid="study.map.credit"
      >
        {map.credit}
      </text>
    {/if}

    <!-- Each text once, invisible, for its box. -->
    <g class="invisible" bind:this={measurer}>
      {#each texts as { kind, text }, i (i)}
        <text class={textClass[kind]} dominant-baseline="central">{text}</text>
      {/each}
    </g>
  </g>
</svg>
