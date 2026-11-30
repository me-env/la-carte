# QA: 033c + 033d (web part) Connect page `/connect`

Verdict: PASS (re-check of the 3b7608b FAIL)
Date: 2026-11-30 · Branch `connect-web` @ 195e52d (first run @ baaa119: FAIL, bugs 1–2 below, now fixed) · no simulator (web only; iOS ACs are not part of this run)
Runs: `qa/screenshots/033cd-web/` (web-render `unset` + `set`, closed and `-open`), `qa/screenshots/033cd-web/placeholders/`
(server with `LA_CARTE_PUBLIC_URL=https://la-carte.example`, `LA_CARTE_SOURCE_URL=https://example.com/src`, via `--url`),
`qa/screenshots/033cd-web/footer/` (landing + support, 390)
Commands @ 195e52d: `scripts/api-test.sh` (✅ 587 passed), `scripts/web-render.sh --root <worktree> --only connect --details-open`
(✅ 24 renders, 0 overflow), placeholder server render `--url … --state set --only connect --width 320,390,1280 --details-open`
(✅ 12 renders, 0 overflow), `design-review.py --mode web` (✅ 36 of 36 PASS). First run @ baaa119: 556 passed, 44 of 44 PASS.
`scripts/ios-ui-test.sh` / `scripts/e2e.sh`: not run (web-only validation; simulators wedged on this Mac).

Method: the API was run from the worktree twice on loopback ports with an in-memory database: once with the placeholder
settings above, once with no `LA_CARTE_*` page settings. Every page check below is curl + an independent HTML parser
whose expected values were typed from 033d's "Source of truth" table (not from the implementation), applied to both
servers (URL `https://la-carte.example/mcp` and `http://127.0.0.1:<port>/mcp`). Both servers were stopped afterwards.

## Acceptance criteria (033d, web side)
| # | Result | Evidence |
|---|---|---|
| 3 | PASS | Text of all 16 copy targets, 10 diffs and 10 diff notes equals the table exactly (both servers); `vscode-link` = the expected VS Code web link, `cursor-link` = the expected Cursor link (also recomputed from the rules: pct + base64) |
| 5 | PASS | `claude-code-command` and `pi-command` exactly as the table (`;`, `--description "La Carte flashcard deck"`) |
| 6 | PASS | No copy target contains `cat >>`, `<<`, `curl`, `\| sh` or a newline; Vibe CLI token command is the table's exactly |
| 7 | PASS | No `-config-path`, `-config`, `-token-config` id on the page |
| 10 | PASS | Editors section: "Add to VS Code"/"Add to Cursor" then command (Copy), "What it changes", diff, note. Claude/Vibe: app link `rel="noreferrer"`, no target; browser link `target="_blank" rel="noopener noreferrer"`; `open` command. `placeholders/connect-1280-light-set-open.png` |
| 11 | PASS | Headers on `/connect` (both servers): CSP `default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`, `nosniff`, `Referrer-Policy: no-referrer`, `Permissions-Policy: camera=(), microphone=(), geolocation=(), clipboard-read=()`, `Cache-Control: public, max-age=300`; no `Set-Cookie` on `/`, `/privacy`, `/support`, `/connect`, `/site/copy.js` |
| 12 | PASS | No form/input/textarea/select/iframe/object/embed/contenteditable/ping/preload links; exactly `<script src="/site/copy.js" defer></script>`; no `on*=`; every `src` relative; every off-site `href` on the allow-list |
| 13 | PASS | Every copy target's only children are `<span class="tok">` (no other attribute); `.tok` rule = `display: inline-block; max-width: 100%`; nothing ends with a newline |
| 14 | PASS | `copy.js` 680 B; none of the 27 deny-list strings (grep) |
| 15 | PASS | All `href="/connect…"` on the four pages have no `?` |
| 16 | PASS | `privacy-note` text exact. Unset: no source sentence, no `{{`. Set: ends "This page is connect.html in the La Carte source code." linking `https://example.com/src` with `target="_blank" rel="noopener noreferrer"` |
| 20 (web) | PASS | `web-connect` at 320/390/1280, light + dark, unset + set + placeholders, closed + open; design-review PASS on all 36 @ 195e52d. Bugs 1–2 of the first run fixed (see Re-check) |
| 21 | PARTIAL | Claude Code: **matched** (both modes). Codex, Pi, Vibe CLI, VS Code (`code`), Cursor: **not installed** on this Mac, left for the user. Details below |
| 22 | PASS | Non-GET methods on `/connect` (POST/PUT/PATCH/DELETE/OPTIONS) → 404, no handler; `/connect/<anything>` → 404; no new route besides `/connect` and `/site/copy.js` |

## Acceptance criteria (033c, still standing)
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `GET /connect` 200 HTML, no token; `GET /site/copy.js` 200 `text/javascript; charset=utf-8`; `/mcp` and `/cards` without token → 401 as before |
| 2 | PASS | `connect-url`, `claude-url`, `chatgpt-url`, `vibe-url` = `https://la-carte.example/mcp` = `resource` of `/.well-known/oauth-protected-resource/mcp`; unset = `http://127.0.0.1:18732/mcp` = its `resource`; no `{{` / `<!-- if` |
| 4 | PASS | No `lc_pat_`; every `Bearer` is followed by `${LA_CARTE_TOKEN}`; every `-token-command` names `LA_CARTE_TOKEN` |
| 5 | PASS | 16 buttons, all `type="button"`, `hidden`, "Copy", one per copy target, `data-copy` names an existing id; diffs have none |
| 8 | PASS | Footers of all four pages: Connect · Privacy · Support, `aria-current="page"` on the current one; landing "How to connect" and `/support` sentence exact |
| 9 | PASS (render) / left for the user (clipboard) | Copy buttons visible in every WebKit render (script ran) |
| 10 | see 033d #20 | |
| 13 | left for the user | |
| 11–12 | n/a | iOS, not in this run |

## AC 21 diff fidelity
Isolated dirs only (`HOME` and `CLAUDE_CONFIG_DIR` in the scratchpad, `LA_CARTE_TOKEN` unset); the real `~/.claude.json`
mtime was checked unchanged. `claude mcp login` was not run (no browser sign-in); `claude mcp login --help` confirms
the subcommand exists in Claude Code 2.1.332.
- **Claude Code OAuth** (`claude mcp add --transport http --scope user la-carte https://la-carte.example/mcp`):
  writes under `"mcpServers"` exactly `"la-carte": { "type": "http", "url": "https://la-carte.example/mcp" }`, same
  keys, order and nesting as the diff. **Matched.**
- **Claude Code token** (`claude mcp add-json … '{"type":"http",…"Bearer ${LA_CARTE_TOKEN}"}}'`): writes type, url,
  headers.Authorization `Bearer ${LA_CARTE_TOKEN}` literally (not expanded). **Matched.**
- A re-run prints "MCP server la-carte already exists in user config", confirming why the command chains with `;`.
- Note for the architect (not a diff mismatch): Claude Code also writes a backup copy of the file to
  `<config dir>/backups/.claude.json.backup.<ms>` on each add. The diff note's "adds only this entry to ~/.claude.json"
  stays true for that file.
- **Not installed, left for the user**: `codex`, `pi`, `vibe` (CLI; Vibe.app is installed but its CLI is not on
  PATH), `code` (VS Code), `cursor`.

## Visual review (design-system web checklist; full-page renders)
- [x] 030h text-page look: brand bar, 640 px column, footer; light and dark both correct
- [x] no pink, no system blue; diffs monochrome; links underlined ink; "Add to VS Code"/"Add to Cursor" bordered ink
  buttons; "Open in the … app · Open in the browser" on one line
- [x] Copy buttons visible, right-aligned, clear; no horizontal overflow at any width (render tool: 0 overflow)
- [x] contrast (design-review PASS on all renders)
- [x] wrapping of diffs and long tokens (bugs 1–2 fixed @ 195e52d, see Re-check)

## Re-check @ 195e52d
Same placeholder server (worktree API, temp SQLite, `LA_CARTE_PUBLIC_URL=https://la-carte.example`,
`LA_CARTE_SOURCE_URL=https://example.com/src`, plus a throwaway `LA_CARTE_DB_KEY`, now required in production mode) and the
normal matrix, both re-rendered over the old PNGs. Server stopped afterwards.
- **Bug 1 fixed.** Every diff line is a block with a 2ch hanging indent: a wrapped line continues indented past the `+`
  gutter and reads as one added line. Checked in Claude Code (OAuth + token), Pi (OAuth + token: `"description": "La
  Carte flashcard` / `deck"`, `"Authorization": "Bearer` / `${LA_CARTE_TOKEN}"`), VS Code (header
  `~/Library/Application` / `Support/Code/User/mcp.json` now hangs, so the path reads as one line), Cursor, Vibe CLI
  (lines fit, no wrap), at 390 (`placeholders/connect-390-light-set-open.png`) and 320
  (`placeholders/connect-320-dark-set-open.png`); unset loopback URL fits on one line (`connect-390-dark-unset-open.png`).
  At 1280 no diff line wraps (`placeholders/connect-1280-light-set-open.png`).
- **Bug 2 fixed.** Overlong tokens break at the block edge: 1280 `claude-code-token-command` `…,"heade` / `rs":…`,
  `vscode-command` `…%22typ` / `e%22…`, `cursor-command` `…name=la-car` / `te&config=…`; 320 URL blocks
  `https://la-carte.example/m` / `cp`. Both lines fill the block, so the break reads as an edge break, not hyphenation.
- Text unchanged: copy targets and diffs (`textContent`, curl + HTML parser) still equal 033d's table; the newline of each
  diff line stays inside its line.
- `public_url` validation: `https://la-carte.example`, `https://la-carte.example/`, `https://carte.example.com`,
  `https://la-carte.example:8443`, `http://127.0.0.1:8000` accepted (also from the env var: `is_production` True);
  `…;rm`, `…?a=1`, no scheme, `$(id)` path rejected. So the production shape `https://<host>` (no path) passes.

Observations (not blocking):
- At 390 `claude-code-token-command` happens to reach the block edge right after `la-` (`…"url":"https://la-` /
  `carte.example/mcp",…`, `placeholders/connect-390-light-set-open.png`): an edge break that coincides with the hyphen,
  depends on the host length; both lines are full width.
- At 320, inline `code` in prose wraps at its hyphen: "Remove it first: `claude mcp remove la-` / `carte`."
  (`placeholders/connect-320-dark-set-open.png`, Claude Code token steps). Not a copy target; normal prose wrapping.
  Design-lead may want `white-space: nowrap` on short inline commands.

## Bugs (first run @ baaa119, fixed @ 195e52d)
1. **Wrapped diff lines lose the diff gutter (320 and 390).** Open `qa/screenshots/033cd-web/placeholders/connect-390-light-set-open.png`
   (or `connect-390-light-set-open.png`), Claude Code section: the line `+    "url": "https://la-carte.example/mcp"`
   renders as `+    "url": "https://la-` and a second line `carte.example/mcp"` starting at column 0 with no `+`.
   A reader sees an added line followed by an unchanged context line, and a URL split after `la-`. The same happens in
   every diff with a line wider than the block: claude-code, claude-code-token, pi (`"description": "La Carte flashcard`
   / `deck"`), pi-token (`"Authorization": "Bearer` / `${LA_CARTE_TOKEN}"`), vscode, cursor, vibe-cli at 390; at 320
   also the VS Code header, which breaks at the space in `~/Library/Application Support/…` so the path looks like two
   lines (`connect-320-dark-set-open.png`, Editors). Expected (033d decision 2 "a git-like unified diff"; brief: "the
   diffs are readable"): a wrapped diff line stays visibly one line, e.g. continuation lines indented past the `+`
   gutter (hanging indent), and no break inside `la-carte` or the URL. The diff is not a copy target, so a per-line
   wrapper is not limited by the copy-target rule; if the fix needs anything else (e.g. horizontal scroll for diffs
   only, which 033c's "never scroll sideways" forbids), that's an architect/design-lead decision.
2. **Overlong tokens break right after the hyphen of `la-carte`, which reads as typographic hyphenation.** At 1280 (the
   Mac width this page is for), `placeholders/connect-1280-light-set-open.png`: `claude-code-token-command` shows
   `'{"type":"http","url":"https://la-` / `carte.example/mcp","headers":…`; `vscode-command` shows `…%22la-` /
   `carte%22…`; `cursor-command` shows `…?name=la-` / `carte&config=…`. At 320 every URL block (`connect-url`,
   `claude-url`, …) shows `https://la-` / `carte.example/mcp` (`placeholders/connect-320-dark-set-open.png`, top).
   The copied text is exact (verified), but someone reading or retyping the command sees a hyphenated word.
   Expected (brief: "no mid-token wraps"): these tokens are wider than the block, so a break inside them is
   unavoidable; it should not land on the hyphen of `la-carte` (e.g. let overlong tokens break at the block edge, or
   prefer breaks after `,` `/` `&` `?`). Design-lead's call on the exact rule; a pytest or render check should cover it.

## Observations (not bugs)
- Non-GET methods on all pages (not only `/connect`) return 404, including `HEAD`; pre-existing behaviour, nothing is
  read from a request body. `GET /connect?x=1` returns the page (query ignored).
- `web-render.sh`'s `set` state doesn't set `LA_CARTE_PUBLIC_URL` or `LA_CARTE_SOURCE_URL`, so the privacy-note link
  and the production URL length are only rendered via a separately started server and `--url` (one state).

## Left for the user
- 033c AC 9 clipboard click in Safari (button text and "Copied" for 2 s), 033c AC 13, 033d AC 23 checklist.
- AC 21 for Codex, Pi, Vibe CLI, VS Code, Cursor (not installed here): run each command, compare the file with the diff.

Tooling request: `web-render.sh` could take extra env for the `set` state (or a `--env KEY=VAL`), so the
`LA_CARTE_PUBLIC_URL` / `LA_CARTE_SOURCE_URL` variant renders in the normal matrix instead of a hand-started server.
A `design-review.py --mode web` check for "line break right after `-` inside a `pre`/`code` token" and "diff
continuation line without gutter" would have caught bugs 1–2 without eyeballing.
