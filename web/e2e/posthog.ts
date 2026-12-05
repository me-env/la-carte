import type { BrowserContext, Request } from "@playwright/test";
import { gunzipSync } from "node:zlib";

// PostHog interception for the site funnel E2E (spec 043). Every request to a PostHog-like host is answered 200 here
// and recorded, so nothing leaves the Mac. (analytics.spec.ts keeps its own copy: spec 043 AC 16 runs it unchanged.)

export const POSTHOG = "https://posthog.invalid";
export const toPostHog = (url: URL) => /posthog/i.test(url.hostname);
/** posthog-js's event endpoints (036 E2E's `ingestion` rule): no `/flags`, `/decide` or remote config. */
export const ingestion = /^\/(e|i\/v0\/e|batch|s)\/?$/;

export interface Sent {
  url: string;
  body: string;
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
export type PostHogEvent = any;

/** The body posthog-js sent: plain JSON, gzip (`compression=gzip-js`) or a base64 `data=` form. */
export function decode(request: Request): string {
  const raw = request.postDataBuffer();
  if (!raw) return "";
  const compression = new URL(request.url()).searchParams.get("compression");
  if (compression === "gzip-js" || (raw[0] === 0x1f && raw[1] === 0x8b)) return gunzipSync(raw).toString("utf8");
  const text = raw.toString("utf8");
  if (compression === "base64" || text.startsWith("data=")) {
    const data = new URLSearchParams(text).get("data") ?? "";
    return Buffer.from(data, "base64").toString("utf8");
  }
  return text;
}

/** Every event object (`{event, properties}`) in a decoded body, however batched. */
export function eventsIn(body: string): PostHogEvent[] {
  let parsed: unknown;
  try {
    parsed = JSON.parse(body);
  } catch {
    return [];
  }
  const found: PostHogEvent[] = [];
  const walk = (value: unknown) => {
    if (Array.isArray(value)) value.forEach(walk);
    else if (value && typeof value === "object") {
      if ("event" in value && "properties" in value) found.push(value);
      else Object.values(value).forEach(walk);
    }
  };
  walk(parsed);
  return found;
}

/** Intercepts every request to a PostHog-like host in `context`, answers 200 and records it. posthog-js drops every
 *  event of an automated browser (`navigator.webdriver`, its bot filter), so the context hides that flag: a test-only
 *  change that lets the real capture path run. */
export async function interceptPostHog(context: BrowserContext): Promise<Sent[]> {
  const sent: Sent[] = [];
  await context.addInitScript(() => Object.defineProperty(Navigator.prototype, "webdriver", { get: () => false }));
  // Playwright's WebKit routes a beacon but hands over no body (nor for a fetch with a Blob body), so there a beacon
  // becomes the same keepalive POST of the Blob's own parts (kept at construction: reading a Blob is async and dies
  // with a page that navigates away). Chromium keeps the real sendBeacon path.
  if (context.browser()?.browserType().name() === "webkit")
    await context.addInitScript(() => {
      const parts = new WeakMap<Blob, BlobPart[]>();
      const NativeBlob = Blob;
      window.Blob = class extends NativeBlob {
        constructor(blobParts?: BlobPart[], options?: BlobPropertyBag) {
          super(blobParts, options);
          if (blobParts) parts.set(this, blobParts);
        }
      };
      navigator.sendBeacon = (url, body) => {
        const kept = body instanceof NativeBlob ? parts.get(body) : undefined;
        const data = kept?.length === 1 ? (kept[0] as BodyInit) : body;
        void fetch(url, { method: "POST", body: data, keepalive: true }).catch(() => {});
        return true;
      };
    });
  await context.route(
    (url) => toPostHog(url),
    async (route) => {
      sent.push({ url: route.request().url(), body: decode(route.request()) });
      await route.fulfill({
        status: 200,
        contentType: "application/json",
        headers: { "Access-Control-Allow-Origin": "*" },
        body: '{"status":1}',
      });
    },
  );
  return sent;
}

export const events = (sent: Sent[]): PostHogEvent[] => sent.flatMap((request) => eventsIn(request.body));
