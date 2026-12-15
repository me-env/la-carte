// Web page views and web vitals for PostHog (spec 036 decision 8). Off unless `GET /analytics/config` names a
// project: then posthog-js is imported lazily (a disabled install loads none of it), cookieless, memory only, and a
// `before_send` keeps `$pageview` / `$web_vitals` with every URL cut to its route template. No `identify`.
// Spec 043 decision 6: `track("web_signed_in")` joins the site funnel; autocapture stays off.

import type { CaptureResult, PostHog, PostHogConfig } from "posthog-js";
import { analyticsConfig } from "./api";
import { parse, type Route } from "./router";

/** The only events that leave the browser. */
const kept = new Set(["$pageview", "$web_vitals", "web_signed_in"]);

type Tracker = Pick<PostHog, "init" | "capture">;

/** Settles once `startAnalytics` has finished: posthog-js when it started, `null` when analytics is off or failed. */
let settle: (tracker: Tracker | null) => void;
const started = new Promise<Tracker | null>((resolve) => (settle = resolve));

/** posthog-js plus its web-vitals extension, bundled (no script from PostHog's CDN). */
async function loadPostHog(): Promise<Tracker> {
  const [{ default: posthog }] = await Promise.all([import("posthog-js"), import("posthog-js/dist/web-vitals")]);
  return posthog;
}

/** Reads the config and starts posthog-js when it names a project; a failed fetch or `null` does nothing. */
export async function startAnalytics(fetchFn: typeof fetch, load = loadPostHog): Promise<void> {
  let tracker: Tracker | null = null;
  try {
    const config = (await analyticsConfig(fetchFn)).posthog;
    if (config !== null) {
      tracker = await load();
      tracker.init(config.key, posthogOptions(config.host));
    }
  } catch {
    tracker = null;
  }
  settle(tracker);
}

/** Sends one named event once analytics has started (it may still be loading); a no-op when it is off or failed. */
export async function track(name: string): Promise<void> {
  (await started)?.capture(name);
}

export function posthogOptions(host: string): Partial<PostHogConfig> {
  return {
    api_host: host,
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
    // Attribution would name the page element behind a slow metric: off.
    capture_performance: { web_vitals: true, network_timing: false, web_vitals_attribution: false },
    disable_external_dependency_loading: true,
    // These send requests that skip `before_send`: /flags carries the initial URL and referrer, remote config and
    // product tours follow it, conversations send the current URL, web experiments fetch per page. We use none.
    advanced_disable_flags: true,
    disable_product_tours: true,
    disable_conversations: true,
    disable_web_experiments: true,
    before_send: beforeSend,
  };
}

/** Keeps page views, web vitals and `web_signed_in` only, tagged `app`, with every URL reduced to origin + route template. */
export function beforeSend(event: CaptureResult): CaptureResult | null {
  if (!kept.has(event.event)) return null;
  return {
    ...event,
    properties: { ...(scrub(event.properties) as CaptureResult["properties"]), app: "la-carte" },
    $set: scrub(event.$set) as CaptureResult["$set"],
    $set_once: scrub(event.$set_once) as CaptureResult["$set_once"],
  };
}

/** Rewrites every URL or path string, however deep (web vitals nest theirs). */
function scrub(value: unknown): unknown {
  if (typeof value === "string") return templateOf(value);
  if (Array.isArray(value)) return value.map(scrub);
  if (typeof value === "object" && value !== null) {
    return Object.fromEntries(Object.entries(value).map(([key, inner]) => [key, scrub(inner)]));
  }
  return value;
}

/** `https://x/app/cards/3f2?q=a#b` → `https://x/app/cards/:id`, `/app/callback?code=c` → `/app/callback`. */
export function templateOf(value: string): string {
  if (value.startsWith("/")) return pathTemplate(new URL(value, "http://x").pathname);
  if (!/^https?:\/\//.test(value)) return value;
  try {
    const url = new URL(value);
    return url.origin + pathTemplate(url.pathname);
  } catch {
    return value;
  }
}

/** An `/app` path's route template (an unknown one is the address the app replaces it with); other paths as is. */
function pathTemplate(pathname: string): string {
  if (pathname !== "/app" && !pathname.startsWith("/app/")) return pathname;
  const route = parse(pathname);
  return route === null ? "/app/" : routeTemplate(route);
}

function routeTemplate(route: Route): string {
  switch (route.name) {
    case "study":
      return "/app/";
    case "callback":
      return "/app/callback";
    case "cards":
      return "/app/cards";
    case "editor":
      return route.noteId === null ? "/app/cards/new" : "/app/cards/:id";
    case "settings":
      return "/app/settings";
    case "tokens":
      return "/app/settings/tokens";
    case "import":
      return "/app/settings/import";
  }
}
