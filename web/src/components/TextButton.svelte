<script lang="ts">
  import type { Snippet } from "svelte";

  // A quiet title3 text button with its key cap under the label (web-app.md §6). `wide`: shown from 720 px only.
  // `column`: a rating button, 96 px wide from 1024 px so the four key caps sit on one grid (§14.6). `ink`: the
  // label's colour and weight classes (a past card's echo, spec 038).
  let {
    testid,
    wide = false,
    column = false,
    ink = "text-ink",
    onclick,
    children,
    hint,
  }: {
    testid: string;
    wide?: boolean;
    column?: boolean;
    ink?: string;
    onclick: () => void;
    children: Snippet;
    hint?: Snippet;
  } = $props();
</script>

<button
  type="button"
  class={[
    wide ? "hidden md:inline-flex" : "inline-flex",
    "min-h-11 min-w-11 cursor-pointer flex-col items-center justify-center gap-2 rounded-row px-4 text-title3 focus-ring hover:bg-hairline",
    ink,
    column && "lg:w-24",
  ]}
  data-testid={testid}
  {onclick}
>
  {@render children()}
  {@render hint?.()}
</button>
