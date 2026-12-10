// Spec 043: the site's PostHog setup (after posthog-js, only with a key). Cookieless, memory only.
// Page views, link/button clicks, one named event per [data-attr] control; never typed or copied
// text, a query or a fragment (per-user data only ever lives in /connect fragments).
(() => {
  const script = document.currentScript;
  const posthog = window.posthog;
  if (!script || !posthog) return;
  const { key, host } = script.dataset;
  const kept = new Set([
    "$pageview", "$autocapture", "app_store_clicked", "testflight_clicked", "web_app_opened", "connect_clicked",
    "connect_client_chosen", "connector_copied", "connector_opened", "connect_page_shared",
  ]);
  const props = ["client", "what", "setup", "placement"];
  // An http(s) URL or a path → origin + path; a referrer from another site → its origin only.
  const clean = (value, referrer) => {
    if (!/^(https?:\/\/|\/)/.test(value)) return value;
    try {
      const url = new URL(value, location.origin);
      if (referrer && url.origin !== location.origin) return url.origin;
      return value.startsWith("/") ? url.pathname : url.origin + url.pathname;
    } catch {
      return value;
    }
  };
  const scrub = (value, referrer = false) => {
    if (typeof value === "string") return clean(value, referrer);
    if (Array.isArray(value)) return value.map((inner) => scrub(inner));
    if (typeof value !== "object" || value === null) return value;
    return Object.fromEntries(
      Object.entries(value).map(([name, inner]) => [name, scrub(inner, name.includes("referrer"))]),
    );
  };
  const beforeSend = (event) => {
    if (!event || !kept.has(event.event)) return null;
    const properties = { ...scrub(event.properties), app: "la-carte" };
    delete properties.$external_click_url;
    return { ...event, properties, $set: scrub(event.$set), $set_once: scrub(event.$set_once) };
  };

  posthog.init(key, {
    api_host: host,
    // Spec 036 decision 8's privacy options.
    cookieless_mode: "always",
    persistence: "memory",
    person_profiles: "never",
    disable_session_recording: true,
    enable_heatmaps: false,
    capture_exceptions: false,
    capture_dead_clicks: false,
    disable_surveys: true,
    disable_external_dependency_loading: true,
    advanced_disable_flags: true,
    disable_product_tours: true,
    disable_conversations: true,
    disable_web_experiments: true,
    capture_pageleave: false,
    capture_performance: false,
    // The site's own: each page is a full load; link and button labels are site copy.
    capture_pageview: true,
    autocapture: {
      dom_event_allowlist: ["click"],
      element_allowlist: ["a", "button"],
      element_attribute_ignorelist: ["href", "src", "srcset", "data-copy", "data-share"],
    },
    capture_copied_text: false,
    rageclick: false,
    mask_all_text: false,
    before_send: beforeSend,
  });

  // One named event per [data-attr] click, sent at once: most of these clicks leave the page.
  const named = (event) => {
    const control = event.target instanceof Element && event.target.closest("[data-attr]");
    if (!control) return;
    const sent = {};
    for (const name of props) if (control.dataset[name]) sent[name] = control.dataset[name];
    posthog.capture(control.dataset.attr, sent, { send_instantly: true, transport: "sendBeacon" });
  };
  document.addEventListener("click", named, true);
})();
