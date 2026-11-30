// The History API routes (spec 034 decision 7). Phase 1 knows Study and the OAuth return; the sheets' paths arrive
// with phases 2 and 3.

export type Route = "study" | "callback";

/** The route of a path, or null for an unknown `/app/*` path (the app replaces it with `/app/`). */
export function parse(pathname: string): Route | null {
  if (pathname === "/app/" || pathname === "/app") return "study";
  if (pathname === "/app/callback") return "callback";
  return null;
}

/** Changes the address without a new history entry (the callback's code and state leave the bar and history). */
export function replace(path: string) {
  history.replaceState(history.state, "", path);
}
