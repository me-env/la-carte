<script lang="ts">
  import { untrack } from "svelte";
  import { fade } from "svelte/transition";
  import {
    geoPinned,
    geoStrokes,
    geoTrackSegments,
    geoZoomAt,
    hitsPin,
    mapLabel,
    revealed as revealedMarks,
    revealViewport,
    startViewport,
    trackCasing,
  } from "../lib/geoMap";
  import {
    GEO_BORDER,
    GEO_COAST,
    GEO_MIN_RIVER,
    GEO_RIVER,
    GEO_SHORE,
    cityBaseCache,
    joinLines,
    shapeLake,
    shapeLand,
    shapeLines,
    zoomBucket,
  } from "../lib/geoShape";
  import { isShortcut, zoomFor } from "../lib/keys";
  import {
    between,
    PLACE_KEY_ZOOM,
    PLACE_PENDING_RING,
    PLACE_PENDING_RING_WIDTH,
    PLACE_PICK_CROSS,
    PLACE_PICK_CROSS_WIDTH,
    PLACE_ROAD,
    PLACE_SELECTED,
    PLACE_SELECTED_HALO,
    PLACE_STROKE,
    PLACE_TAP_SLOP,
    placeSize,
    pxPerUnit,
    revealLabels,
    svgTransform,
    toScreen,
    toUnit,
    unitPath,
    wheelZoom,
    zoomText,
    type Viewport,
  } from "../lib/placeMap";
  import { REFRAME_DELAY_MS } from "../lib/inhale";
  import { isContextPress } from "../lib/pointer";
  import { mapMetrics, type Point, type Size } from "../lib/transitMap";
  import type { AreaMap, Geo } from "../lib/types";

  // A location card's map (spec 056 "Web", "Design notes"), drawn as 051's place map (`PlaceMap.svelte`): one inline
  // SVG filling its frame, the base layers in unit coordinates inside one transformed group (strokes
  // `non-scaling-stroke`), the pin and marks in frame px. France and world (design notes revision 2, a line map): no
  // fills, the coast as the one strong line, then borders, rivers and lakes, all at fixed widths and shaped for the
  // zoom (`lib/geoShape.ts`). Paris (051's base in the metro language, spec 057): parks, water and its shore, roads,
  // tracks (casing, then lines). Then marks, names.
  // Nothing on it is text before the reveal, and the place's name is not in the DOM until then.
  // Hidden: a press that moves less than 5 px is a tap, more a pan; two pointers pinch; the wheel and a trackpad pinch
  // zoom at the pointer; `+` / `-` at the centre. A place-it tap drops or moves the pin (`onPin`, unit point), a tap
  // within 22 px of the pin is `onPinTap`; a name-it tap does nothing. Revealed: framed on the answer (and a pick that
  // isn't "Right"), then frozen. The parent keys this component by card, so each card starts at its own `start`.
  let {
    map,
    geo,
    name,
    pin,
    revealed,
    onPin,
    onPinTap,
  }: {
    map: AreaMap;
    geo: Geo;
    /** The place's name: the answer ring's accessible name once revealed; drawn beside it on a place card only (a
     *  name card shows it in the answer row). */
    name: string;
    /** The pin (unit point): while hidden the user's, once revealed the confirmed pick; null: none. */
    pin: Point | null;
    revealed: boolean;
    onPin: (point: Point) => void;
    onPinTap: () => void;
  } = $props();

  const isPlace = $derived(geo.angle === "place");
  const maxZoom = $derived(map.max_zoom);

  let svg: SVGSVGElement | undefined = $state();
  let frame = $state<Size>({ width: 0, height: 0 });
  let viewport = $state<Viewport>(untrack(() => startViewport(geo.start, map.max_zoom)));
  const zoom = $derived(viewport.zoom);
  const size = (range: readonly [number, number]) => placeSize(range, zoom, maxZoom);

  $effect(() => {
    if (!svg) return;
    const el = svg;
    const measure = () => {
      const box = el.getBoundingClientRect();
      frame = { width: box.width, height: box.height };
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  });

  /** France and world have land; Paris is a city base (water, parks, roads). */
  const isArea = $derived(map.land.length > 0);

  /** Paris's roads' path data, once per map. */
  const roads = $derived(unitPath(map.roads, false));

  /** France and world: shaped in screen pt for the zoom rounded to a half octave, so rebuilt as the zoom crosses a
   *  bucket, not every frame. The coast is every land ring stroked at twice its width; the same rings, filled with the
   *  paper over it, leave only the sea-side half. */
  const unitsPerPt = $derived(frame.width > 0 ? 1 / pxPerUnit(frame, zoomBucket(zoom)) : 0);
  /** Fragments joined into long lines once per map: smoothed as wholes, and a short piece between two long ones
   *  isn't dropped as a stub. */
  const joinedBorders = $derived(joinLines(map.borders));
  const joinedRivers = $derived(joinLines(map.rivers));
  /** Paris: its water and parks shaped for the zoom bucket (`shapeCityBase`, spec 057), clipped by the server at
   *  ±1.6 like the network map. */
  const cityBase = cityBaseCache();
  const city = $derived(
    isArea || unitsPerPt === 0 ? null : cityBase({ water: map.water, parks: map.parks }, unitsPerPt, 1.6),
  );
  const cityPaths = $derived(
    city && {
      parks: city.parks.map((rings) => unitPath(rings, true)),
      water: city.water.map((rings) => unitPath(rings, true)),
      shore: unitPath(city.water.flat(), true),
      shoreClip: city.shoreClip,
    },
  );
  const id = $props.id();
  const shaped = $derived.by(() => {
    if (!isArea || unitsPerPt === 0) return null;
    return {
      land: map.land.map((polygon) => unitPath(shapeLand(polygon, unitsPerPt), true)),
      borders: unitPath(shapeLines(joinedBorders, unitsPerPt, 0), false),
      rivers: unitPath(shapeLines(joinedRivers, unitsPerPt, GEO_MIN_RIVER), false),
      lakes: map.water.map((rings) => unitPath(shapeLake(rings, unitsPerPt), true)),
    };
  });
  /** Rebuilt when the zoom changes only (a shared track's offsets are px). */
  const drawn = $derived(geoStrokes(map, frame, zoom));

  /** The answer, and the pick when it isn't "Right" (place it); the name card's answer is its marker. */
  const marks = $derived(revealedMarks(map, geo, isPlace ? pin : null));
  const answerAt = $derived(toScreen(viewport, frame, marks.answer));
  const pickAt = $derived(revealed && marks.pick ? toScreen(viewport, frame, marks.pick) : null);
  const pinAt = $derived(!revealed && pin ? toScreen(viewport, frame, pin) : null);
  /** A pin fading out ("Design notes"): the old one when a tap moves it; on "Right" the pin, as the ring comes in. */
  let movedFrom = $state<Point | null>(null);
  const leaving = $derived(revealed ? (pin && !marks.pick ? pin : null) : movedFrom);
  const leavingAt = $derived(leaving ? toScreen(viewport, frame, leaving) : null);

  // ---------- The revealed name: measured once revealed (never in the page before), placed by 051's side rule ----------

  let measurer: SVGTextElement | undefined = $state();
  let nameSize = $state<Size>({ width: 0, height: 0 });
  $effect(() => {
    if (!measurer) return;
    const box = measurer.getBBox();
    nameSize = { width: Math.ceil(box.width), height: Math.ceil(box.height) };
  });
  const markSize = PLACE_SELECTED + 2 * PLACE_SELECTED_HALO;
  const nameRect = $derived.by(() => {
    if (!revealed || !isPlace) return null;
    const answer = { c: answerAt, diameter: mapMetrics.target, size: nameSize };
    // The pick has no name: a zero-size one keeps the answer's name clear of its mark.
    const pick = pickAt ? { c: pickAt, diameter: markSize, size: { width: 0, height: 0 } } : null;
    return revealLabels(frame, answer, pick, geoTrackSegments(map, viewport, frame)).answer;
  });

  // ---------- The view: animated framing on reveal and on `+` / `-` ----------

  let animation = 0;
  let target: Viewport | null = null;

  const reducedMotion = () => matchMedia("(prefers-reduced-motion: reduce)").matches;

  function stopAnimation() {
    cancelAnimationFrame(animation);
    target = null;
  }

  /** Motion "standard" (0.25 s, ease-in-out), after `delay` ms; Reduce Motion: a jump. */
  function animateTo(to: Viewport, delay = 0) {
    stopAnimation();
    if (reducedMotion()) {
      viewport = to;
      return;
    }
    const from = viewport;
    const start = performance.now() + delay;
    target = to;
    const step = (now: number) => {
      const t = Math.min(Math.max(now - start, 0) / 250, 1);
      const eased = t < 0.5 ? 2 * t * t : 1 - (-2 * t + 2) ** 2 / 2;
      viewport = between(from, to, eased);
      if (t < 1) animation = requestAnimationFrame(step);
      else target = null;
    };
    animation = requestAnimationFrame(step);
  }

  $effect(() => stopAnimation);

  /** A place card frames the answer once revealed (decision 9): animated from the hidden card, at once on a card shown
   *  revealed (038). Waits for the frame's size. A name card doesn't move: its marker is the answer. */
  let wasHidden = false;
  let framed = false;
  $effect(() => {
    if (!revealed) {
      wasHidden = true;
      return;
    }
    if (framed || !isPlace || frame.width === 0 || frame.height === 0) return;
    framed = true;
    untrack(() => {
      const to = revealViewport(frame, geo.start, marks.answer, marks.pick, maxZoom);
      // A held screen releases first: the framing starts at the overshoot's peak.
      if (wasHidden) animateTo(to, pin ? REFRAME_DELAY_MS : 0);
      else viewport = to;
    });
  });

  /** A press on the map never places the page's caret: after a drag, WebKit (macOS) left it next to the map and then
   *  walked every map node for the word around it on each frame (text candidates), ~350 ms, so input lagged. */
  function onmousedown(event: MouseEvent) {
    event.preventDefault();
  }

  function onkeydown(event: KeyboardEvent) {
    const key = zoomFor(event.key);
    if (!key || revealed || !isShortcut(event) || document.querySelector("dialog[open], :popover-open")) return;
    event.preventDefault();
    const factor = key === "zoomIn" ? PLACE_KEY_ZOOM : 1 / PLACE_KEY_ZOOM;
    const from = target ?? viewport;
    const centre = { x: frame.width / 2, y: frame.height / 2 };
    animateTo(geoZoomAt(from, frame, centre, from.zoom * factor, maxZoom));
  }

  // ---------- Pointers: tap, pan, pinch (hidden card only) ----------

  /** The pointers down on the map, in frame px. */
  // eslint-disable-next-line svelte/prefer-svelte-reactivity -- gesture bookkeeping, never rendered
  const pointers = new Map<number, Point>();
  /** The one-pointer press: a tap until it moves `PLACE_TAP_SLOP` px or turns into a long press, then a pan. */
  let press: { id: number; start: Point; tap: boolean; panning: boolean } | null = null;
  let pinch: { distance: number; zoom: number; unit: Point } | null = null;
  let dragging = $state(false);
  let overPin = $state(false);

  /** A click sequence that began on the hidden map is the map's: the card's click and double-click don't see it. */
  let hiddenAtDown = false;
  let sequenceHidden = false;

  /** The event's point in frame px; the box on screen is scaled while the screen is held (Pending: Inhale). */
  function local(event: { clientX: number; clientY: number }): Point {
    const box = svg!.getBoundingClientRect();
    const scale = frame.width > 0 && box.width > 0 ? box.width / frame.width : 1;
    return { x: (event.clientX - box.left) / scale, y: (event.clientY - box.top) / scale };
  }

  function twoPointers(): { distance: number; mid: Point } {
    const [a, b] = [...pointers.values()] as [Point, Point];
    return { distance: Math.max(Math.hypot(a.x - b.x, a.y - b.y), 1), mid: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 } };
  }

  function onpointerdown(event: PointerEvent) {
    hiddenAtDown = !revealed;
    if (revealed || isContextPress(event) || event.button !== 0) return;
    stopAnimation();
    // A synthetic pointer (a test, the render harness) can't be captured.
    try {
      svg!.setPointerCapture(event.pointerId);
    } catch {
      /* not an active pointer */
    }
    const p = local(event);
    pointers.set(event.pointerId, p);
    if (pointers.size === 1) {
      press = { id: event.pointerId, start: p, tap: true, panning: false };
    } else {
      press = null;
      const { distance, mid } = twoPointers();
      pinch = { distance, zoom: viewport.zoom, unit: toUnit(viewport, frame, mid) };
    }
  }

  function onpointermove(event: PointerEvent) {
    const p = local(event);
    const last = pointers.get(event.pointerId);
    if (!last) {
      overPin = !revealed && pin !== null && isPlace && hitsPin(pin, viewport, frame, p);
      return;
    }
    pointers.set(event.pointerId, p);
    if (pinch && pointers.size >= 2) {
      const { distance, mid } = twoPointers();
      viewport = geoPinned(frame, pinch.unit, mid, (pinch.zoom * distance) / pinch.distance, maxZoom);
      return;
    }
    if (!press) return;
    if (!press.panning) {
      if (Math.hypot(p.x - press.start.x, p.y - press.start.y) < PLACE_TAP_SLOP) return;
      press.panning = true;
      press.tap = false;
      dragging = true;
      viewport = geoPinned(frame, toUnit(viewport, frame, press.start), p, viewport.zoom, maxZoom);
      return;
    }
    viewport = geoPinned(frame, toUnit(viewport, frame, last), p, viewport.zoom, maxZoom);
  }

  function release(event: PointerEvent, cancelled: boolean) {
    if (!pointers.has(event.pointerId)) return;
    const tap = !cancelled && press?.id === event.pointerId && press.tap && pointers.size === 1;
    pointers.delete(event.pointerId);
    if (pointers.size < 2) pinch = null;
    if (pointers.size === 1) {
      // One finger left after a pinch: it pans on, never taps.
      const [[id, p]] = [...pointers.entries()] as [[number, Point]];
      press = { id, start: p, tap: false, panning: true };
    } else if (pointers.size === 0) {
      press = null;
      dragging = false;
    }
    if (!tap || revealed || !isPlace) return;
    const p = local(event);
    if (pin && hitsPin(pin, viewport, frame, p)) onPinTap();
    else {
      movedFrom = pin;
      onPin(toUnit(viewport, frame, p));
    }
  }

  /** A long press opens the Study menu (Study's handler); it never drops a pin. */
  function oncontextmenu() {
    if (press) press.tap = false;
  }

  function onclick(event: MouseEvent) {
    if (event.detail <= 1) sequenceHidden = hiddenAtDown;
    if (sequenceHidden) event.stopPropagation();
  }

  function ondblclick(event: MouseEvent) {
    if (sequenceHidden) event.stopPropagation();
  }

  /** The wheel and a trackpad pinch (Chromium and Firefox: a wheel with `ctrlKey`; Safari: gesture events) zoom at the
   *  pointer. Non-passive, so the page neither scrolls nor zooms. */
  function zoomListeners(node: SVGSVGElement) {
    type GestureEvent = Event & { scale: number; clientX: number; clientY: number };
    let gestureZoom = 1;
    const onwheel = (event: WheelEvent) => {
      if (revealed) return;
      event.preventDefault();
      stopAnimation();
      const to = wheelZoom(viewport.zoom, event.deltaY, event.deltaMode, event.ctrlKey, maxZoom);
      viewport = geoZoomAt(viewport, frame, local(event), to, maxZoom);
    };
    const ongesturestart = (event: Event) => {
      event.preventDefault();
      gestureZoom = viewport.zoom;
    };
    // A touch pinch is the pointers' (iOS Safari fires both).
    const ongesturechange = (event: Event) => {
      event.preventDefault();
      if (revealed || pointers.size > 0) return;
      const gesture = event as GestureEvent;
      viewport = geoZoomAt(viewport, frame, local(gesture), gestureZoom * gesture.scale, maxZoom);
    };
    node.addEventListener("wheel", onwheel, { passive: false });
    node.addEventListener("gesturestart", ongesturestart);
    node.addEventListener("gesturechange", ongesturechange);
    return () => {
      node.removeEventListener("wheel", onwheel);
      node.removeEventListener("gesturestart", ongesturestart);
      node.removeEventListener("gesturechange", ongesturechange);
    };
  }

  const cursor = $derived(
    revealed
      ? undefined
      : dragging
        ? "cursor-grabbing"
        : overPin
          ? "cursor-pointer"
          : isPlace
            ? "cursor-crosshair"
            : "cursor-grab",
  );
  const ring = (mapMetrics.target - mapMetrics.targetRing) / 2;
</script>

<svelte:window {onkeydown} />

<!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_noninteractive_element_interactions -->
<svg
  bind:this={svg}
  class={["absolute inset-0 size-full touch-none select-none", cursor]}
  role="img"
  aria-label={mapLabel(map.id)}
  data-testid="study.geo"
  data-value={zoomText(zoom)}
  {onpointerdown}
  {onmousedown}
  {onpointermove}
  onpointerup={(event) => release(event, false)}
  onpointercancel={(event) => release(event, true)}
  onpointerleave={() => (overPin = false)}
  {oncontextmenu}
  {onclick}
  {ondblclick}
  {@attach zoomListeners}
>
  <g aria-hidden="true">
    <g transform={svgTransform(viewport, frame)}>
      {#if shaped}
        {#each shaped.land as d, i (i)}
          <path
            class="fill-transparent stroke-map-coast"
            vector-effect="non-scaling-stroke"
            stroke-width={2 * GEO_COAST}
            stroke-linejoin="round"
            {d}
          />
        {/each}
        {#each shaped.land as d, i (i)}
          <path class="fill-place-paper" fill-rule="evenodd" {d} />
        {/each}
        {#if shaped.borders}
          <path
            class="fill-transparent stroke-map-border"
            vector-effect="non-scaling-stroke"
            stroke-width={GEO_BORDER}
            stroke-linecap="round"
            stroke-linejoin="round"
            d={shaped.borders}
          />
        {/if}
        {#if shaped.rivers}
          <path
            class="fill-transparent stroke-map-river"
            vector-effect="non-scaling-stroke"
            stroke-width={GEO_RIVER}
            stroke-linecap="round"
            stroke-linejoin="round"
            d={shaped.rivers}
          />
        {/if}
        {#each shaped.lakes as d, i (i)}
          <path
            class="fill-map-sea stroke-map-coast"
            vector-effect="non-scaling-stroke"
            stroke-width={GEO_SHORE}
            stroke-linejoin="round"
            fill-rule="evenodd"
            {d}
          />
        {/each}
      {/if}
      {#if cityPaths}
        {#each cityPaths.parks as d, i (i)}
          <path class="fill-map-park" fill-rule="evenodd" {d} />
        {/each}
        {#each cityPaths.water as d, i (i)}
          <path class="fill-map-sea" fill-rule="evenodd" {d} />
        {/each}
        <!-- The shore stops short of the base's straight cut (spec 057 N2). -->
        <clipPath id="{id}-shore">
          <rect
            x={-cityPaths.shoreClip}
            y={-cityPaths.shoreClip}
            width={2 * cityPaths.shoreClip}
            height={2 * cityPaths.shoreClip}
          />
        </clipPath>
        <path
          class="fill-transparent stroke-map-coast"
          vector-effect="non-scaling-stroke"
          stroke-width={GEO_SHORE}
          stroke-linejoin="round"
          clip-path="url(#{id}-shore)"
          d={cityPaths.shore}
        />
      {/if}
      {#if roads}
        <path
          class="fill-transparent stroke-map-road"
          vector-effect="non-scaling-stroke"
          stroke-width={size(PLACE_ROAD)}
          stroke-linecap="round"
          stroke-linejoin="round"
          d={roads}
        />
      {/if}
      {#each drawn.casings as d, i (i)}
        <path
          class="fill-transparent stroke-place-paper"
          vector-effect="non-scaling-stroke"
          stroke-width={trackCasing(map.tracks[i]!, zoom, maxZoom)}
          stroke-linecap="round"
          stroke-linejoin="round"
          {d}
        />
      {/each}
      {#each drawn.strokes as stroke, i (i)}
        <path
          class="fill-transparent"
          vector-effect="non-scaling-stroke"
          stroke={stroke.line.color}
          stroke-width={size(PLACE_STROKE)}
          stroke-linecap={stroke.shared ? "butt" : "round"}
          stroke-linejoin="round"
          d={stroke.d}
        />
      {/each}
    </g>
  </g>

  {#if leavingAt}
    {#key leaving}
      <g class="pointer-events-none animate-fade-out opacity-0" aria-hidden="true">
        <circle
          class="fill-place-paper"
          cx={leavingAt.x}
          cy={leavingAt.y}
          r={PLACE_SELECTED / 2 + PLACE_SELECTED_HALO}
        />
        <circle class="fill-ink" cx={leavingAt.x} cy={leavingAt.y} r={PLACE_SELECTED / 2} />
      </g>
    {/key}
  {/if}

  {#if pinAt && pin}
    {#key pin}
      <g
        class="pointer-events-none place-mark motion-safe:animate-place-mark-in motion-reduce:animate-fade-in"
        role="img"
        aria-label="Your pin"
        data-testid="study.geo.pin"
        data-x={pin.x}
        data-y={pin.y}
      >
        <circle class="fill-place-paper" cx={pinAt.x} cy={pinAt.y} r={PLACE_SELECTED / 2 + PLACE_SELECTED_HALO} />
        <circle class="fill-ink" cx={pinAt.x} cy={pinAt.y} r={PLACE_SELECTED / 2} />
      </g>
    {/key}
  {/if}

  {#if pickAt}
    {@const h = PLACE_PICK_CROSS / 2}
    <g class="pointer-events-none animate-fade-in" role="img" aria-label="Your pin" data-testid="study.geo.pick">
      <circle class="fill-place-paper" cx={pickAt.x} cy={pickAt.y} r={PLACE_SELECTED / 2 + PLACE_SELECTED_HALO} />
      <circle class="fill-ink-receded" cx={pickAt.x} cy={pickAt.y} r={PLACE_SELECTED / 2} />
      <path
        class="stroke-place-paper"
        stroke-width={PLACE_PICK_CROSS_WIDTH}
        stroke-linecap="round"
        d="M{pickAt.x - h} {pickAt.y - h}L{pickAt.x + h} {pickAt.y + h}M{pickAt.x + h} {pickAt.y - h}L{pickAt.x -
          h} {pickAt.y + h}"
      />
    </g>
  {/if}

  <!-- The target ring: a name card's marker while hidden (no label), the answer once revealed (on a place card it
       comes in with the reveal). -->
  {#if revealed || !isPlace}
    <g
      class={[
        "pointer-events-none",
        isPlace && "place-mark motion-safe:animate-place-mark-in motion-reduce:animate-fade-in",
      ]}
      role="img"
      aria-label={revealed ? name : "Marked place"}
      data-testid={revealed ? "study.geo.answer" : "study.geo.marker"}
    >
      <circle
        class="fill-place-paper stroke-ink"
        cx={answerAt.x}
        cy={answerAt.y}
        r={ring}
        stroke-width={mapMetrics.targetRing}
      />
    </g>
  {/if}

  {#if revealed && isPlace}
    {#if nameRect}
      <text
        class="pointer-events-none animate-fade-in fill-ink stroke-place-paper text-footnote"
        aria-hidden="true"
        x={nameRect.x}
        y={nameRect.y + nameRect.height / 2}
        dominant-baseline="central"
        paint-order="stroke"
        stroke-width={2 * mapMetrics.halo}
        stroke-linejoin="round"
      >
        {name}
      </text>
    {/if}
    <!-- The name once, invisible, for its box. -->
    <text class="invisible text-footnote" aria-hidden="true" bind:this={measurer}>{name}</text>
  {/if}
</svg>

<!-- Pending: Inhale's ring around the held pick, breathing with the screen; kept while the pick moves, so it stays in
     phase. In its own small svg, on its own layer: breathing inside the map's svg, it had WebKit lay out and repaint the
     whole map every frame. -->
{#if pinAt}
  <svg
    class="pointer-events-none absolute inset-0 size-full will-change-transform"
    aria-hidden="true"
    out:fade={{ duration: reducedMotion() ? 0 : 150 }}
  >
    <circle
      class="inhale-ring fill-transparent stroke-ink"
      cx={pinAt.x}
      cy={pinAt.y}
      r={PLACE_PENDING_RING / 2}
      stroke-width={PLACE_PENDING_RING_WIDTH}
    />
  </svg>
{/if}
