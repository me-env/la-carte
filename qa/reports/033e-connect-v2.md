# QA: 033e /connect v2 (app grid, one page per app)

Verdict: **FAIL** (one visual bug: the logos aren't evenly sized; every functional criterion passes)
Date: 2026-11-30 · Branch `connect-v2` @ 801e456 (spec as amended in 4d072c1: logos on except T3 Code, plus the trademark line).
The first pass ran on 6472c0e. All 114 `set` renders are byte-identical between 6472c0e and 801e456.
Runs: `qa/screenshots/033e-connect-v2/web/` (set: `LA_CARTE_PUBLIC_URL=https://la-carte.example`,
`LA_CARTE_SOURCE_URL=https://example.com/src`, throwaway `LA_CARTE_DB_KEY`), `qa/screenshots/033e-connect-v2/web-unset/`,
`qa/screenshots/033e-web/` (Playwright, new spec), `qa/screenshots/033e-web-full/` (full web suite)
Commands:
- `scripts/api-test.sh` ✅ (816 passed, ruff clean)
- `scripts/web-render.sh` ✅ (home at 320/390/1280 and all 11 app pages at 320/390/1280, light + dark, `--details-open`,
  plus unset renders of home, claude and codex at 390/1280: 126 PNGs, 0 overflow, broken image, CSP or console errors)
- `design-review.py --mode web` ✅ (126/126 PASS)
- `scripts/web-e2e.sh 033e-web e2e/connect-site.spec.ts` ✅ (18 passed; the 8 skips are the clipboard tests, which run
  in Chromium only)
- `scripts/web-e2e.sh 033e-web-full` ✅ (187 passed, 25 skipped, no regressions)
- iOS: no change in this phase (AC 17 is phase 3), so no iOS UI run.

Black-box curl check (my own script, written from the spec tables, not from the code), against two live APIs started
from the worktree: one with the placeholder settings and one without. In the `set` state it reported **0 failures**
across all 12 pages. In the `unset` state the only differences are the expected ones: the connector URL falls back to
`http://127.0.0.1:8000/mcp`, so the URL-bearing strings differ from the test URL, and there is no source sentence.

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
| 18 | PASS, except the logo sizing (bug 1) | All the listed renders and more, light + dark, `-open` variants; design-review 126/126. Clipboard after the ChatGPT tab opens and the "Copied" → "Copy command" cycle: verified in Chromium (Playwright). Real Safari and Chrome on the Mac with the Vibe app: user check 2 |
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
- [x] Background edge to edge, light + dark, every width. No overflow at 320.
- [x] Logos are crisp at 2x: the SVGs are vector, with no blur or jaggies (`web-connect-home-1280-dark-set.png`).
- [ ] **Logos evenly sized: no** (bug 1).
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
- [ ] At 320, the logos in a coding row don't line up (bug 2, minor).
- Accessibility (VoiceOver, text size): deferred.

## Bugs
1. **Logos are not evenly sized** (`web-connect-home-1280-light-set.png`, `web-connect-home-390-dark-set.png`).
   Ink boxes measured from the 2x renders at 1280 (tile mark slot 56 px), in CSS px:
   - Claude spark 49×49, VS Code 49×49, Cursor 44×49, OpenCode 40×49, Mistral 49×35, Pi 41×41, **OpenAI Blossom 39×39**.
   - The Blossom (ChatGPT, Codex) is about 20% smaller than its neighbours even at `scale(1.4)`, because the file has
     more built-in clear space than the design note assumed. Pi at `scale(1.25)` is about 16% small.
   - The OpenCode mark is a solid block (ink area about 1770 px² against the Blossom's about 640 px²), so it reads as
     the heaviest tile.

   Expected (design note: "transform: scale() evens out the owners' built-in clear space"): marks of about the same
   optical size. Fix suggestion, for design-lead to set: Blossom about `scale(1.75)`, Pi about `scale(1.5)`, and
   consider OpenCode about `scale(0.8)`. Re-render the home and check again.
2. **(minor) At 320, a row's logos sit at different heights.** "Claude Code" wraps to two lines, so its tile grows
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
