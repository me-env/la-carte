// Pending: Inhale (spec 056 "Pending on a location card"; free placement only, owner 2026-12-17): the held root's
// anchor, the release and cancel keyframes, and Reduce Motion letting go at once.
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  CANCEL_MS,
  cancelFrames,
  holdAt,
  letGo,
  releaseFrames,
  RELEASE_MS,
  rootPoint,
  SETTLE_SLACK_MS,
} from "../src/lib/inhale";

const held = { scale: "0.968", radius: "55px", rim: "rgba(255, 255, 255, 0.13)" };

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

describe("the anchor", () => {
  it("is the screen point itself while the root isn't scaled", () => {
    expect(rootPoint({ x: 120, y: 300 }, { left: 0, top: 0, width: 400 }, 400)).toEqual({ x: 120, y: 300 });
  });

  it("is unscaled from the root's box on screen, whatever origin it is scaled about", () => {
    // A 400 px root held at 0.963 about (100, 200): its box starts at 100·(1 − 0.963) = 3.7 px.
    const scale = 0.963;
    const origin = { x: 100, y: 200 };
    const box = { left: origin.x * (1 - scale), top: origin.y * (1 - scale), width: 400 * scale };
    const layout = { x: 300, y: 500 };
    const screen = { x: origin.x + (layout.x - origin.x) * scale, y: origin.y + (layout.y - origin.y) * scale };
    const p = rootPoint(screen, box, 400);
    expect(p.x).toBeCloseTo(layout.x, 9);
    expect(p.y).toBeCloseTo(layout.y, 9);
  });

  it("falls back to the screen point when the root has no size (no layout)", () => {
    expect(rootPoint({ x: 5, y: 6 }, { left: 0, top: 0, width: 0 }, 0)).toEqual({ x: 5, y: 6 });
  });
});

describe("letting go", () => {
  it("release: held scale → 1.004 at 0.26 s (of 0.56 s, ease-in-out), then a no-bounce settle to 1", () => {
    const frames = releaseFrames(held);
    expect(frames.map((f) => f.scale)).toEqual(["0.968", "1.004", "1"]);
    expect(frames[1]!.offset! * RELEASE_MS).toBeCloseTo(260, 9);
    expect(frames[0]!.easing).toBe("cubic-bezier(0.45, 0, 0.55, 1)");
    // Corners and rim are gone by the overshoot's peak.
    expect(frames[1]).toMatchObject({ borderRadius: "0px", outlineColor: "transparent" });
  });

  it("cancel: straight back to 1, no overshoot", () => {
    expect(cancelFrames(held).map((f) => f.scale)).toEqual(["0.968", "1"]);
  });
});

describe("the root", () => {
  function setup(reduce: boolean) {
    const root = document.createElement("div");
    const animate = vi.fn(() => ({ finished: Promise.resolve(), cancel() {} }) as unknown as Animation);
    root.animate = animate;
    vi.stubGlobal("matchMedia", (query: string) => ({ matches: reduce && query.includes("reduce") }));
    vi.stubGlobal("getComputedStyle", () => ({
      scale: held.scale,
      borderTopLeftRadius: held.radius,
      outlineColor: held.rim,
      transformOrigin: "",
    }));
    return { root, animate };
  }

  it("holds at the point (origin vars, class), re-targets without re-adding, releases with the overshoot", () => {
    vi.useFakeTimers();
    const { root, animate } = setup(false);
    holdAt(root, { x: 40, y: 80 });
    expect(root.classList.contains("inhale")).toBe(true);
    expect(root.style.getPropertyValue("--inhale-x")).toBe("40px");
    expect(root.style.getPropertyValue("--inhale-y")).toBe("80px");
    holdAt(root, { x: 50, y: 90 });
    expect(root.style.getPropertyValue("--inhale-x")).toBe("50px");
    letGo(root, true);
    expect(root.classList.contains("inhale")).toBe(false);
    expect(root.classList.contains("inhale-out")).toBe(true);
    expect(animate).toHaveBeenCalledWith(releaseFrames(held), RELEASE_MS);
    vi.advanceTimersByTime(RELEASE_MS + SETTLE_SLACK_MS - 1);
    expect(root.classList.contains("inhale-out")).toBe(true);
    vi.advanceTimersByTime(1);
    expect(root.classList.contains("inhale-out")).toBe(false);
    vi.useRealTimers();
  });

  it("a let-go whose animation never reports finished still ends on time (WebKit under load)", () => {
    vi.useFakeTimers();
    const { root, animate } = setup(false);
    const cancel = vi.fn();
    animate.mockReturnValueOnce({ finished: new Promise(() => {}), cancel } as unknown as Animation);
    holdAt(root, { x: 40, y: 80 });
    letGo(root, false);
    vi.advanceTimersByTime(CANCEL_MS + SETTLE_SLACK_MS);
    expect(root.classList.contains("inhale-out")).toBe(false);
    expect(cancel).toHaveBeenCalled();
    vi.useRealTimers();
  });

  it("a cancel eases back without the overshoot", () => {
    const { root, animate } = setup(false);
    holdAt(root, { x: 40, y: 80 });
    letGo(root, false);
    expect(animate).toHaveBeenCalledWith(cancelFrames(held), { duration: 250, easing: "ease-in-out" });
  });

  it("a hold during the let-go cancels it and drops inhale-out", () => {
    const { root, animate } = setup(false);
    const cancel = vi.fn();
    animate.mockReturnValueOnce({ finished: new Promise(() => {}), cancel } as unknown as Animation);
    holdAt(root, { x: 40, y: 80 });
    letGo(root, false);
    expect(root.classList.contains("inhale-out")).toBe(true);
    holdAt(root, { x: 60, y: 90 });
    expect(cancel).toHaveBeenCalled();
    expect(root.classList.contains("inhale-out")).toBe(false);
    expect(root.classList.contains("inhale")).toBe(true);
  });

  it("Reduce Motion: letting go is immediate, nothing animates", () => {
    const { root, animate } = setup(true);
    holdAt(root, { x: 40, y: 80 });
    letGo(root, true);
    expect(root.className).toBe("");
    expect(animate).not.toHaveBeenCalled();
  });

  it("nothing to let go when nothing is held", () => {
    const { root, animate } = setup(false);
    letGo(root, true);
    expect(animate).not.toHaveBeenCalled();
  });
});
