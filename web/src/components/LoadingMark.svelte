<script lang="ts">
  // The loading mark (spec 067 decision 4): nothing for 2 s after it mounts, then the pulsing logo.
  import Logo from "./Logo.svelte";

  let shown = $state(false);

  $effect(() => {
    const timer = setTimeout(() => (shown = true), 2_000);
    return () => clearTimeout(timer);
  });
</script>

{#if shown}
  <div data-testid="study.loading"><Logo variant="loading" class="size-16" /></div>
{/if}
