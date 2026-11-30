<script lang="ts">
  import { expiries, maxNameLength, type CreateTokenForm } from "../state/tokens.svelte";
  import IconButton from "./IconButton.svelte";
  import PickerRow from "./PickerRow.svelte";
  import Sheet from "./Sheet.svelte";

  // "New Token" (spec 030d): a name and an expiry, then the token shown once, monospaced, with Copy and "You won't see
  // this token again." Done closes it; the list never shows the value again.
  let { form, onClose }: { form: CreateTokenForm; onClose: () => void } = $props();

  const cell = "flex min-h-11 w-full items-center justify-between gap-4 px-4 py-2.75 text-left";
  const group = "mt-4 separators-inset overflow-hidden rounded-row bg-surface ring-1 ring-hairline";

  /** The name field has the focus once the sheet has focused its title (as a new note's first field). */
  function focusName(input: HTMLInputElement) {
    queueMicrotask(() => input.focus());
  }

  /** Create is gone once the token shows: the title takes the focus, so it stays in the sheet. */
  function focusTitle() {
    document.getElementById("token-title")?.focus();
  }
</script>

<Sheet
  labelledby="token-title"
  onClose={() => {
    if (form.canDismiss) onClose();
  }}
>
  <header class="flex items-center justify-between gap-2 p-4">
    {#if form.value === null}
      <IconButton icon="xmark" label="Cancel" testid="tokens.cancel" disabled={form.isCreating} onclick={onClose} />
    {:else}
      <span class="size-11 shrink-0"></span><!-- keeps the title centred -->
    {/if}
    <h2 id="token-title" class="text-body font-semibold outline-none" tabindex="-1">
      {form.value === null ? "New Token" : "Token Created"}
    </h2>
    {#if form.value === null}
      <IconButton
        icon="checkmark"
        label="Create"
        testid="tokens.create"
        disabled={!form.canCreate}
        onclick={() => form.create()}
      />
    {:else}
      <IconButton icon="checkmark" label="Done" testid="tokens.done" onclick={onClose} />
    {/if}
  </header>
  <div class="min-h-0 flex-1 overflow-y-auto px-4 pb-10">
    <div class="mx-auto max-w-measure">
      {#if form.value === null}
        <form
          onsubmit={(event) => {
            event.preventDefault();
            form.create();
          }}
        >
          <div class={group}>
            <label class="grid min-h-11 w-full gap-0.5 px-4 py-2.75 text-left">
              <span class="text-footnote text-ink-secondary">Name</span>
              <input
                class="min-h-6 bg-transparent text-ellipsis text-ink outline-none placeholder:text-ink-secondary"
                type="text"
                autocomplete="off"
                autocapitalize="off"
                spellcheck="false"
                maxlength={maxNameLength}
                data-testid="tokens.name"
                value={form.name}
                oninput={(event) => form.setName(event.currentTarget.value)}
                {@attach focusName}
              />
            </label>
            <PickerRow
              label="Expires"
              options={expiries}
              value={form.expiry}
              testid="tokens.expiry"
              onChange={(expiry) => (form.expiry = expiry)}
            />
          </div>
        </form>
        {#if form.error}
          <p class="mx-4 mt-2 text-footnote text-ink" role="alert" data-testid="tokens.error">{form.error}</p>
        {/if}
      {:else}
        <div class={group} {@attach focusTitle}>
          <p class="{cell} font-mono break-all select-all" data-testid="tokens.value">{form.value}</p>
          <button
            type="button"
            class="{cell} cursor-pointer focus-ring focus-ring-inset hover:bg-ink/4"
            data-testid="tokens.copy"
            onclick={() => form.copy()}
          >
            {form.copyNotice ?? "Copy"}
          </button>
        </div>
        <p class="mx-4 mt-2 text-footnote text-pretty text-ink-secondary">You won't see this token again.</p>
      {/if}
    </div>
  </div>
</Sheet>
