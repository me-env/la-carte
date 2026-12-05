// jsdom lacks a few browser APIs the components use; these stand-ins only keep them running.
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
