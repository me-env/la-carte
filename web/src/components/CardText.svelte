<script lang="ts">
  import { accentSegments } from "../lib/cardType";
  import { getCardStyle } from "../state/cardStyle.svelte";

  // A card text's content (spec 041 decision 6): with "Heavier first letter" on, each word's first character one
  // weight step above `weight`, same colour (`card-accent`: in American Typewriter, which has no medium, the regular
  // face with a thin stroke). Off, the bare text, so the default DOM is unchanged. The spans stay inline: one string to copy.
  let { text, weight }: { text: string; weight: "font-normal" | "font-medium" } = $props();

  const cardStyle = getCardStyle();
  const heavier = { "font-normal": "font-medium", "font-medium": "font-semibold" };
</script>

{#if cardStyle?.firstLetter}{#each accentSegments(text) as piece, index (index)}{#if piece.accent}<span
        class="{heavier[weight]} card-accent"
      >
        {piece.text}
      </span>{:else}{piece.text}{/if}{/each}{:else}{text}{/if}
