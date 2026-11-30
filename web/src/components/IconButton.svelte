<script lang="ts">
  import Icon, { type IconName } from "./Icon.svelte";

  let {
    icon,
    label,
    testid,
    disabled = false,
    onclick,
  }: { icon: IconName; label: string; testid: string; disabled?: boolean; onclick: () => void } = $props();
</script>

<button
  type="button"
  class="grid size-11 shrink-0 cursor-pointer place-items-center rounded-full text-ink focus-ring hover:bg-hairline disabled:cursor-default disabled:text-ink-receded disabled:hover:bg-transparent"
  aria-label={label}
  title={label}
  data-testid={testid}
  {disabled}
  {onclick}
>
  <Icon name={icon} />
</button>
