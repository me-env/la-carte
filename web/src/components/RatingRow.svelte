<script lang="ts">
  import type { Rating } from "../lib/types";
  import KeyHint from "./KeyHint.svelte";
  import TextButton from "./TextButton.svelte";

  // Show answer, then Forgot · Got it on a phone; from 720 px Forgot · Hard · Got it · Easy (spec 034 AC 10). Caps:
  // ← → with two buttons, 1 2 3 4 with four. While ↓/↑ is held, a phone's Forgot / Got it read Hard / Easy (019 #6).
  // On a past card (spec 038) the row echoes its `given` rating as a held drag does: that side reads the grade in
  // semibold, the others secondary; a button sends the rating it reads (the store keeps the given one).
  let {
    revealed,
    heldArrow,
    given = null,
    onReveal,
    onRate,
  }: {
    revealed: boolean;
    heldArrow: Rating | null;
    given?: Rating | null;
    onReveal: () => void;
    onRate: (rating: Rating) => void;
  } = $props();

  const relabel = $derived(heldArrow ?? given);

  const isLeft = (rating: Rating) => rating === "again" || rating === "hard";

  /** Forgot and Got it stand for their whole side on a phone; Hard and Easy show from 720 px only. */
  function ink(rating: Rating): string {
    if (!given) return "text-ink";
    if (rating === given) return "font-semibold text-ink";
    const phoneSide = (rating === "again" || rating === "good") && isLeft(rating) === isLeft(given);
    return phoneSide ? "font-semibold text-ink md:font-normal md:text-ink-secondary" : "text-ink-secondary";
  }

  /** With two buttons, the side echoing Hard or Easy sends that grade. Read at click time: no listener needed. */
  function rateSide(rating: Rating, echoed: Rating) {
    const fourButtons = matchMedia("(min-width: 45rem)").matches;
    onRate(given === echoed && !fourButtons ? echoed : rating);
  }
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
    <TextButton testid="study.rate.again" column ink={ink("again")} onclick={() => rateSide("again", "hard")}>
      {@render relabelled("Forgot", "Hard", relabel === "hard")}
      {#snippet hint()}<KeyHint>{@render twoOrFour("←", "1")}</KeyHint>{/snippet}
    </TextButton>
    <TextButton testid="study.rate.hard" column wide ink={ink("hard")} onclick={() => onRate("hard")}>
      Hard
      {#snippet hint()}<KeyHint>2</KeyHint>{/snippet}
    </TextButton>
    <TextButton testid="study.rate.good" column ink={ink("good")} onclick={() => rateSide("good", "easy")}>
      {@render relabelled("Got it", "Easy", relabel === "easy")}
      {#snippet hint()}<KeyHint>{@render twoOrFour("→", "3")}</KeyHint>{/snippet}
    </TextButton>
    <TextButton testid="study.rate.easy" column wide ink={ink("easy")} onclick={() => onRate("easy")}>
      Easy
      {#snippet hint()}<KeyHint>4</KeyHint>{/snippet}
    </TextButton>
  {/if}
</footer>
