// Spec 036 decision 8, AC 13-15: posthog-js stays unloaded without a config; with one it gets the privacy options and
// a `before_send` that keeps page views / web vitals only, with URLs cut to route templates.
// Spec 043 AC 8-9: `track` waits for the start and is a no-op without analytics; `web_signed_in` is kept.
import type { CaptureResult } from "posthog-js";
import { describe, expect, it, vi } from "vitest";
import { beforeSend, posthogOptions, startAnalytics } from "../src/lib/analytics";

function setup(answer: Response | Error) {
  const fetch = vi.fn(async () => {
    if (answer instanceof Error) throw answer;
    return answer;
  });
  const init = vi.fn();
  const capture = vi.fn();
  const load = vi.fn(async () => ({ init, capture }));
  const start = () => startAnalytics(fetch as unknown as typeof globalThis.fetch, load);
  return { fetch, init, capture, load, start };
}

/** A fresh module: `track` waits on the module's one start. */
async function freshAnalytics() {
  vi.resetModules();
  return import("../src/lib/analytics");
}

const ok = (body: unknown) => new Response(JSON.stringify(body), { status: 200 });

describe("startAnalytics", () => {
  it("AC 13: {posthog: null} never loads posthog-js", async () => {
    const { fetch, load, start } = setup(ok({ posthog: null }));
    await start();
    expect(fetch).toHaveBeenCalledWith("/analytics/config");
    expect(load).not.toHaveBeenCalled();
  });

  it("AC 13: a failed fetch (offline or an error status) never loads posthog-js", async () => {
    for (const answer of [new TypeError("offline"), new Response("", { status: 500 })]) {
      const { load, start } = setup(answer);
      await start();
      expect(load).not.toHaveBeenCalled();
    }
  });

  it("AC 14: a config initialises posthog-js with its key, host and the privacy options", async () => {
    const { init, start } = setup(ok({ posthog: { key: "phc_test", host: "https://posthog.invalid" } }));
    await start();
    expect(init).toHaveBeenCalledOnce();
    const [key, options] = init.mock.calls[0]!;
    expect(key).toBe("phc_test");
    expect(options).toEqual({
      api_host: "https://posthog.invalid",
      cookieless_mode: "always",
      persistence: "memory",
      autocapture: false,
      capture_pageview: "history_change",
      capture_pageleave: false,
      disable_session_recording: true,
      enable_heatmaps: false,
      capture_exceptions: false,
      capture_dead_clicks: false,
      disable_surveys: true,
      person_profiles: "never",
      capture_performance: { web_vitals: true, network_timing: false, web_vitals_attribution: false },
      disable_external_dependency_loading: true,
      advanced_disable_flags: true,
      disable_product_tours: true,
      disable_conversations: true,
      disable_web_experiments: true,
      before_send: beforeSend,
    });
  });

  it("posthogOptions passes the host through", () => {
    expect(posthogOptions("https://eu.i.posthog.com").api_host).toBe("https://eu.i.posthog.com");
  });
});

describe("track", () => {
  it("043 AC 8: an event tracked before the start finishes is captured once it has started", async () => {
    const analytics = await freshAnalytics();
    const { fetch, capture, load } = setup(ok({ posthog: { key: "phc_test", host: "https://posthog.invalid" } }));
    const tracked = analytics.track("web_signed_in");
    await Promise.resolve();
    expect(capture).not.toHaveBeenCalled();
    await analytics.startAnalytics(fetch as unknown as typeof globalThis.fetch, load);
    await tracked;
    expect(capture).toHaveBeenCalledExactlyOnceWith("web_signed_in");
  });

  it("043 AC 8: with config null or a failed fetch, track does nothing and nothing is imported", async () => {
    for (const answer of [ok({ posthog: null }), new TypeError("offline"), new Response("", { status: 500 })]) {
      const analytics = await freshAnalytics();
      const { fetch, capture, load } = setup(answer);
      const tracked = analytics.track("web_signed_in");
      await analytics.startAnalytics(fetch as unknown as typeof globalThis.fetch, load);
      await expect(tracked).resolves.toBeUndefined();
      expect(load).not.toHaveBeenCalled();
      expect(capture).not.toHaveBeenCalled();
    }
  });

  it("043 AC 8: a failed posthog-js import is a no-op too", async () => {
    const analytics = await freshAnalytics();
    const { fetch } = setup(ok({ posthog: { key: "phc_test", host: "https://posthog.invalid" } }));
    const load = vi.fn(async () => {
      throw new TypeError("chunk failed");
    });
    const tracked = analytics.track("web_signed_in");
    await analytics.startAnalytics(fetch as unknown as typeof globalThis.fetch, load);
    await expect(tracked).resolves.toBeUndefined();
  });
});

const event = (name: string, properties: Record<string, unknown>) =>
  ({ uuid: "u", event: name, properties }) as unknown as CaptureResult;

describe("beforeSend", () => {
  it("AC 15: URLs become origin + route template, without query or hash", () => {
    const sent = beforeSend(
      event("$pageview", {
        $current_url: "https://x/app/cards/3f2a9c?q=a#b",
        $pathname: "/app/cards/3f2a9c",
        $referrer: "https://x/app/callback?code=c&state=s",
        $initial_current_url: "https://x/app/callback?code=c&state=s",
        $prev_pageview_pathname: "/app/settings/tokens",
        $host: "x",
      }),
    )!;
    expect(sent.properties).toMatchObject({
      $current_url: "https://x/app/cards/:id",
      $pathname: "/app/cards/:id",
      $referrer: "https://x/app/callback",
      $initial_current_url: "https://x/app/callback",
      $prev_pageview_pathname: "/app/settings/tokens",
      $host: "x",
    });
  });

  it("AC 15: known routes keep their path; an unknown /app path becomes /app/; other sites keep path only", () => {
    const sent = beforeSend(
      event("$pageview", {
        a: "/app/cards/new",
        b: "/app",
        c: "/app/whatever/secret",
        d: "https://example.com/connect/claude?x=1",
      }),
    )!;
    expect(sent.properties).toMatchObject({
      a: "/app/cards/new",
      b: "/app/",
      c: "/app/",
      d: "https://example.com/connect/claude",
    });
  });

  it("AC 15: web vitals' nested URLs are rewritten too", () => {
    const sent = beforeSend(
      event("$web_vitals", {
        $current_url: "https://x/app/cards/abc?q=zebra",
        $web_vitals_LCP_event: { name: "LCP", value: 1200, $current_url: "https://x/app/cards/abc?q=zebra" },
        $web_vitals_LCP_value: 1200,
      }),
    )!;
    expect(JSON.stringify(sent)).not.toContain("zebra");
    expect(JSON.stringify(sent)).not.toContain("/abc");
    expect(sent.properties["$web_vitals_LCP_event"]).toEqual({
      name: "LCP",
      value: 1200,
      $current_url: "https://x/app/cards/:id",
    });
  });

  it("AC 15: adds app: la-carte", () => {
    expect(beforeSend(event("$pageview", {}))!.properties["app"]).toBe("la-carte");
  });

  it("043 AC 9: keeps web_signed_in, tagged app: la-carte", () => {
    const sent = beforeSend(event("web_signed_in", { $current_url: "https://x/app/callback?code=c" }))!;
    expect(sent.event).toBe("web_signed_in");
    expect(sent.properties).toMatchObject({ app: "la-carte", $current_url: "https://x/app/callback" });
  });

  it("043 AC 9: autocapture stays off in /app", () => {
    expect(posthogOptions("https://eu.i.posthog.com").autocapture).toBe(false);
  });

  it("AC 15: drops every other event", () => {
    for (const name of ["$autocapture", "$exception", "$pageleave", "$identify", "custom"]) {
      expect(beforeSend(event(name, { $current_url: "https://x/app/" }))).toBeNull();
    }
  });
});
