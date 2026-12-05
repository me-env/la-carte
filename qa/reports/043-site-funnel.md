# QA: 043 Site funnel (cookieless posthog-js on the site, named steps, web sign-in)

Verdict: **PASS** (AC 16 amended 2026-12-05 by the manager: Bug 1 resolved; ACs 10–16 PASS in Chromium and WebKit)
Date: 2026-12-05 · Browsers: Playwright Chromium (new headless) + WebKit, desktop 1280 px
Tree: `site-funnel-qa` = main `0993ad1` + `site-funnel-api` (`6de5863`) + `site-funnel-web` (`193a9d5`)
Runs: `qa/screenshots/043-web-amend/` (affected specs after the AC 16 amendment), `qa/screenshots/043-web/` (current tree), `qa/screenshots/043-web-base/` (main baseline),
`qa/screenshots/043-site/web-render/` + `web-render-viewport/` (page renders)
Commands:
- `scripts/web-e2e.sh --baseline main 043-web` (full web suite, both browsers): 2 regressions (Bug 1), 0 still failing,
  26/26 new `site-funnel.spec.ts` tests passed (13 x Chromium, 13 x WebKit).
- `scripts/web-render.sh --only landing|privacy --width 390,1280` (16 renders, set + unset, light + dark):
  0 overflow / broken image / CSP / console error; `design-review.py --mode web`: 16/16 PASS (contrast 5.03–5.09).

## Test setup (spec 043 ACs 10–15)
- New `web/e2e/site-funnel.spec.ts` and `web/e2e/posthog.ts` (PostHog interception). `analytics.spec.ts` changed only
  in its allowed-events line, for AC 16 as amended.
- `scripts/web-e2e.sh`: the `main` and `analytics` APIs get `LA_CARTE_APP_STORE_URL=https://example.invalid/app-store`.
  This is a fake URL that is not Apple's: macOS hands `apps.apple.com` links to the App Store app. `analytics` also
  gets the placeholder `LA_CARTE_SUPPORT_EMAIL=help@example.com`, so `/privacy` and `/support` render their mailto
  links. `analytics` keeps `phc_test` with host `https://posthog.invalid`. Every PostHog request is answered locally
  with a 200.
- No click leaves the site. An init-script listener cancels the default action of every off-site link: the App Store
  badge, claude.ai, chatgpt.com, app schemes and mailto. posthog-js still sees the click. Any other off-site request
  gets a local 204. Before each badge click, the test checks that its `href` is the fake URL.
- posthog-js's bot filter: the test context hides `navigator.webdriver`, as in 036's E2E.
- WebKit harness limit: Playwright's WebKit routes a `sendBeacon` but gives the test no body. In WebKit only, the
  test sends each beacon as a keepalive `fetch` of the same bytes. Chromium tests the real `sendBeacon` path.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1–7 | n/a (pytest, api-engineer) | not re-run by QA |
| 8–9 | n/a (vitest, web-engineer) | not re-run by QA |
| 10 | PASS | `siteFunnel_landingAppStore` (both browsers): `$pageview` with `$pathname "/"`, `$current_url = origin + "/"`, `app: "la-carte"`; badge click → exactly one `app_store_clicked` with no custom property; page stays on `/` |
| 11 | PASS | `siteFunnel_connectClaude`: events sorted by their own timestamps = `$pageview /`, `connect_clicked {placement: features}`, `$pageview /connect`, `connect_client_chosen {client: claude, setup: computer}`, `$pageview /connect/claude` (the `#computer` fragment is stripped), `connector_copied {client: claude, what: url, setup: computer}`, `connector_opened {client: claude, setup: computer}`. Every event's `distinct_id` is `$posthog_cookieless` |
| 12 | PASS | `siteFunnel_webSignIn`: `web_app_opened`, then `$pageview /app/`, then exactly one `web_signed_in` with no property beyond `app`, after the fake sign-in. The card's front and back text (shown and revealed), the email and the tokens appear in no request |
| 13 | PASS | in every test, across every request body: no `/mcp`, MCP URL, `LA_CARTE_TOKEN`, `claude.ai/`, `chatgpt.com`, `vscode:`, `apps.apple.com`, `example.invalid`, `?` on a site URL, `#phone`/`#computer` or email address. No `$copy_autocapture`, `$pageleave` or `$rageclick`. Only `/e/` ingestion. `$external_click_url` is never present. `siteFunnel_controls` clicks every visible `[data-attr]` control, with all `<details>` open, on `/connect`, `/connect/claude`, `/connect/chatgpt` and `/connect/claude-code` in both `#phone` and `#computer` (16 runs). Each click sent its named event with exactly the element's `data-client/what/setup` properties. The mailto links (`ph-no-capture`) sent no `$autocapture` |
| 14 | PASS | after each flow: the only cookie is `lc_web`; no `ph_`/`__ph`/`posthog` key in localStorage or sessionStorage; `indexedDB.databases()` is empty. The helpers' guard saw no CSP violation and no console error on `/`, `/privacy`, `/support`, `/connect*` or `/app` |
| 15 | PASS | `siteFunnel_keyUnset` (main API, no key, both browsers): visits the five site pages, clicks the App Store badge, the Claude tile and Copy. There are 0 requests to any PostHog host, 0 requests to `/site/vendor/` or `/site/analytics.js`, and no `analytics.js` `<script>` |
| 16 | PASS (as amended) | Under the original wording, `analytics_on` failed in both browsers because it received `web_signed_in` (Bug 1). The AC is now amended to allow `web_signed_in`. With line 176 allowing `web_signed_in`, `analytics_on`, `analytics_off` and `analytics_callbackStart` pass in both browsers (`043-web-amend`) |
| 17 | n/a (manual, after deploy) | manager |

Spec's custom properties per named event, as checked: `pick(event)` = the event's non-`$` keys minus `token`,
`distinct_id`, `title` and `app`. It must equal decision 5's list exactly.

## Visual review
- `web-render-viewport/landing-390-light-set.png`: the "Or use it in your browser" link sits centred under the badge,
  in the `.store-soon` style. `landing-1280x900-dark-unset.png`: it sits under "Coming soon to the App Store", in the
  same style.
- `web-render/privacy-1280-light-set.png`: the new paragraph is present ("PostHog's script, served from this site …
  never what you type or copy. It sets no cookie and stores nothing on your device … changes every day"). "Usage
  statistics" now reads "pages viewed and buttons clicked on this site, pages viewed in the web app".
- design-review web mode, 16 renders: all PASS. No visual checklist item fails.

## Bugs
1. **RESOLVED (AC 16 amended 2026-12-05, `analytics.spec.ts:176` now allows `web_signed_in`).** **AC 16 can't pass "unchanged": 036's `analytics_on` E2E forbids the new `web_signed_in`.** Decision 6 makes
   `/app` send `web_signed_in` right after sign-in (correct; AC 12 proves it). `web/e2e/analytics.spec.ts:176` only
   allows `$pageview` and `$web_vitals`, so the test fails in both browsers. Repro: `scripts/web-e2e.sh 043-x
   analytics.spec.ts` on `site-funnel-qa`. Actual events: `[$pageview /app/, $pageview /app/, web_signed_in /app/,
   $pageview /app/cards, $pageview /app/cards/:id]`. This is a conflict in the spec, not a product defect.
   Fix (architect): amend AC 16 to "036's `/app` E2E still passes, with `web_signed_in` (only `app`) added to its
   allowed events". QA then makes that one-line change in `analytics.spec.ts` and re-runs it.

## Notes
- An earlier, aborted run of this QA used an `apps.apple.com` URL, and WebKit opened the real App Store app on the
  Mac. The App Store app was not running when this report was written. Every run since uses the fake
  `example.invalid` URL and cancels the click's navigation.
- `connect-site.spec.ts › testConnectVibe_copyURLAndOpenApp` clicked a `lechat://` link, which macOS could hand to
  the Le Chat app. Its navigation is now cancelled the same way as the badge's, and the copy is still checked. No
  test in these specs can now open a Mac app.

Tooling request: Playwright's WebKit exposes no body for `sendBeacon` (or for a `fetch` with a Blob body), so the
WebKit run has to rewrite beacons in `posthog.ts`. A shared helper, or a note in docs/testing.md, would stop the next
analytics test from finding this again.
