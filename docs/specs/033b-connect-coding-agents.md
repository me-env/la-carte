# 033b — Connect a coding agent (Claude Code, Codex, Pi, Vibe CLI)

Status: ready
Owners: design-lead (short note on the CLI sheet) → ios-engineer → code-reviewer → qa-validator
Amends: [033](033-connect-ai-app.md). Build it **after 033 merges**, on top of the `connect-ai` code; 033's build is
not changed mid-flight. Backlog #75. Updated 2026-11-30 with the user's decisions: Pi is pi.dev; tokens
default to no expiry, with 030d's picker; the public `/connect` page is spec 033c.
Amended by: [033d](033d-connect-on-mac.md) (2026-11-30): its "Source of truth" replaces this spec's commands, links
and config texts; the Config File disclosure becomes a change preview; Editors section; Handoff; /connect privacy rules.
Depends on: 033 (`ConnectAIFeature`), 030d (`apiClient.createToken`, 20-token limit message), 030b (OAuth + DCR,
loopback redirects on any port, already in `LaCarteClient.validate_redirect_uri`).
Design reference: docs/design/reference/03-detail-light.jpg (sheet), 04-list-dark.jpg (list rows); 030d's token
screen for the shown-once token.

## Goal
From the iPhone, the user gets La Carte into a terminal coding agent on their computer with one paste. Every
supported CLI signs in through the browser (OAuth), so the default needs no token. The app gives one command to
copy or share to the Mac, the config file and its path for people who prefer files, and a token in an env var
only for computers with no browser (SSH, CI). Its expiry defaults to Never (user decision 2026-11-30), with 030d's
picker to choose one. The same commands are on the public web page `/connect` ([033c](033c-connect-web-page.md)).

## User stories
- As the user, I open Codex in Connect an AI App, tap Copy Command on my iPhone, paste on my Mac (Universal
  Clipboard), and sign in to La Carte in the browser that opens. Codex can now use my deck.
- As the user, I tap Share and AirDrop the command to my Mac, or send it to myself in Messages or Notes.
- As the user with a config-file setup, I open "Config File", copy the file path and the snippet, and paste
  them on my Mac.
- As the user on a headless server, I tap "Create a Token for Codex" (it never expires unless I pick an expiry
  first). I copy the token once, put it in
  `LA_CARTE_TOKEN`, and run the token version of the command. My config file references the env var and never
  holds the token.

## Research (2026-11-30)
All four CLIs add a remote streamable-HTTP MCP server with one command. All four sign in with OAuth in the
browser and register dynamically (DCR, or CIMD where supported). All four can also read a bearer token from an
env var. None of them can be set up from a phone: each runs in a terminal, and its OAuth callback goes to
`localhost` on that computer. The realistic phone path is to copy on the iPhone, then paste on the Mac through
Universal Clipboard, or send it with AirDrop, Messages or Notes. For phone-only use, the Claude row (033) already
covers Claude Code cloud sessions, which reuse claude.ai connectors. Codex cloud does not use user-added remote
servers. "Unverified" means no official source states it, or it hasn't been run.

| CLI | OAuth (browser) | One-liner (OAuth) | Config file (macOS) | Token via env var |
|---|---|---|---|---|
| **Claude Code** | Yes: DCR/CIMD, loopback callback on a random port. `claude mcp login <name>` from the shell (or `/mcp` in a session) | `claude mcp add --transport http --scope user la-carte <url> && claude mcp login la-carte`. **The default scope is `local`** (this project only), so `--scope user` is needed (checked with `claude mcp add --help`, v2.1.332) | User and local scope live in `~/.claude.json`, which Claude Code manages. Project scope is `.mcp.json` in the project root, shared through git | `${VAR}` expands in `.mcp.json` `url`/`headers` (documented). `claude mcp add-json --scope user` with `${LA_CARTE_TOKEN}` in a header: expansion at user scope is **unverified** |
| **Codex CLI** | Yes. `codex mcp add --url` detects OAuth and opens the browser; `codex mcp login <name>` otherwise | `codex mcp add la-carte --url <url>` | `~/.codex/config.toml` `[mcp_servers.la-carte]` `url = …` (project: `.codex/config.toml` if trusted). No experimental flag since 0.77 (secondary sources) | `--bearer-token-env-var LA_CARTE_TOKEN` (in the source, not on the docs page) / `bearer_token_env_var = "LA_CARTE_TOKEN"` |
| **Pi** (pi.dev, Mario Zechner; repo `earendil-works/pi`, formerly `badlogic/pi-mono`) | Yes, built in (recent versions; MCP was left out at first): `pi mcp login <name>`, DCR when no `clientId` is set. `pi mcp add` does not sign in | `pi mcp add la-carte --url <url> && pi mcp login la-carte` | `~/.pi/agent/mcp.json`, `{"mcpServers": {"la-carte": {"url": …}}}` (project: `.pi/mcp.json`) | `--bearer-token-env-var LA_CARTE_TOKEN` (sends `Authorization: Bearer ${NAME}`); `${VAR}` in `headers` |
| **Vibe CLI** (Mistral `mistral-vibe`) | Yes: `vibe mcp add --url` starts sign-in on add unless `--header`/`--api-key-env` is given. Tokens go to the OS keyring; callback on `127.0.0.1:47823` | `vibe mcp add la-carte --url <url>` | `~/.vibe/config.toml` `[[mcp_servers]]` + `[mcp_servers.auth] type = "oauth"` | `[mcp_servers.auth] type = "static"`, `api_key_env`, `api_key_header = "Authorization"`, `api_key_format = "Bearer {token}"`. The CLI's `--api-key-env` header default is **undocumented**, so the token path uses the config |

Pasteboard (iOS 26):
- `UIPasteboard.setItems(_:options:)` takes `.expirationDate`; iOS removes the item at that time.
- `.localOnly` blocks Universal Clipboard. That would defeat the purpose here, so the copy uses an expiry and not
  `.localOnly`.
- macOS does not honour pasteboard expiry. A token that reaches the Mac stays there until something else is
  copied.
- `org.nspasteboard.ConcealedType` and `TransientType` are a cross-app convention. macOS 26 clipboard history skips
  items that carry them. Whether they survive Universal Clipboard is unverified; adding them costs nothing.
- Writing to the pasteboard never shows the iOS paste prompt.
- The share sheet's own Copy has no expiry, and Messages, Mail and Notes keep what they receive. So the share
  sheet is offered for commands and config, which hold no secret, and never for a token.

Sources:
- Claude Code: code.claude.com/docs/en/mcp (scopes, OAuth, `${VAR}` expansion, add-json, claude.ai connectors in
  Claude Code and cloud sessions); local `claude mcp --help` / `claude mcp add --help` (v2.1.332: default scope
  `local`, `login`, `--callback-port`).
- Codex: learn.chatgpt.com/docs/extend/mcp?surface=cli (developers.openai.com/codex/mcp redirects there);
  github.com/openai/codex/blob/main/codex-rs/cli/src/mcp_cmd.rs (`--bearer-token-env-var`, OAuth on add);
  github.com/openai/codex/pull/4317 (rmcp flag history, secondary); community.openai.com/t/custom-mcp-server-in-codex-web/1378356
  (cloud).
- Pi: docs.pi.dev/latest/mcp, docs.pi.dev/latest/cli; raw.githubusercontent.com/badlogic/pi-mono/main/packages/coding-agent/README.md
  (install, new package `@earendil-works/pi-coding-agent`); mariozechner.at/posts/2025-11-02-what-if-you-dont-need-mcp/
  (original stance); cdn.jsdelivr.net/gh/nicobailon/pi-mcp-adapter@main/README.md ("Pi 0.99 added MCP support of its
  own", the adapter's claim).
- Vibe CLI: docs.mistral.ai/vibe/code/cli/mcp-servers, docs.mistral.ai/vibe/code/cli/configuration.
- Pasteboard: developer.apple.com/documentation/uikit/uipasteboard/optionskey/expirationdate and …/localonly;
  developer.apple.com/forums/thread/748994 (macOS ignores expiry); nspasteboard.org;
  developer.apple.com/forums/thread/794798 (macOS 26 history skips concealed items); support.apple.com/102430
  (Universal Clipboard); developer.apple.com/documentation/uikit/uipastecontrol (prompt only on read).

Consequences:
- **The command is the main path**: one copy, one paste, then a browser sign-in. No token sits in any file. The
  config file is a secondary disclosure. The token is a fallback for computers with no browser.
- **Tokens only through env vars.** Every token variant references `LA_CARTE_TOKEN`; no command or config holds
  the literal. So the command and config can still be shared freely, and the token is copied once with an expiry.
- **No sign-in web page.** The Mac only needs a non-secret one-liner, which Universal Clipboard and AirDrop
  already carry. With OAuth nothing secret is involved, so a page behind sign-in would add a web session for no
  gain. A **public** page with the same commands, `/connect`, is spec [033c](033c-connect-web-page.md) (user
  decision 2026-11-30): it lets someone set up a Mac entirely in the Mac's browser.

## Decisions
1. **Two sections** on the Connect an AI App screen (amends 033 decision 3 and AC 4):
   - "Apps": Claude, ChatGPT, Vibe. They are unchanged, with the same rows, lines and footer.
   - "Coding Agents" (new, after Apps): Claude Code, Codex, Pi, Vibe CLI
     (`settings.connect.app.<id>`, ids `claudeCode`, `codex`, `pi`, `vibeCLI`). Each row's secondary `.meta`
     line names the maker, to tell the two Vibes and "Pi" apart: Claude Code "Anthropic", Codex "OpenAI", Pi
     "pi.dev", Vibe CLI "Mistral". Footer: "Run the command on your computer. It opens your browser to sign in
     to La Carte."
   - Claude Code moves from Apps to Coding Agents. Its 033 secondary line "Terminal" becomes "Anthropic".
2. **CLI guide sheet**: one layout for all four CLIs. It replaces 033's Claude Code guide and keeps its ids,
   medium + large detents and close button. From top to bottom:
   1. Steps (`settings.connect.guide.steps`).
   2. The command, monospaced `.meta`, selectable (`settings.connect.guide.command`).
   3. Primary button "Copy Command" (`settings.connect.guide.open`, as in 033). It reads "Copied" for 2 s and
      keeps the sheet up.
   4. A "Share" button (`settings.connect.guide.share`): a `ShareLink` with the command text, so it can go by
      AirDrop, Messages or Notes.
   5. A collapsed `DisclosureGroup` "Config File" (`settings.connect.guide.config`). Inside: the path, monospaced
      and selectable (`settings.connect.guide.configPath`), with a "Copy Path" button
      (`settings.connect.guide.copyPath`). Then the snippet, monospaced and selectable
      (`settings.connect.guide.configText`), with a "Copy Config" button (`settings.connect.guide.copyConfig`).
      Each button reads "Copied" for 2 s. Below them, a `.meta` line from the CLI's data (`configHint`).
   6. The `.meta` note.
   7. A last section headed "No browser on that computer?": an "Expires" picker (`settings.connect.guide.expiry`,
      030d's options `Never` | `30 days` | `90 days` | `1 year`, **default `Never`**), then a plain button
      "Create a Token for <CLI>" (`settings.connect.guide.createToken`).
3. **Exact text** (`<url>` = the connector URL, e.g. `https://la-carte.example/mcp`):

   **Claude Code**
   - Command: `claude mcp add --transport http --scope user la-carte <url> && claude mcp login la-carte`
   - Steps: 1. "Copy the command and run it in a terminal on your computer." 2. "Sign in to La Carte in the browser
     that opens."
   - Note: "Already added the Claude connector? Claude Code has it too."
   - Config path: `.mcp.json`. configHint: "In your project folder. Claude Code asks you to approve it, then type
     /mcp to sign in."
   - Config:
     ```json
     {
       "mcpServers": {
         "la-carte": { "type": "http", "url": "<url>" }
       }
     }
     ```
   **Codex**
   - Command: `codex mcp add la-carte --url <url>`
   - Steps: same two as Claude Code.
   - Note: "Codex in the cloud and in ChatGPT doesn't use this. It's for the Codex CLI and IDE extension."
   - Config path: `~/.codex/config.toml`. configHint: "Add it to the file, then run codex mcp login la-carte."
   - Config:
     ```toml
     [mcp_servers.la-carte]
     url = "<url>"
     ```
   **Pi**
   - Command: `pi mcp add la-carte --url <url> && pi mcp login la-carte`
   - Steps: same two.
   - Note: "Needs a recent Pi with built-in MCP. Update Pi if pi mcp isn't found."
   - Config path: `~/.pi/agent/mcp.json`. configHint: "If the file exists, add la-carte under mcpServers. Then run
     pi mcp login la-carte."
   - Config:
     ```json
     {
       "mcpServers": {
         "la-carte": { "url": "<url>" }
       }
     }
     ```
   **Vibe CLI**
   - Command: `vibe mcp add la-carte --url <url>`
   - Steps: same two.
   - Note: "This is Mistral's terminal agent. For Vibe on the web or phone, use Vibe under Apps."
   - Config path: `~/.vibe/config.toml`. configHint: "Add it at the end of the file, then type /mcp login
     la-carte in Vibe."
   - Config:
     ```toml
     [[mcp_servers]]
     name = "la-carte"
     transport = "streamable-http"
     url = "<url>"

     [mcp_servers.auth]
     type = "oauth"
     ```
4. **Token fallback** ("Create a Token for <CLI>"):
   - The button calls `apiClient.createToken(name: <CLI title>, expiresInDays: <picker days>)`, i.e.
     `POST /me/tokens {name: "Codex", scope: "deck", expires_in_days: null}` with the default `Never` (30, 90 or
     365 otherwise, as 030d). This is 030d's create call made inline: the name is the CLI's title ("Claude Code",
     "Codex", "Pi", "Vibe CLI"), the expiry is the picker. While the call runs, the button shows a `ProgressView`
     and the button and picker are disabled.
   - Why Never by default (user decision 2026-11-30): a coding agent on a server should keep working; an expiring
     token breaks it silently months later. The token is deck-scoped, shown once, never in a file (env var only),
     and revocable in Access Tokens, which lists it under the CLI's name.
   - Success puts the sheet in **token mode**:
     - The last section shows the token, monospaced (`settings.connect.guide.token`), and a "Copy Token" button
       (`settings.connect.guide.copyToken`, "Copied" for 2 s).
     - It also shows the `.meta` line "You won't see this token again. It never expires; revoke it in Access
       Tokens. Copies clear from this iPhone after 2 minutes." With an expiry, "It never expires" reads "It expires
       in 30 days" / "in 90 days" / "in 1 year".
     - The picker and the create button are gone.
   - In token mode the steps, command and config switch to the token variants below. Copy Command, Share and the
     config buttons copy or share those variants, and **none of them holds the token**. Token-mode steps (all
     CLIs):
     1. "On your computer, add export LA_CARTE_TOKEN= to ~/.zshrc and paste the token after the =."
     2. "Open a new terminal and run the command."
     3. "Added la-carte before? Remove it first: <cli> mcp remove la-carte." Here `<cli>` is `claude`, `codex`,
        `pi` or `vibe`.
   - Token-variant commands and configs:
     - Claude Code: command `claude mcp add-json --scope user la-carte '{"type":"http","url":"<url>","headers":{"Authorization":"Bearer ${LA_CARTE_TOKEN}"}}'`.
       Config `.mcp.json` gains `"headers": { "Authorization": "Bearer ${LA_CARTE_TOKEN}" }`.
     - Codex: command `codex mcp add la-carte --url <url> --bearer-token-env-var LA_CARTE_TOKEN`. Config adds
       `bearer_token_env_var = "LA_CARTE_TOKEN"`.
     - Pi: command `pi mcp add la-carte --url <url> --bearer-token-env-var LA_CARTE_TOKEN`. Config adds
       `"headers": { "Authorization": "Bearer ${LA_CARTE_TOKEN}" }`.
     - Vibe CLI: no documented one-liner (the `--api-key-env` header default is undocumented). The command
       appends the config with a quoted heredoc, so `$` and `{token}` stay literal:
       ```
       cat >> ~/.vibe/config.toml <<'EOF'
       <config>
       EOF
       ```
       where `<config>` is:
       ```toml
       [[mcp_servers]]
       name = "la-carte"
       transport = "streamable-http"
       url = "<url>"

       [mcp_servers.auth]
       type = "static"
       api_key_env = "LA_CARTE_TOKEN"
       api_key_header = "Authorization"
       api_key_format = "Bearer {token}"
       ```
   - Errors, in `.meta` under the button (`settings.connect.guide.error`): the 20-token 422 shows "You have 20
     tokens. Revoke one first." Anything else shows "Couldn't create the token. Try again." These are 030d's
     texts. Reuse its `TooManyTokens` check by moving it to an `APIError` extension in `APIClient` if it isn't
     reachable from `SettingsFeature`.
   - Dismissing the sheet clears the token from state and cancels an in-flight create. A token created anyway
     stays listed in Access Tokens. Reopening the guide starts in OAuth mode.
5. **Copying**:
   - The command, path and config hold no secret. They use the existing `askAI.copy`.
   - The **token** uses a new `AskAIClient.copySecret`. Its live value is
     `UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text, "org.nspasteboard.ConcealedType": Data(), "org.nspasteboard.TransientType": Data()]], options: [.expirationDate: .now + 120])`,
     **without** `.localOnly`, because Universal Clipboard to the Mac is the point.
   - The token is never offered to the share sheet.
   - 030d's `tokens.copy` switches to `copySecret` in this change: the same token, the same rule.
6. **Security**:
   - The token lives only in `ConnectAIFeature.State` while the sheet is up. It isn't stored or persisted, and the
     activity log (029) doesn't instrument this screen.
   - It is never logged: no `print`, `Logger` or `_printChanges` on this reducer, and error texts never include it.
   - The server never logs `Authorization` headers (030a).
   - Tokens are deck-scoped. They never expire unless the user picks an expiry; Access Tokens revokes them.
7. **No API change.** `POST /me/tokens` (030d) and OAuth/DCR (030b) already serve everything. The server already
   accepts loopback redirect URIs on any port (RFC 8252 §7.3, `LaCarteClient.validate_redirect_uri`), which
   Claude Code, Codex and Pi need because their callback ports are random.

## Acceptance criteria
Mock = `LA_CARTE_API=mock`, signed in (base `https://la-carte.example`, connector URL
`https://la-carte.example/mcp`). 033's ACs stay, except 4, 7 and 9, which these amend.

| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | The screen shows "Apps" (Claude, ChatGPT, Vibe) then "Coding Agents" (Claude Code, Codex, Pi, Vibe CLI) in that order, with decision 1's secondary lines and footer (amends 033 AC 4) | UI (light, dark) |
| 2 | Tapping each Coding Agents row presents `settings.connect.guide` with that CLI's title, steps, command, note and config, word for word as decision 3, with the mock URL filled in | unit (each `ConnectApp`'s data) + UI (Codex) |
| 3 | The Claude Code command is exactly `claude mcp add --transport http --scope user la-carte https://la-carte.example/mcp && claude mcp login la-carte` (amends 033 AC 7) | unit + UI |
| 4 | `settings.connect.guide.open` ("Copy Command") copies exactly the shown command with `askAI.copy`, reads "Copied" for 2 s, keeps the sheet up and opens nothing | unit (`TestClock`) + UI (title) |
| 5 | `settings.connect.guide.share` is a share link whose item is exactly the shown command | UI (exists, enabled); item checked by unit test on the `ConnectApp` data |
| 6 | `settings.connect.guide.config` starts collapsed. Opening it shows `configPath` and `configText`. `copyPath` and `copyConfig` copy exactly those strings with `askAI.copy` and read "Copied" for 2 s | unit + UI |
| 7 | `settings.connect.guide.expiry` shows `Never` when the guide opens. `settings.connect.guide.createToken` then sends `createToken(name: "Codex", expiresInDays: nil)` (each CLI: its title); with `90 days` picked it sends `expiresInDays: 90` (each option: 030d's days). It shows a progress state. On success `settings.connect.guide.token` shows the mock `lc_pat_mock…` value, the picker and create button are gone, the `.meta` line reads "It never expires" (or "It expires in 90 days"), and the steps, command and config are the token variants of decision 4 | unit + UI (Codex, default Never) |
| 8 | In token mode, no copied or shared string other than Copy Token's contains the token (checked for the command, config and share item of all four CLIs); each references `LA_CARTE_TOKEN` | unit |
| 9 | `settings.connect.guide.copyToken` calls `askAI.copySecret` with exactly the token (never `askAI.copy`) and reads "Copied" for 2 s. The live `copySecret` sets `.expirationDate` about 120 s ahead, sets no `.localOnly`, and adds the two nspasteboard marker types | unit (reducer) + code review (live value) |
| 10 | A 422 "At most 20 access tokens: revoke one first" shows "You have 20 tokens. Revoke one first." in `settings.connect.guide.error`; any other failure shows "Couldn't create the token. Try again."; the create button is enabled again | unit |
| 11 | Dismissing the sheet (close or swipe) clears the token and the error, resets the expiry to `Never`, and cancels an in-flight create. Reopening the same guide shows OAuth mode | unit |
| 12 | The screen sends only `createToken`, and only on that button (amends 033 AC 9) | unit |
| 13 | 030d's `tokens.copy` now calls `askAI.copySecret` | unit (030d test updated) |
| 14 | Screenshots, light + dark: `connect-list` (re-shot with both sections), `connect-guide-claudecode` (re-shot), `connect-guide-codex`, `connect-guide-codex-config` (disclosure open), `connect-guide-codex-token` (token mode) | UI |
| 15 | Left for the user (Mac, real server). On the iPhone, Copy Command for Claude Code, then paste on the Mac through Universal Clipboard. The command runs, the browser sign-in completes, and `claude mcp list` shows la-carte connected. The same check for Codex, Pi and Vibe CLI if installed. Token mode for one CLI: the token pastes on the Mac within 2 minutes and no longer pastes on the iPhone after 2 minutes. The Claude Code `add-json` variant expands `${LA_CARTE_TOKEN}` at user scope; if it doesn't, report it and the architect switches that variant to `.mcp.json` only | manual |

## Screens & states
- Connect an AI App: Apps + Coding Agents (`connect-list`).
- CLI guide sheet, OAuth mode (`connect-guide-codex`, `connect-guide-claudecode`), with the config open
  (`connect-guide-codex-config`, large detent if needed), and in token mode (`connect-guide-codex-token`). The
  progress and error states need no screenshots.
- QA note: Share opens the system share sheet. Check only that the button exists; the shared text is unit-tested.
  Don't paste the token anywhere in a test.

## TCA shape (iOS)
Everything stays inside `ConnectAIFeature` (`SettingsFeature` module): no new module, no child reducer. The sheet
now has a little logic (the token). That logic is four fields reset on open and dismiss, so a `@Presents` child
would be more code than it saves.
- `ConnectApp` gains `codex`, `pi`, `vibeCLI`. As 033, it is pure data:
  - `var isCodingAgent: Bool` (picks the section).
  - `var maker: String`, the row's secondary line for coding agents.
  - `func command(for mcpURL: URL, token: Bool) -> String?`: nil for the three apps.
  - `var configPath: String?`.
  - `func config(for mcpURL: URL, token: Bool) -> String?`.
  - `var configHint: String?`.
  - `var cliName: String?` (`claude`, `codex`, `pi`, `vibe`, used in token step 3).
  - `func steps(token: Bool) -> [String]`.
  - `title` doubles as the token name.
  - 033's `command(for:)` and `steps` become these.
- **State** additions: `var token: String?`, `var isCreatingToken = false`, `var tokenError: String?`,
  `var tokenExpiry: TokenExpiry = .never`. `Copied` gains `.path`, `.config`, `.token`. `appTapped` and
  `guideDismissed` reset the four new fields.
- **`TokenExpiry`**: 030d's `CreateTokenFeature.Expiry` (`never`, `days30`, `days90`, `year`, with `title` and
  `days`) moves to a `public enum TokenExpiry` in `AccessTokensFeature` (which `SettingsFeature` already depends
  on), used by both screens. No copy of the enum. The shown-once line's "It expires in …" uses the same titles
  ("30 days", "90 days", "1 year").
- **Actions** additions: `tokenExpiryChanged(TokenExpiry)` (the picker's binding; a plain action, the reducer has
  no other binding), `copyPathButtonTapped`, `copyConfigButtonTapped`, `createTokenButtonTapped`,
  `createTokenResponse(Result<String, any Error>)` (only the token value travels), `copyTokenButtonTapped`.
  `openButtonTapped` for a coding agent copies `command(for:token: state.token != nil)`.
- **Effects**: `createTokenButtonTapped` is `.cancellable(id: CancelID.createToken)`, and `guideDismissed`
  cancels it. Copies reuse the 033 `copy(_:as:)` helper; Copy Token takes the `copySecret` branch.
- **Dependencies**: + `apiClient` (`createToken` only). `askAI` gains `copySecret: @Sendable (String) -> Void`
  (live value in decision 5; test value unimplemented). The `AskAIClient` module imports
  `UniformTypeIdentifiers`.
- **View**: `ConnectGuideView` branches on `app.isCodingAgent` (CLI layout) vs app layout (033, unchanged).
  `ShareLink(item: command)`. `DisclosureGroup` with a view-local expanded flag: whether it's open is not
  domain state.
- Parent (`SettingsFeature`): unchanged.
- **Docs** (this change): none beyond this spec and the backlog. `docs/architecture.md` already lists
  `ConnectAIFeature (033)` under `SettingsFeature`.

## API / MCP changes
None (decision 7).

## Accessibility identifiers
New:
- Rows: `settings.connect.app.codex`, `settings.connect.app.pi`, `settings.connect.app.vibeCLI`.
- Guide sheet: `settings.connect.guide.share`, `settings.connect.guide.config`, `settings.connect.guide.configPath`,
  `settings.connect.guide.configText`, `settings.connect.guide.copyPath`, `settings.connect.guide.copyConfig`,
  `settings.connect.guide.expiry`, `settings.connect.guide.createToken`, `settings.connect.guide.token`, `settings.connect.guide.copyToken`,
  `settings.connect.guide.error`.

Kept from 033: `settings.connect.app.claudeCode`, `settings.connect.guide`, `settings.connect.guide.steps`,
`settings.connect.guide.command`, `settings.connect.guide.open`, `settings.connect.guide.close`.

## Design notes (for design-lead; one short pass)
- Same rules as 033: text only, no logos, native `Form`, system glass sheet, no pink, no system blue.
- The CLI sheet has several copy buttons. Only Copy Command is prominent (the 033 primary style). Share, Copy Path,
  Copy Config and Copy Token are plain ink text buttons, like 030d's `tokens.copy`. Share uses the
  `square.and.arrow.up` symbol with its label.
- Monospaced blocks wrap; they never scroll sideways. The config may need the large detent.
- "No browser on that computer?" is a quiet section header. The "Expires" picker is a native `Picker` row
  (menu style, as 030d's form). Token mode mirrors 030d's shown-once screen.

## Out of scope
- The `/connect` web page and the "Open on Your Mac" row: spec 033c. QR codes, Handoff/`NSUserActivity` to the
  Mac.
- Cursor and VS Code one-click links, Gemini CLI, other MCP clients (backlog #74, now without the Vibe CLI).
- Setup entirely on the phone (no CLI supports it). Detecting which CLIs are installed on the Mac.
- Project-scope (`-s project`) commands. Windows/Linux paths (the same `~` paths apply; the copy says "your computer").
- Writing to the Mac's files or shell profile for the user.
- Accessibility (VoiceOver, text size) tests: deferred until release.
