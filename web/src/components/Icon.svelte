<script lang="ts" module>
  // The icon set (web-app.md §1.5): SF Symbols' regular weight redrawn, 1.6 px stroke at 22 px, round caps.
  export type IconName = "list" | "plus" | "xmark" | "retry" | "checkmark" | "search" | "xmarkCircleFill";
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
  {:else if name === "xmarkCircleFill"}
    <!-- §12 item 10's 17-unit glyph on this 24 grid: a full disc, an x from 6 to 11 (×24/17), cut in surface. -->
    <circle cx="12" cy="12" r="12" fill="currentColor" stroke="none" /><path
      class="stroke-surface"
      d="M8.5 8.5l7 7M15.5 8.5l-7 7"
    />
  {/if}
</svg>
