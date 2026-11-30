<script lang="ts">
  import appleBlack from "../assets/apple-logo-black.svg";
  import appleWhite from "../assets/apple-logo-white.svg";
  import googleDark from "../assets/google-logo-dark.svg";
  import googleLight from "../assets/google-logo-light.svg";
  import type { Provider } from "../lib/session";
  import Logo from "./Logo.svelte";

  // Sign-in (specs 030c, 030f, 034; web-app.md §5): Apple above Google, the official buttons, an error slot that
  // always keeps two lines so a message never moves the buttons.
  let { message, onSignIn }: { message: string | null; onSignIn: (provider: Provider) => void } = $props();
  let busy = $state<Provider | null>(null);

  function start(provider: Provider) {
    if (busy) return;
    busy = provider;
    onSignIn(provider);
  }

  // Back from /authorize can restore this page from the bfcache with the spinner still on.
  function onpageshow(event: PageTransitionEvent) {
    if (event.persisted) busy = null;
  }
</script>

<svelte:window {onpageshow} />

{#snippet spinner()}
  <span
    class="mr-2.75 size-4 shrink-0 animate-spin rounded-full border-2 border-current border-t-transparent motion-reduce:animate-pulse-mark"
    aria-hidden="true"
  ></span>
{/snippet}

<div class="h-dvh safe-area">
  <div class="grid h-full place-items-center p-6">
    <main class="mb-24 w-full max-w-signin text-center">
      <Logo variant="still" class="mx-auto size-18" />
      <h1 class="mt-6 text-title font-bold tracking-title">la carte</h1>
      <p class="mt-2 text-ink-secondary">Sign in to get your deck.</p>
      <div class="mt-10 grid gap-3">
        <button
          type="button"
          class="signin-button apple"
          data-testid="signIn.apple"
          disabled={busy === "google"}
          aria-busy={busy === "apple"}
          onclick={() => start("apple")}
        >
          {#if busy === "apple"}
            {@render spinner()}
          {:else}
            <img class="relative top-px -ml-1.5 h-11 w-6 max-w-none dark:hidden" src={appleWhite} alt="" />
            <img class="relative top-px -ml-1.5 hidden h-11 w-6 max-w-none dark:block" src={appleBlack} alt="" />
          {/if}
          Continue with Apple
        </button>
        <button
          type="button"
          class="signin-button"
          data-testid="signIn.google"
          disabled={busy === "apple"}
          aria-busy={busy === "google"}
          onclick={() => start("google")}
        >
          {#if busy === "google"}
            {@render spinner()}
          {:else}
            <span class="relative mr-2.75 size-5.5 overflow-hidden">
              <img class="-m-2.75 size-11 max-w-none dark:hidden" src={googleLight} alt="" />
              <img class="-m-2.75 hidden size-11 max-w-none dark:block" src={googleDark} alt="" />
            </span>
          {/if}
          Continue with Google
        </button>
      </div>
      <div class="mt-4 grid text-subheadline *:col-start-1 *:row-start-1">
        <span class="invisible" aria-hidden="true">&nbsp;<br />&nbsp;</span>
        <p data-testid="signIn.error" role="status">{message ?? ""}</p>
      </div>
      <p class="mt-2 text-footnote text-ink-secondary">
        <a class="underline decoration-1 underline-offset-3 focus-ring" href="/privacy" data-testid="signIn.privacy">
          Privacy
        </a>
      </p>
    </main>
  </div>
</div>
