// Pending: Inhale (spec 051 design notes "Pending: Inhale", spec 056 "Pending on a location card"). While a pick waits
// for its confirming tap, the app root takes the `inhale` class (app.css: draw-in, breath, corners, rim, backdrop)
// with its transform-origin at the pick's point; the confirming tap lets it go with a small overshoot, anything else
// (card change, undo, leaving the screen) eases it back. Reduce Motion: the class does nothing (the stage's tint
// instead) and letting go is immediate.
import type { Point } from "./transitMap";

/** The release: the held scale → 1.004 in 0.26 s ease-in-out (corners and rim gone with it), then a no-bounce settle to
 *  1, 0.56 s in all. */
export const RELEASE_MS = 560;
/** A cancel: back to 1 with Motion "standard", no overshoot. */
export const CANCEL_MS = 250;
/** The reveal reframes this long after the confirming tap: at the overshoot's peak, so the let-go reads first. */
export const REFRAME_DELAY_MS = 260;

/** The held look letting go starts from: the computed scale, corner radius and rim colour. */
export type Held = { scale: string; radius: string; rim: string };

/** Where a point seen on screen lies in the root's own unscaled box (what `transform-origin` takes). The root may be
 *  scaled about any origin (held, mid-breath, mid re-target): its box on screen against its layout width gives the
 *  scale, and the origin cancels out. */
export function rootPoint(screen: Point, box: { left: number; top: number; width: number }, width: number): Point {
  const scale = box.width > 0 && width > 0 ? box.width / width : 1;
  return { x: (screen.x - box.left) / scale, y: (screen.y - box.top) / scale };
}

/** The release keyframes (Web Animations), from the held look. */
export function releaseFrames(from: Held): Keyframe[] {
  return [
    { scale: from.scale, borderRadius: from.radius, outlineColor: from.rim, easing: "cubic-bezier(0.45, 0, 0.55, 1)" },
    {
      scale: "1.004",
      borderRadius: "0px",
      outlineColor: "transparent",
      offset: 260 / RELEASE_MS,
      easing: "cubic-bezier(0.22, 1, 0.36, 1)",
    },
    { scale: "1", borderRadius: "0px", outlineColor: "transparent" },
  ];
}

/** The cancel keyframes, from the held look. */
export function cancelFrames(from: Held): Keyframe[] {
  return [
    { scale: from.scale, borderRadius: from.radius, outlineColor: from.rim },
    { scale: "1", borderRadius: "0px", outlineColor: "transparent" },
  ];
}

const reducedMotion = () => matchMedia("(prefers-reduced-motion: reduce)").matches;

/** A let-go ends this long after its animation's duration: a frame or two for it to start. */
export const SETTLE_SLACK_MS = 40;

let leaving: Animation | null = null;
let settleTimer = 0;

/** Holds the root drawn in about `screen` (viewport px), or re-targets it there if already held (app.css transitions
 *  the origin). */
export function holdAt(root: HTMLElement, screen: Point): void {
  const point = rootPoint(screen, root.getBoundingClientRect(), root.offsetWidth);
  root.style.setProperty("--inhale-x", `${point.x}px`);
  root.style.setProperty("--inhale-y", `${point.y}px`);
  if (root.classList.contains("inhale")) return;
  settle(root);
  // Style flushed with the new origin first, so the class's origin transition doesn't slide it in from the centre.
  void getComputedStyle(root).transformOrigin;
  root.classList.add("inhale");
}

/** Lets the held root go: the release (confirmed) or a cancel. Nothing to animate under Reduce Motion. */
export function letGo(root: HTMLElement, confirmed: boolean): void {
  if (!root.classList.contains("inhale")) return;
  const style = getComputedStyle(root);
  const from: Held = { scale: style.scale, radius: style.borderTopLeftRadius, rim: style.outlineColor };
  root.classList.remove("inhale");
  if (reducedMotion() || !from.scale || from.scale === "none") return;
  root.classList.add("inhale-out");
  leaving = root.animate(
    confirmed ? releaseFrames(from) : cancelFrames(from),
    confirmed ? RELEASE_MS : { duration: CANCEL_MS, easing: "ease-in-out" },
  );
  // Ended by the clock, not by `finished`: WebKit under load (CI, a 1280 px reveal) can resolve it late, which left
  // `inhale-out` on. Cancelling a finished, unfilled animation changes nothing; a late one snaps to its end state.
  settleTimer = window.setTimeout(() => settle(root), (confirmed ? RELEASE_MS : CANCEL_MS) + SETTLE_SLACK_MS);
}

/** Ends a let-go (finished, or cut short by a new hold): the animation gone, the root unclipped. */
function settle(root: HTMLElement): void {
  clearTimeout(settleTimer);
  leaving?.cancel();
  leaving = null;
  root.classList.remove("inhale-out");
}
