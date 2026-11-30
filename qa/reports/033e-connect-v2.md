# QA: 033e /connect v2 (app grid, one page per app)

Verdict: **PASS** (final re-check on c4abc23: `.mark { overflow: clip }` fixes bug 3; every render, design-review,
Playwright and pytest green)
Date: 2026-11-30 · Branch `connect-v2` @ c4abc23. Earlier passes: 6472c0e, 801e456, eb68d76.
Runs: `qa/screenshots/033e-connect-v2/web/` (set: `LA_CARTE_PUBLIC_URL=https://la-carte.example`,
`LA_CARTE_SOURCE_URL=https://example.com/src`, throwaway `LA_CARTE_DB_KEY`), `qa/screenshots/033e-connect-v2/web-unset/`
(both re-rendered on c4abc23), `qa/screenshots/033e-web/` (Playwright), `qa/screenshots/033e-web-full/`
(full web suite, 801e456)

## Final re-check on c4abc23
Commands:
- `scripts/web-render.sh` ✅ home and all 11 app pages at 320/390/1280, light + dark, `--details-open`, states `set`
  and `unset`: 228 PNGs, 0 overflow, broken image, CSP or console error.
- `design-review.py --mode web` ✅ 228/228 PASS (the 12 renders that failed `overflow 0.8` on eb68d76 now pass).
- `scripts/web-e2e.sh 033e-web e2e/connect-site.spec.ts` ✅ 18 passed (8 skips: the Chromium-only clipboard tests).
- `scripts/api-test.sh` ✅ 816 passed, ruff clean.
- On screen, the header Blossom is whole and unclipped at 320 and 390 (`web-connect-chatgpt-320-light-set.png`,
  `web-connect-codex-390-dark-set-open.png`): its ink sits well inside the 64 px slot, so the clip only trims the
  transparent box. The home grid is unchanged (`web-connect-home-320-light-set.png`).

## Earlier re-check on eb68d76 (history)
Commands:
- `scripts/api-test.sh` ✅ (816 passed, ruff clean)
- `scripts/web-render.sh` ⚠️ exit 1: home and all 11 app pages at 320/390/1280, light + dark, `--details-open`
  (114 PNGs). 12 renders report OVERFLOW (bug 3); no broken image, CSP or console error.
- `design-review.py --mode web` ❌ 102/114 PASS. FAIL `overflow 0.8` on `web-connect-chatgpt-{320,390}-{light,dark}-set`
  and `web-connect-codex-{320,390}-{light,dark}-set[-open]`.
- `scripts/web-e2e.sh 033e-web e2e/connect-site.spec.ts` ✅ (18 passed; the 8 skips are the Chromium-only clipboard tests)

Logo ink boxes, measured from the 2x renders (pixels differing from the tile surface, CSS px; same numbers light and dark):

| Mark | scale | tile 44 px (320/390) | tile 56 px (1280) | ink area at 1280 | header 64 px |
|---|---|---|---|---|---|
| Claude spark | 0.9 | 39.5×39.5 | 50×50 | 1072 px² | 57.5×57 |
| OpenAI Blossom | 1.65 | 36×36 | 46×46 | 880 px² | 53×53 |
| Mistral | 1 | 38×27.5 | 49×35 | 1006 px² | 56×40 |
| OpenCode | 0.72 | 25.5×32 | 32.5×40 | 1180 px² | 38×46 |
| Pi | 1.33 | 35×35 | 44×44 | 1210 px² | 50×50 |
| VS Code | 0.8 | 35×35 | 45×45 | 1123 px² | 51×51 |
| Cursor | 0.84 | 32×37 | 42×47 | 1098 px² | 47×54 |

- **Bug 1 fixed.** The ink areas now span 880–1210 px² at 1280 (×1.37), against 640–1770 (×2.8) before. The Blossom is
  no longer the small one and OpenCode no longer the heavy one: thin marks have the larger boxes, solid marks the
  smaller ones, which reads as even weight (`web-connect-home-1280-dark-set.png`, `web-connect-home-320-light-set.png`).
  The app headers use the same scales and match (`web-connect-chatgpt-390-dark-set.png`, `web-connect-opencode-1280-light-set.png`).
- **Bug 2 fixed.** At 320 the ink centres in each row are within 0.4 px: 380.8 / 381.0 / 381.2 (chat row),
  556.8 / 557.0 / 557.0 (Claude Code wraps to two lines), 707.0 / 707.2 (Pi, Vibe CLI), 839.0 / 839.0. T3 Code's empty
  slot puts its name on the row's name line (`web-connect-home-320-light-set.png`, `web-connect-home-1280-dark-set.png`).
- Every logo stays inside its tile with clear space (the Blossom's 72.6 px box at 320 starts 1.7 px under the tile top,
  but its ink starts 20 px down).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | curl: `h1` "Connect an AI agent", the lead, `h2`s "Chat apps" / "Coding agents and editors", and 11 `a#tile-<slug>[href=/connect/<slug>]` in the table's order, with the names and captions. No `pre`, `code`, `ol`, `nav.toc` or URL text. `web-connect-home-{320,390,1280}-{light,dark}-set.png` |
| 2 | PASS | 200 for all 11 slugs. 404 for `/connect/foo`, `/connect/claude/x`, `/connect/`, `/connect/CLAUDE`, `/connect/claude.html`, and for HEAD on `/connect/foo`. Every page has the brand bar, `a#back` "‹ All apps" (the ‹ in an `aria-hidden` span), and the table's `h1` and subtitle |
| 3 | PASS | GET and HEAD on all 12 pages: the CSP with `connect-src 'none'` (no unsafe-*, `*`, `data:` or `http:`), `nosniff`, `no-referrer`, the exact `Permissions-Policy`, no `Set-Cookie`, no body on HEAD. POST/PUT/DELETE/PATCH return 404 |
| 4 | PASS | No form, input or other interactive input element; one `<script src=/site/copy.js defer>`; no `on*=`; every `src`/`srcset` relative. Each page's off-site `href`s are exactly its own allow-list plus the source link. Https links have `target=_blank rel="noopener noreferrer"`; `lechat://` and `cursor://` have `rel=noreferrer` and no target |
| 5 | PASS | One `.primary` per page (Vibe: `.on-pointer` + `.on-touch`). Element, id, label, href, target/rel and data-copy match the Kinds table. The Claude href equals the test-URL add link exactly |
| 6 | PASS | Every `<slug>-next` and `vibe-next-touch` equals the table; all are ≤ 60 characters |
| 7 | PASS | Every copy target, diff, diff note and note equals 033d's table (plus OpenCode's rows) with the test URL. The ChatGPT note links `/connect/codex`; the Vibe CLI note links `/connect/vibe` |
| 8 | PASS | Copy targets hold only bare `span.tok` (diffs: `span.line`/`span.tok`, class only). No newline, `cat >>`, `<<`, `curl` or `\| sh` in copied text; no `lc_pat_` |
| 9 | PASS | Every `data-copy` resolves on the same page. CLI primaries and Copy buttons are `hidden` in the HTML. Paste primaries have `span.if-copy` / `span.no-copy`, and the CSS shows `.if-copy` only under `.can-copy` |
| 10 | PASS | `copy.js` is under 1.5 KB and free of the deny-list. Browser checks (Playwright, Chromium): `html.can-copy` is set. ChatGPT's link copies the URL **and** opens `https://chatgpt.com/plugins` in a new tab (the clipboard holds the URL afterwards). Vibe's `lechat://` link copies the URL. "Copy command" reads "Copied", then "Copy command" again within 4 s; the token "Copy" reads "Copied", then "Copy". Without JS, the label reads "Open ChatGPT" and the CLI button stays hidden |
| 11 | PASS (pointer) / left for the user (touch) | Pointer renders show the app link, the pointer next line and the browser line (`web-connect-vibe-*`); the editors show the primary and hide `-mac-only` (Playwright `testConnectVSCode_…`). The CSS uses `@media not all and (hover: none) and (pointer: coarse)` for the pointer side, the exact complement of the touch query, instead of the spec's literal `(hover: hover)`. That is equivalent or better (every device shows exactly one variant), but the spec wording doesn't match: noted, not a bug. Touch variants: user check 3 (web-render has no touch emulation) |
| 12 | PASS | Per the amended decision 6: logos on every tile and app header except T3 Code (no `img`/`picture` there). `alt=""`, a dark `<source>` for OpenAI, OpenCode and Cursor. All 10 files return 200 `image/svg+xml`, and their SHA-256 matches the spec table and the design note. `#trademarks` in the footer of all 12 pages equals the spec's literal |
| 13 | PASS | Privacy note per kind, exact. Unset: no source sentence, no `{{`. Set: links to `https://example.com/src` with `target=_blank rel="noopener noreferrer"` |
| 14 | PASS | No `/connect…` link carries `?`. The raw-placeholder list and nesting are covered by pytest (green) |
| 15 | PASS | pytest (`test_oauth.py`, green) |
| 16 | NOT INSTALLED | `opencode` is not on this Mac: diff fidelity not run (see "AC 21 / CLIs") |
| 17 | N/A this phase | iOS phase 3 |
| 18 | PASS | All the listed renders and more, light + dark, `-open` variants, set + unset; design-review 228/228 on c4abc23. Clipboard after the ChatGPT tab opens and the "Copied" → "Copy command" cycle: verified in Chromium (Playwright). Real Safari and Chrome on the Mac with the Vibe app: user check 2 |
| 19 | Left for the user | Checklist 1–6 and the glance in 7 |
| 20 | PASS | Every `.svg` under `/site/media/logos/` is served with `Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'`. A scan of all 10 files finds no `<script`, `on…=`, `href=`, `<foreignObject`, `<!ENTITY`, `<!DOCTYPE` or `url(http` |

### AC 21 (033d) / AC 16: CLI diff fidelity (scratch dirs only; real configs untouched)
- **Claude Code 2.1.332: matched.** Both commands ran with `HOME` and `CLAUDE_CONFIG_DIR` set to a scratchpad dir, with
  `LA_CARTE_TOKEN` unset. `claude mcp add --transport http --scope user la-carte https://la-carte.example/mcp` wrote
  `mcpServers.la-carte = {"type":"http","url":"https://la-carte.example/mcp"}`. `claude mcp add-json …` wrote the
  same plus `"headers":{"Authorization":"Bearer ${LA_CARTE_TOKEN}"}`, with the variable kept literal. Both equal the
  page diffs. `claude mcp login` was skipped (it needs a browser).
- **Codex, OpenCode, Pi, Vibe CLI: not installed** on this Mac. Their fidelity (and the OpenCode round trip, user
  check 5) stays open.

## Visual review
- [x] Background edge to edge, light + dark, every width. No overflow (bug 3 fixed in c4abc23; web-render reports 0 overflow).
- [x] Logos are crisp at 2x: the SVGs are vector, with no blur or jaggies (`web-connect-home-1280-dark-set.png`).
- [x] Logos evenly sized (fixed in eb68d76, table above).
- [x] Vibe button: "Copy URL and open Vibe" with a space (`web-connect-vibe-390-light-set.png`,
  `web-connect-vibe-1280-dark-set.png`). The earlier "openVibe" bug is gone. Note: `textContent` still reads
  "Copy URL and openOpen Vibe" because both spans are in the DOM. That's by design: the rendered text and
  `innerText` are right.
- [x] T3 Code page: name-only header, "Set up Claude Code" primary, the next line, the Codex/OpenCode line, the note,
  and no code (`web-connect-t3-code-390-dark-set.png`, `web-connect-t3-code-1280-light-set.png`). The name-only tile
  looks intentional: name and caption are centred in the same tile height.
- [x] Trademark line on every page, secondary colour, wraps cleanly at 320.
- [x] Monochrome diffs, wrapped long `open '…'` command (`web-connect-vscode-1280-light-set-open.png`,
  `web-connect-codex-390-light-set-open.png`, `web-connect-opencode-1280-dark-set-open.png`).
- [x] At 320, a row's logos line up (fixed in eb68d76).
- Accessibility (VoiceOver, text size): deferred.

## Bugs
None open.

Fixed in c4abc23 (kept for the record):
3. (fixed) **Header Blossom box passes the viewport's left edge at 320 and 390 (design-review FAIL).** On `/connect/chatgpt`
   and `/connect/codex`, `header.app-head > span.mark > picture > img.scale-165` is a 64 px box scaled by 1.65 =
   105.6 px, centred on the slot at x 20–84, so its rect runs from x −0.8 to 104.8. The page margin is 20 px below
   481 px, so any scale above 1.625 crosses the edge. web-render reports `OVERFLOW … past 0.8` and design-review fails
   `overflow 0.8 (limit 0)` on 12 renders (both pages, 320 and 390, light and dark, plus Codex `-open`). The ink itself
   starts at x 25.5, so nothing is visibly cut, and 1280 is clean (the margin is wider).
   Repro: `scripts/web-render.sh --out DIR --state set --path /connect/chatgpt:c --width 390` then
   `uv run scripts/design-review.py --mode web DIR/*.png`.
   Expected: design-review green. Fix options for design-lead: a header-only cap at scale ≤ 1.62 (the Blossom ink would
   be about 52 px instead of 53), or clip the transparent box inside `.mark` (`overflow: clip`) and confirm that
   web-render then reports the clipped rect. Re-run the two commands above.

Fixed in eb68d76 (kept for the record):
1. (fixed) **Logos are not evenly sized** (`web-connect-home-1280-light-set.png`, `web-connect-home-390-dark-set.png`).
   Ink boxes measured from the 2x renders at 1280 (tile mark slot 56 px), in CSS px:
   - Claude spark 49×49, VS Code 49×49, Cursor 44×49, OpenCode 40×49, Mistral 49×35, Pi 41×41, **OpenAI Blossom 39×39**.
   - The Blossom (ChatGPT, Codex) is about 20% smaller than its neighbours even at `scale(1.4)`, because the file has
     more built-in clear space than the design note assumed. Pi at `scale(1.25)` is about 16% small.
   - The OpenCode mark is a solid block (ink area about 1770 px² against the Blossom's about 640 px²), so it reads as
     the heaviest tile.

   Expected (design note: "transform: scale() evens out the owners' built-in clear space"): marks of about the same
   optical size. Fix suggestion, for design-lead to set: Blossom about `scale(1.75)`, Pi about `scale(1.5)`, and
   consider OpenCode about `scale(0.8)`. Re-render the home and check again.
2. (fixed) **(minor) At 320, a row's logos sit at different heights.** "Claude Code" wraps to two lines, so its tile grows
   and, with the content centred, its spark sits about 10 px higher than the Codex and OpenCode marks in the same row
   (`web-connect-home-320-light-set.png`). Top-aligning the tile content (or a fixed mark offset) would keep the marks
   on one line.

## Left for the user
Spec checklist 1–6 (Claude's prefilled dialog, clipboard survives copy-then-open in real Safari/Chrome with the Vibe
app, the iPhone touch variants, the ChatGPT button names, the OpenCode sign-in, T3 Code), and the glance in 7. The
editor and Vibe touch variants can only be judged on the iPhone.

## Tests added
`web/e2e/connect-site.spec.ts`:
- Chromium clipboard: ChatGPT copy-and-open, Vibe app link, the 5 CLI "Copy command" buttons, the token Copy button.
- Both browsers: tile and back navigation, the T3 Code pointer, the Claude prefilled add link (query parsed), the
  VS Code redirect link, and labels with JS off.
- Off-site pages are stubbed with `context.route`. The clipboard is read from a stub origin, because `/connect`'s
  Permissions-Policy blocks `clipboard-read`.

Tooling request: `web-render.sh` touch emulation (the spec's request) would turn AC 11's touch half and user check 3
into renders. A `screen-sample.py` mode that measures the ink box of each `<img>` from `boxes.json` would make "logos
evenly sized" a number rather than a hand-cut crop.
