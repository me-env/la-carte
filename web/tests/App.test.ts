// The app shell's first screen (spec 034 ACs 2, 7): no live session lands on sign-in, never on "Can't reach your deck".
import { render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import App from "../src/App.svelte";
import { createApi } from "../src/lib/api";
import { createSession } from "../src/lib/session";
import { settle } from "./fakes";

afterEach(() => {
  vi.restoreAllMocks();
  vi.useRealTimers();
});

/** The app over the real session and api, every request answered by `respond`. */
async function start(respond: () => Response) {
  history.replaceState(null, "", "/app/");
  const fetch = vi.fn(async () => respond()) as unknown as typeof globalThis.fetch;
  const session = createSession({ fetch });
  render(App, { session, api: createApi(fetch, session) });
  await settle();
  await settle();
  return fetch;
}

describe("App", () => {
  it("shows sign-in when the first refresh answers 401 (no cookie)", async () => {
    const fetch = await start(() => new Response(JSON.stringify({ error: "invalid_grant" }), { status: 401 }));
    expect(screen.getByTestId("signIn.apple")).toBeTruthy();
    expect(screen.getByTestId("signIn.error").textContent).toBe("");
    expect(screen.queryByTestId("study.message")).toBeNull();
    expect(fetch).toHaveBeenCalledOnce();
  });

  it("shows sign-in when the refresh is refused (403: the page's origin isn't the server's)", async () => {
    vi.spyOn(console, "warn").mockImplementation(() => {});
    await start(() => new Response(JSON.stringify({ error: "access_denied" }), { status: 403 }));
    expect(screen.getByTestId("signIn.apple")).toBeTruthy();
    expect(screen.queryByTestId("study.message")).toBeNull();
  });

  it("shows nothing for 2 s of a pending launch refresh, then the loading mark (spec 067 ACs 6, 8-10)", async () => {
    vi.useFakeTimers();
    history.replaceState(null, "", "/app/");
    const fetch = vi.fn(() => new Promise<Response>(() => {})) as unknown as typeof globalThis.fetch;
    const session = createSession({ fetch });
    render(App, { session, api: createApi(fetch, session) });
    await vi.advanceTimersByTimeAsync(1_900);
    expect(screen.queryByTestId("study.loading")).toBeNull();
    expect(document.querySelector("svg")).toBeNull();
    await vi.advanceTimersByTimeAsync(100);
    const mark = screen.getByTestId("study.loading");
    expect(mark.querySelector("svg")?.getAttribute("class")).toContain("animate-pulse-mark");
    expect(fetch).toHaveBeenCalledOnce();
  });
});
