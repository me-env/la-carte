<script lang="ts">
  import Icon, { type IconName } from "./Icon.svelte";

  let { icon, label, testid, onclick }: { icon: IconName; label: string; testid: string; onclick: () => void } =
    $props();
</script>

<button
  type="button"
  class="grid size-11 shrink-0 cursor-pointer place-items-center rounded-full text-ink focus-ring hover:bg-hairline"
  aria-label={label}
  title={label}
  data-testid={testid}
  {onclick}
>
  <Icon name={icon} />
</button>
