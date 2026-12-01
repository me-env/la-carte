<script lang="ts" module>
  export type Section = "study" | "cards" | "settings";
</script>

<script lang="ts">
  import { tick, type Snippet } from "svelte";
  import { isShortcut, navCommandFor } from "../lib/keys";
  import Icon, { type IconName } from "./Icon.svelte";
  import Logo from "./Logo.svelte";

  // The desktop shell from 1024 px (web-app.md §14.5): the sidebar (brand, Study, Cards with the note count, New card,
  // then Settings and the account at the bottom) and the content area. Its items go to the routes; S, D, N and / too.

  let {
    section,
    count,
    email,
    onGo,
    onAdd,
    onSearch,
    children,
  }: {
    section: Section;
    /** The number of notes, once the list has loaded. */
    count: number | null;
    email: string | null;
    onGo: (path: string) => void;
    onAdd: () => void;
    onSearch: () => void;
    children: Snippet;
  } = $props();

  let aside = $state<HTMLElement>();
  let content = $state<HTMLElement>();

  // Focus left on a sidebar item (Space and Enter would be that link's, not Study's) moves into the content, as native
  // apps do: on another section, and on a click of the item already showing. After a tick: a closing "Discard
  // changes?" puts focus back on the link first.
  function focusContent() {
    void tick().then(() => {
      if (aside?.contains(document.activeElement)) content?.focus();
    });
  }

  $effect(() => {
    void section;
    focusContent();
  });

  const item =
    "flex h-11 w-full cursor-pointer items-center gap-2.5 rounded-thumb px-2.5 text-subheadline text-ink focus-ring hover:bg-ink/4 keys:h-8";

  /** A plain click stays in the app; a modified one (new tab, new window) is the browser's. */
  function follow(event: MouseEvent, path: string) {
    if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    onGo(path);
    focusContent();
  }

  function onkeydown(event: KeyboardEvent) {
    if (event.defaultPrevented || !isShortcut(event)) return;
    if (document.querySelector("dialog[open], :popover-open")) return;
    const command = navCommandFor(event.key);
    if (!command) return;
    event.preventDefault();
    if (command === "study") onGo("/app/");
    else if (command === "cards") onGo("/app/cards");
    else if (command === "add") onAdd();
    else onSearch();
  }
</script>

<svelte:window {onkeydown} />

{#snippet nav(id: Section, path: string, icon: IconName, label: string, testid: string)}
  <a
    href={path}
    class={[item, section === id && "bg-ink/6 font-medium hover:bg-ink/6"]}
    aria-current={section === id ? "page" : undefined}
    data-testid={testid}
    onclick={(event) => follow(event, path)}
  >
    <span class="text-ink-secondary"><Icon name={icon} size="size-4.5" stroke={1.7} /></span>
    <span class="flex-1">{label}</span>
    {#if id === "cards" && count !== null}
      <span class="text-footnote text-ink-secondary tabular-nums" data-testid="nav.cards.count">{count}</span>
    {/if}
  </a>
{/snippet}

<div class="grid h-dvh shell-sidebar">
  <aside bind:this={aside} class="flex min-h-0 flex-col border-r border-hairline bg-ink/3 px-3 pb-3">
    <div class="flex h-13 shrink-0 items-center gap-2 px-2.5">
      <Logo variant="still" class="size-4.5" />
      <span class="text-subheadline font-semibold tracking-title">la carte</span>
    </div>
    <nav class="mt-2 grid gap-0.5" aria-label="la carte">
      {@render nav("study", "/app/", "stack", "Study", "nav.study")}
      {@render nav("cards", "/app/cards", "list", "Cards", "nav.cards")}
    </nav>
    <button type="button" class="{item} mt-4 text-ink-secondary hover:text-ink" data-testid="nav.add" onclick={onAdd}>
      <Icon name="plus" size="size-4.5" stroke={1.7} />
      <span class="flex-1 text-left">New card</span>
      <kbd
        class="hidden rounded-key px-1.25 font-sans text-footnote ring-1 ring-hairline ring-inset keys:inline"
        aria-hidden="true"
      >
        N
      </kbd>
    </button>
    <div class="mt-auto grid gap-0.5">
      {@render nav("settings", "/app/settings", "gear", "Settings", "nav.settings")}
      {#if email}
        <p class="truncate px-2.5 pt-2 text-footnote text-ink-secondary" data-testid="nav.account">{email}</p>
      {/if}
    </div>
  </aside>
  <div bind:this={content} class="min-h-0 min-w-0 outline-none" tabindex="-1">
    {@render children()}
  </div>
</div>
