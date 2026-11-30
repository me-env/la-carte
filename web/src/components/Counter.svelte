<script lang="ts">
  import { isDone, type Ladder } from "../lib/ladder";

  // Study's counter "8 to review" (spec 021): only the number in accent. It opens the milestones popover, a native
  // `popover` (Esc and an outside click close it); with no ladder yet it does nothing.
  let { count, unit, ladder }: { count: number; unit: string; ladder: Ladder | null } = $props();
</script>

<button
  type="button"
  class="inline-flex min-h-11 cursor-pointer items-center rounded-full px-4 text-subheadline text-ink-secondary focus-ring anchor-counter hover:bg-hairline"
  aria-label="Milestones: {count} {unit}"
  data-testid="study.remaining"
  popovertarget={ladder ? "milestones" : undefined}
>
  <span><span class="font-normal text-accent">{count}</span> {unit}</span>
</button>

{#if ladder}
  <div
    id="milestones"
    popover="auto"
    class="under-counter w-55 rounded-row bg-surface p-4 text-body text-ink shadow-popover"
    data-testid="study.milestones"
  >
    <ul class="grid gap-4">
      {#each ladder.rows as row (row.kind)}
        <li data-testid="study.milestone.{row.kind}">
          {#if isDone(row)}
            <span class="flex justify-between gap-4 text-ink-secondary" aria-label="{row.label}, done">
              <span>{row.label}</span>
              <svg
                class="size-4.5"
                viewBox="0 0 18 18"
                fill="none"
                stroke="currentColor"
                stroke-width="2"
                stroke-linecap="round"
                stroke-linejoin="round"
                aria-hidden="true"
              >
                <path d="M3 9.5l4 4 8-9" />
              </svg>
            </span>
          {:else}
            <span class="flex justify-between gap-4">
              <span>{row.label}</span>
              <span class="text-ink-secondary tabular-nums">{row.done}/{row.total}</span>
            </span>
            <progress class="mt-2 block h-1 w-full progress-ink" value={row.done} max={row.total}>
              {row.done}/{row.total}
            </progress>
          {/if}
        </li>
      {/each}
    </ul>
  </div>
{/if}
