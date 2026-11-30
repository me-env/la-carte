<script lang="ts">
  import { onMount } from "svelte";
  import type { Api } from "./lib/api";
  import { storedAIApp } from "./lib/askAI";
  import { parse, replace } from "./lib/router";
  import { readCallback, signInMessages, signInURL, type Provider, type Session } from "./lib/session";
  import { StudyStore } from "./state/study.svelte";
  import SignIn from "./components/SignIn.svelte";
  import Study from "./components/Study.svelte";

  // The app shell (spec 034): who is signed in, then Sign-in or Study. Starts with a refresh through the cookie;
  // `/app/callback` finishes the OAuth round trip first.
  let { session, api }: { session: Session; api: Api } = $props();

  type Auth = { kind: "unknown" } | { kind: "signedOut"; message: string | null } | { kind: "signedIn" };
  let auth = $state<Auth>({ kind: "unknown" });
  let store = $state<StudyStore>();

  function signedIn() {
    store = new StudyStore(api, {
      onSignedOut: () => (auth = { kind: "signedOut", message: signInMessages.sessionExpired }),
      aiApp: () => storedAIApp(localStorage),
      copy: (text) => navigator.clipboard.writeText(text),
      open: (url) => void window.open(url, "_blank", "noopener"),
    });
    auth = { kind: "signedIn" };
  }

  async function start() {
    if (parse(location.pathname) === "callback") {
      const callback = readCallback(location.search, sessionStorage, location.origin);
      if ("code" in callback && (await session.exchange(callback.code, callback.verifier))) {
        replace(parse(callback.path) === "study" ? callback.path : "/app/");
        return signedIn();
      }
      replace("/app/");
      auth = { kind: "signedOut", message: "message" in callback ? callback.message : signInMessages.failed };
      return;
    }
    if (parse(location.pathname) === null) replace("/app/");
    // Offline: Study says "Can't reach your deck" and retries; it is not a sign-out.
    if ((await session.refresh()) === "signedOut") auth = { kind: "signedOut", message: null };
    else signedIn();
  }

  async function signIn(provider: Provider) {
    location.assign(await signInURL(provider, location.pathname, sessionStorage, location.origin));
  }

  onMount(() => void start());
</script>

{#if auth.kind === "signedOut"}
  <SignIn message={auth.message} onSignIn={signIn} />
{:else if auth.kind === "signedIn" && store}
  <Study {store} />
{/if}
