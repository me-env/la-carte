# QA: 030h Web: landing page, privacy policy, support page

Verdict: PASS
Date: 2026-11-29 · Branch `web-030h` at 6b9933e (code) / 42ccc9d (spec text only) · Renderer: WebKit (WKWebView) full-page snapshots, 2x
Runs: `qa/screenshots/030h-web/` (28 PNGs, gitignored like every screenshot run; regenerate with the steps below)
Commands: `scripts/api-test.sh` (328 passed), curl matrix against two local servers (all green), WebKit renders (all opened and checked).
No iOS UI tests: this spec touches no app screen, so `ios-ui-test.sh` / `e2e.sh` do not apply.

Setup: two uvicorn servers from the worktree with `LA_CARTE_API_TOKEN=qa-token` (to prove the pages bypass auth) and a
scratch SQLite DB, `env -i` so no stray config leaks in:
- `:8731` no optional env ("unset" renders)
- `:8732` `LA_CARTE_SUPPORT_EMAIL=support@example.com`, `LA_CARTE_OPERATOR_NAME="Example Name"`,
  `LA_CARTE_APP_STORE_URL=https://apps.apple.com/app/id0` ("set" renders)

Renders: design-lead's `snap.swift`, copied and changed in my scratch folder: snapshot at 2x (the original's
`snapshotWidth = width*2` gives 4x on a Retina Mac), a non-persistent website data store (the pages are
`max-age=300`, so the default store served stale HTML/CSS across server restarts: my first privacy renders showed the
pre-6b9933e page), an optional `reduce` argument that switches the `prefers-reduced-motion: reduce` rules on, and a
`scrollWidth`/`clientWidth` print for the overflow check.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | Both servers: `/`, `/privacy`, `/support` 200 `text/html; charset=utf-8`, `Cache-Control: public, max-age=300`, no token; `/site/site.css` 200 `text/css`; all 10 `site/media/*` 200 with `image/webp` / `video/mp4` / `image/svg+xml`, `max-age=86400`; MP4 `Range` request → 206 (Safari playback). `/icon.svg`, `/favicon.ico`, `/apple-touch-icon.png`, `/icon.png` 200. REST `/cards` and `/mcp` 401 without the token, `/cards` 200 with it. Public bypass is narrow: `/site/`, `/site/x`, `/sitex`, `/site.css`, `/privacy/x` all 401 |
| 2 | PASS | Every `src`/`href`/`srcset`/`poster` in the 6 served pages starts with `/`, except `mailto:support@example.com` and `https://apps.apple.com/app/id0` (the placeholder); `site.css` has no `url(`, `@import` or `http`; no `<script>`; no `Set-Cookie` on any of the 36 responses |
| 3 | PASS | Set: operator, email (mailto + text) and badge link shown. Unset: no `{{`, no `<!-- if/else/end`, no `mailto:"`, no badge, `/` shows "Coming soon to the App Store", operator falls back to "the developer of la carte". Escaping: `render_pages` with `a<b>@x.com`, `O"<script>`, `…?a=1&b=<2>` gives `a&lt;b&gt;…`, `O&quot;&lt;script&gt;`, `a=1&amp;b=&lt;2&gt;`, no raw `<script>` (plus `test_values_are_html_escaped`) |
| 4 | PASS | `/privacy` (both configs) contains "openid email", "Hide My Email", "90 days", "Delete Account", "The developer can read the feedback you send", "no tracking", "Last updated: 28 November 2026", and the 032 phrases "encrypted at rest", "not end-to-end encryption", "can't read" (the stricter AC 4 on `main`) |
| 5 | PASS | No `http(s)://` and no email address in `index.html`, `privacy.html`, `support.html`, `site.css`. Only the Apple badge SVGs (media, unmodified artwork) contain `http://www.w3.org/…` namespace URIs |
| 6 | PASS | `site/` 708 KB; videos 266 KB and 299 KB; every `<img>` has `alt`, both `<video>`s `aria-label` + `poster` (pytest + read) |
| 7 | PASS | `PrivacyInfo.xcprivacy` lists EmailAddress, UserID, ProductInteraction, OtherDiagnosticData, OtherUserContent; `/privacy` has a line for each ("Your email address and an account identifier", "Your deck" / "Reports and feedback", "App activity" with errors) and names all five in "In App Store terms…", with "app functionality only, none for tracking" |
| 8 | PASS | See below |
| 9 | Left for the manager + user | After deploy, on the iPhone (manual) |

### AC 8 renders (all opened, full page)
- Landing, badge: `web-landing-390-light-set.png`, `-390-dark-set.png`, `-1280-light-set.png`, `-1280-dark-set.png`. Badge black on light, white on dark, 40 px, clear space above, nothing beside it.
- Landing, "Coming soon": `web-landing-{390,1280}-{light,dark}-unset.png`: 15 px secondary text where the badge was.
- Landing, Reduce Motion: `web-landing-{390,1280}-{light,dark}-set-reducemotion.png`: the `.still` poster ("petrichor", "Show answer") replaces the video; without it the video is playing (revealed frame "the smell of rain on dry earth", Forgot / Got it), so autoplay works too.
- Dark demo is dark: both the dark video and the dark poster show the dark app (no bright screen on the dark page).
- Diagram legible at 390 and 1280, light and dark: two-headed arrows, "study / over the API", "add cards, quiz / over MCP", "Database, encrypted at rest".
- Person still + widget side by side at 1280, stacked at 390; points centred; footer Privacy · Support left, © right.
- Privacy: `web-privacy-{390,1280}-{light,dark}-{set,unset}.png`: new "How your data is protected" section and the 3-row threat table read well at 390 (no squeeze) and 1280; footer marks "Privacy" current.
- Support: `web-support-{390,1280}-{light,dark}-{set,unset}.png`: email line only when set; footer marks "Support" current.
- Overflow: `scrollWidth == clientWidth` for all three pages at 320, 390 and 1280 px.
- Contrast (from the CSS tokens): ink on background 16.3:1 light / 15.5:1 dark; secondary on background 5.1:1 / 5.0:1;
  secondary on surface 5.3:1 light, **4.43:1 dark** (diagram node captions "iPhone app", "Claude, ChatGPT, …", "on our server"; 13 px). Readable, but see note 1.

## Visual review (docs/design-system.md, Web)
- [x] background edge to edge, light + dark; dark via `prefers-color-scheme`
- [x] no pink in the page chrome (only the icon, and the widget's today dot inside the still)
- [x] links ink, underlined; one column, 640 px measure at 1280 (measured on the support/privacy renders)
- [x] long text wraps, no truncation, no horizontal overflow at 320/390/1280
- [x] Dynamic Type / VoiceOver: deferred (docs/testing.md)

## Bugs
None blocking.

Notes (not blocking, for design-lead):
1. Dark `--ink-secondary` (#8A8A88) on `--surface` (#252525) is 4.43:1, just under WCAG AA 4.5:1 for the 13 px diagram
   captions. Lightening dark secondary a little (or putting the node fill on background) would clear it.

Left for the user/manager: AC 9 (iPhone Safari after deploy, Google branding accepts `/privacy`). Real Safari
autoplay/Reduce Motion on iOS is only emulated here (WebKit on macOS, media rules forced on).
