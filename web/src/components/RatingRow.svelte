<script lang="ts">
  import type { Rating } from "../lib/types";
  import KeyHint from "./KeyHint.svelte";
  import TextButton from "./TextButton.svelte";

  // Show answer, then Forgot · Got it on a phone; from 720 px Forgot · Hard · Got it · Easy (spec 034 AC 10). Caps:
  // ← → with two buttons, 1 2 3 4 with four. While ↓/↑ is held, a phone's Forgot / Got it read Hard / Easy (019 #6).
  let {
    revealed,
    heldArrow,
    onReveal,
    onRate,
  }: {
    revealed: boolean;
    heldArrow: Rating | null;
    onReveal: () => void;
    onRate: (rating: Rating) => void;
  } = $props();
</script>

<!-- Below 720 px both labels share one cell, the inactive one invisible, so the button never changes width. -->
{#snippet relabelled(label: string, held: string, isHeld: boolean)}
  <span class="grid *:col-start-1 *:row-start-1">
    <span class={[isHeld && "invisible md:visible"]}>{label}</span>
    <span class={["md:hidden", !isHeld && "invisible"]}>{held}</span>
  </span>
{/snippet}

{#snippet twoOrFour(arrow: string, digit: string)}
  <span class="md:hidden">{arrow}</span><span class="hidden md:inline">{digit}</span>
{/snippet}

<footer
  id="study-rating-row"
  class="flex min-h-dock items-start justify-center gap-10 px-6 pt-4 pb-12 md:gap-8 md:pb-6 lg:gap-2"
>
  {#if !revealed}
    <TextButton testid="study.reveal" onclick={onReveal}>
      Show answer
      {#snippet hint()}<KeyHint>Space</KeyHint>{/snippet}
    </TextButton>
  {:else}
    <TextButton testid="study.rate.again" column onclick={() => onRate("again")}>
      {@render relabelled("Forgot", "Hard", heldArrow === "hard")}
      {#snippet hint()}<KeyHint>{@render twoOrFour("←", "1")}</KeyHint>{/snippet}
    </TextButton>
    <TextButton testid="study.rate.hard" column wide onclick={() => onRate("hard")}>
      Hard
      {#snippet hint()}<KeyHint>2</KeyHint>{/snippet}
    </TextButton>
    <TextButton testid="study.rate.good" column onclick={() => onRate("good")}>
      {@render relabelled("Got it", "Easy", heldArrow === "easy")}
      {#snippet hint()}<KeyHint>{@render twoOrFour("→", "3")}</KeyHint>{/snippet}
    </TextButton>
    <TextButton testid="study.rate.easy" column wide onclick={() => onRate("easy")}>
      Easy
      {#snippet hint()}<KeyHint>4</KeyHint>{/snippet}
    </TextButton>
  {/if}
</footer>
