<script lang="ts">
  import { tokenDetail } from "../lib/format";
  import type { TokensStore } from "../state/tokens.svelte";
  import CreateToken from "./CreateToken.svelte";
  import IconButton from "./IconButton.svelte";
  import Sheet from "./Sheet.svelte";

  // Access tokens (web-app.md §5, spec 030d): the sheet at /app/settings/tokens. One row per token with its name and
  // "Created · Last used · Expires", a Revoke text button (the web has no swipe); + opens "New Token".
  let { store, onBack }: { store: TokensStore; onBack: () => void } = $props();

  const now = new Date();
</script>

<Sheet open={store.form === null} labelledby="tokens-title" onClose={onBack}>
  <header class="flex items-center justify-between gap-2 p-4">
    <IconButton icon="back" label="Settings" testid="tokens.back" onclick={onBack} />
    <h2 id="tokens-title" class="text-body font-semibold outline-none" tabindex="-1">Access Tokens</h2>
    <IconButton icon="plus" label="New Token" testid="tokens.add" onclick={() => store.openForm()} />
  </header>
  <div class="min-h-0 flex-1 overflow-y-auto px-4 pb-10">
    <div class="mx-auto max-w-measure">
      {#if store.phase !== "loading"}
        <div class="separators-inset mt-4 overflow-hidden rounded-row bg-surface ring-1 ring-hairline">
          {#each store.tokens as token (token.id)}
            <div
              class="flex min-h-11 w-full items-center justify-between gap-4 px-4 py-2.75 text-left"
              data-testid="tokens.row.{token.id}"
            >
              <div class="min-w-0">
                <span class="block truncate">{token.name}</span>
                <small class="block text-footnote text-ink-secondary">{tokenDetail(token, now)}</small>
              </div>
              <button
                type="button"
                class="min-h-11 shrink-0 cursor-pointer rounded-row px-4 text-body text-destructive focus-ring hover:bg-hairline"
                aria-label="Revoke {token.name}"
                data-testid="tokens.row.{token.id}.revoke"
                onclick={() => store.revoke(token.id)}
              >
                Revoke
              </button>
            </div>
          {:else}
            <p class="flex min-h-11 items-center px-4 py-2.75 text-ink-secondary">
              {store.phase === "failed" ? "Couldn't load your tokens." : "No access tokens."}
            </p>
          {/each}
        </div>
      {/if}
      {#if store.revokeFailed}
        <p class="mx-4 mt-2 text-footnote text-ink" role="alert" data-testid="tokens.error">
          Couldn't revoke the token. Try again.
        </p>
      {/if}
      <p class="mx-4 mt-2 text-footnote text-ink-secondary">
        A token lets a script or an MCP client use your deck. Keep it secret, like a password.
      </p>
    </div>
  </div>
</Sheet>

{#if store.form}
  {#key store.form}
    <CreateToken form={store.form} onClose={() => store.closeForm()} />
  {/key}
{/if}
