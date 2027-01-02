<script lang="ts">
  import { untrack } from "svelte";
  import { fade } from "svelte/transition";
  import { cityBaseCache, zoomBucket } from "../lib/geoShape";
  import { isShortcut, zoomFor } from "../lib/keys";
  import {
    between,
    casingWidth,
    clampZoom,
    fittedViewport,
    framing,
    hasMoved,
    hitTest,
    labelAt,
    landmarkAt,
    landmarkRects,
    mapCardLabels,
    mapCardRoundels,
    placeFades,
    pinned,
    PLACE_BASE_CLEAR,
    PLACE_BASE_REACH,
    PLACE_DOT,
    PLACE_DOT_RING,
    PLACE_KEY_ZOOM,
    PLACE_PICK_CROSS,
    PLACE_PICK_CROSS_WIDTH,
    PLACE_ROAD,
    PLACE_SELECTED,
    PLACE_SELECTED_HALO,
    PLACE_STROKE,
    PLACE_TAP_SLOP,
    pxPerUnit,
    placeSize,
    placeLabels,
    placeStrokes,
    revealNames,
    revealRoundels,
    roundelLabel,
    startViewport,
    stationNamed,
    svgTransform,
    toScreen,
    toUnit,
    unitPath,
    wheelZoom,
    windowViewport,
    zoomAt,
    zoomText,
    type Frame,
    type MapLabel,
    type Viewport,
  } from "../lib/placeMap";
  import { isContextPress } from "../lib/pointer";
  import {
    edgeFadeStops,
    landmarkOpacity,
    mapMetrics,
    roundelRect,
    type MapRoundel,
    type Point,
    type Rect,
    type Size,
  } from "../lib/transitMap";
  import type { NetworkMap, TransitLine } from "../lib/types";
  import { LANDMARK_GLYPH, markRect } from "../lib/mapLabels";
  import LandmarkMarker from "./LandmarkMarker.svelte";

  // A place card's map (spec 051 "Web", "Design notes"): one inline SVG filling its frame. The network (base layers,
  // casings, line strokes) is drawn in unit coordinates inside one transformed group, strokes with
  // `vector-effect="non-scaling-stroke"` at the zoom's width; dots, marks and labels are placed in frame px from the
  // viewport (`lib/placeMap.ts`), so every size stays constant while zooming. While hidden: a press that moves less than
  // 5 px is a tap (the nearest dot within 22 px), more is a pan; two pointers pinch; the wheel and trackpad pinch zoom
  // at the pointer; `+` / `-` zoom at the centre. Revealed: framed on the answer (and the wrong pick), then frozen, so
  // the card's own double-click and right-click (spec 050) work on it. No station name is drawn before the reveal.
  // The parent keys this component by card, so each card starts in the fitted view.
  //
  // A station map card (spec 052) passes `target` and `halfWidth` instead of `station`: the map starts on the card's
  // 049 window, draws 049's target ring (never named), the offered `names` from 3×, and the edge roundels of its
  // `lines` (spec 057 N11, placed once on the start framing) until the view first moves. A tap anywhere on it is
  // `onmaptap` (the card reveals); `frozen` once revealed. A place card starts zoomed to fill a wide slot (N15) and gets
  // its edge roundels once its reveal framing has settled (N13).
  //
  // Layers, bottom up: base, lines, station dots, marks (target ring, roundels, pick, answer), offered and revealed
  // names, then the landmarks (marker and label) last, out of the edge fades (spec 066 decision 8; the layout keeps
  // them clear of dots, marks and names, so nothing under them shows the difference).
  //
  // Its edges fade to the paper over 40 px of screen at every size, over everything but the landmarks (specs 057, 061
  // N4): `edge="place"` (a place card) by two nested CSS masks (`map-fade-y`, `map-fade-x`, = `placeFades`, the
  // straight 0 → 1 of `edgeFadeStops`), the fitted view in the clear area inside them; `edge="station"` (a station map
  // card) by two nested SVG masks (N14's feather). The landmarks are drawn over it in a second SVG, same frame px, each
  // marker and label at one opacity, the lowest the fades give over their boxes (`landmarkOpacity`), recomputed as the
  // view moves. Roundels sit inside the clear area (N5). Labels are laid out once per zoom bucket and drawn beside their
  // points (spec 065): a pan never moves one off its point, a landmark fades as one unit. The base is shaped for the
  // zoom bucket (`shapeCityBase`): parks, roads, then flat water over them (N6); its straight ±1.6 clip fades to the
  // paper from ±1.2 under four gradient rects in unit coordinates, under the tracks (N8).
  let {
    map,
    hiddenPlaces,
    station,
    pick = null,
    revealed = false,
    onSelect,
    target: targetName,
    halfWidth,
    names: offered = [],
    lines = [],
    frozen,
    onmaptap,
    testid = "study.place",
    label: givenLabel,
    edge,
  }: {
    map: NetworkMap;
    hiddenPlaces: string[];
    /** A place card's asked station (the answer). */
    station?: string;
    /** The station tapped: it reveals the card at once (spec 051, owner 2026-12-17); null: none. */
    pick?: string | null;
    revealed?: boolean;
    onSelect?: (name: string) => void;
    /** A station map card's asked station: its target ring, and the start framing's centre. */
    target?: string;
    /** The 049 window's half-width (network units): the start framing (spec 052 decision 4). */
    halfWidth?: number;
    /** The names drawn beside their dots, nearest first. */
    names?: string[];
    /** The card's lines (map order): the edge roundels, drawn while the view is at the start framing. */
    lines?: TransitLine[];
    /** No pan, zoom or tap: by default once revealed. */
    frozen?: boolean;
    /** Any tap on the map (a station map card reveals). */
    onmaptap?: () => void;
    testid?: string;
    label?: string;
    /** How its edges fade to the paper: a place card's frame, or a station map card's. */
    edge?: "place" | "station";
  } = $props();

  const still = $derived(frozen ?? revealed);
  const id = $props.id();

  let svg: SVGSVGElement | undefined = $state();
  let frame = $state<Frame>({ width: 0, height: 0 });
  let viewport = $state<Viewport>(fittedViewport);

  const answer = $derived(station === undefined ? undefined : stationNamed(map, station));
  const targetStation = $derived(targetName === undefined ? undefined : stationNamed(map, targetName));
  const wrongPick = $derived(pick !== null && pick !== station ? stationNamed(map, pick) : undefined);
  const zoom = $derived(viewport.zoom);
  /** Rebuilt when the zoom changes only (a shared edge's offsets are px). */
  const drawn = $derived(placeStrokes(map, frame, zoom));
  const dot = $derived(placeSize(PLACE_DOT, zoom));
  const ring = $derived(placeSize(PLACE_DOT_RING, zoom));
  /** The roads' path data, once per map; water and parks shaped for the zoom bucket (the cache keeps them while the
   *  zoom stays in its half octave). */
  const roads = $derived(map.base.roads.map((road) => unitPath([road], false)));
  const cityBase = cityBaseCache();
  const shaped = $derived(frame.width > 0 ? cityBase(map.base, 1 / pxPerUnit(frame, zoomBucket(zoom))) : null);
  const parks = $derived(shaped ? shaped.parks.map((rings) => unitPath(rings, true)) : []);
  const water = $derived(shaped ? shaped.water.map((rings) => unitPath(rings, true)) : []);
  /** The base fade (N8), one rect per side in unit coordinates: paper at ±1.6 (`from`), clear at ±1.2 (`to`). The tall
   *  frame only: the square never shows the base's edge (its half side is `s`, the edge 1.6·s out, and a pan never
   *  shows more than 1× does), and in its SVG masks Chromium stalled on the gradient rects (E2E, 4 parallel workers). */
  const [reach, band] = [PLACE_BASE_REACH, PLACE_BASE_REACH - PLACE_BASE_CLEAR];
  const baseFades = [
    { side: "left", x: -reach, y: -reach, width: band, height: 2 * reach, from: [0, 0], to: [1, 0] },
    { side: "right", x: reach - band, y: -reach, width: band, height: 2 * reach, from: [1, 0], to: [0, 0] },
    { side: "top", x: -reach, y: -reach, width: 2 * reach, height: band, from: [0, 0], to: [0, 1] },
    { side: "bottom", x: -reach, y: reach - band, width: 2 * reach, height: band, from: [0, 1], to: [0, 0] },
  ] as const;
  const drawnFades = $derived(edge === "place" ? baseFades : []);
  $effect(() => {
    if (!svg) return;
    const el = svg;
    const measure = () => {
      const box = el.getBoundingClientRect();
      const size = { width: box.width, height: box.height };
      frame = edge === "place" ? { ...size, fades: placeFades } : size;
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  });

  // ---------- Labels: each text measured once (as the 049 map), in its own unscaled SVG ----------

  const textClass = { station: "text-footnote", place: "text-footnote font-semibold" };
  const halo = "stroke-place-paper";
  const placeNames = $derived(map.base.places.map((place) => place.name));
  /** The station names measured: the revealed ones (place card), or the offered ones (station map card). */
  const names = $derived(
    station === undefined ? offered : [station, ...(pick !== null && pick !== station ? [pick] : [])],
  );
  let measurer: SVGGElement | undefined = $state();
  let sizes = $state<Record<string, Size>>({});
  $effect(() => {
    void [placeNames, names, revealed];
    if (!measurer) return;
    const boxes: Record<string, Size> = {};
    for (const el of measurer.querySelectorAll("text")) {
      const box = el.getBBox();
      boxes[`${el.dataset.kind}:${el.textContent}`] = { width: Math.ceil(box.width), height: Math.ceil(box.height) };
    }
    sizes = boxes;
  });
  const sizeOf = (kind: "station" | "place", text: string): Size => sizes[`${kind}:${text}`] ?? { width: 0, height: 0 };

  const answerAt = $derived(answer && toScreen(viewport, frame, answer));
  const pickAt = $derived(wrongPick && toScreen(viewport, frame, wrongPick));
  /** The pick's mark: the solid dot and its halo. */
  const markSize = PLACE_SELECTED + 2 * PLACE_SELECTED_HALO;
  /** The zoom bucket: labels are laid out again only when it changes (spec 065), never on a pan. */
  const bucket = $derived(zoomBucket(zoom));
  const measurePlace = (name: string) => sizeOf("place", name);
  /** The card's start zoom: its bucket is laid out at it, so the start view keeps its names. */
  let startZoom = $state<number | null>(null);
  /** The reveal framing's zoom, set once on reveal: from then on its bucket is laid out at it instead. */
  let revealZoom = $state<number | null>(null);
  const framedZoom = $derived(revealZoom ?? startZoom);
  /** The bucket the place card's labels are laid out for: the reveal framing's from the reveal on, through its
   *  animation (a revealed map is frozen there), as iOS. */
  const placeBucket = $derived(revealZoom !== null ? zoomBucket(revealZoom) : bucket);
  /** The revealed names, laid out once at the reveal framing, like every label (spec 065), so they never overlap. */
  const revealedNames = $derived(
    revealZoom !== null && answer && station
      ? revealNames(
          map,
          hiddenPlaces,
          placeBucket,
          frame,
          measurePlace,
          { at: answer, name: station, diameter: mapMetrics.target, size: sizeOf("station", station) },
          wrongPick && pick ? { at: wrongPick, name: pick, diameter: markSize, size: sizeOf("station", pick) } : null,
          revealZoom,
        )
      : null,
  );
  /** A place card's landmarks, placed by the rule in `lib/placeMap.ts` for the bucket, clear of the revealed marks. */
  const placeLandmarks = $derived(
    placeLabels(
      map,
      hiddenPlaces,
      placeBucket,
      frame,
      measurePlace,
      revealed && answer ? answer : null,
      revealed && wrongPick ? [{ at: wrongPick, diameter: markSize }] : [],
      revealedNames ? [revealedNames.answer, ...(revealedNames.pick ? [revealedNames.pick] : [])] : [],
      framedZoom,
    ),
  );

  // ---------- Roundels until the first move: a station map card (052) from its start, a place card once revealed ----------

  /** The view the roundels are placed on, set once: a station map card's start framing (decision 4), a place card's
   *  settled reveal framing (N13); the next card is a new component. */
  let start = $state<Viewport | null>(null);
  $effect(() => {
    if (start || !targetStation || halfWidth === undefined || frame.width === 0 || frame.height === 0) return;
    const at = windowViewport(targetStation, halfWidth, frame);
    start = at;
    startZoom = at.zoom;
    viewport = at;
  });
  /** Once the view leaves `start` the roundels go, for good on this card. */
  let moved = $state(false);
  $effect(() => {
    if (start && !moved && hasMoved(start, viewport, frame)) moved = true;
  });
  const measureLabel = (kind: "station" | "place", name: string) => sizeOf(kind, name);
  /** A station map card's roundels, placed once on the start framing (N11): its names avoid the served ones only. */
  const startRoundels = $derived(
    start && targetStation
      ? mapCardRoundels(map, lines, hiddenPlaces, start, frame, measureLabel, targetStation, offered)
      : null,
  );
  const cardRoundels = $derived(moved ? null : startRoundels);
  const targetAt = $derived(targetStation && toScreen(viewport, frame, targetStation));
  /** The served roundels as labels fixed to their centres, taken once on the start framing. */
  const servedLabels = $derived.by(() => {
    const view = start;
    return view && startRoundels ? startRoundels.served.map((r) => roundelLabel(r, view, frame)) : [];
  });
  /** The start bucket's labels avoid the served roundels and keep their places once those go (spec 065 decision 4). */
  const startPinned = $derived(start && zoomBucket(start.zoom) === bucket ? servedLabels : []);
  const cardLabels = $derived(
    targetStation &&
      mapCardLabels(map, hiddenPlaces, bucket, frame, measureLabel, targetStation, offered, startPinned, startZoom),
  );
  /** Every fixed label where it is drawn at this view: beside its point, whatever the pan. */
  const at = (label: MapLabel) => ({ name: label.name, rect: labelAt(label, viewport, frame) });
  /** Every landmark's marker and label where they are drawn at this view, and the one opacity both are drawn at. */
  const places = $derived(
    (cardLabels ? cardLabels.places : placeLandmarks).map((l) => {
      const placed = landmarkAt(l, viewport, frame);
      return { ...placed, opacity: landmarkOpacity([placed.marker, placed.label], frame, edge ?? null) };
    }),
  );
  const offeredNames = $derived(cardLabels ? cardLabels.names.map(at) : []);
  const answerName = $derived(revealedNames && labelAt(revealedNames.answer, viewport, frame));
  const pickName = $derived(revealedNames?.pick && labelAt(revealedNames.pick, viewport, frame));
  /** What a revealed place card's roundels avoid, taken once on its settled framing: its names, landmarks and pick. */
  let revealTaken = $state<Rect[] | null>(null);
  /** A revealed place card's roundels, clear of `revealTaken` (N13): placed once, not on every frame of a move. */
  const placeRoundels = $derived(
    start && !moved && answer && !targetStation && revealTaken
      ? revealRoundels(map, start, frame, answer, revealTaken)
      : [],
  );
  const shownRoundels: MapRoundel[] = $derived(
    cardRoundels ? [...cardRoundels.served, ...cardRoundels.others] : placeRoundels,
  );

  // ---------- The view: animated framing on reveal and on `+` / `-` ----------

  let animation = 0;
  let target: Viewport | null = null;

  const reducedMotion = () => matchMedia("(prefers-reduced-motion: reduce)").matches;

  function stopAnimation() {
    cancelAnimationFrame(animation);
    target = null;
  }

  /** Motion "standard" (0.25 s, ease-in-out); Reduce Motion: a jump. Then `done`, unless stopped first. */
  function animateTo(to: Viewport, done?: () => void) {
    stopAnimation();
    if (reducedMotion()) {
      viewport = to;
      done?.();
      return;
    }
    const from = viewport;
    const start = performance.now();
    target = to;
    const step = (now: number) => {
      const t = Math.min(Math.max(now - start, 0) / 250, 1);
      const eased = t < 0.5 ? 2 * t * t : 1 - (-2 * t + 2) ** 2 / 2;
      viewport = between(from, to, eased);
      if (t < 1) animation = requestAnimationFrame(step);
      else {
        target = null;
        done?.();
      }
    };
    animation = requestAnimationFrame(step);
  }

  $effect(() => stopAnimation);

  /** A place card starts on its stations' central box (061 N13) on the first measured size. */
  let opened = false;
  $effect(() => {
    if (opened || station === undefined || frame.width === 0 || frame.height === 0) return;
    opened = true;
    untrack(() => {
      viewport = startViewport(frame, map.stations);
      startZoom = viewport.zoom;
    });
  });

  /** Frames the answer once revealed: animated from the hidden card, at once on a card shown revealed (038). Waits
   *  for the frame's size: framing a 0 × 0 frame would keep the fitted view. Once there, the roundels' view. */
  let wasHidden = false;
  let framed = false;
  $effect(() => {
    if (!revealed) {
      wasHidden = true;
      return;
    }
    if (framed || !answer || frame.width === 0 || frame.height === 0) return;
    framed = true;
    untrack(() => {
      const to = framing(viewport, frame, answer, wrongPick ?? null);
      revealZoom = to.zoom;
      const settle = () => {
        start = to;
        revealTaken =
          answerName && revealedNames
            ? [
                answerName,
                ...(pickName ? [pickName] : []),
                ...(pickAt ? [markRect({ c: pickAt, diameter: markSize })] : []),
                ...placeLandmarks.flatMap((p) => landmarkRects(landmarkAt(p, to, frame))),
              ]
            : null;
      };
      if (wasHidden) animateTo(to, settle);
      else {
        viewport = to;
        settle();
      }
    });
  });

  /** A press on the map never places the page's caret: after a drag, WebKit (macOS) left it next to the map and then
   *  walked every map node for the word around it on each frame (text candidates), ~350 ms, so input lagged. */
  function onmousedown(event: MouseEvent) {
    event.preventDefault();
  }

  function onkeydown(event: KeyboardEvent) {
    const key = zoomFor(event.key);
    if (!key || still || !isShortcut(event) || document.querySelector("dialog[open], :popover-open")) return;
    event.preventDefault();
    const factor = key === "zoomIn" ? PLACE_KEY_ZOOM : 1 / PLACE_KEY_ZOOM;
    const from = target ?? viewport;
    const centre = { x: frame.width / 2, y: frame.height / 2 };
    animateTo(zoomAt(from, frame, centre, clampZoom(from.zoom * factor)));
  }

  // ---------- Pointers: tap, pan, pinch (hidden card only) ----------

  /** The pointers down on the map, in frame px. */
  // eslint-disable-next-line svelte/prefer-svelte-reactivity -- gesture bookkeeping, never rendered
  const pointers = new Map<number, Point>();
  /** The one-pointer press: a tap until it moves `PLACE_TAP_SLOP` px or turns into a long press, then a pan. */
  let press: { id: number; start: Point; tap: boolean; panning: boolean } | null = null;
  let pinch: { distance: number; zoom: number; unit: Point } | null = null;
  let dragging = $state(false);
  let overDot = $state(false);

  /** A click sequence that began on the hidden map is the map's: the card's click and double-click don't see it (a
   *  double-click there is two taps, spec 051 "Web"). */
  let hiddenAtDown = false;
  let sequenceHidden = false;

  /** The event's point in frame px, whatever scale the box is drawn at on screen. */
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
    hiddenAtDown = !still;
    if (still || isContextPress(event) || event.button !== 0) return;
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
      overDot = !still && !onmaptap && hitTest(map.stations, viewport, frame, p) !== null;
      return;
    }
    pointers.set(event.pointerId, p);
    if (pinch && pointers.size >= 2) {
      const { distance, mid } = twoPointers();
      viewport = pinned(frame, pinch.unit, mid, (pinch.zoom * distance) / pinch.distance);
      return;
    }
    if (!press) return;
    if (!press.panning) {
      if (Math.hypot(p.x - press.start.x, p.y - press.start.y) < PLACE_TAP_SLOP) return;
      press.panning = true;
      press.tap = false;
      dragging = true;
      viewport = pinned(frame, toUnit(viewport, frame, press.start), p, viewport.zoom);
      return;
    }
    viewport = pinned(frame, toUnit(viewport, frame, last), p, viewport.zoom);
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
    if (tap && !still) {
      if (onmaptap) {
        onmaptap();
        return;
      }
      const index = hitTest(map.stations, viewport, frame, local(event));
      if (index === null) return;
      navigator.vibrate?.(18); // the tap that answers: 056's confirm haptic (Android only; Safari ignores it)
      onSelect?.(map.stations[index]!.name);
    }
  }

  /** A long press opens the Study menu (Study's handler); it never selects. */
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
      if (still) return;
      event.preventDefault();
      stopAnimation();
      viewport = zoomAt(
        viewport,
        frame,
        local(event),
        wheelZoom(viewport.zoom, event.deltaY, event.deltaMode, event.ctrlKey),
      );
    };
    const ongesturestart = (event: Event) => {
      event.preventDefault();
      gestureZoom = viewport.zoom;
    };
    // A touch pinch is the pointers' (iOS Safari fires both).
    const ongesturechange = (event: Event) => {
      event.preventDefault();
      if (still || pointers.size > 0) return;
      const gesture = event as GestureEvent;
      viewport = zoomAt(viewport, frame, local(gesture), gestureZoom * gesture.scale);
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
    still ? undefined : dragging ? "cursor-grabbing" : overDot ? "cursor-pointer" : "cursor-grab",
  );
  const label = $derived(
    givenLabel ??
      (!revealed
        ? `Map of ${map.network}`
        : `Map of ${map.network}: ${station}${wrongPick ? `. Your pick: ${pick}` : ""}`),
  );
</script>

<svelte:window {onkeydown} />

{#snippet name(text: string, rect: { x: number; y: number; height: number }, fill: string)}
  <text
    class={[textClass.station, halo, fill]}
    x={rect.x}
    y={rect.y + rect.height / 2}
    dominant-baseline="central"
    paint-order="stroke"
    stroke-width={2 * mapMetrics.halo}
    stroke-linejoin="round"
  >
    {text}
  </text>
{/snippet}

{#snippet roundelMarks()}
  {#if shownRoundels.length > 0}
    <g class="pointer-events-none" aria-hidden="true" out:fade={{ duration: reducedMotion() ? 0 : 250 }}>
      {#each shownRoundels as roundel (roundel.line.line)}
        {@const box = roundelRect(roundel)}
        <g data-testid="{testid}.roundel">
          <rect {...box} rx={mapMetrics.roundel / 2} fill={roundel.line.color} />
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
{/snippet}

{#if edge === "place"}
  <!-- Two nested masks, one per axis (no mask-composite: WebKit ignores it), over everything but the landmarks (spec
       061 N4). CSS, not SVG: Chromium stalled on the base fade's gradient rects inside SVG masks. -->
  <div class="absolute inset-0 map-fade-y">
    <div class="absolute inset-0 map-fade-x">
      {@render drawing()}
    </div>
  </div>
{:else}
  {@render drawing()}
{/if}

<!-- The landmarks last, out of the fades, over the map in the same frame px: each marker and its name at one opacity
     (spec 066 decision 8). -->
<svg class="pointer-events-none absolute inset-0 size-full select-none" aria-hidden="true">
  <defs>
    <path id="{id}-landmark" d={LANDMARK_GLYPH} />
  </defs>
  {#each places as place (place.name)}
    <LandmarkMarker
      c={{ x: place.marker.x + place.marker.width / 2, y: place.marker.y + place.marker.height / 2 }}
      glyph="#{id}-landmark"
      paper="place"
      testid="study.place.landmarkMarker"
      opacity={place.opacity}
    />
  {/each}
  {#each places as place (place.name)}
    <text
      class={[textClass.place, halo, "fill-map-landmark"]}
      x={place.label.x}
      y={place.label.y + place.label.height / 2}
      dominant-baseline="central"
      paint-order="stroke"
      stroke-width={2 * mapMetrics.halo}
      stroke-linejoin="round"
      opacity={place.opacity}
      data-testid="study.place.landmark"
    >
      {place.name}
    </text>
  {/each}
</svg>

{#snippet drawing()}
  <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_noninteractive_element_interactions -->
  <svg
    bind:this={svg}
    class={["absolute inset-0 size-full touch-none select-none", cursor]}
    role="img"
    aria-label={label}
    data-testid={testid}
    data-value={zoomText(zoom)}
    {onpointerdown}
    {onmousedown}
    {onpointermove}
    onpointerup={(event) => release(event, false)}
    onpointercancel={(event) => release(event, true)}
    onpointerleave={() => (overDot = false)}
    {oncontextmenu}
    {onclick}
    {ondblclick}
    {@attach zoomListeners}
  >
    <defs>
      {#each drawnFades as { side, from, to } (side)}
        <linearGradient id="{id}-base-{side}" x1={from[0]} y1={from[1]} x2={to[0]} y2={to[1]}>
          <stop offset="0" class="stop-place-paper" />
          <stop offset="1" class="stop-place-paper" stop-opacity="0" />
        </linearGradient>
      {/each}
      {#if edge === "station" && frame.width > 0}
        {#each [["h", "1", "0", frame.width], ["v", "0", "1", frame.height]] as const as [axis, x2, y2, length] (axis)}
          <linearGradient id="{id}-{axis}" x1="0" y1="0" {x2} {y2}>
            {#each edgeFadeStops("station", length) as [offset, opacity], i (i)}
              <stop {offset} stop-color="white" stop-opacity={opacity} />
            {/each}
          </linearGradient>
          <mask id="{id}-mask-{axis}" maskUnits="userSpaceOnUse" x="0" y="0" width={frame.width} height={frame.height}>
            <rect width={frame.width} height={frame.height} fill="url(#{id}-{axis})" />
          </mask>
        {/each}
      {/if}
    </defs>

    <!-- A station map card: everything but the landmarks fades over its outer 40 px (spec 061 N4). -->
    <g mask={edge === "station" ? `url(#${id}-mask-v)` : undefined}>
      <g mask={edge === "station" ? `url(#${id}-mask-h)` : undefined}>
        <g aria-hidden="true">
          <g transform={svgTransform(viewport, frame)}>
            {#each parks as d, i (i)}
              <path class="fill-map-park" fill-rule="evenodd" {d} />
            {/each}
            {#each roads as d, i (i)}
              <path
                class="fill-transparent stroke-map-road"
                vector-effect="non-scaling-stroke"
                stroke-width={placeSize(PLACE_ROAD, zoom)}
                stroke-linecap="round"
                stroke-linejoin="round"
                {d}
              />
            {/each}
            <!-- Flat water over the roads (N6): no road crosses a river. -->
            {#each water as d, i (i)}
              <path class="fill-map-sea" fill-rule="evenodd" {d} />
            {/each}
            {#each drawnFades as { side, ...rect } (side)}
              <rect x={rect.x} y={rect.y} width={rect.width} height={rect.height} fill="url(#{id}-base-{side})" />
            {/each}
            {#each drawn.casings as d, i (i)}
              <path
                class="fill-transparent stroke-place-paper"
                vector-effect="non-scaling-stroke"
                stroke-width={casingWidth(map.edges[i]!, zoom)}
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
                stroke-width={placeSize(PLACE_STROKE, zoom)}
                stroke-linecap={stroke.shared ? "butt" : "round"}
                stroke-linejoin="round"
                d={stroke.d}
                data-testid="study.place.stroke"
              />
            {/each}
          </g>
          {#each map.stations as s, i (i)}
            {@const c = toScreen(viewport, frame, s)}
            <circle
              class="fill-place-paper stroke-ink-secondary"
              cx={c.x}
              cy={c.y}
              r={(dot - ring) / 2}
              stroke-width={ring}
              data-testid="study.place.dot"
              data-index={i}
            />
          {/each}
        </g>

        <!-- Marks and names let the pointer through to the dots under them. -->
        <!-- A station map card: the target (never named), the roundels while at the start framing. -->
        {#if targetAt && cardLabels}
          <circle
            class="pointer-events-none fill-place-paper stroke-ink"
            cx={targetAt.x}
            cy={targetAt.y}
            r={(mapMetrics.target - mapMetrics.targetRing) / 2}
            stroke-width={mapMetrics.targetRing}
            data-testid="{testid}.target"
          />
          {@render roundelMarks()}
        {/if}

        {#if revealed && answerAt && station}
          {#if pickAt && pick}
            {@const h = PLACE_PICK_CROSS / 2}
            <g class="pointer-events-none" role="img" aria-label="Your pick: {pick}" data-testid="study.place.pick">
              <circle
                class="fill-place-paper"
                cx={pickAt.x}
                cy={pickAt.y}
                r={PLACE_SELECTED / 2 + PLACE_SELECTED_HALO}
              />
              <circle class="fill-ink-receded" cx={pickAt.x} cy={pickAt.y} r={PLACE_SELECTED / 2} />
              <path
                class="stroke-place-paper"
                stroke-width={PLACE_PICK_CROSS_WIDTH}
                stroke-linecap="round"
                d="M{pickAt.x - h} {pickAt.y - h}L{pickAt.x + h} {pickAt.y + h}M{pickAt.x + h} {pickAt.y -
                  h}L{pickAt.x - h} {pickAt.y + h}"
              />
            </g>
          {/if}
          <g class="pointer-events-none" role="img" aria-label={station} data-testid="study.place.answer">
            <circle
              class="fill-place-paper stroke-ink"
              cx={answerAt.x}
              cy={answerAt.y}
              r={(mapMetrics.target - mapMetrics.targetRing) / 2}
              stroke-width={mapMetrics.targetRing}
            />
          </g>
        {/if}

        <!-- Names: a station map card's offered names, then the revealed ones. -->
        <g class="pointer-events-none" aria-hidden="true">
          {#each offeredNames as placed (placed.name)}
            <g
              class="motion-safe:animate-fade-in"
              data-testid="{testid}.label"
              out:fade={{ duration: reducedMotion() ? 0 : 250 }}
            >
              {@render name(placed.name, placed.rect, "fill-ink")}
            </g>
          {/each}
          {#if revealed && station && answerName}
            <g class="animate-fade-in">
              {@render name(station, answerName, "fill-ink")}
              {#if pickName && pick}
                {@render name(pick, pickName, "fill-ink-secondary")}
              {/if}
            </g>
          {/if}
        </g>
        {#if edge === "place"}
          <!-- A revealed place card's roundels (N13). -->
          {@render roundelMarks()}
        {/if}
      </g>
    </g>

    <!-- Each text once, invisible, for its box: the places always, the names only once revealed, so no station name is
       in the page before the reveal. Inside the map's SVG, so the frame holds one media element. -->
    <g class="invisible" aria-hidden="true" bind:this={measurer}>
      {#each placeNames as text, i (i)}
        <text class={textClass.place} data-kind="place">{text}</text>
      {/each}
      {#if revealed || station === undefined}
        {#each names as text (text)}
          <text class={textClass.station} data-kind="station">{text}</text>
        {/each}
      {/if}
    </g>
  </svg>
{/snippet}
