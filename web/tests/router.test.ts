// The routes and Back behaviour of spec 034 decision 7 (ACs 25, 32, 33).
import { afterEach, describe, expect, it, vi } from "vitest";
import { close, depth, editorPath, listen, navigate, parentPath, parse, replace, restore } from "../src/lib/router";

afterEach(() => {
  vi.restoreAllMocks();
  history.replaceState(null, "", "/app/");
});

describe("router", () => {
  it("parses the app's paths; anything else is unknown", () => {
    expect(parse("/app/")).toEqual({ name: "study" });
    expect(parse("/app")).toEqual({ name: "study" });
    expect(parse("/app/callback")).toEqual({ name: "callback" });
    expect(parse("/app/cards")).toEqual({ name: "cards" });
    expect(parse("/app/cards/new")).toEqual({ name: "editor", noteId: null });
    expect(parse("/app/cards/1a2b")).toEqual({ name: "editor", noteId: "1a2b" });
    expect(parse("/app/settings")).toEqual({ name: "settings" });
    expect(parse("/app/settings/tokens")).toEqual({ name: "tokens" });
    expect(parse("/app/settings/import")).toEqual({ name: "import" });
    expect(parse("/app/settings/other")).toBeNull();
    expect(parse("/app/cards/1/2")).toBeNull();
    expect(parse("/app/elsewhere")).toBeNull();
    expect(parse(editorPath("a b"))).toEqual({ name: "editor", noteId: "a b" });
  });

  it("closes the editor and Settings to Cards, Cards to Study, Access tokens to Settings (AC 36)", () => {
    expect(parentPath({ name: "editor", noteId: "1" })).toBe("/app/cards");
    expect(parentPath({ name: "cards" })).toBe("/app/");
    expect(parentPath({ name: "settings" })).toBe("/app/cards");
    expect(parentPath({ name: "tokens" })).toBe("/app/settings");
    expect(parentPath({ name: "import" })).toBe("/app/settings");
  });

  it("navigate adds an entry of ours; close goes Back over it", () => {
    const listener = vi.fn();
    const stop = listen(listener);
    navigate("/app/cards");
    expect([location.pathname, depth()]).toEqual(["/app/cards", 1]);
    expect(listener).toHaveBeenCalledTimes(1);
    const back = vi.spyOn(history, "back").mockImplementation(() => {});
    close("/app/");
    expect(back).toHaveBeenCalledOnce();
    stop();
  });

  it("a deep link opened cold closes to its parent, never out of the app", () => {
    history.replaceState(null, "", "/app/cards/42");
    const back = vi.spyOn(history, "back");
    const listener = vi.fn();
    const stop = listen(listener);
    close("/app/cards");
    expect(back).not.toHaveBeenCalled();
    expect(location.pathname).toBe("/app/cards");
    expect(listener).toHaveBeenCalledOnce();
    stop();
  });

  it("restore puts an entry back without telling the listeners; replace tells them", () => {
    const listener = vi.fn();
    const stop = listen(listener);
    restore("/app/cards/new");
    expect([location.pathname, depth()]).toEqual(["/app/cards/new", 1]);
    expect(listener).not.toHaveBeenCalled();
    replace("/app/");
    expect(listener).toHaveBeenCalledOnce();
    stop();
  });

  it("calls the listeners on the browser's Back and Forward", () => {
    const listener = vi.fn();
    const stop = listen(listener);
    window.dispatchEvent(new PopStateEvent("popstate"));
    expect(listener).toHaveBeenCalledOnce();
    stop();
    window.dispatchEvent(new PopStateEvent("popstate"));
    expect(listener).toHaveBeenCalledOnce();
  });
});
