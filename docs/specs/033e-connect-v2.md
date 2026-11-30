# 033e — /connect v2: pick your app, one button, one line

Status: ready
Owners: design-lead (logo files, last-row check) → api-engineer (web) → code-reviewer → qa-validator; ios-engineer
(OpenCode row in the app, phase 3).
Amends: [033d](033d-connect-on-mac.md) (and through it 033, 033b, 033c). Where they disagree, 033e wins. 033d's
"Source of truth" table stays the source of truth for every command, link, diff and note. This spec **extends** it
(OpenCode, Claude's install link, the new per-page texts) and changes only the web page's structure. Backlog #83.
Amended by: [033f](033f-connect-phone-computer.md) (phone and computer setups, T3 Code mark, "Using another tool?"):
where they disagree, 033f wins.
Design: [`docs/design/connect.md`](../design/connect.md) (design-lead, feadc0e + b39bcb0; blind A/B 8/10 vs 4/10).
Design reference: the current `/connect` render (033c/033d), `docs/design/reference/04-list-dark.jpg` (grouped tiles
on a surface), 030h's text pages.
Research (2026-11-30, scratchpad, not in the repo): `connect-research/{direct-add,pi-others}.md`, plus two read-only
checks for this spec: OpenCode (source of v2.4.3 and v1.19.6, both CLIs run in a throwaway HOME) and T3 Code (source
of pingdotgg/t3code at 7380d2a, not run). Findings are summarised in "OpenCode" and "T3 Code" below.

## Goal
The user, after testing the live page: "It should show the logo and their associated product, and clicking on one
should be a new page, not a scroll. And then it puts the thing in your clipboard. No one wants to read steps. Just
say what to do."

`/connect` becomes a grid of app tiles. Each tile opens `/connect/<app>`: one button that does the work (copies, or
opens the app's own add dialog), one line saying what to do next, and the 033d details (what the button copied,
"What it changes", the token fallback) underneath. Every 033d privacy rule stays.

## User stories
- On my Mac I open `/connect`, click the Claude tile, click "Add to Claude". Claude opens its Add custom connector
  dialog with La Carte and the URL filled in. I press Add, then Connect, and sign in.
- I click the ChatGPT tile, click "Copy URL and open ChatGPT". ChatGPT's plugins page opens and the URL is on my
  clipboard. I do what the one line says.
- I click the OpenCode tile, click "Copy command", paste it in Terminal and press Return. My browser opens to sign
  in to La Carte.
- I use T3 Code. Its page tells me T3 Code uses my agents' own setup and sends me to the Claude Code page.

## Decisions
1. **Routes.** `/connect` = the home grid. `/connect/<slug>` = one page per app, eleven slugs: `claude`, `chatgpt`,
   `vibe`, `claude-code`, `codex`, `opencode`, `pi`, `vibe-cli`, `t3-code`, `vscode`, `cursor`. Unknown slug: the
   normal 404. No redirect script; old anchors (`/connect#codex`) land on the grid. The app's "Open on Your Mac" and
   Handoff URL stays exactly `<base>/connect` (033d AC 15). No query on any `/connect` URL, ever.
2. **One template.** Every app page is `site/connect-app.html` filled from one data row. The rows live in a new
   module `api/src/la_carte_api/connect_pages.py` (a frozen dataclass per app, one tuple `CONNECT_PAGES`, texts as
   string literals copied from the table below with `<url>` → `{{mcp_url}}`-style substitution done once). `site.py`
   renders the home and the eleven pages at startup into `render_pages()`'s dict, so `PAGES`-driven routing,
   `PUBLIC_PATHS` and the per-path headers cover them with no new mechanism. `PAGE_HEADERS` applies to every path
   equal to `/connect` or starting with `/connect/`.
   - Template mechanics: `fill()`'s `<!-- if name -->` blocks do not nest (the regex is non-greedy), so every
     optional part of the page (each kind's primary action, the URL block, the command block, the diff, the token
     disclosure, the note, the Mac-only browser line, the phone next line) is **one top-level block**. No nesting.
   - `fill()` gains triple-brace raw placeholders `{{{name}}}`. The allowed list is **exactly five**:
     `tiles_chat`, `tiles_coding` (`connect.html`) and `mark` (`connect-app.html`), HTML that `site.py` builds with
     every value `html.escape`d; `note` and `token_steps` (`connect-app.html`), committed string constants from
     `connect_pages.py` only, never a deployment value (no URL, env var or setting reaches them unescaped). A pytest
     enforces the list: any other `{{{…}}}` in a committed template fails.
3. **Kinds** (the primary action; design note table, extended):

   | Kind | Apps | Primary element | Label | Click |
   |---|---|---|---|---|
   | direct | Claude | `<a class="primary" id="claude-add-link" href="<Claude add link>" target="_blank" rel="noopener noreferrer">` | "Add to Claude" | opens Claude's prefilled dialog; copies nothing |
   | paste | ChatGPT, Vibe | `<a class="primary" data-copy="<slug>-url" href="…">` | `<span class="if-copy">Copy URL and open</span><span class="no-copy">Open</span> <App>` | copies the URL, then the link opens the app (no `preventDefault`) |
   | cli | Claude Code, Codex, OpenCode, Pi, Vibe CLI | `<button type="button" class="primary" id="<slug>-copy" data-copy="<slug>-command" hidden>` | "Copy command" → "Copied" 2 s | copies the command |
   | editor | VS Code, Cursor | `<a class="primary" id="<slug>-link" href="…">` (033d links and attributes) | "Add to VS Code" / "Add to Cursor" | opens the editor's install dialog |
   | pointer | T3 Code | `<a class="primary" id="t3-code-link" href="/connect/claude-code">` | "Set up Claude Code" | opens our Claude Code page |

   - Vibe has **two** primary anchors, one shown per media query: `vibe-app-link` (`lechat://app/connections`,
     `rel="noreferrer"`, class `on-pointer`, shown under `(hover: hover)`) and `vibe-web-link`
     (`https://chat.mistral.ai/chat/`, `target="_blank" rel="noopener noreferrer"`, class `on-touch`, shown under
     `(hover: none) and (pointer: coarse)`). Both copy `vibe-url`. Pure CSS, no script decides.
   - ChatGPT's anchor: `https://chatgpt.com/plugins`, `target="_blank" rel="noopener noreferrer"`, `id="chatgpt-link"`.
   - Editors on a phone: the primary is hidden under the touch query and one `.meta` line shows instead: "Open this
     page on your Mac." (`<slug>-mac-only`, `on-touch`).
   - Without `copy.js` (or without `navigator.clipboard`): CLI buttons stay `hidden`, the command block (select-all)
     is the fallback; paste anchors read "Open ChatGPT" / "Open Vibe" (`.if-copy` is shown only under
     `html.can-copy`, `.no-copy` only without it), so the label never lies.
4. **`copy.js`** (still ≤ 1.5 KB, 033d deny-list unchanged): if `navigator.clipboard` exists, add class `can-copy`
   to `<html>`; for every `[data-copy]`, unhide it (buttons) and on click call
   `navigator.clipboard.writeText(target.textContent)` **synchronously inside the handler** (user activation, before
   the browser leaves). A `<button>` reads "Copied" for 2 s (the per-block "Copy" buttons read "Copy" again, the
   primary reads "Copy command" again: the script restores the button's original text). An `<a>`: the default
   action is not prevented and its text is not changed. The script never reads `href`, never navigates. Fallback if
   a browser drops the clipboard on navigation (user check 2): `preventDefault`, `await writeText`, then `el.click()`
   once more behind a guard flag. Still no `location`, `open(` or `href`.
5. **The table, extended** (below): every 033d command, diff, diff note and note is kept word for word, except the
   two in-page links noted. New: Claude's install link, OpenCode's row, T3 Code's page, and per-page texts (subtitle,
   next line, caption, privacy note). Dropped from the page (the app keeps them): the steps (`ol`), the `open`
   commands for Claude and Vibe (`claude-open`, `vibe-open`; the primary does it), the Claude/Vibe "Open in the
   browser" links (Vibe keeps a Mac-only one), the in-page index, the top "Connector URL" section.
6. **Logos on, with a trademark line** (the user's decision, 2026-11-30, answering "Logos on /connect: Anthropic,
   OpenAI and Microsoft restrict using their logos. How to ship?": "Ship logos now with a trademark line"; design
   note open question 1, option b).
   - `Logo(light: str, dark: str | None, scale: float)` (file names under `site/media/logos/`) or `None`. `None` =
     the tile and the page header show the name only: the mark slot collapses, the tile keeps its size.
   - **Logos** for Claude, Claude Code, ChatGPT, Codex, Vibe, Vibe CLI, Pi, VS Code, Cursor and OpenCode (files in
     the table under "Logo files"). T3 Code: the mark cut out of its app icon (the user's decision, 2026-11-30;
     033f decision 10). Was: name only.
   - **Trademark line** (`p#trademarks` in the footer of every `/connect*` page, a secondary line): the exact text
     is the `TRADEMARKS` constant in `site.py` (`test_site.py` pins the same literal):
     "Claude, Claude Code, ChatGPT, Codex, Mistral, Vibe, Cursor, Pi, OpenCode and T3 Code are trademarks of their
     respective owners. Visual Studio Code, VS Code, and the Visual Studio Code icon are trademarks of Microsoft
     Corporation. La Carte isn’t affiliated with or endorsed by them." The second sentence is Microsoft's attribution
     wording from its VS Code brand guidelines, word for word. A new app or mark on `/connect` adds its name here
     in the same change.
   - Only files in use are committed. Each is the owner's file, byte for byte, its SHA-256 pinned in `test_site.py`
     (the `test_apple_web.py` pattern); never redrawn, recoloured or re-exported; CSS scales only (aspect kept),
     per-file `transform: scale()` from the design note. `<picture><source media="(prefers-color-scheme: dark)">`
     only where the owner ships a dark file. `alt=""` (the name is the link text). Served from `/site/media/logos/`
     (`img-src 'self'`, the existing media mount, one-day cache).
   - The committed-text scan (`test_committed_site_text_has_no_urls_or_emails`) skips files whose hash is pinned
     (their bytes are the owner's, not ours, and may hold XML namespace or metadata URLs).
7. **T3 Code is a pointer, not a setup.** T3 Code drives the agents the user already has (Claude Code, Codex,
   OpenCode, Cursor, Pi, ACP agents) and, per its own docs, loads the MCP servers each agent loads from its own
   config. It also has its own `~/.t3/userdata/settings.json` (`mcpServers`), but no CLI and no install link to write
   it, so using it means a hand edit, which 033d decision 1 rules out. Its page sends the user to Claude Code (primary)
   or Codex / OpenCode (secondary line). Whether a T3 Code thread really picks up a `claude mcp add --scope user`
   server and its sign-in is **unverified** (user check 6); if it doesn't, the architect revises this page.
8. **OpenCode targets v2** (the current line, "The current version is OpenCode v2" on opencode.ai). v1.x rejects
   `--global` and writes another shape; the page's note says what to do on v1.
9. **No REST, MCP or OAuth change.** OpenCode registers `http://127.0.0.1:<port>/callback` and
   `http://localhost:<port>/callback` (v2) or `http://127.0.0.1:19876/mcp/oauth/callback` (v1); our DCR accepts
   loopback http on any port for both hosts (`oauth.py` `_loopback`, RFC 8252 §7.3). api-engineer adds one DCR
   regression test registering exactly v2's two URIs.

## Source of truth (033d's, extended)
`<url>` = the connector URL (tests: `https://la-carte.example/mcp`). 033d's "Links", "Apps", "Coding agents" and
"Editors" sections stand; below are the additions and the web page's per-page texts. pct = 033d's pct.

### Links (new)
- **Claude add link** = `https://claude.ai/customize/connectors?modal=add-custom-connector&connectorName=La%20Carte&connectorUrl=`
  + pct(`<url>`). Documented (claude.com/docs/connectors/building/directory-vs-custom, "Custom connector install
  link"). https on every device (`claude://` drops these parameters). Test URL:
  `https://claude.ai/customize/connectors?modal=add-custom-connector&connectorName=La%20Carte&connectorUrl=https%3A%2F%2Fla-carte.example%2Fmcp`.
- Off-site link allow-list, **per page** (each page links only to its own app, plus `{{source_url}}`): `claude` →
  the Claude add link; `chatgpt` → `https://chatgpt.com/plugins`; `vibe` → `lechat://app/connections`,
  `https://chat.mistral.ai/chat/`; `vscode` → the VS Code web link; `cursor` → the Cursor link. Every other page,
  and the home: none. Https links carry `target="_blank" rel="noopener noreferrer"`, custom-scheme links
  `rel="noreferrer"` and no target (033d decision 8).

### OpenCode (new coding agent)
| id / slug | Maker | OAuth command (`opencode-command`) | Token command (`opencode-token-command`) | Note (`opencode` note) |
|---|---|---|---|---|
| `opencode` / `opencode` | Anomaly | `opencode mcp add la-carte --global --url <url> && opencode mcp auth la-carte` | `opencode mcp add la-carte --global --url <url> --header 'Authorization=Bearer {env:LA_CARTE_TOKEN}'` | "For OpenCode 2. On OpenCode 1, leave out --global." |

- `&&`, not `;`: `opencode mcp add` overwrites an existing entry and exits 0 (tested on both versions), so a re-run
  still signs in; if `add` fails (e.g. v1 rejecting `--global`), `auth` would only fail too.
- `{env:LA_CARTE_TOKEN}` is OpenCode's own substitution, read when OpenCode starts; the single quotes keep the shell
  from touching it. An unset variable gives `Bearer ` and a 401, never a leak. The docs also suggest `"oauth": false`
  for header-only servers; there is no flag for it and it isn't needed with a valid token, so we don't ask for a
  hand edit.
- Token steps (app; the page shows them in the disclosure, 033d style): 1. "On your computer, add
  `export LA_CARTE_TOKEN=` to `~/.zshrc` and paste the token after the =." 2. "Open a new terminal and run the
  command." (No "remove first": `add` replaces the entry.)

**OpenCode**, OAuth. Note (`opencode-diff-note`): "OpenCode adds only this entry to
~/.config/opencode/opencode.json (opencode.jsonc if that is the file you have) and replaces an older la-carte entry.
It keeps your comments, and keeps your sign-in itself, not in this file."
```diff
--- ~/.config/opencode/opencode.json
+++ ~/.config/opencode/opencode.json
@@ "mcp" › "servers" @@
+  "la-carte": {
+    "type": "remote",
+    "url": "<url>"
+  }
```
Token. Note (`opencode-token-diff-note`): "OpenCode adds only this entry to ~/.config/opencode/opencode.json. It names
LA_CARTE_TOKEN, never the token."
```diff
--- ~/.config/opencode/opencode.json
+++ ~/.config/opencode/opencode.json
@@ "mcp" › "servers" @@
+  "la-carte": {
+    "type": "remote",
+    "url": "<url>",
+    "headers": {
+      "Authorization": "Bearer {env:LA_CARTE_TOKEN}"
+    }
+  }
```
(Source: v2.4.3 `packages/cli/src/handlers/mcp/add.ts`, jsonc-parser `modify`, tested in a throwaway HOME; v2 writes
under `mcp.servers`, writes no `enabled`/`oauth`/`$schema`.)

### Per-page texts (web only)
Subtitle = the one secondary line under the `h1`. Caption = the tile's second line (coding group only). Next line =
`<slug>-next` (≤ 60 characters, imperative, says "the URL").

| slug | Name (`h1`, tile) | Caption | Subtitle | Next line |
|---|---|---|---|---|
| `claude` | Claude | — | Web, desktop and iPhone | "Press Add in Claude, then Connect and sign in." |
| `chatgpt` | ChatGPT | — | Web | "Click Add custom MCP server, paste the URL and press Create." |
| `vibe` | Vibe | — | Mistral · web, Mac and phone | pointer: "Paste the URL in New connector › Add custom connector." · touch (`vibe-next-touch`): "In Connectors, add a custom connector and paste the URL." |
| `claude-code` | Claude Code | Terminal | Anthropic · terminal | "Paste in Terminal and press Return." |
| `codex` | Codex | Terminal | OpenAI · terminal and IDE | same |
| `opencode` | OpenCode | Terminal | Anomaly · terminal | same |
| `pi` | Pi | Terminal | pi.dev · terminal | same |
| `vibe-cli` | Vibe CLI | Terminal | Mistral · terminal | same |
| `t3-code` | T3 Code | App | Runs your coding agents | "Then restart the agent's session in T3 Code." |
| `vscode` | VS Code | Editor | Microsoft · with GitHub Copilot | "Click Install in VS Code, then sign in." |
| `cursor` | Cursor | Editor | Anysphere | "Click Install in Cursor, then sign in." |

Below the primary and next line, per kind:
- **direct (Claude)**: label "Or paste the connector URL yourself", `claude-url` block with its Copy button. Note:
  033d's Claude note.
- **paste (ChatGPT, Vibe)**: label "Connector URL", `<slug>-url` block with its Copy button. Vibe, pointer only: one
  `.meta` line `vibe-browser-line` "No Vibe app? <a id="vibe-browser-link">Open it in the browser</a>"
  (`https://chat.mistral.ai/chat/`). Notes: 033d's, except ChatGPT's ends "…can't add cards: use
  <a href="/connect/codex">Codex</a>." (no "below").
- **cli**: the `<slug>-command` block (no Copy inside: the primary copies it), "What it changes" (`<details>`
  `<slug>-changes`) holding 033d's diff + diff note, then "No browser on that computer?" (`<details>`
  `<slug>-token`) holding 033d's token text, steps, token command (with Copy), token diff + note; then the note.
  Vibe CLI's note ends "…For Vibe chat, use <a href="/connect/vibe">Vibe</a>." (was "Vibe under Apps").
- **editor**: label "Or run this in Terminal", `<slug>-command` (033d's `open '<link>'`, with Copy: 033d
  requirement 2), "What it changes" with 033d's diff + note, then the note (VS Code's).
- **pointer (T3 Code)**: one `.meta` line `t3-code-other`: "Using Codex or OpenCode in T3 Code? Set up
  <a href="/connect/codex">Codex</a> or <a href="/connect/opencode">OpenCode</a>." Note (`t3-code-note`): "T3 Code
  runs the agents you already use and loads the MCP servers each one has. Add La Carte to that agent once." No code
  block, no diff, no token.

Privacy note (`privacy-note`, every page, one `.meta` line above the footer), then 033d's source-code sentence when
`LA_CARTE_SOURCE_URL` is set ("This page is part of the <a>La Carte source code</a>." — the file name no longer
fits one template):
- Home: "This page sends nothing back: no forms, no analytics, no cookies."
- paste: "This page sends nothing back: no forms, no analytics, no cookies. The button copies and opens <App>,
  nothing else."
- direct and editor: "… The button only opens <App>."
- cli: "… The button only copies: nothing runs until you paste."
- pointer: "… The button only opens another page of this site."

Home texts: `h1` "Connect an AI agent"; lead "Let your AI read and add cards in your deck. Pick your app."; group
`h2`s "Chat apps" (Claude, ChatGPT, Vibe) and "Coding agents and editors" (Claude Code, Codex, OpenCode / Pi,
Vibe CLI, T3 Code / VS Code, Cursor, in that order). Each tile: `<a class="tile" id="tile-<slug>"
href="/connect/<slug>">`, mark (if any), name, caption.

## Acceptance criteria
pytest: `LA_CARTE_PUBLIC_URL=https://la-carte.example`. "Text of `<id>`" = the element's `textContent`. 033d's ACs
for the **app** stand. 033d's web ACs 3, 10, 12, 13, 14, 16 are replaced by the ones below; 11, 15, 22 now apply to
every `/connect*` page.

| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | `GET /connect` returns the home: `h1`, lead, two group `h2`s and 11 tiles in the table's order and groups; each tile is `a#tile-<slug>[href="/connect/<slug>"]` holding the name and (coding group) the caption. No `pre`, `code`, `ol`, `nav.toc` or URL text on the home | pytest |
| 2 | `GET /connect/<slug>` returns 200 for the 11 slugs and 404 for any other (`/connect/foo`, `/connect/claude/x`). Every page has the brand bar, `a#back[href="/connect"]` "‹ All apps" (the `‹` in an `aria-hidden` span), the `h1` and subtitle of the table | pytest |
| 3 | Every `/connect*` page has exactly 033d AC 11's headers (CSP with `connect-src 'none'`, nosniff, `Referrer-Policy: no-referrer`, `Permissions-Policy`), no `Set-Cookie`, and only takes GET/HEAD (033c AC) | pytest |
| 4 | Every `/connect*` page: no input element of 033d decision 7's list, exactly one `<script>` (`/site/copy.js`, `defer`), no `on*=` attribute, every `src` relative; every `href` relative, `#…`, or on **that page's** allow-list (Links) | pytest |
| 5 | Each app page has exactly one `.primary` (Vibe: two, one `.on-pointer` and one `.on-touch`); its element, id, label, `href`, `target`/`rel` and `data-copy` are the Kinds table's. The Claude primary's `href` equals the Claude add link exactly | pytest |
| 6 | The text of `<slug>-next` (and `vibe-next-touch`) equals the per-page table; each is ≤ 60 characters | pytest |
| 7 | The text of every copy target and diff (`<slug>-url`, `<slug>-command`, `<slug>-token-command`, `<slug>-diff`, `<slug>-token-diff`, the diff notes, the notes) equals 033d's table, plus OpenCode's rows, with the test URL; the two notes with new links read as written here | pytest |
| 8 | Pastejacking (033d AC 13, every page): each copy target's only children are bare `<span class="tok">`; the copied text equals the table; no copied text holds a newline, `cat >>`, `<<`, `curl` or `\| sh`; no page holds a token (`lc_pat_`) | pytest |
| 9 | Every `data-copy` points at an existing copy target on the same page; CLI primaries and Copy buttons are `hidden` in the HTML; paste primaries hold `span.if-copy` "Copy URL and open" and `span.no-copy` "Open", and `site.css` shows `.if-copy` only under `html.can-copy` | pytest |
| 10 | `copy.js` ≤ 1.5 KB, free of 033d decision 8's deny-list, adds `can-copy` to `<html>` only when `navigator.clipboard` exists, and handles `a[data-copy]` without `preventDefault` | pytest (text) + QA (browser, AC 18) |
| 11 | Editors: under `(hover: none) and (pointer: coarse)` the primary is hidden and `<slug>-mac-only` "Open this page on your Mac." shows; under `(hover: hover)` the reverse. Vibe: `vibe-app-link` + `vibe-next` + `vibe-browser-line` on pointer, `vibe-web-link` + `vibe-next-touch` on touch. The rules are CSS media queries only | pytest (CSS rules present) + QA render (AC 18) |
| 12 | Logos: every tile and app-page header except T3 Code has `<img alt="">` (plus a dark `<source>` when the row has one) pointing at `/site/media/logos/<file>`, per the "Logo files" table; T3 Code's has no `<img>`/`<picture>`. Every file in `site/media/logos/` is referenced by a row and has a pinned SHA-256; every pinned hash matches. The footer of every `/connect*` page holds `#trademarks` whose text equals `TRADEMARKS` (decision 6) | pytest |
| 13 | The privacy note on each page equals its kind's text; with `LA_CARTE_SOURCE_URL` unset no source sentence and no `{{` remain; set, it links there with `target="_blank" rel="noopener noreferrer"` | pytest |
| 14 | No link to `/connect…` on any page carries `?`; the templates use no nested if-blocks; the only raw placeholders in committed templates are `{{{tiles_chat}}}`, `{{{tiles_coding}}}` (`connect.html`), `{{{mark}}}`, `{{{note}}}` and `{{{token_steps}}}` (`connect-app.html`), and `note`/`token_steps` values come only from `connect_pages.py` constants (decision 2) | pytest |
| 15 | DCR accepts OpenCode v2's registration (`http://127.0.0.1:53124/callback`, `http://localhost:53124/callback`) and v1's (`http://127.0.0.1:19876/mcp/oauth/callback`) | pytest |
| 16 | OpenCode diff fidelity (QA Mac, opencode installed in a throwaway HOME only; `OPENCODE_CONFIG_DIR` in the scratchpad, never the real `~/.config`): run both OpenCode commands (`auth` skipped) and compare the written entry with the diff. Report matched / differs (with the real hunk) / not installed | QA (report) |
| 17 | App (phase 3): `ConnectApp.opencode` in Coding Agents after Codex, with the row detail "Anomaly", the commands, diffs and notes of the table (`ConnectTextsTests` case); 033d's app ACs hold for it | unit + UI (list re-shot) |
| 18 | Screenshots (light + dark, `web-render.sh --path`): `web-connect-home` at 320, 390, 1280; `web-connect-claude`, `web-connect-chatgpt`, `web-connect-vibe`, `web-connect-codex`, `web-connect-opencode`, `web-connect-t3-code`, `web-connect-vscode` at 390 and 1280; `-open` variants of `codex` with both `<details>` open. `design-review.py --mode web` passes on all. In Safari and Chrome on the Mac (no app needed): clicking ChatGPT's primary leaves the URL on the clipboard after the tab opens; the Copy command primary reads "Copied" then "Copy command" | QA |
| 19 | Left for the user: the checklist below | manual |
| 20 | Logo safety: no file in `site/media/logos/` contains `<script`, an `on…=` attribute, `href=` (incl. `xlink:href=`), `<foreignObject`, `<!ENTITY` or `<!DOCTYPE`, or `url(http` (case-insensitive); a pytest scans every file. Every `.svg` response under `/site/media/` carries a restrictive `Content-Security-Policy` (`SVG_CSP` in `site.py`: `default-src 'none'; style-src 'unsafe-inline'`; it is same-origin with `/app`), so an SVG opened directly runs nothing and loads nothing | pytest |

## Left for the user (Mac + iPhone, real server; about 10 minutes)
1. [ ] **Claude's prefilled dialog**: on `/connect/claude`, "Add to Claude" opens claude.ai with "La Carte" and the
   URL filled in and an external-link notice; Add, Connect and sign-in complete. Also on the iPhone (Safari).
2. [ ] **Clipboard survives copy-then-open**, in Safari and in Chrome on the Mac: on `/connect/vibe`, "Copy URL and
   open Vibe" opens the Vibe app (after the browser's "Open Vibe?" prompt) and ⌘V in Server URL pastes the URL. Same
   on `/connect/chatgpt` (new tab). If either browser loses it, tell the manager: the decision 4 fallback ships.
3. [ ] On the iPhone, `/connect/vibe` shows "Copy URL and open Vibe" going to chat.mistral.ai, and the touch next line.
4. [ ] ChatGPT's next line matches the button ChatGPT shows ("Add custom MCP server", "Create").
5. [ ] OpenCode: run the command, sign in in the browser, and `opencode mcp list` shows la-carte connected.
6. [ ] T3 Code (if installed): after `claude mcp add` + sign-in from `/connect/claude-code`, a new Claude thread in
   T3 Code lists La Carte's tools without a second sign-in.
7. [x] **Logos**: decided 2026-11-30, "Ship logos now with a trademark line" (decision 6). Left: glance at the
   live home and say if any mark looks off.

## Screens & states
- Home: one state (light, dark; 320 / 390 / 1280). The one names-only tile (T3 Code) must look intentional, not
  broken, next to the logo tiles: design-lead checks the render.
- App page: one state per kind (direct, paste, cli, editor, pointer), plus Vibe's touch variant and an editor's
  touch variant. `web-render.sh` renders with a mouse pointer; the touch variants are judged on the iPhone (user
  check 3) unless tooling adds touch emulation (see Tooling request).
- Coding group now has 8 tiles (3 + 3 + 2). design-lead decides whether the last row stays left-aligned at two
  tiles (default: yes, `repeat(3, 1fr)` unchanged) and checks the T3 Code caption "App".

## TCA shape (iOS)
Phase 3 only, inside 033d's shape (`SettingsFeature`, `ConnectApp`, `ConnectSetup`): one more `ConnectApp` case
`opencode` (section `codingAgents`, after `codex`), `title` "OpenCode", `detail` "Anomaly", `cliName` "opencode",
its two `ConnectSetup` literals and note from the table. No new state, action or dependency. T3 Code is web-only for
now (backlog #83 note). If the 033d iOS work on `connect-ai` hasn't started when this lands, fold it in there.

## API / MCP changes
- **No REST, MCP or OAuth change.** One DCR regression test (AC 15).
- Web (api-engineer, branch `connect-v2` from `main`):
  - New `connect_pages.py` (rows), `site/connect-app.html` (the one template); `site/connect.html` becomes the home.
  - `site.py`: `fill()` raw `{{{…}}}` placeholders; `page_values` gains `claude_add_link`; `render_pages` renders the
    home + eleven pages; headers for `/connect/*`.
  - `copy.js` per decision 4; `site.css` per the design note (tiles, header, `.primary`, `.on-pointer`/`.on-touch`,
    `.if-copy`/`.no-copy`, disclosures).
  - `site/media/logos/`: the files below (sources and hashes); `MediaFiles` adds AC 20's CSP to `.svg`.
  - `TRADEMARKS` in `site.py`, shown in every `/connect*` footer (decision 6).
  - `test_site.py`: ACs 1–15 and 20; 033d's page tests move to per-page assertions (same table constants).

### Logo files (full hashes pinned in `test_site.py`)
Committed byte for byte from the owners' files; only the file names were changed (see Deviations).

| Tile(s) | File | SHA-256 | Source |
|---|---|---|---|
| Claude, Claude Code | `Claude-Spark-Clay.svg` | `6d53db4be375e899c937c26cf16684a80d6e869b1928d72b37748bef2560e219` | anthropic.com/press-kit (zip › Claude logos › 3 Claude Spark › `Claude Spark - Clay.svg`) |
| ChatGPT, Codex | `OAI_OpenAI-Blossom_Black.svg` / `OAI_OpenAI-Blossom_White.svg` (dark) | `75c1e9fffa5e8c437bec1d67197a73992bca45d166c6ff23215185dea8fae92a` / `01d158767c4eec0e47bd617e67759c33da0accd1438be1a8d29dfdb99ce87285` | cdn.openai.com/brand/openai-logos.zip (openai.com/brand) |
| Vibe, Vibe CLI | `Mistral-Icon-Gradient-RGB.svg` | `5aa0534fb52009c3ef9321544cd14d4b84ba34d4ee041abb3bdde9c3f2e765ca` | mistral.ai/brand (Mistral_Logos_2026.zip) |
| Pi | `pi-logo-auto.svg` | `abd66e7868b2d24f0f0895f9237ee8a6dcb22337583b0dc54aeb595acecb4d6b` | pi.dev ("Download SVG", published as `logo-auto.svg`) |
| VS Code | `vscode.svg` | `74ad401c6487a0dc5af1f6b2935556ab2d3553ae45effc7e1697b4d117d046b6` | code.visualstudio.com/brand (icons zip) |
| Cursor | `CUBE_2D_LIGHT.svg` / `CUBE_2D_DARK.svg` (dark) | `c483c02f78eb2619778fdd959e72a9adfac4844854472cd2653d4cbfd60e4d71` / `cd0e3e5d8991a4cdd4577f8896cd063105207665165c73e25a1ff918dd367eb7` | cursor.com/brand (brand-assets zip) |
| OpenCode | `opencode-logo-transparent-light.svg` / `opencode-logo-transparent-dark.svg` (dark) | `8fb1cffb7171c85d4c12a8219250f31a397e316b53e94ca14c171452eb3efed7` / `502ff18efbef0432d8a702481669767c0738d744d18c45d6c3bd3b776d2d6a8e` | opencode.ai/brand/files/ ("Default" logo; 4:5, min 16×20, no recolour; the suffix names the **background**: `-light` is dark ink) |
| T3 Code | `t3code-mark*.svg` (design-lead) | pinned in `test_site.py` (our file: the owner's mark with the app-icon square removed, nothing else changed) | `assets/prod/logo.svg` in pingdotgg/t3code (commit recorded with the hash). User decision 2026-11-30, spec 033f decision 10; was: name only |

## Deviations recorded (api-engineer, 6472c0e; accepted)
- **HEAD on every site route**, not only `/connect*`: `render_pages()` pages all take GET and HEAD (one route
  helper in `app.py`). Harmless (HEAD = GET without a body) and matches AC 3 for `/connect*`.
- **Editors' next line hidden on phones**: on `/connect/vscode` and `/connect/cursor` the `<slug>-next` line
  ("Click Install in …") carries `on-pointer`, so under the touch query only `<slug>-mac-only` shows. It names a
  button the phone can't press. AC 11 reads with that: touch shows `-mac-only` only; pointer shows primary + next.
- **Logo files renamed, bytes unchanged**: `Claude Spark - Clay.svg` → `Claude-Spark-Clay.svg` (no spaces in URLs),
  Pi's `logo-auto.svg` → `pi-logo-auto.svg` (says whose it is). The pinned hashes are the owners' bytes.

## OpenCode findings (2026-11-30)
- Two lines ship: **v2** (`@opencode/cli` 2.4.3, tag v2.4.3 2026-11-29, `opencode.ai/v2/install`, brew
  `anomalyco/tap/opencode-v2`; the site calls it current) and **v1** (`opencode-ai` 1.19.6, 2026-11-17; GitHub's
  "latest release" still shows it).
- v2 `mcp add <name> --url <url> [--header k=v]… [--global]`: non-interactive, flags before or after the name.
  Without `--global` it writes to the **current directory's** project config. Existing entry: overwritten, exit 0.
  v1: same without `--global` (yargs strict: unknown argument → help, exit 1); non-interactive `add` always writes
  the global config; no name → an interactive wizard.
- Config: `~/.config/opencode/opencode.json`, else `opencode.jsonc`, else a new `opencode.json`. Edited with
  jsonc-parser `modify`: comments and trailing commas survive. v2 writes `mcp.servers.la-carte = {type: "remote",
  url}`; v1 writes `mcp.la-carte` (and a fresh v1 install creates `opencode.jsonc` with `$schema`). v2 reads v1's
  shape too.
- OAuth: on by default for remote servers. v2 `opencode mcp auth la-carte` opens the browser (TTY), loopback
  127.0.0.1 on an ephemeral port, DCR with both 127.0.0.1 and localhost redirects, `token_endpoint_auth_method:
  none`; CIMD instead if we advertise it. A 401 marks the server "needs authentication" (no auto browser). v1: fixed
  `http://127.0.0.1:19876/mcp/oauth/callback`, tokens in `~/.local/share/opencode/mcp-auth.json` (0600). v2 keeps
  tokens in its credential store outside the config (path inferred: `~/.local/share/opencode/opencode.db`).
- Token: `headers` with `{env:VAR}`; `--header` flag; `"oauth": false` recommended by the docs but hand-edit only.
- Not verified: a real OAuth round trip (user check 5).
- Sources: opencode.ai/docs/{mcp-servers,cli,config}; anomalyco/opencode v2.4.3 `packages/cli/src/commands/commands.ts`
  264-286, `handlers/mcp/add.ts`, `core/src/mcp/oauth.ts`; v1.19.6 `packages/opencode/src/cli/cmd/mcp.ts` 430-500,
  `src/mcp/oauth-provider.ts`; opencode.ai/brand, opencode.ai/brand.md.

## T3 Code findings (2026-11-30)
- T3 Tools' (pingdotgg) "open-source control plane for coding agents": Electron desktop app (macOS, Windows, Linux),
  web (app.t3.codes), a `t3` CLI, iOS and Android; v0.1.13 (2026-11-26). It drives Claude Code (Agent SDK, user
  settings loaded), Codex (`codex app-server`), Cursor, OpenCode, Pi and ACP agents; "T3 Code does not resell
  tokens".
- `docs/user/tools.md`: its own MCP servers (`~/.t3/userdata/settings.json`, `mcpServers`, remote `url` + `headers`
  with `${VAR}`) "come on top of the ones each agent loads from its own config, which T3 Code never edits". No
  settings UI yet, no CLI, no install link (`t3code://` only opens app pages). OAuth is delegated to the agent (a
  "Sign in" notice in the thread, then paste the redirect URL). Pi doesn't get T3's servers yet.
- Conclusion: point users at the agent's own setup (decision 7). Sources: README.md, `docs/user/{tools,providers-claude,
  providers-codex}.md`, `apps/server/src/orchestration-v2/Adapters/ClaudeAdapterV2.ts` (settingSources),
  `CodexAdapterV2.ts`, `packages/contracts/src/agentTools.ts`, `TRADEMARK.md`.

## Accessibility identifiers (web element ids)
- Home: `tile-<slug>` (11).
- Every `/connect*` page: `trademarks`. Every app page: `back`, `<slug>-next`, `privacy-note`; the primary per the Kinds table (`claude-add-link`,
  `chatgpt-link`, `vibe-app-link`, `vibe-web-link`, `<slug>-copy` for CLIs, `vscode-link`, `cursor-link`,
  `t3-code-link`).
- Kept from 033d: `<slug>-url` (claude, chatgpt, vibe), `<slug>-command`, `<slug>-token-command`, `<slug>-diff`,
  `<slug>-token-diff`, `<slug>-diff-note`, `<slug>-token-diff-note` (now also `opencode-*`), `vscode-command`,
  `cursor-command`, `vscode-diff`, `cursor-diff`.
- New: `<slug>-changes`, `<slug>-token` (`<details>`), `vibe-next-touch`, `vibe-browser-line`, `vibe-browser-link`,
  `vscode-mac-only`, `cursor-mac-only`, `t3-code-other`, `t3-code-note`.
- Removed: `connect-url`, `claude-open`, `vibe-open`, `claude-app-link`, `claude-web-link`, `chatgpt-web-link`, the
  section ids (`#claude`, …).
- iOS (phase 3): `settings.connect.app.opencode`.

## Design notes
`docs/design/connect.md` is the design; this spec adds only: two more tiles (OpenCode "Terminal", T3
Code "App"); the pointer kind (same primary button, links within the site); names-only tiles (the mark slot
collapses, name and caption centred in the same tile height); the editor/Vibe touch swap; the monochrome diff rule
of 033d holds.

## Implementation order
0. **design-lead** (short): last-row and names-only renders on a local copy, T3 Code/OpenCode captions; hand the
   three default logo sets to api-engineer.
1. **api-engineer** (`connect-v2`): everything under "API / MCP changes". → code-reviewer → qa-validator (ACs 1–16,
   18; renders; design-critic only if design-lead asks).
2. **The user**: the checklist (1–6, and a glance for 7).
3. **ios-engineer**: AC 17 (with or after 033d's iOS work). → code-reviewer → qa-validator.

## Out of scope
- The app's Connect an AI App screen layout (it keeps 033d's guides; same simplification in the app = a new spec).
- T3 Code's own `settings.json` route and its prompt-link idea (`app.t3.codes/new?prompt=…`: prefills a draft that
  asks T3's agent to add the server; not a documented install link): backlog #79.
- LM Studio and Goose "Add to" tiles (cheap, direct-add links exist): backlog #79, first in line.
- OpenCode v1-specific commands, `"oauth": false` hand edits, project-scope installs.
- Trademark emails to the owners (the user's call).
- Accessibility (VoiceOver, text size) tests: deferred until release.

Tooling request (for tooling-lead): `web-render.sh` can't emulate a touch device (`hover: none`, `pointer: coarse`),
so the Vibe and editor phone variants can only be judged on the iPhone today. A `--touch` flag (Playwright WebKit
`hasTouch` + the media features) would let QA render them.
