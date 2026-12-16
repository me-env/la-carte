// The History API routes (spec 034 decision 7): Study at `/app/`, the OAuth return, and the sheets over Study.
// `history.state.depth` counts our own entries under the current one, so closing a sheet goes Back when the previous
// entry is ours and replaces the address with the parent's otherwise (a deep link opened cold closes into the app).

export type Route =
  | { name: "study" }
  | { name: "callback" }
  | { name: "cards" }
  /** The note editor: `noteId` null for a new note. */
  | { name: "editor"; noteId: string | null }
  | { name: "settings" }
  | { name: "tokens" }
  /** Import from Anki (spec 053). */
  | { name: "import" };

/** The route of a path, or null for an unknown `/app/*` path (the app replaces it with `/app/`). */
export function parse(pathname: string): Route | null {
  if (pathname === "/app/" || pathname === "/app") return { name: "study" };
  if (pathname === "/app/callback") return { name: "callback" };
  if (pathname === "/app/cards") return { name: "cards" };
  if (pathname === "/app/settings") return { name: "settings" };
  if (pathname === "/app/settings/tokens") return { name: "tokens" };
  if (pathname === "/app/settings/import") return { name: "import" };
  if (pathname === "/app/cards/new") return { name: "editor", noteId: null };
  const note = /^\/app\/cards\/([^/]+)$/.exec(pathname);
  if (note) return { name: "editor", noteId: decodeURIComponent(note[1]!) };
  return null;
}

/** Where closing a route's sheet goes when Back would leave the app. */
export function parentPath(route: Route): string {
  if (route.name === "editor" || route.name === "settings") return "/app/cards";
  if (route.name === "tokens" || route.name === "import") return "/app/settings";
  return "/app/";
}

export function editorPath(noteId: string | null): string {
  return `/app/cards/${noteId === null ? "new" : encodeURIComponent(noteId)}`;
}

const listeners = new Set<() => void>();

/** Calls `listener` after every change of address: ours and the browser's Back / Forward. Returns the unsubscribe. */
export function listen(listener: () => void): () => void {
  listeners.add(listener);
  if (listeners.size === 1) window.addEventListener("popstate", notify);
  return () => {
    listeners.delete(listener);
    if (listeners.size === 0) window.removeEventListener("popstate", notify);
  };
}

function notify() {
  for (const listener of listeners) listener();
}

/** How many of our entries lie under the current one. */
export function depth(): number {
  const state: unknown = history.state;
  return typeof state === "object" && state !== null && "depth" in state && typeof state.depth === "number"
    ? state.depth
    : 0;
}

/** A new entry (a sheet opens). */
export function navigate(path: string) {
  history.pushState({ depth: depth() + 1 }, "", path);
  notify();
}

/** Changes the address without a new history entry (the callback's code and state leave the bar and history). */
export function replace(path: string) {
  history.replaceState(history.state, "", path);
  notify();
}

/** Puts back an entry Back just left, without telling the listeners (a dirty editor stays open, AC 32). */
export function restore(path: string) {
  history.pushState({ depth: depth() + 1 }, "", path);
}

/** Closes the current sheet: Back when the previous entry is ours, else the parent's address. */
export function close(parent: string) {
  if (depth() > 0) history.back();
  else replace(parent);
}
