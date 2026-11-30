# 033 — Connect an AI app (Settings)

Status: ready
Owners: design-lead (notes below, short) → ios-engineer → code-reviewer → qa-validator
Depends on: 030b (OAuth + DCR on `/mcp`, deployed), 030c (Settings account section, build-time server URL).
Backlog #73.
Amended by: [033d](033d-connect-on-mac.md) (2026-11-30): its "Source of truth" replaces this spec's commands, links
and config texts; the Config File disclosure becomes a change preview; Editors section; Handoff; /connect privacy rules.
Design reference: docs/design/reference/04-list-dark.jpg (plain list rows), 03-detail-light.jpg (sheet); Settings →
Access Tokens (030d) for the pushed screen.

## Goal
The user lets Claude, ChatGPT, Vibe or Claude Code use their deck ("add these words to my deck") without reading
docs. Settings → "Connect an AI App" shows the deck's connector URL. It also lists one row per app. Each row shows
a short numbered guide, then copies the URL and opens that app's connector page. Sign-in is OAuth on our consent
page (030b/030g), so no token is involved.

## User stories
- As the user, I tap Claude, read three short steps, tap "Copy URL and Open Claude", paste the URL into "Add custom
  connector", sign in, and Claude can use my deck on the web, desktop and phone.
- As a developer, I copy a ready `claude mcp add …` command for Claude Code.

## Research (2026-11-30)
None of these clients has a deep link or URL scheme that opens "add connector" with the URL filled in. All of them
accept OAuth 2.1 with Dynamic Client Registration (DCR), which the API already serves (030b). The best we can do is
copy the URL, open the right page, and show the steps. "Unverified" means no official source says it.

| Client | Can add a remote MCP server | Where (UI path) | Page we open | Auth | Phone |
|---|---|---|---|---|---|
| **Claude** (claude.ai, Desktop, iOS) | Free (one custom connector), Pro, Max, Team/Enterprise (owners only) | Customize › Connectors › + › Add custom connector (Team/Enterprise: Organization settings › Connectors) | `https://claude.ai/customize/connectors` (direct web URL; no `?url=` prefill, no documented `claude://` path) | OAuth: "Register automatically" = DCR (also "Claude's published identity" = CIMD, own client id); a fixed "Request headers" bearer is also possible | Adding on mobile is "in beta"; web/Desktop is the main path. A connector added once belongs to the account and appears on iOS, Desktop and in Claude Code |
| **Claude Desktop** | Same connector as above (account-wide) | Same Connectors UI | (covered by the Claude row) | Same | — |
| **Claude Code** | Yes | `claude mcp add --transport http <name> <url>`, then `/mcp` (or `claude mcp login <name>`) to sign in | none (copy the command) | OAuth (DCR/CIMD, browser on loopback), or `--header "Authorization: Bearer …"` | — |
| **ChatGPT** | Business, Enterprise, Edu (admins or granted users). Plus / Pro: **unverified** (older docs: Developer mode; the current help page omits them) | `chatgpt.com/plugins` › + › Add custom MCP server; name, URL, auth, tick "I understand…", Create; then install the plugin. Legacy: Settings › Apps › Create. Connectors were renamed Apps, then Plugins (2026) | `https://chatgpt.com/plugins` (no prefill) | No auth, OAuth (static client, CIMD or **DCR**), or mixed; no static bearer documented | Creating is "web only". A created plugin then works in the app (**unverified**) |
| **Vibe** (Mistral; Le Chat until May 2026, spec 016) | Any account owner (Free, Pro, Student are admins of their own account); Team/Enterprise: an org admin | Side panel › Intelligence (some guides: Context) › Connectors › + Add Connector › Custom MCP Connector; name (no spaces or special characters), Server URL, Connect; then turn it on in a chat's tools | `https://chat.mistral.ai/chat/` (opens the app or the web, 016); no connectors URL found | No auth, bearer / basic, or **OAuth 2.1 with DCR** (detected automatically) | Adding from the app isn't documented (**unverified**) |
| Mistral Vibe CLI | Yes | `vibe mcp add <name> --url <url>` or `~/.vibe/config.toml` `[[mcp_servers]]` | — | OAuth or static key | Backlog #74 |

Sources:
- Claude: support.claude.com/en/articles/11175166-getting-started-with-custom-connectors-using-remote-mcp and
  support.claude.com/en/articles/11176164-use-connectors. Claude Code: code.claude.com/docs/en/mcp.
- ChatGPT: help.openai.com/en/articles/12584461 ("Connecting custom MCP servers in ChatGPT") and
  developers.openai.com/api/docs/guides/developer-mode.
- Vibe / Le Chat: docs.mistral.ai/le-chat/knowledge-integrations/connectors/mcp-connectors,
  help.mistral.ai/en/articles/393511-using-my-mcp-connectors-with-le-chat,
  help.mistral.ai/en/articles/682992-le-chat-is-now-vibe, mistral.ai/news/le-chat-mcp-connectors-memories,
  docs.mistral.ai/vibe/code/cli/mcp-servers.md.

Consequences for this spec:
- **No "Create a token for <app>"**: every listed client signs in with OAuth + DCR. A client that only takes a
  token can still use Settings → Access Tokens (030d). The footer says so (decision 6).
- **Claude Desktop needs no row**: the Claude connector is account-wide. Claude Code gets the connector from
  claude.ai too, but its row stays for people who use only the CLI.
- **The guide is always needed**, because nothing opens with the URL filled in. Rows open a guide sheet; the sheet's
  one button copies the URL and opens the page.

## Decisions
1. **Settings row**: a new section after Account holds one row, "Connect an AI App" (`settings.connect`, chevron,
   like Access Tokens). Its footer reads "Let Claude, ChatGPT or Vibe read and add cards in your deck." The row
   pushes `ConnectAIFeature`. It is shown only when `apiClient.baseURL()` isn't nil (it always has a value after
   030c; mock: `https://la-carte.example`).
2. **Connector URL** = `baseURL.appending(path: "mcp")`, shown exactly (no trailing slash): the protected-resource
   metadata's `resource` must equal what the user types (030b). Mock: `https://la-carte.example/mcp`.
3. **Screen** (`Form`, title "Connect an AI App", inline):
   - Section "Connector URL": the URL in monospaced `.body`, selectable (`settings.connect.url`), and a
     "Copy URL" button (`settings.connect.copyURL`). After a tap the button reads "Copied" for 2 s.
     Footer: "Paste it into any app that supports MCP connectors."
   - Section "Apps": four rows in this order: Claude, ChatGPT, Vibe, Claude Code
     (`settings.connect.app.<id>`, ids `claude`, `chatgpt`, `vibe`, `claudeCode`). Each row has the title and a
     `.meta` secondary line: Claude "Web, desktop and iPhone", ChatGPT "Web", Vibe "Web and app", Claude Code
     "Terminal". Tapping a row presents its guide sheet.
   - Footer of "Apps": "Each app asks you to sign in to La Carte. If an app asks for a token instead, create one in
     Access Tokens."
4. **Guide sheet** (`settings.connect.guide`, medium + large detents, title = the app name, a close button
   `settings.connect.guide.close`). It holds numbered steps (`settings.connect.guide.steps`), one button, and a
   `.meta` note. Exact text, where `<url>` is the connector URL:

   **Claude**: button "Copy URL and Open Claude" (`settings.connect.guide.open`) → `https://claude.ai/customize/connectors`
   1. Tap Copy URL and Open Claude.
   2. In Connectors, tap + and choose Add custom connector.
   3. Name it La Carte, paste the URL and tap Add.
   4. Tap Connect and sign in to La Carte.

   Note: "Add it once: it works in Claude on the web, desktop and iPhone, and in Claude Code. The free plan allows
   one custom connector. On Team and Enterprise plans, an owner adds it."

   **ChatGPT**: button "Copy URL and Open ChatGPT" → `https://chatgpt.com/plugins`
   1. Tap Copy URL and Open ChatGPT.
   2. Tap + and choose Add custom MCP server.
   3. Name it La Carte, paste the URL, choose OAuth and tap Create.
   4. Install the plugin and sign in to La Carte.

   Note: "ChatGPT adds MCP servers on the web, and not on every plan. On Business and Enterprise plans, an admin may
   need to allow it."

   **Vibe**: button "Copy URL and Open Vibe" → `https://chat.mistral.ai/chat/`
   1. Tap Copy URL and Open Vibe.
   2. Open the side panel, then Intelligence › Connectors.
   3. Tap Add Connector, choose Custom MCP Connector, name it LaCarte and paste the URL.
   4. Tap Connect, sign in to La Carte, then turn La Carte on in a chat's tools.

   Note: "If Vibe on your phone has no Connectors, do it at chat.mistral.ai on a computer."

   **Claude Code**: the command in monospaced `.meta`, selectable (`settings.connect.guide.command`):
   `claude mcp add --transport http la-carte <url>`. The button is "Copy Command" (`settings.connect.guide.open`)
   and reads "Copied" for 2 s; nothing opens.
   1. Run this command in a terminal.
   2. In Claude Code, type /mcp, choose la-carte and sign in.

   Note: "Already added the Claude connector? Claude Code has it too."
5. **Open**: the button copies the URL (`askAI.copy`, the pasteboard client 030d reuses), dismisses the sheet, then
   calls `openURL(page)`. The URL is a plain `https://` link with no `universalLinksOnly` option: the AI app
   opens it if it claims the path, otherwise Safari does. There is no "isn't installed" state, and the URL is on the
   pasteboard either way.
6. **No token flow, no API change.** Access Tokens (030d) stays the path for token-only clients, as the footer says.
   The footer doesn't link there, to avoid a second way into the same screen.
7. **No third-party logos**: rows are text only (design notes).

## Acceptance criteria
Mock = `LA_CARTE_API=mock`, signed in (base URL `https://la-carte.example`).

| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Settings shows "Connect an AI App" (`settings.connect`) in its own section after Account, with decision 1's footer; tapping it pushes the screen titled "Connect an AI App" | unit + UI (light, dark) |
| 2 | `settings.connect.url` shows exactly `https://la-carte.example/mcp` in mock; `ConnectAIFeature.State(baseURL:)` builds `<base>/mcp` with no double or trailing slash, both for a base with a trailing slash and one without | unit + UI |
| 3 | `settings.connect.copyURL` copies exactly the connector URL (recorded `askAI.copy`), its title becomes "Copied", then "Copy URL" again after 2 s | unit (`TestClock`) + UI (title) |
| 4 | The "Apps" section lists Claude, ChatGPT, Vibe, Claude Code in that order, with the secondary lines and footer of decision 3 | UI |
| 5 | Tapping `settings.connect.app.claude` (and each other row) presents `settings.connect.guide` with that app's title, steps and note, word for word as decision 4 | unit (state) + UI (Claude and Claude Code) |
| 6 | In the Claude, ChatGPT and Vibe guides, `settings.connect.guide.open` copies the connector URL, dismisses the sheet, and calls `openURL` with exactly `https://claude.ai/customize/connectors`, `https://chatgpt.com/plugins` or `https://chat.mistral.ai/chat/`. Copying happens before opening | unit |
| 7 | The Claude Code guide shows `claude mcp add --transport http la-carte https://la-carte.example/mcp` in `settings.connect.guide.command`. `settings.connect.guide.open` ("Copy Command") copies exactly that string, opens nothing, keeps the sheet up and reads "Copied" for 2 s | unit + UI |
| 8 | `settings.connect.guide.close` and a swipe down dismiss the sheet; nothing is copied or opened | unit + UI |
| 9 | The screen sends no API request | unit (no `apiClient` endpoint overridden besides `baseURL`) |
| 10 | Screenshots, light + dark: `settings-connect` (the Settings row), `connect-list`, `connect-guide-claude`, `connect-guide-claudecode` | UI |
| 11 | Left for the user (device, real server): on the iPhone, each Open lands on a page where the steps make sense (the Claude app or Safari, chatgpt.com in Safari or the app, Vibe). The user connects Claude (web) and Vibe end to end via the steps and the consent page, and asks each one to add a card | manual |

## Screens & states
- Settings: the new section with one row (`settings-connect`).
- Connect an AI App: the URL section and the Apps section (`connect-list`); the URL button after a copy reads "Copied"
  (no screenshot needed).
- Guide sheet, medium detent: Claude (`connect-guide-claude`), Claude Code with the command (`connect-guide-claudecode`).
  ChatGPT and Vibe use the same layout (no screenshots).

QA note: tapping Open in the simulator leaves the app for Safari. Tap it last in a test, or only check the guide;
the opened URL is unit-tested (AC 6).

## TCA shape (iOS)
- **Module**: `ConnectAIFeature` + `ConnectAIView` + `ConnectGuideView` are new files in the **`SettingsFeature`
  module**: no new target, the same pattern as `CreateTokenFeature` inside `AccessTokensFeature`. Its one parent is
  Settings and it adds no dependency.
- `enum ConnectApp: String, CaseIterable, Identifiable { case claude, chatgpt, vibe, claudeCode }`. It is pure data:
  `title`, `detail` (the row's secondary line), `steps: [String]`, `note`, `buttonTitle`, `page: URL?` (nil for
  Claude Code), and `command(for mcpURL: URL) -> String?` (non-nil only for Claude Code).
- **State** (`@ObservableState`, `Equatable`): `let mcpURL: URL`, `var guide: ConnectApp?`, `var copied: Copied?`
  (`enum Copied { case url, command }`). `init(baseURL: URL)`.
- **Actions**: `copyURLButtonTapped`, `appTapped(ConnectApp)`, `guideDismissed` (close button and swipe, via the
  sheet's `item` binding), `openButtonTapped`, `copiedExpired`.
  - `copyURLButtonTapped`: copy, `copied = .url`, start the 2 s expiry (`clock.sleep`, `CancelID.copied`,
    `cancelInFlight`).
  - `openButtonTapped`: guard `guide`. For Claude Code: copy the command, `copied = .command`, start the expiry.
    For the others: copy the URL, `guide = nil`, then `openURL(page)` in the effect, copy first.
  - `copiedExpired`: `copied = nil`.
- **Dependencies**: `askAI` (`copy` only), `openURL`, `continuousClock`.
- **Parent** (`SettingsFeature`): `@Presents var connect: ConnectAIFeature.State?`, actions `connectTapped` and
  `connect(PresentationAction<ConnectAIFeature.Action>)`, `.ifLet(\.$connect, action: \.connect)`.
  `connectTapped` reads `apiClient.baseURL()`; it never runs with nil, because the row is hidden then. A State
  `var showsConnect: Bool`, set from `baseURL()` in `onAppear`, drives that (no logic in the view). The view adds a
  second `.navigationDestination(item:)`, as for tokens. No delegate actions: nothing flows back.
- The guide is a plain `var guide: ConnectApp?` presented with `.sheet(item:)`. It isn't a `@Presents` child
  reducer because it has no logic of its own.
- **Docs** (in this change): `docs/architecture.md` feature tree now shows `ConnectAIFeature (033)` under
  `SettingsFeature`.

## API / MCP changes
None. `/mcp`, OAuth metadata, DCR (`/register`) and the consent page (030b, 030g) already serve every client above.

## Accessibility identifiers
`settings.connect` (Settings row), `settings.connect.url`, `settings.connect.copyURL`,
`settings.connect.app.claude`, `settings.connect.app.chatgpt`, `settings.connect.app.vibe`,
`settings.connect.app.claudeCode`, `settings.connect.guide` (sheet), `settings.connect.guide.steps`,
`settings.connect.guide.command`, `settings.connect.guide.open`, `settings.connect.guide.close`.

## Design notes (for design-lead; short pass before implementation)
- Native `Form` and system rows on `Theme.surface`, as the rest of Settings. No custom cells, no cards, and no
  pink: none of the five accent places apply.
- **Text only, no app logos.** Anthropic's, OpenAI's and Mistral's marks would each need their brand terms, and
  their guidelines are written for partners and integrations. The design-system rule for third-party artwork
  ("official files only, used as their owner's guidelines say") would need a check per company. App names as
  plain text are nominative use and enough. If design-lead wants logos later, that is a separate owner decision,
  like the Apple and Google buttons in 030g.
- App rows: title `.body` ink, detail `.meta` `secondaryInk`. The accessory is a chevron or none, because the row
  presents a sheet (design-lead's call; Apple's Settings uses none for sheet rows).
- The URL is monospaced and selectable, without truncation; it wraps if long. "Copy URL" is a plain ink text
  button in the same section, like 030d's `tokens.copy`.
- Guide sheet: system glass at the medium detent, with no `.presentationBackground` and no opaque row fills
  (design-system "Liquid Glass"). Steps are a numbered list in `.body`, the note in `.meta` `secondaryInk`, and the
  command monospaced. The primary button follows the sheet conventions design-lead set in 009b (likely
  `.buttonStyle(.glassProminent)` tinted ink, or a full-width bordered button). Avoid system blue.

## Out of scope
- Deep links that prefill the URL (no client offers one), and detecting installed apps (016 decision 1).
- Logos of the AI apps (design notes).
- "Create a token for <app>": no listed client needs one (research). Access Tokens (030d) stays as is.
- Mistral Vibe CLI, Cursor, VS Code (one-click install links), Gemini and other MCP clients: backlog #74.
- A QR code or AirDrop of the URL to a computer: only if users ask.
- Accessibility (VoiceOver, text size) tests: deferred until release.
