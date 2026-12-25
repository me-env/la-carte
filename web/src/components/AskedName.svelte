<script lang="ts">
  // A map card's question in the title's name row (spec 061 N3: the hidden station, the location name-it card): "?",
  // then the name in ink (it is the answer), cross-fading in the same cell; a plain swap under Reduce Motion. The name
  // carries `study.back`.
  let { name, revealed, testid }: { name: string; revealed: boolean; testid?: string } = $props();
</script>

<p class="grid text-center text-card-1 font-medium tracking-title text-ink" data-testid={testid}>
  {#if revealed}
    <span class="col-start-1 row-start-1 self-end opacity-0 motion-safe:animate-fade-out" aria-hidden="true">?</span>
    <span
      class="col-start-1 row-start-1 self-end text-balance card-wrap motion-safe:animate-fade-in"
      data-testid="study.back"
    >
      {name}
    </span>
  {:else}
    <span class="col-start-1 row-start-1 self-end">?</span>
  {/if}
</p>
