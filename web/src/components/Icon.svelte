<script lang="ts" module>
  // The icon set (web-app.md §1.5): SF Symbols' regular weight redrawn, 1.6 px stroke at 22 px, round caps.
  export type IconName =
    | "list"
    | "plus"
    | "xmark"
    | "retry"
    | "checkmark"
    | "search"
    | "xmarkCircleFill"
    | "gear"
    | "back"
    | "uturnBackward"
    | "stack"
    | "filter"
    | "filterFill";
</script>

<script lang="ts">
  // `size` and `stroke` default to the icon-button glyph; the search field's glyph is smaller (§5).
  let { name, size = "size-5.5", stroke = 1.6 }: { name: IconName; size?: string; stroke?: number } = $props();
</script>

<svg
  class={size}
  viewBox="0 0 24 24"
  fill="none"
  stroke="currentColor"
  stroke-width={stroke}
  stroke-linecap="round"
  stroke-linejoin="round"
  aria-hidden="true"
>
  {#if name === "list"}
    <path d="M9 6h11M9 12h11M9 18h11" /><circle cx="4.5" cy="6" r=".6" /><circle cx="4.5" cy="12" r=".6" /><circle
      cx="4.5"
      cy="18"
      r=".6"
    />
  {:else if name === "plus"}
    <path d="M12 4v16M4 12h16" />
  {:else if name === "xmark"}
    <path d="M6 6l12 12M18 6L6 18" />
  {:else if name === "retry"}
    <path d="M19.5 12a7.5 7.5 0 1 1-2.2-5.3" /><path d="M19.5 4v4h-4" />
  {:else if name === "checkmark"}
    <path d="M5 12.5l4.5 4.5L19 7" />
  {:else if name === "search"}
    <circle cx="10.5" cy="10.5" r="6.5" /><path d="M15.5 15.5L20 20" />
  {:else if name === "gear"}
    <path
      d="M21.32 10.15L21.32 13.85L19.06 13.4L17.99 16L19.9 17.28L17.28 19.9L16 17.99L13.4 19.06L13.85 21.32L10.15 21.32L10.6 19.06L8 17.99L6.72 19.9L4.1 17.28L6.01 16L4.94 13.4L2.68 13.85L2.68 10.15L4.94 10.6L6.01 8L4.1 6.72L6.72 4.1L8 6.01L10.6 4.94L10.15 2.68L13.85 2.68L13.4 4.94L16 6.01L17.28 4.1L19.9 6.72L17.99 8L19.06 10.6Z"
    /><circle cx="12" cy="12" r="3" />
  {:else if name === "stack"}
    <rect x="4.5" y="8" width="15" height="12" rx="2.5" /><path d="M7.5 4.5h9" />
  {:else if name === "uturnBackward"}
    <path d="M9 14L4 9l5-5" /><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11" />
  {:else if name === "back"}
    <path d="M15 5l-7 7 7 7" />
  {:else if name === "filter"}
    <!-- line.3.horizontal.decrease.circle (spec 045). -->
    <circle cx="12" cy="12" r="9.5" /><path d="M7.5 8.5h9M9 12h6M10.5 15.5h3" />
  {:else if name === "filterFill"}
    <!-- line.3.horizontal.decrease.circle.fill: an ink disc, the lines cut out in the background. -->
    <circle cx="12" cy="12" r="10.25" fill="currentColor" stroke="none" /><path
      class="stroke-background"
      d="M7.5 8.5h9M9 12h6M10.5 15.5h3"
    />
  {:else if name === "xmarkCircleFill"}
    <!-- §12 item 10's 17-unit glyph on this 24 grid: a full disc, an x from 6 to 11 (×24/17), cut in surface. -->
    <circle cx="12" cy="12" r="12" fill="currentColor" stroke="none" /><path
      class="stroke-surface"
      d="M8.5 8.5l7 7M15.5 8.5l-7 7"
    />
  {/if}
</svg>
