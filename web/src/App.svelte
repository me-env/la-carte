<script lang="ts">
  import { onMount, tick, untrack } from "svelte";
  import { track } from "./lib/analytics";
  import type { Api } from "./lib/api";
  import { storedAIApp } from "./lib/askAI";
  import { close, editorPath, listen, navigate, parentPath, parse, replace, restore, type Route } from "./lib/router";
  import type { Note } from "./lib/types";
  import { readCallback, signInMessages, signInURL, type Provider, type Session } from "./lib/session";
  import { CardStyle, setCardStyle } from "./state/cardStyle.svelte";
  import { DeckStore } from "./state/deck.svelte";
  import { EditorStore } from "./state/editor.svelte";
  import { SettingsStore } from "./state/settings.svelte";
  import { StudyStore } from "./state/study.svelte";
  import { TokensStore } from "./state/tokens.svelte";
  import { AnkiImportStore } from "./state/ankiImport.svelte";
  import AccessTokens from "./components/AccessTokens.svelte";
  import AnkiImport from "./components/AnkiImport.svelte";
  import Deck from "./components/Deck.svelte";
  import LoadingMark from "./components/LoadingMark.svelte";
  import NoteEditor from "./components/NoteEditor.svelte";
  import Settings from "./components/Settings.svelte";
  import Shell, { type Section } from "./components/Shell.svelte";
  import SignIn from "./components/SignIn.svelte";
  import Study from "./components/Study.svelte";

  // The app shell (spec 034): who is signed in, then Sign-in or Study with the route's sheet over it (decision 7).
  // Starts with a refresh through the cookie; `/app/callback` finishes the OAuth round trip first.
  // From 1024 px (`wide`, web-app.md §14.4) the same routes render in the desktop shell: the sidebar, then Study, Cards
  // (list + editor pane), Settings, Access Tokens or Import from Anki inline. A modal <dialog> can't become a pane, so CSS can't do it.
  let { session, api }: { session: Session; api: Api } = $props();

  type Auth = { kind: "unknown" } | { kind: "signedOut"; message: string | null } | { kind: "signedIn" };
  let auth = $state<Auth>({ kind: "unknown" });
  let study = $state<StudyStore>();
  let deck = $state<DeckStore>();
  let editor = $state<EditorStore | null>(null);
  let settings = $state<SettingsStore | null>(null);
  let tokens = $state<TokensStore | null>(null);
  let ankiImport = $state<AnkiImportStore | null>(null);
  /** The card font options (spec 041): Settings writes them, Study's card reads them. */
  const cardStyle = new CardStyle(localStorage, document.documentElement);
  setCardStyle(cardStyle);
  let route = $state<Route>({ name: "study" });
  /** The editor is closing on purpose (saved, deleted, discarded, clean): the Back this makes isn't questioned. */
  let leaving = false;

  const wideQuery = matchMedia("(min-width: 64rem)");
  let wide = $state(wideQuery.matches);
  /** The sidebar's account line (`GET /me`), once the shell has shown. */
  let email = $state<string | null>(null);
  let shellLoaded = false;
  /** Where a dirty editor pane was leaving for: "Discard" goes on there; "Keep editing", Back or a save forget it. */
  let pendingLeave: (() => void) | null = null;
  let deckView = $state<ReturnType<typeof Deck>>();
  let noteEditor = $state<ReturnType<typeof NoteEditor>>();

  const section = $derived<Section>(
    route.name === "cards" || route.name === "editor"
      ? "cards"
      : route.name === "settings" || route.name === "tokens" || route.name === "import"
        ? "settings"
        : "study",
  );

  // The sidebar's note count and account, once the shell shows (Cards loads its own list as it opens).
  $effect(() => {
    if (!wide || auth.kind !== "signedIn" || shellLoaded) return;
    shellLoaded = true;
    untrack(() => {
      if (route.name !== "cards") deck?.load();
      api.me().then(
        (me) => (email = me.email),
        () => {},
      );
    });
  });

  function signedOut() {
    study?.stop();
    auth = { kind: "signedOut", message: signInMessages.sessionExpired };
  }
  const copy = (text: string) => navigator.clipboard.writeText(text);

  /** Sign Out, or the account was deleted: every store with the deck's data is dropped and the sign-in screen shows
   *  at once (Study unmounts, so nothing reloads signed out); then the session family is revoked
   *  (`DELETE /oauth/session`, which also clears the cookie) and the memory token goes. */
  async function endSession() {
    study?.stop();
    tokens?.closeForm();
    study = deck = undefined;
    editor = settings = tokens = ankiImport = null;
    route = { name: "study" };
    email = null;
    shellLoaded = false;
    auth = { kind: "signedOut", message: null };
    replace("/app/");
    await session.signOut();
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

  /** Shows a route: a new editor store when the editor opens on another note (a new note saved in the pane keeps its
   *  store, rebased on the saved note); the list reloads as Cards opens. */
  function show(next: Route) {
    if (next.name === "editor") {
      const sameNote = route.name === "editor" && (route.noteId === next.noteId || editor?.note?.id === next.noteId);
      if (!sameNote || !editor) {
        const known = next.noteId === null ? undefined : deck?.notes.find((note) => note.id === next.noteId);
        editor = newEditor(next.noteId, known);
      }
    } else {
      editor = null;
    }
    const inSettings = next.name === "settings" || next.name === "tokens" || next.name === "import";
    if (inSettings && !settings) {
      settings = new SettingsStore(api, {
        storage: localStorage,
        root: document.documentElement,
        cardStyle,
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
      tokens?.closeForm();
      tokens = null;
    }
    if (next.name === "import" && !ankiImport) {
      ankiImport = new AnkiImportStore(api, {
        onSignedOut: signedOut,
        onImported: () => {
          deck?.load();
          study?.deckChanged();
        },
      });
    } else if (next.name !== "import") {
      ankiImport = null;
    }
    // Opening Cards again starts the filter at All; setFilter reloads the list, whichever route opens it.
    if (showsCards(next) && !showsCards(route) && deck?.filter) deck.setFilter(null);
    else if (next.name === "cards" && route.name !== "cards") deck?.load();
    route = next;
  }

  /** The Cards screen is on screen at `r`: wide with the list pane; narrow, its sheet, also under the editor and
   *  Settings. Opening it again starts the filter at All (spec 045 decision 7). */
  function showsCards(r: Route): boolean {
    return wide ? r.name === "cards" || r.name === "editor" : r.name !== "study" && r.name !== "callback";
  }

  function newEditor(noteId: string | null, known?: Note): EditorStore {
    // A new note stays new until its first save: the pane keeps the same store for the saves after it.
    let isNew = noteId === null;
    const store: EditorStore = new EditorStore(
      api,
      {
        onSignedOut: signedOut,
        onSaved: (note) => {
          deck?.saved(note, isNew);
          isNew = false;
          study?.deckChanged();
          pendingLeave = null;
          if (wide) keepOpen(note, store);
          else leaveEditor();
        },
        onDeleted: (id) => {
          deck?.removed(id);
          study?.deckChanged();
          pendingLeave = null;
          if (wide) {
            // Not Back: that would reopen the row selected before this one.
            leaving = true;
            replace("/app/cards");
          } else leaveEditor();
        },
      },
      noteId,
      known,
    );
    return store;
  }

  /** Saved in the editor pane: the note stays selected and open in the same store (edits made while it saved stay);
   *  a new note takes its own address. An editor already left is not brought back. */
  function keepOpen(note: Note, store: EditorStore) {
    if (store !== editor) return;
    store.rebase(note);
    if (route.name !== "editor" || route.noteId !== note.id) {
      leaving = true;
      replace(editorPath(note.id));
    }
  }

  /** The address changed: ours, or the browser's Back / Forward. Signed out, the sign-in screen keeps the path. */
  function onAddressChange() {
    if (auth.kind !== "signedIn") return;
    const next = parse(location.pathname);
    if (next === null || next.name === "callback") return replace("/app/");
    const leavesEditor = route.name === "editor" && (next.name !== "editor" || next.noteId !== route.noteId);
    // Back from a dirty editor: its entry comes back and "Discard changes?" asks (AC 32).
    if (leavesEditor && route.name === "editor" && editor && !leaving && !editor.requestClose()) {
      pendingLeave = null;
      restore(editorPath(route.noteId));
      return;
    }
    // Back while a new token is shown: it stays (it can't be seen again); Done closes it.
    if (route.name === "tokens" && next.name !== "tokens" && tokens?.form?.value) {
      restore("/app/settings/tokens");
      return;
    }
    leaving = false;
    show(next);
  }

  function leaveEditor() {
    leaving = true;
    const pending = pendingLeave;
    pendingLeave = null;
    if (pending) pending();
    else close(parentPath(route));
  }

  /** When wide, a sidebar item, a row or a key goes to `path` (`move`: a new entry, or `replace` for ↑ ↓); from a
   *  dirty editor "Discard changes?" asks first. */
  function go(path: string, move: (path: string) => void = navigate) {
    if (location.pathname === path) return;
    if (route.name === "editor" && editor && !editor.requestClose()) {
      pendingLeave = () => move(path);
      return;
    }
    move(path);
  }

  /** Enter on a row: its note in the pane, focus in its first field. */
  async function editNote(id: string) {
    go(editorPath(id));
    await tick();
    noteEditor?.focusField();
  }

  /** `/`: the search field, from Study or Settings by way of Cards. */
  async function searchCards() {
    if (section !== "cards") go("/app/cards");
    await tick();
    deckView?.focusSearch();
  }

  /** Esc in an editor field: focus goes back to the selected row. */
  function backToList() {
    if (document.activeElement instanceof HTMLElement) document.activeElement.blur();
    if (route.name === "editor" && route.noteId !== null) deckView?.focusRow(route.noteId);
  }

  // Study's first load must ask for a token in the same task as this launch refresh (session.ts `noAnswer`, spec 067
  // AC 6): no await that yields a macrotask may come between them, or a stalled launch waits 10 s twice.
  async function start() {
    if (parse(location.pathname)?.name === "callback") {
      const callback = readCallback(location.search, sessionStorage, location.origin);
      if ("code" in callback && (await session.exchange(callback.code, callback.verifier))) {
        void track("web_signed_in");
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
    const onWideChange = () => (wide = wideQuery.matches);
    wideQuery.addEventListener("change", onWideChange);
    const stopListening = listen(onAddressChange);
    return () => {
      wideQuery.removeEventListener("change", onWideChange);
      stopListening();
    };
  });
</script>

{#if auth.kind === "unknown"}
  <!-- The launch session refresh: nothing for 2 s, then the loading mark where Study shows it (spec 067 AC 6). -->
  <main class="grid h-dvh place-items-center px-6"><div class="mb-12"><LoadingMark /></div></main>
{:else if auth.kind === "signedOut"}
  <SignIn message={auth.message} onSignIn={signIn} />
{:else if auth.kind === "signedIn" && study && deck && wide}
  <Shell
    {section}
    count={deck.total}
    {email}
    onGo={(path) => go(path)}
    onAdd={() => go(editorPath(null))}
    onSearch={searchCards}
  >
    {#if route.name === "cards" || route.name === "editor"}
      <Deck
        bind:this={deckView}
        store={deck}
        open
        wide
        selected={route.name === "editor" ? route.noteId : null}
        detail={route.name === "editor" && editor ? editorPane : undefined}
        onOpenNote={(id) => go(editorPath(id))}
        onAdd={() => go(editorPath(null))}
        onMove={(id) => go(editorPath(id), replace)}
        onEdit={editNote}
        onClearSelection={() => go("/app/cards")}
      />
    {:else if route.name === "settings" && settings}
      <Settings
        store={settings}
        open
        wide
        onTokens={() => navigate("/app/settings/tokens")}
        onImport={() => navigate("/app/settings/import")}
      />
    {:else if route.name === "tokens" && tokens}
      <AccessTokens store={tokens} wide onBack={() => close("/app/settings")} />
    {:else if route.name === "import" && ankiImport}
      <AnkiImport store={ankiImport} wide onBack={() => close("/app/settings")} onOpenCards={() => go("/app/cards")} />
    {:else}
      <Study store={study} wide onSettings={() => go("/app/settings")} />
    {/if}
  </Shell>
{:else if auth.kind === "signedIn" && study && deck}
  <Study
    store={study}
    onDeck={() => navigate("/app/cards")}
    onAdd={() => navigate(editorPath(null))}
    onSettings={() => navigate("/app/settings")}
  />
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
      onImport={() => navigate("/app/settings/import")}
    />
  {/if}
  {#if tokens}
    <AccessTokens store={tokens} onBack={() => close("/app/settings")} />
  {/if}
  {#if ankiImport}
    <AnkiImport store={ankiImport} onBack={() => close("/app/settings")} onOpenCards={() => navigate("/app/cards")} />
  {/if}
  {#if route.name === "editor" && editor}
    {#key editor}
      <NoteEditor store={editor} onLeave={leaveEditor} onStay={() => (pendingLeave = null)} />
    {/key}
  {/if}
{/if}

{#snippet editorPane()}
  {#if editor}
    {#key editor}
      <NoteEditor
        bind:this={noteEditor}
        store={editor}
        wide
        onLeave={leaveEditor}
        onStay={() => (pendingLeave = null)}
        onEscape={backToList}
        onClearSelection={() => go("/app/cards")}
      />
    {/key}
  {/if}
{/snippet}
