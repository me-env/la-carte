<script lang="ts" generics="T extends string">
  // A picker as a value row (web-app.md §5 Settings "Ask AI", §6 `Cell` + value): the label left, the value and an
  // up/down chevron right, like iOS's menu picker. The native <select> lies transparent over the whole row, so a click
  // anywhere opens the browser's own menu and the keyboard works as on any <select>; the row draws its focus ring.
  let {
    label,
    options,
    value,
    testid,
    onChange,
  }: {
    label: string;
    options: { value: T; label: string }[];
    value: T;
    testid: string;
    onChange: (value: T) => void;
  } = $props();
</script>

<label
  class="relative flex min-h-11 w-full cursor-pointer items-center justify-between gap-4 px-4 py-2.75 text-left hover:bg-ink/4 has-focus-visible:outline-2 has-focus-visible:-outline-offset-2 has-focus-visible:outline-ink"
>
  <span>{label}</span>
  <span class="inline-flex items-center gap-1.5 text-ink-secondary" aria-hidden="true">
    {options.find((option) => option.value === value)?.label}
    <svg
      class="h-3.25 w-2.25"
      viewBox="0 0 9 13"
      fill="none"
      stroke="currentColor"
      stroke-width="1.6"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <path d="M1.5 4.5L4.5 1.5l3 3M1.5 8.5l3 3 3-3" />
    </svg>
  </span>
  <select
    class="absolute inset-0 cursor-pointer opacity-0"
    aria-label={label}
    data-testid={testid}
    onchange={(event) => onChange(event.currentTarget.value as T)}
  >
    {#each options as option (option.value)}
      <option value={option.value} selected={option.value === value}>{option.label}</option>
    {/each}
  </select>
</label>
