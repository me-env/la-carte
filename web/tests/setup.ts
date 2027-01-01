// jsdom lacks a few browser APIs the components use; these stand-ins only keep them running.
import { textBox } from "./textBox";

globalThis.ResizeObserver ??= class {
  observe() {}
  unobserve() {}
  disconnect() {}
};

if (!HTMLDialogElement.prototype.showModal) {
  HTMLDialogElement.prototype.showModal = function (this: HTMLDialogElement) {
    this.open = true;
  };
  HTMLDialogElement.prototype.close = function (this: HTMLDialogElement) {
    this.open = false;
    this.dispatchEvent(new Event("close"));
  };
}

// A narrow window unless a test makes it wide (`wideWindow` in fakes.ts): App reads `matchMedia` once as it mounts.
globalThis.matchMedia ??= () =>
  ({ matches: false, addEventListener() {}, removeEventListener() {} }) as unknown as MediaQueryList;

// No layout: no drawn lines (`fitToWidestLine` then leaves the box alone).
Range.prototype.getClientRects ??= () => [] as unknown as DOMRectList;

// No text layout: an SVG text's box from its length and font class (the station map measures its labels, spec 049).
if (!("getBBox" in SVGElement.prototype)) {
  const kindOf = (el: Element) =>
    el.classList.contains("text-footnote") && el.classList.contains("font-semibold") ? "place" : "station";
  Object.defineProperty(SVGElement.prototype, "getBBox", {
    value(this: SVGElement) {
      const { width, height } = textBox(this.textContent ?? "", kindOf(this));
      return { x: 0, y: -height / 2, width, height };
    },
    configurable: true, // a test can stand in for the browser's hinting (StudyMap.test.ts)
  });
}

// No Web Animations: a Svelte transition's animation finishes at once (the station map's roundels fade out, spec 052).
Element.prototype.animate ??= function () {
  const animation = { onfinish: null as (() => void) | null, playState: "finished", currentTime: 0, cancel() {} };
  queueMicrotask(() => animation.onfinish?.());
  return animation as unknown as Animation;
};
