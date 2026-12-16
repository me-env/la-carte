<script lang="ts">
  import { middleTruncate } from "../state/ankiImport.svelte";

  // A file name cut in the middle as Finder does ("French voca…ry.apkg"), measured against the line's width; CSS's
  // own `truncate` can only cut at the end, and leaves a gap before a kept extension. Its parent gives it the width
  // (a `flex-1` cell), so the shorter text never narrows the line it is measured against.
  let { name }: { name: string } = $props();

  let width = $state(0);
  let line = $state<HTMLElement>();

  /** Whether a text fits the line in the line's own font (canvas measure; without a canvas, it all fits). */
  function fitsIn(element: HTMLElement, available: number) {
    const context = document.createElement("canvas").getContext("2d");
    if (!context) return () => true;
    const font = getComputedStyle(element);
    context.font = `${font.fontStyle} ${font.fontWeight} ${font.fontSize} ${font.fontFamily}`;
    return (text: string) => context.measureText(text).width < available;
  }

  const shown = $derived(line && width > 0 ? middleTruncate(name, fitsIn(line, width)) : name);
</script>

<span bind:this={line} bind:clientWidth={width} class="block truncate">
  <span aria-hidden="true">{shown}</span><span class="sr-only">{name}</span>
</span>
