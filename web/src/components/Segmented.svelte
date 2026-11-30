<script lang="ts" generics="T extends string">
  // A segmented control (web-app.md §6 `Segmented`): toggle buttons with `aria-pressed`, the selected one on a surface
  // thumb. `class` places it (Basic | Person: `mx-auto my-4 w-55 grid-cols-2`).
  let {
    options,
    value,
    label,
    testid,
    class: placement,
    onChange,
  }: {
    options: { value: T; label: string }[];
    value: T;
    label: string;
    testid: string;
    class: string;
    onChange: (value: T) => void;
  } = $props();
</script>

<div class={["grid rounded-seg bg-ink/6 p-0.5", placement]} role="group" aria-label={label} data-testid={testid}>
  {#each options as option (option.value)}
    <button
      type="button"
      class="min-h-8 cursor-pointer rounded-thumb text-subheadline text-ink focus-ring aria-pressed:bg-surface aria-pressed:font-semibold aria-pressed:shadow-thumb"
      aria-pressed={option.value === value}
      data-testid="{testid}.{option.value}"
      onclick={() => onChange(option.value)}
    >
      {option.label}
    </button>
  {/each}
</div>
