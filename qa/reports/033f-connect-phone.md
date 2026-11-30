# QA: 033f /connect phone and computer setups

Verdict: **PASS**
Date: 2026-11-30 · Branch `connect-phone` @ d4ab4a1 (worktree `.claude/worktrees/connect-phone`)
Runs:
- `qa/screenshots/033f-connect-phone/web/`: web-render, state `set`, 12 pages x `#phone` / `#computer` x 320, 390,
  1280 x light, dark, plus `-open` (240 PNGs)
- `qa/screenshots/033f-connect-phone/web-unset/`: state `unset`, home (both setups), Codex and ChatGPT phone (42 PNGs)
- `qa/screenshots/033f-web/`: Playwright (Chromium + WebKit), device-emulation screenshots and logs

## Commands
- `scripts/api-test.sh` ✅ 908 passed, ruff clean.
- API from the worktree, two states, checked with curl plus an HTML parse (BeautifulSoup) against the spec tables:
  - **placeholders set** (`LA_CARTE_PUBLIC_URL=https://la-carte.example`, `LA_CARTE_SOURCE_URL=https://example.com/src`,
    a throwaway `LA_CARTE_DB_KEY`): 1467 checks, 0 failures.
  - **unset** (no `LA_CARTE_*`): 898 checks, 0 failures.
  - The 033e build (main @ 3106bef) ran beside it with the same settings. Every 033e id on every page (except the four
    removed ones) is still there, inside `.setup-computer`, with the same text. Its href is unchanged, or gains
    `#computer` on `/connect…` links.
- `scripts/web-render.sh --root <worktree> --details-open` (288 + 48 cases) ✅ 0 overflow, broken image, CSP or console
  error.
- `design-review.py --mode web` ✅ 282/282 PASS.
- `scripts/web-e2e.sh 033f-web e2e/connect-setups.spec.ts e2e/connect-site.spec.ts` ✅ 43 passed. The 9 skips are
  Chromium-only clipboard tests on WebKit.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | All 12 pages: `span.setup-target#phone`, `#computer` are the first two element children of `.page`. Each page has exactly one `.setup-phone` and one `.setup-computer`, and no id appears twice (both states) |
| 2 | PASS | `site.css` line 435 has the media query verbatim; lines 439–442 hold the four `body:has(#phone:target)` / `body:has(#computer:target)` rules. No `on-touch`/`on-pointer` in the CSS or in any served page |
| 3 | PASS | Each setup has `nav.seg#seg-in-<setup>[aria-label=Setup]` with exactly "Phone" `#phone` and "Computer" `#computer`. `aria-current="true"` is only on its own setup's anchor |
| 4 | PASS | Phone tiles: 3, chat only, `/connect/<slug>#phone`. Computer tiles: 11, `#computer`. `back-phone` → `/connect#phone`, `back` → `/connect#computer`. Every in-text `/connect/…` link in a setup ends in that setup's fragment (ChatGPT notes, Vibe CLI note, T3 Code line). No `?`. Playwright follows them in both browsers (`testConnectSetups_phoneLinksKeepFragment`, `_computerLinksKeepFragment`) |
| 5 | PASS | Phone home: 3 chat tiles, the exact `coding-names-phone` line, `send-phone` = `button.primary.secondary[data-share=address-phone][hidden]`, `address-phone` = `https://la-carte.example/connect` (set) or `http://127.0.0.1:8000/connect` (unset). No coding tile |
| 6 | PASS | One `.primary` per phone chat page; id, label, href, target/rel and data-copy match the table. `claude-add-link-phone` = the Claude add link exactly; `claude-browser-link-phone` = that link + `#no_universal_links`. ChatGPT: `https://chatgpt.com/plugins#no_universal_links`. Vibe: `https://chat.mistral.ai/connections`. Next, line and note texts are exact; the next lines are ≤ 60 characters. Vibe's next line has U+00A0 before `›`, and it keeps "connector ›" together on screen (`web-connect-vibe-phone-390-light-set.png`). URL labels: Claude "Or paste the connector URL yourself", ChatGPT/Vibe "Connector URL". Each has a hidden Copy button |
| 7 | PASS | 8 coding/editor pages: `-remote-phone`, `-send-phone` (`button.primary[data-share=<slug>-address-phone][hidden]`), the exact address. No `pre`, `code`, `details`, `.diff`, `[data-copy]`, `.note` or `-other` id in the phone setup (`web-connect-codex-phone-390-dark-set.png`) |
| 8 | PASS | 033e diff above: every computer-setup id, text and primary as on main. Vibe's computer setup has one primary (`vibe-app-link`) and `vibe-browser-line`. `vibe-web-link`, `vibe-next-touch`, `vscode-mac-only` and `cursor-mac-only` exist nowhere. `vscode-next` is visible in Playwright |
| 9 | PASS | `privacy-note-phone` is exact per page kind; the source sentence is present when set and absent when unset. Computer `privacy-note` matches 033e. GET and HEAD on all 12 pages: CSP with `connect-src 'none'` and no `unsafe-*`/`*`/`data:`/`http:`, `nosniff`, `no-referrer`, the exact `Permissions-Policy`, no `Set-Cookie`, no body on HEAD. No input element, one `<script src=/site/copy.js defer>`, no `on*=`, relative `src`. The off-site hrefs per page equal the 033e + phone allow-list, and https links carry `target=_blank rel="noopener noreferrer"`. No `lc_pat_`, no `{{`, no newline/`cat >>`/`<<`/`curl`/`\| sh` in copy targets (other-config* excepted) |
| 10 | PASS | Both home setups carry the table's texts. Computer: `section#other` with an `h2`. Phone: `details#other-phone` without `open`, placed after the send block. `other-config*` and `other-token-config*` parse to the spec JSON and match `json.dumps(indent=2)` byte for byte (no trailing newline). Copy targets hold only bare `span.tok`. The token appears only as `${LA_CARTE_TOKEN}` (plus the variable named in the prose). Every Copy `data-copy` is in its own setup. Copy on `other-config` puts that JSON on the clipboard (Chromium, `testConnectOther_copyConfig`) |
| 11 | PASS | `copy.js` is 1480 bytes; no `location`, `href`, `fetch` or storage. Pytest's Node harness is green. Browser behaviour with stubbed APIs, in Chromium and WebKit: (a) `share` is called once with `{url: <address text>}` and the clipboard is not touched; on app pages it shares the page's own address with no fragment; a rejected share raises no page error and the label is unchanged. (b) Clipboard only: the address is written, the label reads "Link copied", then the original text within 4 s. (c) Neither API: the button stays hidden and the address line shows |
| 12 | PASS | pytest (green). Address spans hold only text and `<wbr>`, with no `<`, `#` or `?` |
| 13 | PASS | The T3 Code tile and both headers use `t3code-mark-black.svg` with a dark `<source>` `t3code-mark-white.svg`, `alt=""`. Served SHA-256 is `48a72a56…fd44` / `359eccf9…4071`, equal to `test_site.py` and the design note. Each file has the SVG CSP and a clean safety scan. Upstream `pingdotgg/t3code@7380d2a assets/prod/logo.svg` hashes `fbceddbc…e673` as pinned; the mark's `d` path is byte-identical to the upstream glyph path. No tile or header is names-only |
| 14 | PASS | Every listed render and more (see Runs). design-review 282/282. Switch spacing measured from `boxes.json`: 24 px under the lead/header and 24 px above the first element, on the home and app pages, both setups, at 390 and 1280 |
| 15 | PASS (Playwright Chromium + WebKit) | `testConnectSetups_switchTogglesWithoutReload`: Phone → Computer switches in the same document (a window marker survives), Back restores `#phone`, and scroll is at the top. Also passes with JS disabled (`testConnectSetups_switchWorksWithoutJS`). Tiles keep the setup. Clipboard copy of `other-config` passes in Chromium. Real Safari clipboard: left for the user |
| 16 | PASS (emulation) / left for the user (simulator, device) | With Playwright device emulation (`isMobile` + `hasTouch`) in Chromium and WebKit, the media query shows the phone setup with no fragment on `iPhone 15` and `iPhone 15 landscape`, and the computer setup on `iPad (gen 7)`. A fragment still overrides detection (`qa/screenshots/033f-web/web/connect-detect-*-{chromium,webkit}.png`). iPhone-simulator Safari was not run (no repo script for it). The real share sheet is user check 4 |
| 17 | PASS | Checked 2026-11-30 on help.openai.com/en/articles/12584461, "Connecting custom MCP servers in ChatGPT" (marked "Updated: yesterday"). It says: "Custom MCP server connections and full MCP support are available for ChatGPT Business and Enterprise/Edu customers"; "Full MCP is only available to Business and Enterprise/Edu users, currently."; "Pro users can connect custom MCP servers with read/fetch permissions." Plus is not mentioned. Adding cards is a write action, so "On Plus and Pro, ChatGPT can't add cards" still holds and no note change is needed. The same article answers "Can I connect custom MCP servers on mobile?" with "No - web only", which supports the phone line "ChatGPT adds MCP servers on the web only, so this opens your browser." |
| 18 | Left for the user | Checklist below |

## Visual review
- [x] Background runs edge to edge in light and dark at every width; nothing overflows (web-render 0, design-review 0).
- [x] The switch reads as an iOS segmented control in both schemes: a white/raised selected segment in light, a
  lighter grey one in dark (`web-connect-home-phone-390-light-set.png`, `web-connect-codex-phone-390-dark-set.png`,
  `web-connect-home-computer-1280-dark-set.png`).
- [x] Phone home: outlined "Send this page to your computer" under the coding-names line, the address line, then a
  closed "Using another tool?" (`web-connect-home-phone-390-light-set.png`). Open at 320 dark, the snippets and Copy
  buttons fit (`web-connect-home-phone-320-dark-set-open.png`).
- [x] Coding pages, phone: one filled button, the address line, nothing else (`web-connect-codex-phone-390-dark-set.png`).
- [x] Chat pages, phone: the filled primary, a bold next line, the secondary line, the URL block, the note
  (`web-connect-claude-phone-390-light-set.png`, `web-connect-chatgpt-phone-320-dark-set.png`,
  `web-connect-vibe-phone-390-light-set.png`).
- [x] Computer home at 1280: 3 + 8 tiles, then "Using another tool?" in the group-label style, the two snippets and the
  closed token disclosure (`web-connect-home-computer-1280-dark-set.png`).
- [x] T3 Code mark: crisp, black on light and white on dark, centred like the others
  (`web-connect-t3-code-computer-390-light-set.png`, `qa/screenshots/033f-web/web/connect-detect-iPad-webkit.png`).
  Observation for design-lead, not a bug: the solid "T3" glyph reads a little heavier than the line marks (Blossom,
  Claude spark). It is within the measured scale.
- Observation, not a bug: at 320 px the config JSON wraps inside the URL string (`"http://127.0.0.1:8000/mc` / `p"`,
  `web-connect-home-phone-320-dark-set-open.png`). That is the long local URL; the copied text is unaffected, and
  033e's diffs wrap the same way.
- Accessibility (VoiceOver, text size): deferred.

## Tests added or changed (qa-owned)
- `web/e2e/connect-setups.spec.ts` (new): switch with JS and without, fragments through links, send button with
  stubbed `navigator.share` (resolve and reject), clipboard fallback, neither API, device emulation (iPhone 15
  portrait and landscape, iPad gen 7), Copy on `other-config`.
- `web/e2e/connect-site.spec.ts`: the 033e tests now expect `#computer` on tile, back and T3 links, scope `h1` to
  `.setup-computer` (each page has two `h1`), and expect `vibe-web-link` / `vscode-mac-only` to be absent.

## Bugs
None.

## Left for the user (real iPhone, about 5 minutes)
1. [ ] **Claude**: on `/connect/claude` (phone setup), "Add to Claude" opens the Claude app's add dialog with La Carte
   and the URL filled in; "Add it in the browser" stays in Safari with the same dialog.
2. [ ] **ChatGPT**: "Copy URL and open ChatGPT" stays in Safari (does not open the ChatGPT app), and the clipboard
   holds the URL there.
3. [ ] **Vibe**: "Copy URL and open Vibe" lands on Mistral's Connectors page in Safari (the spec's fallback is
   `https://chat.mistral.ai/` if it doesn't).
4. [ ] **Share sheet**: "Send this page to your computer" shows the system share sheet; AirDrop to the Mac opens
   `/connect` on the computer setup.
Also open on a device or simulator: the no-fragment default in real iPhone Safari (portrait and landscape) and on an
iPad (AC 16), and Copy on `other-config` in real Safari on the Mac (AC 15).

Tooling request: a repo script that opens a URL in iPhone/iPad-simulator Safari and screenshots it (AC 16 asks for it;
QA may not run ad-hoc `simctl`). Today the media query is only proven under Playwright emulation.
