# 033c — Connect page on the web (`/connect`) + "Open on Your Mac"

Status: ready
Owners: design-lead (short note below) → api-engineer (page, route, `copy.js`, tests) ∥ tooling-lead (one line in
`scripts/web-render.sh`) → ios-engineer (one row, after 033b merges) → code-reviewer → qa-validator
Amended by: [033d](033d-connect-on-mac.md) (2026-11-30): its "Source of truth" replaces this spec's commands, links
and config texts; the Config File disclosure becomes a change preview; Editors section; Handoff; /connect privacy rules.
Depends on: 030h (site, `site.css`, placeholders, `web-render.sh`), 030b (OAuth + DCR: why no sign-in is needed),
033 / 033b (the texts this page repeats; the iOS row lands on 033b's screen). Backlog #76.
Design reference: the 030h text pages (`/support`, `/privacy`: brand bar, 640 px column, footer); 033b's CLI sheet
for the order of command → config → token.

## Goal
Someone setting up an AI client on a Mac does it entirely in the Mac's browser: `<server>/connect` shows the
connector URL already filled in and, for every client 033/033b support, the steps, commands and config files, each
with a Copy button. The page is public: it holds nothing secret, so anyone can read how to connect (it fits the
open-source story). The app's Connect screen gets "Open on Your Mac", which sends the page's URL to the Mac.

## User stories
- As the user at my Mac, I open `/connect` (from the landing page's footer or AirDropped from the app), click Copy
  next to the Codex command, paste it in Terminal and sign in in the browser tab that opens.
- As the user, I follow the Claude section: copy the URL, click through to Claude's Connectors page, add it.
- As the user with a headless server, I open "No browser on that computer?" under Codex: it tells me to create a
  token in the app, and gives the env-var command and config. The page never shows a token.
- As the user on my iPhone, I tap "Open on Your Mac" in Connect an AI App and AirDrop the page to my Mac.

## Decisions
1. **Public, no sign-in.** Every command on the page uses OAuth (the CLI or app signs in itself) or reads the token
   from `LA_CARTE_TOKEN`; nothing on it is secret or per-user. A page behind sign-in would need a web session
   (030h: no web sign-in, no cookies) for no gain.
2. **No token on the web, and no token creation from the web.** Rejected because:
   - `POST /me/tokens` accepts only the app's own access token (030b, 030d decision 4: "Create access tokens from
     the la-carte app"). Creating tokens from a browser would change that security rule and add a web session,
     cookies and CSRF protection to a public site.
   - A web page has no pasteboard expiry or concealed marker (033b decision 5); a token shown in a tab stays in
     it, in screen shares and in extensions' reach.
   - It serves almost no one: every client on a computer with a browser uses OAuth. The token path is for
     headless machines, and their owner has the app, which creates the token (033b) or lists it (030d).
   So each coding agent's token section says where to create the token in the app, then shows the env-var
   command and config, which hold no secret. Web token creation goes to the backlog only if users ask.
3. **Copy buttons: a minimal script, served as a same-origin file.** The trade-off:
   - *Select-all text only (no JS):* `user-select: all` on each block makes one click select the whole command,
     then ⌘C. It keeps 030h's no-JS rule and adds no attack surface. But it is two steps with no feedback, and
     this page's whole job is copying long text (the Vibe CLI token command is 12 lines).
   - *A copy script:* one click, "Copied" feedback like the app (033 / 033b), using the async Clipboard API
     (`navigator.clipboard.writeText`, a secure context: HTTPS in production, `localhost` in dev). Cost: one
     ~20-line file and one documented exception to "no JavaScript".
   - **Choice: the script, plus `user-select: all` as the fallback.** It is `/site/copy.js`, loaded only by
     `/connect` (`<script src="/site/copy.js" defer></script>`), not inline: an inline script would need
     `'unsafe-inline'` or a hash pinned in the header, while a file keeps the policy at `script-src 'self'`. It
     does one thing: un-hide every `button[data-copy]` and, on click, write the `textContent` of the element whose
     id is `data-copy`, then set the label to "Copied" for 2 s. No network calls, no storage, no cookies, no
     imports, no `eval`. Without JS (or without clipboard access) the buttons stay `hidden` and the page works
     through select-all.
   - `/connect` sends `Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self';
     img-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'` and
     `X-Content-Type-Options: nosniff`. The other three pages are unchanged (no script).
4. **Route and files.** `connect.html` joins `site/`; `PAGES` gains `"/connect": "connect.html"` (so it is public
   and filled at startup like the others, `Cache-Control: public, max-age=300`, plus decision 3's two headers).
   `GET /site/copy.js` is a `file_route` with `text/javascript; charset=utf-8`, added to `PUBLIC_PATHS` like
   `/site/site.css`.
5. **Server URL pre-filled**: a new placeholder `{{mcp_url}}` = `settings.base_url + "/mcp"` (always set:
   `LA_CARTE_PUBLIC_URL`, else the local address). It equals the OAuth protected-resource metadata's `resource`
   (030b), which is what clients must type. Values stay HTML-escaped by `fill()`. Template text that must contain
   `<` (the Vibe CLI heredoc `<<'EOF'`) is written as `&lt;` in the template; the copy script reads `textContent`,
   so the copied text is exact.
6. **Third-party links.** The app sections link to the three connector pages 033 opens, and only those:
   `https://claude.ai/customize/connectors`, `https://chatgpt.com/plugins`, `https://chat.mistral.ai/chat/`, each
   `target="_blank" rel="noopener noreferrer"` (the user comes back to this tab to copy). They are links, not
   loaded resources, so 030h's "no external resources" still holds. 030h's committed-text scan (AC 5) and link
   check (AC 2) allow exactly these three URLs, in `connect.html` only.
7. **Same texts as the app.** Every command, path, config and note on the page is word for word 033b decisions 3–4
   (and 033 decision 4's notes), with the URL filled in. Steps change only where the Mac differs from the iPhone
   ("click" for "tap", the link instead of the app's Open button). From now on a change to a command or config in
   033b's `ConnectApp` data updates `connect.html` in the same change (added to `docs/architecture.md`).
8. **Links in.** The footer of all four pages becomes `Connect · Privacy · Support` (the current page keeps
   `aria-current`). The landing's "Your AI agent can add cards." line ends with ` <a href="/connect">How to
   connect</a>`. `/support`'s "Connect an AI agent" paragraph becomes: "Follow the steps on the
   <a href="/connect">Connect page</a>: it has the address to paste and the command for each agent."
9. **"Open on Your Mac" in the app.** Connect an AI App (033/033b) gets a last section, after Coding Agents, with
   one `ShareLink` row "Open on Your Mac" (`settings.connect.openOnMac`, `laptopcomputer` symbol) whose item is
   `<base>/connect` (mock `https://la-carte.example/connect`). Footer: "Sends this setup page to your computer
   with AirDrop, Messages or Notes. It has every command and no token."

## Page content (`/connect`), top to bottom
Text page layout (030h): brand bar, `main.doc`, footer. `<code>` ids below are the test hooks; every one has a Copy
button `<button type="button" class="copy" data-copy="<id>" hidden>Copy</button>`.

- `title`: "Connect an AI agent · la carte". `h1` "Connect an AI agent". Lead: "Let Claude, ChatGPT, Vibe or a
  coding agent read and add cards in your deck. Each one asks you to sign in to La Carte in your browser."
- An in-page index (`nav aria-label="On this page"`): "Apps: Claude · ChatGPT · Vibe" and "Coding agents: Claude
  Code · Codex · Pi · Vibe CLI", linking `#claude`, `#chatgpt`, `#vibe`, `#claude-code`, `#codex`, `#pi`,
  `#vibe-cli`.
- `h2` "Connector URL": `connect-url` = `{{mcp_url}}`. Below: "Paste it into any app that supports MCP
  connectors."
- `h2` "Apps". One `section` per app (`id` = slug), `h3` = the app name. Each shows the URL again
  (`<slug>-url`), so no scrolling back:
  - **Claude** (`#claude`): 1. "Copy the URL." 2. "Open Claude's <a>Connectors page</a>, click + and choose Add
    custom connector." 3. "Name it La Carte, paste the URL and click Add." 4. "Click Connect and sign in to La
    Carte." Note: 033's Claude note.
  - **ChatGPT** (`#chatgpt`): 1. "Copy the URL." 2. "Open ChatGPT's <a>Plugins page</a>, click + and choose Add
    custom MCP server." 3. "Name it La Carte, paste the URL, choose OAuth and click Create." 4. "Install the plugin
    and sign in to La Carte." Note: 033's ChatGPT note.
  - **Vibe** (`#vibe`): 1. "Copy the URL." 2. "Open <a>Vibe</a>, then the side panel, then Intelligence ›
    Connectors." 3. "Click Add Connector, choose Custom MCP Connector, name it LaCarte and paste the URL." 4. "Click
    Connect, sign in to La Carte, then turn La Carte on in a chat's tools." No note (033's is about the phone).
- `h2` "Coding agents". Lead: "Run the command on your computer. It opens your browser to sign in to La Carte."
  One `section` per CLI (`id` = slug: `claude-code`, `codex`, `pi`, `vibe-cli`), `h3` = the CLI's title with its
  maker as a meta span (033b decision 1: Anthropic, OpenAI, pi.dev, Mistral):
  1. Steps: "1. Copy the command and run it in a terminal. 2. Sign in to La Carte in the browser that opens."
  2. `<slug>-command`: 033b decision 3's command.
  3. The note: 033b decision 3's note.
  4. `<details>` "Config file": `<slug>-config-path`, `<slug>-config` (033b decision 3), then the configHint.
  5. `<details>` "No browser on that computer?": "Create a token in the La Carte app: Settings › Connect an AI App
     › <CLI> › Create a Token. This page never shows a token." Then 033b decision 4's three token-mode steps,
     `<slug>-token-command`, and `<slug>-token-config` with the same config path.
- Footer (decision 8).

## Acceptance criteria
pytest uses the existing `test_site.py` fixtures (`unset`, `configured`) plus `LA_CARTE_PUBLIC_URL=https://la-carte.example`
where a URL is checked. "Text of `<id>`" = the element's content with tags stripped and entities unescaped (what
the copy script copies).

| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | `GET /connect` returns 200 HTML without a token, with `Cache-Control: public, max-age=300`, decision 3's exact `Content-Security-Policy`, `X-Content-Type-Options: nosniff` and no `Set-Cookie`. `GET /site/copy.js` returns 200 `text/javascript` without a token. `/`, `/privacy`, `/support`, `/mcp` and REST behave as before | pytest |
| 2 | With `LA_CARTE_PUBLIC_URL=https://la-carte.example`, the text of `connect-url` and of `claude-url`, `chatgpt-url`, `vibe-url` is exactly `https://la-carte.example/mcp`, equal to `resource` in `GET /.well-known/oauth-protected-resource/mcp`. Unset, it is `<base_url>/mcp`. No `{{` or `<!-- if` is left in the page | pytest |
| 3 | For each of the four CLIs, the text of `<slug>-command`, `<slug>-config-path`, `<slug>-config`, `<slug>-token-command` and `<slug>-token-config` equals 033b decisions 3–4 exactly, with `https://la-carte.example/mcp` (an expected table in the test; whitespace and newlines included) | pytest |
| 4 | The page contains no `lc_pat_` and no `Authorization: Bearer ` followed by anything but `${LA_CARTE_TOKEN}` (or Vibe's `{token}` format); every `<slug>-token-*` text contains `LA_CARTE_TOKEN` | pytest |
| 5 | Every `button[data-copy]` has `type="button"`, `hidden`, the label "Copy", and a `data-copy` naming an existing id; every id in ACs 2–3 has exactly one such button | pytest |
| 6 | `/connect` loads nothing external: its only `<script>` is `<script src="/site/copy.js" defer></script>` (no inline script, no `on*=` attribute); every `src` is relative; every `href` is relative, `#…`, or one of decision 6's three URLs, which carry `target="_blank"` and `rel="noopener noreferrer"`. `/`, `/privacy`, `/support` still have no `<script>` (030h AC 2 amended) | pytest |
| 7 | `copy.js` is ≤ 1.5 KB and contains none of `fetch`, `XMLHttpRequest`, `import`, `eval`, `Function(`, `localStorage`, `sessionStorage`, `cookie`, `http`; the committed-text scan (030h AC 5) allows exactly decision 6's three URLs in `connect.html` and nothing else anywhere | pytest |
| 8 | All four pages' footers link `/connect`, `/privacy`, `/support` in that order, with `aria-current="page"` on the current one; the landing and `/support` link `/connect` with decision 8's text | pytest |
| 9 | In a WebKit render (`web-render.sh`), the Copy buttons are visible (the script ran) and clicking one in Safari on the Mac puts exactly the block's text on the clipboard and reads "Copied" for 2 s, then "Copy" | QA (render: buttons shown) + manual (clipboard) |
| 10 | Renders `web-connect` at 320, 390 and 1280 wide, light + dark, unset + set: no horizontal overflow (code wraps, never scrolls sideways), readable contrast, no pink or blue, the 030h text-page look; `design-review.py --mode web` passes. `web-landing` and `web-support` are re-rendered for the new footer | QA (screenshots) |
| 11 | iOS: Connect an AI App shows a last section with `settings.connect.openOnMac` ("Open on Your Mac") and decision 9's footer. `ConnectAIFeature.State(baseURL:)` builds `<base>/connect` with no double or trailing slash (base with and without a trailing slash); the share item is that URL (mock `https://la-carte.example/connect`) | unit + UI (exists, enabled) |
| 12 | Screenshots, light + dark: `connect-list` re-shot with the new section | UI |
| 13 | Left for the user (Mac, real server): open `<PUBLIC>/connect` in Safari and Chrome; copy the Claude Code and Codex commands with the buttons, run them, sign in in the browser, and `claude mcp list` / `codex mcp list` show la-carte. AirDrop "Open on Your Mac" from the iPhone and the page opens on the Mac | manual |

## Screens & states
- Web: `/connect` with both `<details>` closed (`web-connect`, the renders of AC 10). The open state is checked by
  design-lead on a local copy with `open` attributes (`web-render.sh --file`), no QA screenshot needed.
- iOS: `connect-list` (re-shot). The share sheet is the system's: QA checks only that the row exists (033b's QA
  note); the URL is unit-tested.

## TCA shape (iOS)
- `ConnectAIFeature.State` gains `let webURL: URL` (= `baseURL.appending(path: "connect")`), set in
  `init(baseURL:)` next to `mcpURL`. No new action, effect or dependency: `ShareLink(item: store.webURL)` in
  `ConnectAIView` is view-only. Parent unchanged.

## API / MCP changes
- New public routes: `GET /connect` (HTML) and `GET /site/copy.js`. No JSON, REST or MCP change.
- `site.py`: `PAGES` + `/connect`; `page_values` + `mcp_url`; `/connect` responses carry decision 3's headers.
- Tests: `api/tests/test_site.py` (ACs 1–8; 030h's script and URL checks amended as ACs 6–7 say).
- Tooling (tooling-lead, one line): `scripts/web-render.sh` adds `/connect:connect` to its pages, so
  `--only connect` works; `docs/testing.md` lists the fourth page.
- Docs (this change): `docs/architecture.md` (Web pages: `/connect`, `copy.js`, the CSP, "commands match 033b";
  public paths and the REST table row); `docs/design-system.md` "Web" (the one JS exception, code blocks and copy
  buttons).

## Accessibility identifiers
- iOS: `settings.connect.openOnMac`.
- Web (no accessibility ids; test hooks are element ids): `connect-url`, `<slug>-url` for `claude`, `chatgpt`,
  `vibe`; `<slug>-command`, `<slug>-config-path`, `<slug>-config`, `<slug>-token-command`, `<slug>-token-config`
  for `claude-code`, `codex`, `pi`, `vibe-cli`. Section ids are the slugs. Semantic HTML: one `h1`, `h2` per group,
  `h3` per client, `ol` for steps.

## Design notes (for design-lead; one short pass, then review the render)
- The 030h text page, unchanged: brand bar, left-aligned 640 px column, 20 px `h2`, footer. `h3` per client at the
  17 px headline weight (600); the maker in `--ink-secondary` meta size.
- **Code blocks** (`pre > code` for multi-line, `code` for the URL and path): monospaced system stack
  (`ui-monospace, SFMono-Regular, Menlo, monospace`), 15 px, `--surface` fill, 1 px `--hairline` ring, radius 12,
  padding 12 × 16. `white-space: pre-wrap; overflow-wrap: anywhere`: wrap, never scroll sideways (as 033b).
  `user-select: all`, so one click selects the block even without the script.
- **Copy button**: a plain ink text button, top-right inside the block (or right after it at phone width; your
  call), 44 px tall hit area, label "Copy" → "Copied" for 2 s. Text only: no pink, no system blue, no icon.
- **Details** (`<details>`/`<summary>`): the summary in ink, the system disclosure marker, 12 px above the content.
  No custom chevrons.
- The in-page index is one or two quiet lines in secondary ink, links underlined as everywhere.
- Third-party links are plain text links ("Connectors page"): no logos (033 design notes).

## Out of scope
- A token on the web, creating or listing tokens on the web, any web sign-in (decision 2).
- QR codes, Handoff, per-client deep links from the app (`/connect#codex` from each guide): only if users ask.
- Cursor / VS Code / Gemini CLI (backlog #74), Windows/Linux-specific paths, localisation.
- Scripts or CSP on the other pages; analytics.
- Accessibility (VoiceOver, text size) tests: deferred until release.
