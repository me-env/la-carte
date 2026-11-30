<script lang="ts">
  import { onMount } from "svelte";
  import type { Api } from "./lib/api";
  import { storedAIApp } from "./lib/askAI";
  import { close, editorPath, listen, navigate, parentPath, parse, replace, restore, type Route } from "./lib/router";
  import { readCallback, signInMessages, signInURL, type Provider, type Session } from "./lib/session";
  import { DeckStore } from "./state/deck.svelte";
  import { EditorStore } from "./state/editor.svelte";
  import { SettingsStore } from "./state/settings.svelte";
  import { StudyStore } from "./state/study.svelte";
  import { TokensStore } from "./state/tokens.svelte";
  import AccessTokens from "./components/AccessTokens.svelte";
  import Deck from "./components/Deck.svelte";
  import NoteEditor from "./components/NoteEditor.svelte";
  import Settings from "./components/Settings.svelte";
  import SignIn from "./components/SignIn.svelte";
  import Study from "./components/Study.svelte";

  // The app shell (spec 034): who is signed in, then Sign-in or Study with the route's sheet over it (decision 7).
  // Starts with a refresh through the cookie; `/app/callback` finishes the OAuth round trip first.
  let { session, api }: { session: Session; api: Api } = $props();

  type Auth = { kind: "unknown" } | { kind: "signedOut"; message: string | null } | { kind: "signedIn" };
  let auth = $state<Auth>({ kind: "unknown" });
  let study = $state<StudyStore>();
  let deck = $state<DeckStore>();
  let editor = $state<EditorStore | null>(null);
  let settings = $state<SettingsStore | null>(null);
  let tokens = $state<TokensStore | null>(null);
  let route = $state<Route>({ name: "study" });
  /** The editor is closing on purpose (saved, deleted, discarded, clean): the Back this makes isn't questioned. */
  let leaving = false;

  const signedOut = () => (auth = { kind: "signedOut", message: signInMessages.sessionExpired });
  const copy = (text: string) => navigator.clipboard.writeText(text);

  /** Sign Out, or the account was deleted: the session family is revoked (`DELETE /oauth/session`, which also clears
   *  the cookie), the memory token and every store with the deck's data are dropped, and the sign-in screen shows. */
  async function endSession() {
    study?.hidden(); // no auto-refresh may run signed out
    await session.signOut();
    study = deck = undefined;
    editor = settings = tokens = null;
    route = { name: "study" };
    auth = { kind: "signedOut", message: null };
    replace("/app/");
  }

  function signedIn() {
    study = new StudyStore(api, {
      onSignedOut: signedOut,
      aiApp: () => storedAIApp(localStorage),
      copy,
      open: (url) => void window.open(url, "_blank", "noopener"),
    });
    deck = new DeckStore(api, { onSignedOut: signedOut, onChanged: () => study?.deckChanged() });
    auth = { kind: "signedIn" };
    show(parse(location.pathname) ?? { name: "study" });
  }

  /** Shows a route: a new editor store when the editor opens on another note; the list reloads as Cards opens. */
  function show(next: Route) {
    if (next.name === "editor") {
      if (route.name !== "editor" || route.noteId !== next.noteId || !editor) {
        const known = next.noteId === null ? undefined : deck?.notes.find((note) => note.id === next.noteId);
        editor = new EditorStore(
          api,
          {
            onSignedOut: signedOut,
            onSaved: (note) => {
              deck?.saved(note);
              study?.deckChanged();
              leaveEditor();
            },
            onDeleted: (id) => {
              deck?.removed(id);
              study?.deckChanged();
              leaveEditor();
            },
          },
          next.noteId,
          known,
        );
      }
    } else {
      editor = null;
    }
    const inSettings = next.name === "settings" || next.name === "tokens";
    if (inSettings && !settings) {
      settings = new SettingsStore(api, {
        storage: localStorage,
        root: document.documentElement,
        signOut: endSession,
        onSignedOut: signedOut,
      });
      settings.load();
    } else if (!inSettings) {
      settings = null;
    }
    if (next.name === "tokens" && !tokens) {
      tokens = new TokensStore(api, { onSignedOut: signedOut, copy });
      tokens.load();
    } else if (next.name !== "tokens") {
      tokens = null;
    }
    if (next.name === "cards" && route.name !== "cards") deck?.load();
    route = next;
  }

  /** The address changed: ours, or the browser's Back / Forward. Signed out, the sign-in screen keeps the path. */
  function onAddressChange() {
    if (auth.kind !== "signedIn") return;
    const next = parse(location.pathname);
    if (next === null || next.name === "callback") return replace("/app/");
    const leavesEditor = route.name === "editor" && (next.name !== "editor" || next.noteId !== route.noteId);
    // Back from a dirty editor: its entry comes back and "Discard changes?" asks (AC 32).
    if (leavesEditor && route.name === "editor" && editor && !leaving && !editor.requestClose()) {
      restore(editorPath(route.noteId));
      return;
    }
    leaving = false;
    show(next);
  }

  function leaveEditor() {
    leaving = true;
    close(parentPath(route));
  }

  async function start() {
    if (parse(location.pathname)?.name === "callback") {
      const callback = readCallback(location.search, sessionStorage, location.origin);
      if ("code" in callback && (await session.exchange(callback.code, callback.verifier))) {
        const target = parse(callback.path);
        replace(target && target.name !== "callback" ? callback.path : "/app/");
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

  onMount(() => {
    void start();
    return listen(onAddressChange);
  });
</script>

{#if auth.kind === "signedOut"}
  <SignIn message={auth.message} onSignIn={signIn} />
{:else if auth.kind === "signedIn" && study && deck}
  <Study store={study} onDeck={() => navigate("/app/cards")} onAdd={() => navigate(editorPath(null))} />
  {#if route.name !== "study" && route.name !== "callback"}
    <Deck
      store={deck}
      open={route.name === "cards"}
      onClose={() => close("/app/")}
      onOpenNote={(id) => navigate(editorPath(id))}
      onAdd={() => navigate(editorPath(null))}
      onSettings={() => navigate("/app/settings")}
    />
  {/if}
  {#if settings}
    <Settings
      store={settings}
      open={route.name === "settings"}
      onBack={() => close("/app/cards")}
      onTokens={() => navigate("/app/settings/tokens")}
    />
  {/if}
  {#if tokens}
    <AccessTokens store={tokens} onBack={() => close("/app/settings")} />
  {/if}
  {#if route.name === "editor" && editor}
    {#key editor}
      <NoteEditor store={editor} onLeave={leaveEditor} />
    {/key}
  {/if}
{/if}
