<script lang="ts">
  import { aiApps } from "../lib/askAI";
  import { cardTypefaces } from "../lib/cardType";
  import { themes } from "../lib/theme";
  import type { SettingsStore } from "../state/settings.svelte";
  import Alert from "./Alert.svelte";
  import Chevron from "./Chevron.svelte";
  import IconButton from "./IconButton.svelte";
  import PickerRow from "./PickerRow.svelte";
  import Segmented from "./Segmented.svelte";
  import Sheet from "./Sheet.svelte";
  import ToggleRow from "./ToggleRow.svelte";

  // Settings (web-app.md §5, specs 003, 004, 016b, 030c, 030d, 041, 053): the sheet at /app/settings, pushed from
  // Cards (back chevron). Groups in iOS order: Account, Connect an AI App (the server's /connect page, same tab),
  // Import (Import from Anki), Appearance, Ask AI, then Privacy Policy and Delete Account behind its alert.
  // `wide` (from 1024 px, §14.9): a pane in the content area with a toolbar title and no back chevron (the sidebar).
  let {
    store,
    open,
    wide = false,
    onBack,
    onTokens,
    onImport,
  }: {
    store: SettingsStore;
    /** False while Access tokens is on top: the sheet stays mounted (and scrolled) under it. */
    open: boolean;
    wide?: boolean;
    /** Below 1024 px only: the sidebar goes back when wide. */
    onBack?: () => void;
    onTokens: () => void;
    onImport: () => void;
  } = $props();

  const groupTitle = "mx-4 mt-6 mb-2 text-body font-semibold first:mt-4";
  const group = "separators-inset overflow-hidden rounded-row bg-surface ring-1 ring-hairline";
  const cell = "flex min-h-11 w-full items-center justify-between gap-4 px-4 py-2.75 text-left";
  const action = `${cell} cursor-pointer focus-ring focus-ring-inset hover:bg-ink/4 disabled:cursor-default`;
  const footnote = "mx-4 mt-2 text-footnote text-pretty text-ink-secondary";
  const value = "inline-flex items-center gap-1.5 text-ink-secondary";
</script>

<Sheet {open} inline={wide} labelledby="settings-title" onClose={onBack}>
  {#if wide}
    <header class="flex h-13 shrink-0 items-center border-b border-hairline px-6">
      <h2 id="settings-title" class="text-subheadline font-semibold outline-none" tabindex="-1">Settings</h2>
    </header>
  {:else}
    <header class="flex items-center justify-between gap-2 p-4">
      <IconButton icon="back" label="Cards" testid="settings.back" onclick={() => onBack?.()} />
      <h2 id="settings-title" class="text-body font-semibold outline-none" tabindex="-1">Settings</h2>
      <span class="size-11 shrink-0"></span><!-- keeps the title centred -->
    </header>
  {/if}
  <div class={["min-h-0 flex-1 overflow-y-auto pb-10", wide ? "px-6" : "px-4"]}>
    <div class={["max-w-measure", !wide && "mx-auto"]}>
      <h3 class={groupTitle}>Account</h3>
      <div class={group}>
        <div class={cell}>
          <div>
            <span data-testid="settings.account.email">{store.accountTitle}</span>
            {#if store.accountDetail}
              <small class="block text-footnote text-ink-secondary">{store.accountDetail}</small>
            {/if}
          </div>
        </div>
        <button type="button" class={action} data-testid="settings.tokens" onclick={onTokens}>
          Access Tokens<Chevron />
        </button>
        <button
          type="button"
          class={action}
          data-testid="settings.signOut"
          disabled={store.isSigningOut}
          onclick={() => store.signOut()}
        >
          Sign Out
        </button>
      </div>

      <h3 class={groupTitle}>Connect an AI App</h3>
      <div class={group}>
        <a class={action} href="/connect" data-testid="settings.connect">
          Claude, ChatGPT, Vibe, coding agents<Chevron />
        </a>
      </div>
      <p class={footnote}>Let Claude, ChatGPT or Vibe read and add cards in your deck.</p>

      <h3 class={groupTitle}>Import</h3>
      <div class={group}>
        <button type="button" class={action} data-testid="settings.import" onclick={onImport}>
          Import from Anki<Chevron />
        </button>
      </div>

      <h3 class={groupTitle}>Appearance</h3>
      <div class={group}>
        <div class="py-2">
          <Segmented
            options={themes}
            value={store.theme}
            label="Appearance"
            testid="settings.theme"
            class="mx-4 grid-cols-4"
            onChange={(theme) => store.setTheme(theme)}
          />
        </div>
        <PickerRow
          label="Card font"
          options={cardTypefaces}
          value={store.cardTypeface}
          testid="settings.cardFont"
          onChange={(typeface) => store.setCardTypeface(typeface)}
        />
        <ToggleRow
          label="Heavier first letter"
          checked={store.firstLetter}
          testid="settings.firstLetter"
          onChange={(on) => store.setFirstLetter(on)}
        />
      </div>

      <h3 class={groupTitle}>Ask AI</h3>
      <div class={group}>
        <PickerRow
          label="App"
          options={aiApps.map((app) => ({ value: app.id, label: app.title }))}
          value={store.aiApp}
          testid="settings.aiApp"
          onChange={(app) => store.setAIApp(app)}
        />
      </div>
      <p class={footnote}>Ask about this card copies the card and opens this app.</p>

      <div class="{group} mt-10">
        <a class={action} href="/privacy" target="_blank" rel="noopener noreferrer" data-testid="settings.privacy">
          Privacy Policy<span class={value} aria-hidden="true">↗</span>
        </a>
        <button
          type="button"
          class="{action} text-destructive"
          data-testid="settings.deleteAccount"
          disabled={store.isDeleting}
          onclick={() => store.requestDelete()}
        >
          Delete Account
        </button>
      </div>
      <p class={footnote}>Deletes your account and all its data from the server.</p>
    </div>
  </div>
</Sheet>

<Alert
  open={store.isDeleteShown}
  title="Delete your account?"
  message="Your deck, reviews, activity and feedback are deleted from the server. This can't be undone."
  cancel="Cancel"
  confirm="Delete Account"
  testid={{ cancel: "settings.deleteAccount.cancel", confirm: "settings.deleteAccount.confirm" }}
  onCancel={() => store.cancelDelete()}
  onConfirm={() => store.deleteAccount()}
/>

<Alert
  open={store.deleteFailed}
  title="Couldn't delete your account. Try again."
  confirm="OK"
  testid={{ alert: "settings.error", confirm: "settings.error.ok" }}
  onConfirm={() => store.dismissDeleteError()}
/>
