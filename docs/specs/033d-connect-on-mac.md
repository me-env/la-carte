# 033d — Connect on Mac: change previews, desktop apps, editors, privacy

Status: ready
Owners: design-lead (short notes) → api-engineer (web, branch `connect-web`) ∥ ios-engineer (app, branch `connect-ai`
after 033 merges) → code-reviewer → qa-validator. cicd-lead: one check (decision 9).
Amends: [033](033-connect-ai-app.md), [033b](033b-connect-coding-agents.md), [033c](033c-connect-web-page.md).
Where they disagree, 033d wins. **Its "Source of truth" section replaces every command, link and config text in
033, 033b and 033c.** Backlog #77.
Depends on: fb2a5d3 (DCR accepts `cursor://` redirects; on `main`, not yet pushed or deployed), 030d
(`createToken`), 033 (`ConnectAIFeature`, in review on `connect-ai`), 033c (WIP on `connect-web`).
Design reference: the 030h text pages and 033c's `/connect` render (web); 03-detail-light.jpg (sheet),
04-list-dark.jpg (list rows); 030d's token screen.
Research (2026-11-30, scratchpad, not in the repo): `connect-research/{mechanism,claude,vibe,openai,pi-others,handoff-privacy}.md`.

## Goal
Setting up La Carte on a Mac is simple and safe. Desktop apps (Claude, Vibe, ChatGPT) and editors (VS Code,
Cursor) get one-click links. Coding agents get one command each, written by the agent's own CLI. Next to each
command the user sees the exact change it makes to their config file, as a short diff. Every path also has a
command line to copy. No file from the user's computer ever reaches our server.

## User requirements (2026-11-30)
1. Whenever setup changes an agent's config file on the Mac, show a git-like unified diff of the changed hunks
   before it happens.
2. Always offer a copyable command line.
3. **Hard rule: no file from the user's computer is ever sent to our server.**
4. Simple for Mac desktop apps: the Vibe Mac app, Claude Desktop, the ChatGPT desktop app, VS Code, Cursor.

## User stories
- On my Mac I open `/connect`, read under Codex that the command adds 2 lines to `~/.codex/config.toml`, copy the
  command, run it, and sign in to La Carte in the browser tab that opens.
- On `/connect` I click "Add to VS Code". VS Code shows La Carte and asks me to install it. I confirm and sign in.
- On `/connect` I click "Open in the Claude app". Claude Desktop opens on Connectors, where I paste the URL.
- On my iPhone, in Connect an AI App, my Mac shows a Handoff icon. One click opens `/connect` in Safari.
- On a headless server I create a token in the app, copy it, run the Vibe CLI token command and paste the token
  when it asks. The token goes in `~/.vibe/.env`, not in my shell history.

## Decisions
1. **Native CLI commands only (v1).** We never write a file on the user's computer: each CLI writes its own config
   (its format, locking and keyring). All four CLIs take the token mode through an env-var flag, so the token
   variants need no file edit by us either. Concretely:
   - We never edit `~/.claude.json` (Claude Code manages it: large, holds account state, rewritten while running).
   - 033b's Vibe CLI `cat >> ~/.vibe/config.toml <<'EOF'` heredoc is **removed**. Vibe writes inline
     `mcp_servers = [...]` / `mcp_servers = []`, and appending `[[mcp_servers]]` after that gives invalid TOML,
     which breaks the CLI and the Vibe Mac app's Code sessions (vibe.md, tested).
   - Claude Code and Pi chain `add ; login` with `;`, not `&&`. On a re-run `claude mcp add` exits 1 ("already
     exists"), and `&&` would skip the sign-in the user is re-running for.
   - Pi gets `--description "La Carte flashcard deck"`: Pi ranks and loads deferred MCP tools by description.
2. **Change preview (requirement 1).** Next to every command that makes a CLI or editor write a config file, the
   page and the app show "What it changes": the file path and the scoped hunk that CLI will write, as a unified
   diff (`---`/`+++` header, `@@ <where> @@`, `+` lines), then one `.meta` line (the diff note). The diffs come
   from the research: Claude Code and Codex shapes come from a run or from the source. Pi, Vibe and the editors
   come from docs or the source and are confirmed by QA's fidelity check (AC 21). **Running the command is the
   user's confirmation.** The diff is never a copy target. It never contains a token: the Vibe `.env` line shows
   `<your token>`.
3. **The config-file disclosure goes away.** 033b's "Config File" (path + snippet + Copy Path / Copy Config) and
   033c's `<slug>-config-path`, `<slug>-config` and `<slug>-token-config` are replaced by the diff. A
   hand-pasted snippet is how a file gets corrupted (a Codex duplicate table, a Vibe append), and the command
   does the same job safely. The path stays visible in the diff header.
4. **Desktop apps.** Their connectors live in the account, not in a file, so they need no diff.
   - **Claude** (Desktop, web, iPhone, Claude Code): the account connector. On `/connect`, "Open in the Claude
     app" (`claude://claude.ai/customize/connectors`) and "Open in the browser"
     (`https://claude.ai/customize/connectors`), plus a copyable `open '…'` command. The iPhone keeps the https
     link (033).
   - **Vibe** (the Mac app, web, phone): the account connector. On `/connect`, "Open in the Vibe app"
     (`lechat://app/connections`) and "Open in the browser" (`https://chat.mistral.ai/chat/`, 033's link, then
     Connectors in the sidebar), plus `open '…'`. The steps drop 033's unconfirmed "Intelligence ›".
     `https://chat.mistral.ai/connections` is a better browser link but unverified (curl gets a 403). Swap it in
     only after the user's check.
   - **ChatGPT** (web plugin, 033's flow) with a corrected plan note: Pro can only read, so for adding cards on
     Plus or Pro, point to Codex.
   - **Codex** covers the ChatGPT desktop app's Codex side, the Codex CLI and the IDE extension: all three share
     `~/.codex/config.toml`.
   - Every custom-scheme link is **left for the user to verify** and always sits next to its https fallback.
5. **Editors (v1): VS Code and Cursor.** On `/connect`: an "Add to VS Code" button (a `vscode.dev/redirect`
   link) and an "Add to Cursor" button (a `cursor://` link), each with a copyable `open '<link>'` command, the
   diff of what the editor writes, and steps. The editor shows its own confirm dialog. On the iPhone, the same
   two rows in a new "Editors" section, with **Copy Command and Share only** (the links open Mac apps). Cursor's
   OAuth works only once fb2a5d3 is deployed. LM Studio and Goose are cheap but go to the backlog to keep this spec
   small (#79, first in line).
6. **Hand-off from the iPhone.**
   - The Connect an AI App screen advertises a Handoff activity: `.userActivity(NSUserActivityTypeBrowsingWeb)`
     with `webpageURL = <base>/connect` and `isEligibleForHandoff = true`. A Mac on the same Apple Account shows
     the Handoff icon, which opens the page in the browser. "Open on Your Mac" (033c, AirDrop/ShareLink) stays the
     visible path.
   - Tokens move **only** by Copy Token: a 2-minute expiry, concealed, Universal Clipboard (033b decision 5). Never
     by share sheet, AirDrop, Messages, Notes, QR or the web page.
   - No QR code.
7. **Privacy rules for `/connect`** (requirement 3; the page never receives anything but a GET):
   - Headers: the CSP already on `connect-web` (e034d95, with `connect-src 'none'`), `nosniff`, plus
     `Referrer-Policy: no-referrer` and
     `Permissions-Policy: camera=(), microphone=(), geolocation=(), clipboard-read=()`. No `Set-Cookie`.
   - **No input at all**: no `<form>`, `<input>`, `<textarea>`, `<select>`, `contenteditable`, `<iframe>`,
     `<object>`, `<embed>`, `ping=`, `<link rel="preload|prefetch|dns-prefetch|preconnect">`, file picker or drop
     zone.
   - **Copy targets are text only** (pastejacking guard). A copy target's only children are the bare
     `<span class="tok">` wraps `site.py` adds (attribute `class="tok"` and nothing else). The `.tok` rule in
     `site.css` only sets `display: inline-block` and `max-width`, never anything that hides text. The copied
     `textContent` equals the table exactly. Every command is one line with no trailing newline, so a paste never
     runs by itself.
   - `copy.js` deny-list, extended (decision 8 lists it). Size cap 1.5 KB.
   - **Per-user data only ever in the `#fragment`**, never in a `/connect` path or query (fragments never reach
     the server). Today nothing per-user is in any URL. The app's share and Handoff URL is exactly
     `<base>/connect`.
   - A short privacy note on the page (text in "Source of truth"), with a link to the page's source when
     `LA_CARTE_SOURCE_URL` is set (new optional env, a placeholder like `{{operator}}`, so no repo URL is
     committed). It claims only what the headers and the source show. It never says "provably".
   - No third-party subresource, ever. Links only: decision 8's allow-list.
8. **Allowed off-site links and copy.js deny-list (pytest).**
   - Links (in `connect.html` only): `https://claude.ai/customize/connectors`, `https://chatgpt.com/plugins`,
     `https://chat.mistral.ai/chat/`, `claude://claude.ai/customize/connectors`, `lechat://app/connections`, the
     VS Code web link and the Cursor link (built, see the table), and `{{source_url}}`. Https links carry
     `target="_blank" rel="noopener noreferrer"`. Custom-scheme links carry `rel="noreferrer"` and no target.
   - `copy.js` must not contain: `fetch`, `XMLHttpRequest`, `import`, `eval`, `Function(`, `localStorage`,
     `sessionStorage`, `indexedDB`, `cookie`, `http`, `sendBeacon`, `WebSocket`, `EventSource`, `postMessage`,
     `Worker`, `open(`, `location`, `innerHTML`, `outerHTML`, `insertAdjacentHTML`, `document.write`, `src`,
     `href`, `readText`, `.read(`.
9. **Server logs (cicd-lead, one read-only check).** `docs/deploy.md` already says Dokploy's Requests monitoring
   (Traefik's access log) stays off. Confirm on Dokploy that it is off, and report. /connect has no query today,
   but `/privacy`'s "without the query string" holds only if Traefik logs nothing.
10. **One source of truth, two tests.** The page and the app hold their own copy of the strings below. The pytest
    (`test_site.py`) and the Swift unit test (`ConnectTextsTests`) each assert them against this table, filled
    with `https://la-carte.example/mcp`. A change to a command, link, diff or note changes this spec, the page,
    the app and both tests in the same change (`docs/architecture.md` now points here instead of 033b).
11. **The setup script is a future option**, not v1 (backlog #78, rules recorded there and below in "Out of
    scope").

## Source of truth: commands, links, diffs, notes
`<url>` = the connector URL (`<base>/mcp`; tests: `https://la-carte.example/mcp`). Slugs are web ids, ids are
`ConnectApp` cases. All commands are single lines.

### Links (built from `<url>`)
- `<vscode-json>` = compact JSON, keys in this order: `{"name":"la-carte","type":"http","url":"<url>"}`.
- **VS Code link** = `vscode:mcp/install?` + pct(`<vscode-json>`).
- **VS Code web link** = `https://vscode.dev/redirect?url=` + pct(VS Code link).
- **Cursor link** = `cursor://anysphere.cursor-deeplink/mcp/install?name=la-carte&config=` +
  pct(base64(`{"url":"<url>"}`)) (standard base64 with padding).
- pct = percent-encode every byte except RFC 3986 unreserved `A–Z a–z 0–9 - . _ ~` (Python
  `urllib.parse.quote(s, safe="")`; Swift `addingPercentEncoding` with exactly that set).
- Expected for the test URL:
  - VS Code link: `vscode:mcp/install?%7B%22name%22%3A%22la-carte%22%2C%22type%22%3A%22http%22%2C%22url%22%3A%22https%3A%2F%2Fla-carte.example%2Fmcp%22%7D`
  - VS Code web link: `https://vscode.dev/redirect?url=vscode%3Amcp%2Finstall%3F%257B%2522name%2522%253A%2522la-carte%2522%252C%2522type%2522%253A%2522http%2522%252C%2522url%2522%253A%2522https%253A%252F%252Fla-carte.example%252Fmcp%2522%257D`
  - Cursor link: `cursor://anysphere.cursor-deeplink/mcp/install?name=la-carte&config=eyJ1cmwiOiJodHRwczovL2xhLWNhcnRlLmV4YW1wbGUvbWNwIn0%3D`

### Apps (no file changes, no diff)
| id / slug | Row detail (app) | iPhone opens | Mac links (`/connect`) | Copyable command (`/connect`, id) | Note (app and page) |
|---|---|---|---|---|---|
| `claude` / `claude` | Web, desktop and iPhone | `https://claude.ai/customize/connectors` | App: `claude://claude.ai/customize/connectors` · Browser: `https://claude.ai/customize/connectors` | `open 'claude://claude.ai/customize/connectors'` (`claude-open`) | 033's note, unchanged |
| `chatgpt` / `chatgpt` | Web | `https://chatgpt.com/plugins` | Browser: `https://chatgpt.com/plugins` | none (the URL is the copy) | "ChatGPT adds MCP servers on the web only. On Business and Enterprise plans, an admin may need to allow it. On Plus and Pro, ChatGPT can't add cards: use Codex, below." |
| `vibe` / `vibe` | Web and app | `https://chat.mistral.ai/chat/` | App: `lechat://app/connections` · Browser: `https://chat.mistral.ai/chat/` | `open 'lechat://app/connections'` (`vibe-open`) | "Add it once: it works in Vibe on the web, the Mac app and your phone. On a Team plan, an admin may need to add it." |

App steps (iPhone; the page says "click" for "tap" and step 1 is "Copy the URL."):
- Claude: 033's four steps, unchanged. Page step 2: "Open Connectors in the Claude app or in your browser, click +
  and choose Add custom connector."
- ChatGPT: 033's four steps, unchanged.
- Vibe: 1. "Tap Copy URL and Open Vibe." 2. "Open Connectors in the sidebar." 3. "Tap New connector, choose Custom
  MCP Connector, name it LaCarte and paste the URL." 4. "Tap Connect, sign in to La Carte, then turn LaCarte on in
  a chat's tools." Page step 2: "Open the Vibe app or Vibe in your browser, then Connectors in the sidebar."

### Coding agents
Section footer and page lead: "Run the command on your computer. It opens your browser to sign in to La Carte."
OAuth steps (all four): 1. "Copy the command and run it in a terminal on your computer." 2. "Sign in to La Carte
in the browser that opens." Codex adds 3. "Using the IDE extension or the ChatGPT desktop app? Restart it."

| id / slug | Maker | OAuth command (`<slug>-command`) | Token command (`<slug>-token-command`) | Note |
|---|---|---|---|---|
| `claudeCode` / `claude-code` | Anthropic | `claude mcp add --transport http --scope user la-carte <url> ; claude mcp login la-carte` | `claude mcp add-json --scope user la-carte '{"type":"http","url":"<url>","headers":{"Authorization":"Bearer ${LA_CARTE_TOKEN}"}}'` | "Already added the Claude connector and signed in to Claude Code with the same account? Skip this: Claude Code has it." |
| `codex` / `codex` | OpenAI | `codex mcp add la-carte --url <url>` | `codex mcp add la-carte --url <url> --bearer-token-env-var LA_CARTE_TOKEN` | "Works in the Codex CLI, the Codex IDE extension and Codex in the ChatGPT desktop app. Codex in the cloud doesn't use it." |
| `pi` / `pi` | pi.dev | `pi mcp add la-carte --url <url> --description "La Carte flashcard deck" ; pi mcp login la-carte` | `pi mcp add la-carte --url <url> --description "La Carte flashcard deck" --bearer-token-env-var LA_CARTE_TOKEN` | "Needs a recent Pi with built-in MCP. Update Pi if pi mcp isn't found." |
| `vibeCLI` / `vibe-cli` | Mistral | `vibe mcp add la-carte --url <url>` | `mkdir -p ~/.vibe && touch ~/.vibe/.env && chmod 600 ~/.vibe/.env && printf 'Paste your La Carte token: ' && read -rs t && printf 'LA_CARTE_TOKEN=%s\n' "$t" >> ~/.vibe/.env && unset t && echo && vibe mcp add la-carte --url <url> --api-key-env LA_CARTE_TOKEN` | "Mistral's terminal agent; the Vibe Mac app's Code sessions share its settings. For Vibe chat, use Vibe under Apps." |

The Vibe token command keeps vibe.md's `mkdir`/`printf`/`chmod` but reads the token from a hidden prompt
instead of `pbpaste`. `pbpaste` exists only on a Mac, and token mode is for headless machines (SSH, Linux), where
`$(pbpaste)` would write an empty token without failing. `chmod 600` comes before the write, so the file is never
readable by others, even briefly. `read -rs` works in zsh and bash.

Token-mode steps: Claude Code, Codex, Pi keep 033b's three (export in `~/.zshrc`, new terminal, remove first).
Vibe CLI: 1. "Copy the token, then run the command on your computer." 2. "Paste the token when it asks and press
Return. It isn't shown." 3. "Added la-carte before? Remove it first: vibe mcp remove la-carte."

Diffs (`<slug>-diff`, `<slug>-token-diff`; the app shows the one for its mode) and diff notes (`<slug>-diff-note`,
`<slug>-token-diff-note`):

**Claude Code**, OAuth. Note: "Claude Code adds only this entry to ~/.claude.json, a file it manages. It keeps your
sign-in itself, not in this file."
```diff
--- ~/.claude.json
+++ ~/.claude.json
@@ "mcpServers" @@
+  "la-carte": {
+    "type": "http",
+    "url": "<url>"
+  }
```
Token. Note: "Claude Code adds only this entry to ~/.claude.json. It names LA_CARTE_TOKEN, never the token."
```diff
--- ~/.claude.json
+++ ~/.claude.json
@@ "mcpServers" @@
+  "la-carte": {
+    "type": "http",
+    "url": "<url>",
+    "headers": {
+      "Authorization": "Bearer ${LA_CARTE_TOKEN}"
+    }
+  }
```
**Codex**, OAuth. Note: "Codex adds only these lines to ~/.codex/config.toml and replaces an older la-carte entry.
It keeps your sign-in itself, not in this file."
```diff
--- ~/.codex/config.toml
+++ ~/.codex/config.toml
@@ new table @@
+[mcp_servers.la-carte]
+url = "<url>"
```
Token. Note: "Codex adds only these lines to ~/.codex/config.toml. They name LA_CARTE_TOKEN, never the token."
```diff
--- ~/.codex/config.toml
+++ ~/.codex/config.toml
@@ new table @@
+[mcp_servers.la-carte]
+url = "<url>"
+bearer_token_env_var = "LA_CARTE_TOKEN"
```

**Pi**, OAuth. Note: "Pi adds only this entry to ~/.pi/agent/mcp.json and replaces an older la-carte entry. Signing
in saves your sign-in in ~/.pi/agent/mcp-auth.json."
```diff
--- ~/.pi/agent/mcp.json
+++ ~/.pi/agent/mcp.json
@@ "mcpServers" @@
+  "la-carte": {
+    "url": "<url>",
+    "description": "La Carte flashcard deck"
+  }
```
Token. Note: "Pi adds only this entry to ~/.pi/agent/mcp.json. It names LA_CARTE_TOKEN, never the token."
```diff
--- ~/.pi/agent/mcp.json
+++ ~/.pi/agent/mcp.json
@@ "mcpServers" @@
+  "la-carte": {
+    "url": "<url>",
+    "description": "La Carte flashcard deck",
+    "headers": {
+      "Authorization": "Bearer ${LA_CARTE_TOKEN}"
+    }
+  }
```

**Vibe CLI**, OAuth. Note: "Vibe adds this to ~/.vibe/config.toml and saves the file in its own format, so comments
in it aren't kept. It keeps your sign-in in the Keychain."
```diff
--- ~/.vibe/config.toml
+++ ~/.vibe/config.toml
@@ end of file @@
+[[mcp_servers]]
+name = "la-carte"
+transport = "streamable-http"
+url = "<url>"
+
+[mcp_servers.auth]
+type = "oauth"
+scopes = []
```
Token (two files). Note: "Vibe saves config.toml in its own format, so comments in it aren't kept. The token goes
in ~/.vibe/.env, which only you can read."
```diff
--- ~/.vibe/config.toml
+++ ~/.vibe/config.toml
@@ end of file @@
+[[mcp_servers]]
+name = "la-carte"
+transport = "streamable-http"
+url = "<url>"
+
+[mcp_servers.auth]
+type = "static"
+api_key_env = "LA_CARTE_TOKEN"
--- ~/.vibe/.env
+++ ~/.vibe/.env
@@ end of file @@
+LA_CARTE_TOKEN=<your token>
```

### Editors
Section footer (app): "Run the command on your Mac. The editor asks you to confirm, then to sign in to La Carte."
No token mode.

| id / slug | Maker | Button (`/connect`, id) | Command (`<slug>-command`) | Steps (page; the app says "Copy the command and run it in Terminal on your Mac." for step 1) | Note |
|---|---|---|---|---|---|
| `vscode` / `vscode` | Microsoft | "Add to VS Code" → VS Code web link (`vscode-link`) | `open '<VS Code link>'` | 1. "Click Add to VS Code, or run the command in Terminal." 2. "VS Code shows La Carte: click Install, then sign in to La Carte when it asks." | "Needs VS Code with GitHub Copilot's agent mode." |
| `cursor` / `cursor` | Anysphere | "Add to Cursor" → Cursor link (`cursor-link`) | `open '<Cursor link>'` | 1. "Click Add to Cursor, or run the command in Terminal." 2. "Cursor shows La Carte: click Install, then Connect, and sign in to La Carte." | none |

**VS Code**. Note: "VS Code shows this server and asks before adding it to its mcp.json."
```diff
--- ~/Library/Application Support/Code/User/mcp.json
+++ ~/Library/Application Support/Code/User/mcp.json
@@ "servers" @@
+  "la-carte": {
+    "type": "http",
+    "url": "<url>"
+  }
```
**Cursor**. Note: "Cursor shows this server and asks before adding it to ~/.cursor/mcp.json."
```diff
--- ~/.cursor/mcp.json
+++ ~/.cursor/mcp.json
@@ "mcpServers" @@
+  "la-carte": {
+    "url": "<url>"
+  }
```

### Page-only texts
- Index (`nav`): adds "Editors: VS Code · Cursor" (`#vscode`, `#cursor`).
- "What it changes" is the label above each diff (page and app).
- Privacy note (`privacy-note`, after Editors, before the footer): "This page sends nothing back. It has no forms,
  no analytics and no cookies, and its browser policy blocks it from sending data anywhere. The commands run on
  your computer: every change they make to a config file is shown above, and they talk only to the AI agent and,
  when you sign in, to La Carte. No file from your computer is sent to La Carte." With `LA_CARTE_SOURCE_URL` set, it ends with "This page
  is connect.html in the <a>La Carte source code</a>."

## Acceptance criteria
Mock = `LA_CARTE_API=mock`, signed in (base `https://la-carte.example`). pytest: `LA_CARTE_PUBLIC_URL=https://la-carte.example`.
"Text of `<id>`" = the element's `textContent`. 033's ACs 1–3, 5–6 and 8 stand. 033b's ACs stand except 6 and 14
(replaced here) and 3 (the command changes). 033c's ACs stand except 3, 6 and 7 (replaced here).

| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | The app's Connect an AI App lists sections Connector URL, Apps (Claude, ChatGPT, Vibe), Coding Agents (Claude Code, Codex, Pi, Vibe CLI), Editors (VS Code, Cursor), then Open on Your Mac, with the table's detail/maker lines and footers. The view builds the sections from `ConnectSection.allCases`, not per-section code | unit (section membership) + UI (light, dark) |
| 2 | For every `ConnectApp` and both modes, the command, diff, diff note, note and (editors) link equal the table exactly with `https://la-carte.example/mcp`: one `ConnectTextsTests` case per client | unit |
| 3 | `/connect`: the text of every `<slug>-command`, `<slug>-token-command`, `<slug>-diff`, `<slug>-token-diff`, `<slug>-diff-note`, `<slug>-token-diff-note`, `claude-open`, `vibe-open`, `vscode-command`, `cursor-command`, `vscode-diff`, `cursor-diff` (and their notes) equals the table exactly; `vscode-link` / `cursor-link` `href`s equal the expected links. Replaces 033c AC 3 | pytest |
| 4 | Every coding-agent and editor guide in the app shows "What it changes" with the diff (`settings.connect.guide.diff`) and its note (`settings.connect.guide.diffNote`) under the command. In token mode it shows the token diff. No diff contains the token (mock `lc_pat_mock…`), and Vibe's `.env` line reads `<your token>` | unit + UI (Codex OAuth, Codex token) |
| 5 | The Claude Code command is `claude mcp add --transport http --scope user la-carte https://la-carte.example/mcp ; claude mcp login la-carte` (amends 033b AC 3); Pi's uses `;` and `--description "La Carte flashcard deck"` | unit + pytest |
| 6 | No string the app or page offers to copy or share contains `cat >>`, `<<`, `curl`, `\| sh` or a newline; the Vibe CLI token command is the table's exactly | unit + pytest |
| 7 | The 033b Config File disclosure is gone: no `settings.connect.guide.config`, `.configPath`, `.configText`, `.copyPath`, `.copyConfig` in the app, and no `-config-path`, `-config`, `-token-config` ids on the page | unit + UI + pytest |
| 8 | Editors in the app: `settings.connect.app.vscode` and `.cursor` present the guide with steps, command, diff and note. `settings.connect.guide.open` reads "Copy Command", copies exactly `open '<link>'` with `askAI.copy`, reads "Copied" for 2 s, and opens nothing. Share shares the same text. No token section | unit + UI (VS Code) |
| 9 | Apps in the app: ChatGPT's note and Vibe's steps and note are the table's; the opened pages are still 033's https URLs (033 AC 6) | unit |
| 10 | `/connect` has an Editors section with "Add to VS Code" (`vscode-link`) and "Add to Cursor" (`cursor-link`), each followed by its command (with a Copy button), "What it changes" and the diff. The Claude and Vibe sections show "Open in the Claude app" / "Open in the Vibe app" (custom-scheme link, `rel="noreferrer"`, no target), "Open in the browser" (https, `target="_blank" rel="noopener noreferrer"`) and the `open` command | pytest |
| 11 | `/connect` headers: the CSP as in e034d95 (with `connect-src 'none'`), `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `Permissions-Policy: camera=(), microphone=(), geolocation=(), clipboard-read=()`, no `Set-Cookie`; no directive has `unsafe-inline`, `unsafe-eval`, `*`, `data:` or an `http` origin | pytest |
| 12 | `/connect` has no input (decision 7's element list), exactly one `<script>` (`/site/copy.js`, `defer`), no `on*=` attribute; every `src` is relative; every `href` is relative, `#…`, or on decision 8's allow-list. Replaces 033c AC 6 | pytest |
| 13 | Pastejacking: every copy target's `textContent` equals the table; its only child elements are `<span class="tok">` with no other attribute; the `.tok` rule in `site.css` sets only `display` and `max-width`; no copied text ends with a newline | pytest |
| 14 | `copy.js` ≤ 1.5 KB and free of decision 8's deny-list; the committed-text scan (030h AC 5) allows decision 8's links in `connect.html` only. Replaces 033c AC 7 | pytest |
| 15 | No `/connect` link or app URL to `/connect` carries a query: the app's `webURL` is exactly `https://la-carte.example/connect` (no query, no fragment); `<a href="/connect…">` on all pages has no `?` | unit + pytest |
| 16 | The privacy note (`privacy-note`) is present with the table's text. With `LA_CARTE_SOURCE_URL` unset, the source sentence is absent and no `{{` remains; set to `https://example.com/src`, it links there (`rel="noopener noreferrer"`, `target="_blank"`) | pytest |
| 17 | Handoff: `ConnectAIView` sets `.userActivity(NSUserActivityTypeBrowsingWeb)` with `webpageURL = store.webURL` and `isEligibleForHandoff = true` | code review + manual (AC 23) |
| 18 | Tokens never leave by share: in token mode `settings.connect.guide.share` shares the token-variant command, which holds no token; Copy Token still uses `askAI.copySecret` (033b ACs 8–9) | unit |
| 19 | The guide is a `@Presents` child: dismissing it (close, swipe, or the app guide's open) drops the token and error and cancels an in-flight `createToken` with no extra reset code; reopening shows OAuth mode with expiry `Never` (033b AC 11) | unit |
| 20 | Screenshots, light + dark: `connect-list` (re-shot, Editors section), `connect-guide-codex` (diff), `connect-guide-codex-token`, `connect-guide-vibecli-token` (two-file diff), `connect-guide-vscode`; web `web-connect` at 320, 390, 1280 (unset + set), `design-review.py --mode web` passes. `connect-guide-codex-config` is retired | UI + QA renders |
| 21 | Diff fidelity, where the CLI is installed on the QA Mac (isolated dirs only: `CLAUDE_CONFIG_DIR`, `CODEX_HOME`, `PI_CODING_AGENT_DIR`, `VIBE_HOME` in the scratchpad; never the real files, never `~/Library`): run each table command against `https://la-carte.example/mcp` (Vibe OAuth with `--no-login`; token variants with `LA_CARTE_TOKEN` unset) and compare the written entry with the diff. Report each CLI as matched, differs (with the real hunk) or not installed. The architect updates the table if one differs | QA (report) |
| 22 | Nothing in this spec reads, uploads or posts a file: no new route, no request body on `/connect`; the app's only request stays `createToken` (033b AC 12) | pytest + unit |
| 23 | Left for the user: the checklist below | manual |

## Left for the user (Mac + iPhone, real server; about 10 minutes)
- [ ] `open 'claude://claude.ai/customize/connectors'` lands on Connectors in Claude Desktop.
- [ ] `open 'lechat://app/connections'` lands on Connectors in the Vibe Mac app; does `https://chat.mistral.ai/connections` work in Safari (if yes, the architect swaps it in)? Is the button "New connector" or "+ Add Connector"?
- [ ] "Add to VS Code" and "Add to Cursor" on `/connect` open the editor's install dialog, and sign-in completes (Cursor after fb2a5d3 is deployed).
- [ ] With the Connect screen open on the iPhone, the Mac shows a Handoff icon that opens `<PUBLIC>/connect`.
- [ ] Codex in the ChatGPT desktop app lists la-carte after `codex mcp add` and a restart.
- [ ] A connector added in the Vibe Mac app also shows on the phone; Vibe Desktop's Code sessions list a server added with `vibe mcp add`.
- [ ] Any diff AC 21 couldn't check (CLIs not installed): run the command, then compare the file with the diff.

## Screens & states
- App: `connect-list` (five sections). The guide for coding agents in OAuth mode (`connect-guide-codex`) and token
  mode (`connect-guide-codex-token`, `connect-guide-vibecli-token`), and for editors (`connect-guide-vscode`).
  The diff may need the large detent.
- Web: `web-connect` with `<details>` closed. Design-lead checks the open token sections on a local copy
  (`web-render.sh --file`, as 033c).
- QA notes: the editor and app links open other apps. QA checks only that they exist and their `href`s (pytest).
  Never paste a token in a test.

## TCA shape (iOS)
Replaces 033b's "TCA shape" (033b's token fields move into the child). Per the 033 code review: section grouping on
`ConnectApp`, a `@Presents` child for the guide, data-driven commands and diffs. Everything stays in the
`SettingsFeature` module: new files `ConnectGuideFeature.swift`, `ConnectApp.swift` (data + texts),
`ConnectGuideView.swift` (existing, now scoped to the child).
- **Data**:
  - `enum ConnectSection: CaseIterable { case apps, codingAgents, editors }` with `title`, `footer`, and
    `var apps: [ConnectApp]` (`ConnectApp.allCases.filter { $0.section == self }`).
  - `enum ConnectApp: String, CaseIterable, Identifiable, Sendable` with cases `claude, chatgpt, vibe, claudeCode,
    codex, pi, vibeCLI, vscode, cursor`, and `section`, `title`, `detail`, `steps(token: Bool)`, `note`,
    `buttonTitle`, `page: URL?` (apps only) and `cliName: String?` (coding agents, for token step 3).
  - `struct ConnectSetup: Equatable, Sendable { let command: String; let diff: String; let diffNote: String }` and
    `func setup(for mcpURL: URL, token: Bool) -> ConnectSetup?` (nil for apps, and for editors when `token`).
    The texts are **one string literal per client and mode, copied from the table**, with `<url>` (and, for
    editors, `<link>`) substituted once. No per-case string building.
  - `enum ConnectLinks` with `vscode(_ mcpURL: URL) -> String` and `cursor(_ mcpURL: URL) -> String` (the
    "Links" rules). The page computes the same in `site.py`.
- **Child `ConnectGuideFeature`** (`@Reducer`):
  - State (`@ObservableState`, `Equatable`): `let app: ConnectApp`, `let mcpURL: URL`, `var copied: Copied?`
    (`.command`, `.token`), `var token: String?`, `var isCreatingToken = false`, `var tokenError: String?`,
    `var tokenExpiry: TokenExpiry = .never`. Computed `setup` = `app.setup(for: mcpURL, token: token != nil)`.
  - Actions: `primaryButtonTapped` (apps: copy the URL, `openURL(page)`, then `dismiss()`, in that order in one
    effect; coding agents and editors: copy `setup.command`, "Copied" for 2 s), `closeButtonTapped` (`dismiss`),
    `tokenExpiryChanged(TokenExpiry)`, `createTokenButtonTapped`, `createTokenResponse(Result<String, any Error>)`,
    `copyTokenButtonTapped`, `copiedExpired`.
  - Dependencies: `askAI` (`copy`, `copySecret`), `openURL`, `continuousClock`, `apiClient` (`createToken` only),
    `dismiss`.
  - Dismissal (close, swipe, open) tears the child down: its state (token) goes and its effects are cancelled by
    the `ifLet`. That replaces 033b's manual reset in `guideDismissed`.
- **Parent `ConnectAIFeature`**: State `let mcpURL`, `let webURL`, `var urlCopied = false`,
  `@Presents var guide: ConnectGuideFeature.State?`. Actions `copyURLButtonTapped`, `appTapped(ConnectApp)`,
  `guide(PresentationAction<ConnectGuideFeature.Action>)`, `copiedExpired`.
  `.ifLet(\.$guide, action: \.guide) { ConnectGuideFeature() }`. No delegate actions: nothing flows back.
- **View**: `ConnectAIView` iterates `ConnectSection.allCases`, then the Open on Your Mac section (033c), and
  carries the Handoff `.userActivity` (decision 6). If Xcode asks for it, `NSUserActivityTypeBrowsingWeb` goes in
  `NSUserActivityTypes` in the app's Info.plist (tell design-lead, who owns `ios/Config/Info.plist`).
  `.sheet(item: $store.scope(state: \.guide, action: \.guide))`. `ConnectGuideView` branches on `app.section`:
  apps (033 layout), coding agents (steps, command, Copy Command, Share, "What it changes", note, token section),
  editors (the same without the token section). The diff is monospaced, selectable, wraps, never scrolls sideways.
- No logging of the child's state (033b decision 6): no `_printChanges`, no `Logger`.
- **Docs (this change)**: `docs/architecture.md`'s web-pages paragraph points to 033d's table and the new headers.
  The feature tree gains `ConnectGuideFeature`.

## API / MCP changes
- **No REST, MCP or OAuth change** beyond fb2a5d3 (DCR accepts Cursor's `cursor://` redirect). Push and deploy it
  before the Cursor check.
- Web (api-engineer, `connect-web`):
  - `connect.html`: Editors section, app links, `open` commands, diffs, privacy note; the config blocks are removed.
  - `site.py`: `page_values` gains `vscode_link`, `vscode_web_link`, `cursor_link` (the table's "Links") and
    `source_url` (`LA_CARTE_SOURCE_URL`, optional, `''` when unset). `PAGE_HEADERS["/connect"]` gains
    `Referrer-Policy` and `Permissions-Policy`.
  - `copy.js` is unchanged; only its deny-list test grows.
  - `test_site.py`: ACs 3, 5–7 (page side), 10–16, 22.
  - `docs/deploy.md` and `.env.example`: `LA_CARTE_SOURCE_URL` (optional, the public repo URL). The manager sets it
    in Dokploy.

## Accessibility identifiers
- iOS new: `settings.connect.app.vscode`, `settings.connect.app.cursor`, `settings.connect.guide.diff`,
  `settings.connect.guide.diffNote`.
- iOS removed (033b, never shipped): `settings.connect.guide.config`, `.configPath`, `.configText`, `.copyPath`,
  `.copyConfig`.
- iOS kept: 033's and 033b's other ids, 033c's `settings.connect.openOnMac`.
- Web element ids: `claude-open`, `vibe-open`, `claude-app-link`, `claude-web-link`, `vibe-app-link`,
  `vibe-web-link`, `chatgpt-web-link`, `vscode`, `cursor` (sections), `vscode-link`, `cursor-link`,
  `vscode-command`, `cursor-command`, `vscode-diff`, `cursor-diff`, `vscode-diff-note`, `cursor-diff-note`,
  `<slug>-diff`, `<slug>-token-diff`, `<slug>-diff-note`, `<slug>-token-diff-note` for the four CLIs,
  `privacy-note`. Removed: `<slug>-config-path`, `<slug>-config`, `<slug>-token-config`.

## Design notes (design-lead; one short pass on both surfaces)
- The diff is plain monospaced text in the code-block style (033c web, 033b app), **monochrome**: no red or green,
  no pink, no system blue, no extra spans (they would break the text-only rule). It isn't a copy target, so no
  Copy button and no `user-select: all`. "What it changes" is a quiet label in `--ink-secondary` / `.meta`.
- "Add to VS Code" / "Add to Cursor" and "Open in the Claude app" / "Open in the Vibe app": text links or
  bordered text buttons in ink, no vendor badges or logos (033 rule). The browser fallback sits on the same line.
- Privacy note: one `.meta`-size paragraph above the footer, no box.
- App: the Editors section looks like Coding Agents. The guide may open at the large detent when the diff is long.

## Implementation order
1. **design-lead**: the notes above, in this spec, before implementation (short; both surfaces).
2. **api-engineer** on `connect-web` (now): finish 033c's WIP (pastejacking test), merge `main` (fb2a5d3), then
   033d's web part. → code-reviewer → qa-validator (web ACs, renders).
3. **ios-engineer** on `connect-ai` after 033 merges: 033b + 033c's iOS row + 033d as one change, built to 033d's
   TCA shape (the child reducer from the start, no 033b intermediate). → code-reviewer → qa-validator (iOS ACs,
   AC 21).
4. **cicd-lead**: decision 9's Traefik check; with the manager, `LA_CARTE_SOURCE_URL` in Dokploy.
5. **The user**: the checklist. Then the architect updates any link or diff that failed.
Steps 2 and 3 run in parallel: they share only this table.

## Out of scope
- **A setup script** (backlog #78). If it ever ships: a static file in the repo, byte-identical for every server
  (URL as an argument). Pinned to a git tag or commit SHA, or an immutable GitHub release, with its SHA-256
  published on GitHub and on `/connect` (a pytest checks they match). Downloaded, checked (`shasum -a 256 -c`),
  readable (`less`), then run with `sh`. **Never `curl | sh`.** It re-runs itself under
  `sandbox-exec -p '(version 1)(allow default)(deny network*)'`, so it has no network. It reads only the one
  config file, prints a `diff -U3`, asks y/N on `/dev/tty`, backs up with `cp -p`, writes in place, and refuses
  JSONC, inline `mcp_servers` tables or an existing la-carte entry. It never touches `~/.claude.json`, never calls
  `python3`/`git` (they are install shims on macOS), and never runs the CLI's login. Under 200 lines of POSIX sh,
  with shellcheck in CI.
- A browser file picker or anything on the page that reads a local file (rejected: requirement 3).
- More editors and clients: LM Studio, Goose, opencode, Devin Desktop/Windsurf, Zed, Gemini/Antigravity CLI +
  Copilot CLI, Raycast + Warp (backlog #79, in that order).
- Claude Desktop's `claude_desktop_config.json` (stdio only) and `.mcpb` extensions; Claude plugins.
- QR codes; tokens on the web; OAuth device flow for headless machines (no CLI supports it for MCP).
- Prefilled connector forms (no app offers one; `connectorName=` prefill for Claude is unverified, later).
- Windows/Linux paths and Linux editors. Accessibility (VoiceOver, text size) tests: deferred until release.
