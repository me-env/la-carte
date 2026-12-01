import Vision
import XCTest

/// Specs 033, 033b, 033c (iOS row), 033d, 033e (OpenCode row): Settings → "Connect an AI App" against the mock deck
/// (`LA_CARTE_API=mock`, signed in, base `https://la-carte.example`). Texts are 033d's / 033e's "Source of truth"
/// with the mock URL. Pasteboard contents, `openURL` arguments, request bodies and "no other request" are unit tests
/// (`ConnectAIFeatureTests`, `ConnectGuideFeatureTests`, `ConnectTextsTests`); these check screens, navigation, labels
/// and timings.
final class ConnectAIUITests: SettingsTestCase {
  static let mcpURL = "https://la-carte.example/mcp"
  static let settingsFooter = "Let Claude, ChatGPT or Vibe read and add cards in your deck."
  static let urlFooter = "Paste it into any app that supports MCP connectors."
  static let openOnMacFooter =
    "Sends this setup page to your computer with AirDrop, Messages or Notes. It has every command and no token."

  struct Section {
    let title: String, footer: String, rows: [String]
  }

  /// 033d AC 1 (+ 033e AC 17: OpenCode after Codex).
  static let sections: [Section] = [
    Section(title: "Apps",
            footer: "Each app asks you to sign in to La Carte. If an app asks for a token instead, create one in "
              + "Access Tokens.",
            rows: ["claude", "chatgpt", "vibe"]),
    Section(title: "Coding Agents",
            footer: "Run the command on your computer. It opens your browser to sign in to La Carte.",
            rows: ["claudeCode", "codex", "opencode", "pi", "vibeCLI"]),
    Section(title: "Editors",
            footer: "Run the command on your Mac. The editor asks you to confirm, then to sign in to La Carte.",
            rows: ["vscode", "cursor"]),
  ]

  struct Guide {
    let id: String, title: String, detail: String, button: String, steps: [String], note: String?
    var command: String? = nil, diff: String? = nil, diffNote: String? = nil
  }

  static let oauthSteps = ["Copy the command and run it in a terminal on your computer.",
                           "Sign in to La Carte in the browser that opens."]

  /// Apps (033 steps; 033d notes and Vibe steps).
  static let apps: [Guide] = [
    Guide(id: "claude", title: "Claude", detail: "Web, desktop and iPhone", button: "Copy URL and Open Claude",
          steps: ["Tap Copy URL and Open Claude.",
                  "In Connectors, tap + and choose Add custom connector.",
                  "Name it La Carte, paste the URL and tap Add.",
                  "Tap Connect and sign in to La Carte."],
          note: "Add it once: it works in Claude on the web, desktop and iPhone, and in Claude Code. The free plan "
            + "allows one custom connector. On Team and Enterprise plans, an owner adds it."),
    Guide(id: "chatgpt", title: "ChatGPT", detail: "Web", button: "Copy URL and Open ChatGPT",
          steps: ["Tap Copy URL and Open ChatGPT.",
                  "Tap + and choose Add custom MCP server.",
                  "Name it La Carte, paste the URL, choose OAuth and tap Create.",
                  "Install the plugin and sign in to La Carte."],
          note: "ChatGPT adds MCP servers on the web only. On Business and Enterprise plans, an admin may need to "
            + "allow it. On Plus and Pro, ChatGPT can't add cards: use Codex, below."),
    Guide(id: "vibe", title: "Vibe", detail: "Web and app", button: "Copy URL and Open Vibe",
          steps: ["Tap Copy URL and Open Vibe.",
                  "Open Connectors in the sidebar.",
                  "Tap New connector, choose Custom MCP Connector, name it LaCarte and paste the URL.",
                  "Tap Connect, sign in to La Carte, then turn LaCarte on in a chat's tools."],
          note: "Add it once: it works in Vibe on the web, the Mac app and your phone. On a Team plan, an admin may "
            + "need to add it."),
  ]

  /// Coding agents, OAuth mode (033d table; OpenCode from 033e).
  static let agents: [Guide] = [
    Guide(id: "claudeCode", title: "Claude Code", detail: "Anthropic", button: "Copy Command", steps: oauthSteps,
          note: "Already added the Claude connector and signed in to Claude Code with the same account? Skip this: "
            + "Claude Code has it.",
          command: "claude mcp add --transport http --scope user la-carte https://la-carte.example/mcp ; "
            + "claude mcp login la-carte",
          diff: """
            --- ~/.claude.json
            +++ ~/.claude.json
            @@ "mcpServers" @@
            +  "la-carte": {
            +    "type": "http",
            +    "url": "https://la-carte.example/mcp"
            +  }
            """,
          diffNote: "Claude Code adds only this entry to ~/.claude.json, a file it manages. It keeps your sign-in "
            + "itself, not in this file."),
    Guide(id: "codex", title: "Codex", detail: "OpenAI", button: "Copy Command",
          steps: oauthSteps + ["Using the IDE extension or the ChatGPT desktop app? Restart it."],
          note: "Works in the Codex CLI, the Codex IDE extension and Codex in the ChatGPT desktop app. Codex in the "
            + "cloud doesn't use it.",
          command: "codex mcp add la-carte --url https://la-carte.example/mcp",
          diff: """
            --- ~/.codex/config.toml
            +++ ~/.codex/config.toml
            @@ new table @@
            +[mcp_servers.la-carte]
            +url = "https://la-carte.example/mcp"
            """,
          diffNote: "Codex adds only these lines to ~/.codex/config.toml and replaces an older la-carte entry. It "
            + "keeps your sign-in itself, not in this file."),
    Guide(id: "opencode", title: "OpenCode", detail: "Anomaly", button: "Copy Command", steps: oauthSteps,
          note: "For OpenCode 2. On OpenCode 1, leave out --global.",
          command: "opencode mcp add la-carte --global --url https://la-carte.example/mcp && "
            + "opencode mcp auth la-carte",
          diff: """
            --- ~/.config/opencode/opencode.json
            +++ ~/.config/opencode/opencode.json
            @@ "mcp" › "servers" @@
            +  "la-carte": {
            +    "type": "remote",
            +    "url": "https://la-carte.example/mcp"
            +  }
            """,
          diffNote: "OpenCode adds only this entry to ~/.config/opencode/opencode.json (opencode.jsonc if that is "
            + "the file you have) and replaces an older la-carte entry. It keeps your comments, and keeps your "
            + "sign-in itself, not in this file."),
    Guide(id: "pi", title: "Pi", detail: "pi.dev", button: "Copy Command", steps: oauthSteps,
          note: "Needs a recent Pi with built-in MCP. Update Pi if pi mcp isn't found.",
          command: "pi mcp add la-carte --url https://la-carte.example/mcp --description \"La Carte flashcard deck\" "
            + "; pi mcp login la-carte",
          diff: """
            --- ~/.pi/agent/mcp.json
            +++ ~/.pi/agent/mcp.json
            @@ "mcpServers" @@
            +  "la-carte": {
            +    "url": "https://la-carte.example/mcp",
            +    "description": "La Carte flashcard deck"
            +  }
            """,
          diffNote: "Pi adds only this entry to ~/.pi/agent/mcp.json and replaces an older la-carte entry. Signing "
            + "in saves your sign-in in ~/.pi/agent/mcp-auth.json."),
    Guide(id: "vibeCLI", title: "Vibe CLI", detail: "Mistral", button: "Copy Command", steps: oauthSteps,
          note: "Mistral's terminal agent; the Vibe Mac app's Code sessions share its settings. For Vibe chat, use "
            + "Vibe under Apps.",
          command: "vibe mcp add la-carte --url https://la-carte.example/mcp",
          diff: """
            --- ~/.vibe/config.toml
            +++ ~/.vibe/config.toml
            @@ end of file @@
            +[[mcp_servers]]
            +name = "la-carte"
            +transport = "streamable-http"
            +url = "https://la-carte.example/mcp"
            +
            +[mcp_servers.auth]
            +type = "oauth"
            +scopes = []
            """,
          diffNote: "Vibe adds this to ~/.vibe/config.toml and saves the file in its own format, so comments in it "
            + "aren't kept. It keeps your sign-in in the Keychain."),
  ]

  static let vscodeLink = "vscode:mcp/install?%7B%22name%22%3A%22la-carte%22%2C%22type%22%3A%22http%22%2C%22url%22"
    + "%3A%22https%3A%2F%2Fla-carte.example%2Fmcp%22%7D"
  static let cursorLink = "cursor://anysphere.cursor-deeplink/mcp/install?name=la-carte&config="
    + "eyJ1cmwiOiJodHRwczovL2xhLWNhcnRlLmV4YW1wbGUvbWNwIn0%3D"

  static let editors: [Guide] = [
    Guide(id: "vscode", title: "VS Code", detail: "Microsoft", button: "Copy Command",
          steps: ["Copy the command and run it in Terminal on your Mac.",
                  "VS Code shows La Carte: click Install, then sign in to La Carte when it asks."],
          note: "Needs VS Code with GitHub Copilot's agent mode.",
          command: "open '\(vscodeLink)'",
          diff: """
            --- ~/Library/Application Support/Code/User/mcp.json
            +++ ~/Library/Application Support/Code/User/mcp.json
            @@ "servers" @@
            +  "la-carte": {
            +    "type": "http",
            +    "url": "https://la-carte.example/mcp"
            +  }
            """,
          diffNote: "VS Code shows this server and asks before adding it to its mcp.json."),
    Guide(id: "cursor", title: "Cursor", detail: "Anysphere", button: "Copy Command",
          steps: ["Copy the command and run it in Terminal on your Mac.",
                  "Cursor shows La Carte: click Install, then Connect, and sign in to La Carte."],
          note: nil,
          command: "open '\(cursorLink)'",
          diff: """
            --- ~/.cursor/mcp.json
            +++ ~/.cursor/mcp.json
            @@ "mcpServers" @@
            +  "la-carte": {
            +    "url": "https://la-carte.example/mcp"
            +  }
            """,
          diffNote: "Cursor shows this server and asks before adding it to ~/.cursor/mcp.json."),
  ]

  static var allGuides: [Guide] { apps + agents + editors }

  /// 033b decision 4 token steps (Claude Code, Codex, Pi) and 033d's Vibe CLI ones.
  static let exportSteps = [
    "On your computer, add export LA_CARTE_TOKEN= to ~/.zshrc and paste the token after the =.",
    "Open a new terminal and run the command.",
    "Added la-carte before? Remove it first: codex mcp remove la-carte.",
  ]
  static let codexTokenCommand =
    "codex mcp add la-carte --url https://la-carte.example/mcp --bearer-token-env-var LA_CARTE_TOKEN"
  static let codexTokenDiff = """
    --- ~/.codex/config.toml
    +++ ~/.codex/config.toml
    @@ new table @@
    +[mcp_servers.la-carte]
    +url = "https://la-carte.example/mcp"
    +bearer_token_env_var = "LA_CARTE_TOKEN"
    """
  static let codexTokenDiffNote =
    "Codex adds only these lines to ~/.codex/config.toml. They name LA_CARTE_TOKEN, never the token."
  static let vibeTokenSteps = [
    "Copy the token, then run the command on your computer.",
    "Paste the token when it asks and press Return. It isn't shown.",
    "Added la-carte before? Remove it first: vibe mcp remove la-carte.",
  ]
  static let vibeTokenCommand = "mkdir -p ~/.vibe && touch ~/.vibe/.env && chmod 600 ~/.vibe/.env && printf "
    + "'Paste your La Carte token: ' && read -rs t && printf 'LA_CARTE_TOKEN=%s\\n' \"$t\" >> ~/.vibe/.env && "
    + "unset t && echo && vibe mcp add la-carte --url https://la-carte.example/mcp --api-key-env LA_CARTE_TOKEN"
  static let vibeTokenDiff = """
    --- ~/.vibe/config.toml
    +++ ~/.vibe/config.toml
    @@ end of file @@
    +[[mcp_servers]]
    +name = "la-carte"
    +transport = "streamable-http"
    +url = "https://la-carte.example/mcp"
    +
    +[mcp_servers.auth]
    +type = "static"
    +api_key_env = "LA_CARTE_TOKEN"
    --- ~/.vibe/.env
    +++ ~/.vibe/.env
    @@ end of file @@
    +LA_CARTE_TOKEN=<your token>
    """
  static let vibeTokenDiffNote = "Vibe saves config.toml in its own format, so comments in it aren't kept. The token "
    + "goes in ~/.vibe/.env, which only you can read."
  static let neverFootnote = "You won't see this token again. It never expires; revoke it in Access Tokens. Copies "
    + "clear from this iPhone after 2 minutes."
  static let removedConfigIds = ["config", "configPath", "configText", "copyPath", "copyConfig"]
    .map { "settings.connect.guide.\($0)" }

  // MARK: - 033d AC 1 (+ 033c AC 11, 033e AC 17), 033 AC 1–3, 5, 8; 033d AC 9: list, Copy URL, app guides, close

  // One test per appearance: both in one test took 7–10 min on CI (≈ 4× local), over the 10 min allowance (run
  // 46737257204).
  @MainActor
  func testConnectAI_listGuidesCopyAndClose_light() {
    checkListGuidesCopyAndClose(.light)
  }

  @MainActor
  func testConnectAI_listGuidesCopyAndClose_dark() {
    checkListGuidesCopyAndClose(.dark)
  }

  @MainActor
  private func checkListGuidesCopyAndClose(_ appearance: XCUIDevice.Appearance) {
    continueAfterFailure = true
    XCUIDevice.shared.appearance = appearance
    let app = launch(api: .mock)
    openConnect(app, appearance: appearance)

    // 033 AC 2: the URL exactly.
    let url = el(app, "settings.connect.url")
    XCTAssertTrue(url.waitFor(timeout: 5), "settings.connect.url missing")
    XCTAssertEqual(url.label, Self.mcpURL, "connector URL")
    XCTAssertTrue(staticText(app, Self.urlFooter).exists, "no URL footer '\(Self.urlFooter)'")
    snapshot("connect-list", appearance: appearance)

    // 033 AC 3: Copy URL → "Copied" → "Copy URL" after 2 s.
    assertCopiedFlash(el(app, "settings.connect.copyURL"), idle: "Copy URL",
                      snapshot: "connect-url-copied", appearance: appearance)

    // 033d AC 1: sections in order, rows in order with their detail lines, headers and footers; then Open on
    // Your Mac. Rows are checked pairwise after scrolling each into view (the list is taller than the screen).
    var previous: (id: String, element: XCUIElement)? = nil
    for section in Self.sections {
      for id in section.rows {
        let guide = Self.allGuides.first { $0.id == id }!
        let row = el(app, "settings.connect.app.\(id)")
        reveal(app, row)
        XCTAssertTrue(row.exists, "settings.connect.app.\(id) missing")
        note("row \(id): '\(row.label)'")
        XCTAssertTrue(row.label.hasPrefix(guide.title), "row \(id) '\(row.label)' isn't '\(guide.title)…'")
        XCTAssertTrue(row.label.contains(guide.detail), "row \(id) '\(row.label)' lacks '\(guide.detail)'")
        if let previous, previous.element.exists, previous.element.frame.height > 0 {
          XCTAssertGreaterThanOrEqual(row.frame.minY, previous.element.frame.maxY - 1,
                                      "row \(id) not after \(previous.id)")
        }
        previous = (id, row)
      }
      let header = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", section.title)).firstMatch
      XCTAssertTrue(header.exists, "no section header '\(section.title)'")
      let footer = staticText(app, section.footer)
      XCTAssertTrue(footer.exists, "no \(section.title) footer '\(section.footer)'")
      if let previous, footer.exists {
        XCTAssertGreaterThanOrEqual(footer.frame.minY, previous.element.frame.maxY - 1,
                                    "\(section.title) footer not under its last row")
      }
    }
    // The old Claude Code detail line is gone.
    XCTAssertFalse(el(app, "settings.connect.app.claudeCode").label.contains("Terminal"),
                   "Claude Code row still says Terminal")

    // 033c AC 11: Open on Your Mac, last, enabled, with its footer.
    let openOnMac = el(app, "settings.connect.openOnMac")
    reveal(app, openOnMac)
    XCTAssertTrue(openOnMac.exists, "settings.connect.openOnMac missing")
    XCTAssertTrue(openOnMac.label.contains("Open on Your Mac"), "openOnMac label '\(openOnMac.label)'")
    XCTAssertTrue(openOnMac.isEnabled, "Open on Your Mac disabled")
    if let previous {
      XCTAssertGreaterThanOrEqual(openOnMac.frame.minY, previous.element.frame.maxY - 1,
                                  "Open on Your Mac not after the Editors")
    }
    XCTAssertTrue(staticText(app, Self.openOnMacFooter).exists, "no Open on Your Mac footer")
    snapshot("connect-list-bottom", appearance: appearance)

    // 033 AC 5 / 033d AC 9: the app guides' title, steps, button and note; no command, diff or token section.
    // The app rows are at the top and the list is at its bottom: scroll up first.
    for guide in Self.apps {
      openGuide(app, guide, scrollUpFirst: true)
      assertGuide(app, guide)
      XCTAssertFalse(el(app, "settings.connect.guide.command").exists, "\(guide.id) shows a command")
      XCTAssertFalse(el(app, "settings.connect.guide.diff").exists, "\(guide.id) shows a diff")
      XCTAssertFalse(el(app, "settings.connect.guide.createToken").exists, "\(guide.id) shows a token section")
      if guide.id == "claude" { snapshot("connect-guide-claude", appearance: appearance) }
      if guide.id == "vibe" { snapshot("connect-guide-vibe", appearance: appearance) }
      // 033 AC 8: the close button dismisses; nothing opens.
      closeGuide(app, guide)
      XCTAssertEqual(app.state, .runningForeground, "closing \(guide.id) left the app")
    }

    // 033 AC 8: a swipe down dismisses too.
    openGuide(app, Self.apps[0])
    swipeSheetDown(app, from: sheetTitle(app, "Claude"))
    waitForAbsence(el(app, "settings.connect.guide"), "guide still up after a swipe down")
    XCTAssertEqual(app.state, .runningForeground, "the swipe left the app")
    XCTAssertTrue(sheetBar(app, "Connect an AI App").exists, "not back on Connect an AI App after the swipe")
    XCTAssertEqual(el(app, "settings.connect.copyURL").label, "Copy URL", "a dismissal copied the URL")
    app.terminate()
  }

  // MARK: - 033b ACs 2, 4, 5, 7; 033d ACs 4, 5, 7, 19; 033e AC 17: coding-agent guides, Copy Command, token mode
  // Split in four, each under the CI per-test allowance (CI runs ≈ 4× slower than local; light + dark in one test
  // reached the 10 min allowance in run 46737257204): Claude Code + Codex (Copy Command, Codex token mode), then
  // OpenCode, Pi and Vibe CLI (Vibe CLI token mode), each in light and in dark.

  @MainActor
  func testConnectAI_codingAgentGuidesAndToken_claudeCodeCodex_light() {
    checkCodingAgents(["claudeCode", "codex"], .light)
  }

  @MainActor
  func testConnectAI_codingAgentGuidesAndToken_claudeCodeCodex_dark() {
    checkCodingAgents(["claudeCode", "codex"], .dark)
  }

  @MainActor
  func testConnectAI_codingAgentGuidesAndToken_openCodePiVibeCLI_light() {
    checkCodingAgents(["opencode", "pi", "vibeCLI"], .light)
  }

  @MainActor
  func testConnectAI_codingAgentGuidesAndToken_openCodePiVibeCLI_dark() {
    checkCodingAgents(["opencode", "pi", "vibeCLI"], .dark)
  }

  @MainActor
  private func checkCodingAgents(_ ids: [String], _ appearance: XCUIDevice.Appearance) {
    // Stop at the first failure: each attempt takes minutes on CI, and a retry starts over anyway.
    continueAfterFailure = false
    XCUIDevice.shared.appearance = appearance
    let app = launch(api: .mock)
    openConnect(app, appearance: appearance)

    // Every coding agent: title, OAuth steps, command, diff, diff note, note, Share, Copy Command; no config UI;
    // the token section with expiry "Never".
    for guide in Self.agents where ids.contains(guide.id) {
      openGuide(app, guide)
      expandGuide(app, guide)
      assertGuide(app, guide)
      assertSetup(app, guide, command: guide.command!, diff: guide.diff!, diffNote: guide.diffNote!)
      if guide.id == "codex" { snapshot("connect-guide-codex", appearance: appearance) }
      if guide.id == "claudeCode" { snapshot("connect-guide-claudecode", appearance: appearance) }
      let expiry = el(app, "settings.connect.guide.expiry")
      scrollIntoView(app, el(app, "settings.connect.guide.createToken"))
      XCTAssertTrue(expiry.waitFor(timeout: 5), "\(guide.id): settings.connect.guide.expiry missing")
      XCTAssertTrue(expiry.label.contains("Never") || (expiry.value as? String ?? "").contains("Never"),
                    "\(guide.id): expiry isn't Never: '\(expiry.label)' / '\(expiry.value ?? "")'")
      let create = el(app, "settings.connect.guide.createToken")
      XCTAssertEqual(create.label, "Create a Token for \(guide.title)", "\(guide.id) create button")
      XCTAssertTrue(staticText(app, "No browser on that computer?").exists, "\(guide.id): no token header")
      if guide.id == "codex" { snapshot("connect-guide-codex-bottom", appearance: appearance) }

      if guide.id == "codex" {
        // 033b AC 4: Copy Command → Copied, sheet stays, nothing opens, back after 2 s.
        scrollBackIntoView(app, el(app, "settings.connect.guide.open"))
        assertCopiedFlash(el(app, "settings.connect.guide.open"), idle: "Copy Command")
        XCTAssertTrue(el(app, "settings.connect.guide").exists, "guide gone after Copy Command")
        XCTAssertEqual(app.state, .runningForeground, "Copy Command left the app")

        // 033b AC 7 / 033d AC 4: create a token (default Never) → token mode.
        scrollIntoView(app, create)
        create.tap()
        let token = el(app, "settings.connect.guide.token")
        XCTAssertTrue(token.waitFor(timeout: 10), "codex: no token after Create")
        XCTAssertTrue(token.label.hasPrefix("lc_pat_mock"), "token '\(token.label)'")
        let tokenValue = token.label
        XCTAssertFalse(el(app, "settings.connect.guide.expiry").exists, "picker still shown in token mode")
        XCTAssertFalse(el(app, "settings.connect.guide.createToken").exists, "create still shown in token mode")
        XCTAssertTrue(el(app, "settings.connect.guide.copyToken").exists, "no Copy Token")
        XCTAssertEqual(el(app, "settings.connect.guide.copyToken").label, "Copy Token")
        XCTAssertTrue(staticText(app, Self.neverFootnote).exists, "no 'It never expires' footnote")
        scrollBackIntoView(app, el(app, "settings.connect.guide.steps"))
        XCTAssertEqual(stepLines(app), Self.exportSteps, "codex token steps")
        assertSetup(app, guide, command: Self.codexTokenCommand, diff: Self.codexTokenDiff,
                    diffNote: Self.codexTokenDiffNote, token: tokenValue)
        snapshot("connect-guide-codex-token", appearance: appearance)
        scrollFullyIntoView(app, el(app, "settings.connect.guide.copyToken"))
        snapshot("connect-guide-codex-token-bottom", appearance: appearance)
        // Copy Token → Copied for 2 s (pasteboard content and copySecret are the unit test's).
        assertCopiedFlash(el(app, "settings.connect.guide.copyToken"), idle: "Copy Token")

        // 033d AC 19: closing drops the token; reopening shows OAuth mode with expiry Never.
        closeGuide(app, guide)
        openGuide(app, guide)
        XCTAssertFalse(el(app, "settings.connect.guide.token").exists, "token survived closing the guide")
        XCTAssertEqual(el(app, "settings.connect.guide.command").label, guide.command, "reopened not in OAuth mode")
        scrollIntoView(app, el(app, "settings.connect.guide.createToken"))
        let reopened = el(app, "settings.connect.guide.expiry")
        XCTAssertTrue(reopened.label.contains("Never") || (reopened.value as? String ?? "").contains("Never"),
                      "reopened expiry isn't Never: '\(reopened.label)'")
      }

      if guide.id == "vibeCLI" {
        // 033d AC 4: the two-file token diff with `<your token>`, never the token.
        let create = el(app, "settings.connect.guide.createToken")
        create.tap()
        let token = el(app, "settings.connect.guide.token")
        XCTAssertTrue(token.waitFor(timeout: 10), "vibeCLI: no token after Create")
        let tokenValue = token.label
        scrollBackIntoView(app, el(app, "settings.connect.guide.steps"))
        XCTAssertEqual(stepLines(app), Self.vibeTokenSteps, "vibeCLI token steps")
        assertSetup(app, guide, command: Self.vibeTokenCommand, diff: Self.vibeTokenDiff,
                    diffNote: Self.vibeTokenDiffNote, token: tokenValue)
        scrollIntoView(app, el(app, "settings.connect.guide.diff"), maxSwipes: 2)
        snapshot("connect-guide-vibecli-token", appearance: appearance)
        scrollFullyIntoView(app, el(app, "settings.connect.guide.copyToken"))
        snapshot("connect-guide-vibecli-token-bottom", appearance: appearance)
      }
      closeGuide(app, guide)
    }
    app.terminate()
  }

  // MARK: - 033d AC 8: editors (VS Code, Cursor): command, Copy Command, Share, diff, note; no token section

  @MainActor
  func testConnectAI_editorGuides() {
    continueAfterFailure = true
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      openConnect(app, appearance: appearance)
      for guide in Self.editors {
        openGuide(app, guide)
        expandGuide(app, guide)
        assertGuide(app, guide)
        assertSetup(app, guide, command: guide.command!, diff: guide.diff!, diffNote: guide.diffNote!)
        XCTAssertFalse(el(app, "settings.connect.guide.expiry").exists, "\(guide.id) has an expiry picker")
        XCTAssertFalse(el(app, "settings.connect.guide.createToken").exists, "\(guide.id) has a token button")
        XCTAssertFalse(staticText(app, "No browser on that computer?").exists, "\(guide.id) has a token section")
        if guide.id == "vscode" {
          snapshot("connect-guide-vscode", appearance: appearance)
          assertCopiedFlash(el(app, "settings.connect.guide.open"), idle: "Copy Command")
          XCTAssertTrue(el(app, "settings.connect.guide").exists, "guide gone after Copy Command")
          XCTAssertEqual(app.state, .runningForeground, "Copy Command left the app (opened the link?)")
        }
        if guide.id == "cursor" { snapshot("connect-guide-cursor", appearance: appearance) }
        closeGuide(app, guide)
      }
      app.terminate()
    }
  }

  // MARK: - 033 AC 6 (UI side): Open dismisses the sheet and leaves for the app's page (Safari in the simulator)

  @MainActor
  func testConnectAI_openLeavesForPage() {
    continueAfterFailure = true
    XCUIDevice.shared.appearance = .light
    let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
    let app = launch(api: .mock)
    openDeck(app)
    openSettings(app)
    let row = el(app, "settings.connect")
    XCTAssertTrue(row.waitFor(timeout: 5), "settings.connect missing")
    scrollIntoView(app, row)
    row.tap()
    XCTAssertTrue(sheetBar(app, "Connect an AI App").waitFor(timeout: 5), "Connect an AI App not pushed")

    for (guide, host) in zip(Self.apps, ["claude.ai", "chatgpt.com", "chat.mistral.ai"]) {
      openGuide(app, guide)
      el(app, "settings.connect.guide.open").tap()
      let left = safari.wait(for: .runningForeground, timeout: 20)
      XCTAssertTrue(left, "\(guide.id): Open didn't bring Safari (or the app) to the front")
      if left {
        // Safari's address bar shows the host once the new page's navigation starts.
        let address = safari.descendants(matching: .any).matching(
          NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", host, host)).firstMatch
        XCTAssertTrue(address.waitFor(timeout: 15), "\(guide.id): Safari never shows \(host)")
        note("\(guide.id): Safari shows '\(address.exists ? address.label : "<none>")' (expected host \(host))")
        snapshot("connect-open-\(guide.id)", appearance: .light)
      }
      app.activate()
      XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "La Carte not back in front")
      XCTAssertFalse(el(app, "settings.connect.guide").exists, "\(guide.id): guide still up after Open")
      XCTAssertTrue(sheetBar(app, "Connect an AI App").waitFor(timeout: 5),
                    "\(guide.id): not on Connect an AI App after Open")
    }
    safari.terminate()
  }

  // MARK: - Helpers

  /// Settings (033 AC 1: own section after Account, footer) → Connect an AI App.
  @MainActor
  private func openConnect(_ app: XCUIApplication, appearance: XCUIDevice.Appearance) {
    openDeck(app)
    openSettings(app)
    let row = el(app, "settings.connect")
    XCTAssertTrue(row.waitFor(timeout: 5), "settings.connect missing")
    scrollIntoView(app, row)
    XCTAssertTrue(row.label.contains("Connect an AI App"), "settings.connect label '\(row.label)'")
    let signOut = el(app, "settings.signOut")
    XCTAssertGreaterThan(row.frame.minY, signOut.frame.maxY, "Connect row not after the Account section")
    XCTAssertTrue(staticText(app, Self.settingsFooter).exists, "no Settings footer '\(Self.settingsFooter)'")
    row.tap()
    XCTAssertTrue(sheetBar(app, "Connect an AI App").waitFor(timeout: 5), "Connect an AI App not pushed")
  }

  /// A static text with exactly this label (a query string over 128 characters throws: use a predicate).
  @MainActor
  private func staticText(_ app: XCUIApplication, _ label: String) -> XCUIElement {
    app.staticTexts.matching(NSPredicate(format: "label == %@", label)).firstMatch
  }

  /// Taps `button` (labelled `idle`): "Copied" shows right after the tap, then the label is back to `idle`, never
  /// sooner than 2 s after the tap (1.9 s floor for clock skew) and within 30 s. "Copied" is read from screenshots
  /// taken as soon as the tap returns (text recognition in the button's frame; 8 shots over ≈ 1 s, since the label
  /// crossfades), not from the accessibility tree: on CI one tree query can outlast the 2 s "Copied" (runs
  /// 46619299226, 46664871674: the first read already saw `idle`). Runner latency only lengthens the measured hold,
  /// so no upper bound tighter than the wait. The exact 2 s is a TestClock test.
  @MainActor
  private func assertCopiedFlash(_ button: XCUIElement, idle: String, snapshot name: String? = nil,
                                 appearance: XCUIDevice.Appearance = .light,
                                 file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(button.label, idle, "before the tap", file: file, line: line)
    let tappedAt = Date()
    button.tap()
    // Screenshots straight after the tap (no accessibility query), read afterwards: the label crossfades, so the
    // first one can catch both words.
    var shots: [(at: TimeInterval, shot: XCUIScreenshot)] = []
    for _ in 0..<8 {
      shots.append((Date().timeIntervalSince(tappedAt), XCUIScreen.main.screenshot()))
      Thread.sleep(forTimeInterval: 0.1)
    }
    let frame = button.frame  // after the tap: tapping scrolls a button at the screen's edge into view
    let reads = shots.map { (at: $0.at, shot: $0.shot, text: recognizedText(in: $0.shot, frame: frame)) }
    note("\(idle) after the tap: " + reads.map { String(format: "%.1f s '%@'", $0.at, $0.text) }.joined(separator: ", "))
    let copied = reads.first { $0.text.contains("Copied") && !$0.text.contains("Copy") }
    XCTAssertNotNil(copied, "\(idle): no 'Copied' on screen after the tap in \(frame) (read \(reads.map(\.text)))",
                    file: file, line: line)
    guard copied != nil else { return }  // no 30 s wait for a revert that can't be timed
    if let name {
      let attachment = XCTAttachment(screenshot: (copied ?? reads[0]).shot)
      attachment.name = "\(name)-\(appearance == .dark ? "dark" : "light")"
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    waitForLabel(button, idle, timeout: 30, file: file, line: line)
    let held = Date().timeIntervalSince(tappedAt)
    note("\(idle): back \(String(format: "%.1f", held)) s after the tap (2 s + runner latency)")
    XCTAssertGreaterThanOrEqual(held, 1.9, "\(idle): Copied reverted after \(held) s, before 2 s", file: file, line: line)
  }

  /// The text Vision reads in `frame` (points) of a screenshot, lines joined with spaces.
  @MainActor
  private func recognizedText(in shot: XCUIScreenshot, frame: CGRect) -> String {
    let image = shot.image
    let scale = image.scale
    let pixels = frame.insetBy(dx: -4, dy: -4)
      .applying(CGAffineTransform(scaleX: scale, y: scale)).integral
    guard let crop = image.cgImage?.cropping(to: pixels) else { return "<no crop>" }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    do {
      try VNImageRequestHandler(cgImage: crop).perform([request])
    } catch {
      return "<Vision error: \(error)>"
    }
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
  }

  /// `scrollIntoView` stops once the element is hittable, which is as soon as its centre is on screen: a button at
  /// the sheet's bottom edge then sits half under the home indicator, where the Vision read of its label sees nothing
  /// (CI run 46712499360, Copy Token). This scrolls on until the whole frame is 80 pt clear of the screen's bottom.
  @MainActor
  private func scrollFullyIntoView(_ app: XCUIApplication, _ element: XCUIElement) {
    scrollIntoView(app, element)
    let bottom = app.windows.firstMatch.frame.maxY - 80
    var swipes = 0
    while element.frame.maxY > bottom, swipes < 3 {
      let window = app.windows.firstMatch
      window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
      swipes += 1
    }
    XCTAssertLessThanOrEqual(element.frame.maxY, bottom, "\(element.identifier) still at the screen's bottom edge")
  }

  @MainActor
  private func openGuide(_ app: XCUIApplication, _ guide: Guide, scrollUpFirst: Bool = false,
                         file: StaticString = #filePath, line: UInt = #line) {
    let row = el(app, "settings.connect.app.\(guide.id)")
    reveal(app, row, scrollUpFirst: scrollUpFirst)
    XCTAssertTrue(row.exists, "settings.connect.app.\(guide.id) missing", file: file, line: line)
    row.tap()
    XCTAssertTrue(el(app, "settings.connect.guide").waitFor(timeout: 5), "settings.connect.guide missing for \(guide.id)",
                  file: file, line: line)
    waitForSheet(app, guide.title, file: file, line: line)
  }

  /// The list is lazy: rows off screen don't exist. Scrolls down, then back up (`scrollUpFirst`: up, then down),
  /// until `element` is hittable.
  @MainActor
  private func reveal(_ app: XCUIApplication, _ element: XCUIElement, scrollUpFirst: Bool = false) {
    if element.waitFor(timeout: 2), element.isHittable { return }
    if scrollUpFirst {
      scrollBackIntoView(app, element, maxSwipes: 6)
      if element.exists, element.isHittable { return }
      scrollIntoView(app, element, maxSwipes: 4)
    } else {
      scrollIntoView(app, element, maxSwipes: 4)
      if element.exists, element.isHittable { return }
      scrollBackIntoView(app, element, maxSwipes: 6)
    }
  }

  /// Drags the guide sheet from its title to the top: the large detent (033d: the diff may need it).
  @MainActor
  private func expandGuide(_ app: XCUIApplication, _ guide: Guide) {
    let title = sheetTitle(app, guide.title)
    guard title.waitFor(timeout: 5) else { return note("\(guide.id): no sheet title to drag") }
    let window = app.windows.firstMatch
    let before = title.frame.minY
    title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)))
    _ = poll(timeout: 3) { title.frame.minY < before - 50 }
    note("\(guide.id): sheet title y \(Int(before)) → \(Int(title.frame.minY))")
  }

  @MainActor
  private func closeGuide(_ app: XCUIApplication, _ guide: Guide, file: StaticString = #filePath, line: UInt = #line) {
    let close = el(app, "settings.connect.guide.close")
    XCTAssertTrue(close.waitFor(timeout: 5), "settings.connect.guide.close missing", file: file, line: line)
    close.tap()
    waitForAbsence(el(app, "settings.connect.guide"), "\(guide.id) guide still up after close", file: file, line: line)
    XCTAssertTrue(sheetBar(app, "Connect an AI App").waitFor(timeout: 5), "not back on Connect an AI App",
                  file: file, line: line)
  }

  @MainActor
  private func stepLines(_ app: XCUIApplication) -> [String] {
    el(app, "settings.connect.guide.steps").staticTexts.allElementsBoundByIndex.map(\.label)
      .filter { $0.range(of: #"^\d+\.$"#, options: .regularExpression) == nil }
  }

  @MainActor
  private func assertGuide(_ app: XCUIApplication, _ guide: Guide, file: StaticString = #filePath, line: UInt = #line) {
    let steps = el(app, "settings.connect.guide.steps")
    XCTAssertTrue(steps.waitFor(timeout: 5), "settings.connect.guide.steps missing", file: file, line: line)
    let texts = steps.staticTexts.allElementsBoundByIndex.map(\.label)
    note("\(guide.id) steps: \(texts)")
    let numbers = texts.filter { $0.range(of: #"^\d+\.$"#, options: .regularExpression) != nil }
    XCTAssertEqual(stepLines(app), guide.steps, "\(guide.id) steps", file: file, line: line)
    XCTAssertEqual(numbers, (1...guide.steps.count).map { "\($0)." }, "\(guide.id) step numbers", file: file, line: line)
    XCTAssertEqual(el(app, "settings.connect.guide.open").label, guide.button, "\(guide.id) button",
                   file: file, line: line)
    if let text = guide.note {
      XCTAssertTrue(staticText(app, text).exists, "\(guide.id) note missing: '\(text)'", file: file, line: line)
    }
  }

  /// The command, Share, "What it changes", the diff and its note (033d AC 4, 7, 8); none holds `token`.
  @MainActor
  private func assertSetup(_ app: XCUIApplication, _ guide: Guide, command: String, diff: String, diffNote: String,
                           token: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
    let commandText = el(app, "settings.connect.guide.command")
    XCTAssertTrue(commandText.waitFor(timeout: 5), "\(guide.id): no command", file: file, line: line)
    XCTAssertEqual(commandText.label, command, "\(guide.id) command", file: file, line: line)
    let share = el(app, "settings.connect.guide.share")
    XCTAssertTrue(share.exists, "\(guide.id): no Share", file: file, line: line)
    XCTAssertTrue(share.isEnabled, "\(guide.id): Share disabled", file: file, line: line)
    XCTAssertTrue(share.label.contains("Share"), "\(guide.id): Share label '\(share.label)'", file: file, line: line)
    XCTAssertTrue(staticText(app, "What it changes").exists, "\(guide.id): no 'What it changes'", file: file, line: line)
    let diffText = el(app, "settings.connect.guide.diff")
    XCTAssertTrue(diffText.exists, "\(guide.id): no diff", file: file, line: line)
    XCTAssertEqual(diffText.label, diff, "\(guide.id) diff", file: file, line: line)
    let noteText = el(app, "settings.connect.guide.diffNote")
    XCTAssertTrue(noteText.exists, "\(guide.id): no diff note", file: file, line: line)
    XCTAssertEqual(noteText.label, diffNote, "\(guide.id) diff note", file: file, line: line)
    if share.exists, diffText.exists, noteText.exists, commandText.exists {
      XCTAssertLessThan(commandText.frame.maxY, diffText.frame.minY, "\(guide.id): diff not under the command",
                        file: file, line: line)
      XCTAssertLessThan(diffText.frame.maxY, noteText.frame.minY + 1, "\(guide.id): note not under the diff",
                        file: file, line: line)
    }
    for id in Self.removedConfigIds {
      XCTAssertFalse(el(app, id).exists, "\(guide.id): \(id) still present (033d AC 7)", file: file, line: line)
    }
    if let token {
      for (name, text) in [("command", commandText.label), ("diff", diffText.label), ("diff note", noteText.label)] {
        XCTAssertFalse(text.contains(token), "\(guide.id): the \(name) holds the token", file: file, line: line)
      }
    }
  }
}
