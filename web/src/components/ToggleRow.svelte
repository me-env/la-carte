<script lang="ts">
  // A switch row (spec 041 "Heavier first letter"): the label left, an iOS-shaped switch right (51 × 31). No green in
  // the app (design-system.md): the knob is white in every state; on, the track is `switch-on` (ink in light, grey in
  // dark), off a light grey. A native checkbox with `role="switch"` carries the state and the keyboard; the row is its label,
  // so a click anywhere toggles it, and the row draws its focus ring.
  let {
    label,
    checked,
    testid,
    onChange,
  }: { label: string; checked: boolean; testid: string; onChange: (checked: boolean) => void } = $props();
</script>

<label
  class="flex min-h-11 w-full cursor-pointer items-center justify-between gap-4 px-4 py-1.5 text-left hover:bg-ink/4 has-focus-visible:outline-2 has-focus-visible:-outline-offset-2 has-focus-visible:outline-ink"
>
  <span>{label}</span>
  <input
    type="checkbox"
    role="switch"
    class="peer sr-only"
    {checked}
    data-testid={testid}
    onchange={(event) => onChange(event.currentTarget.checked)}
  />
  <span
    class="relative h-7.75 w-12.75 shrink-0 rounded-full bg-ink/16 transition-colors peer-checked:bg-switch-on after:absolute after:top-0.5 after:left-0.5 after:size-6.75 after:rounded-full after:bg-knob after:shadow-thumb after:transition-transform peer-checked:after:translate-x-5"
    aria-hidden="true"
  ></span>
</label>
