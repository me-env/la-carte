import Foundation
import Testing

@testable import SettingsFeature

/// Spec 033d decision 10 / AC 2, 033e AC 17: every client's texts equal 033d's "Source of truth" table (plus 033e's
/// OpenCode rows) word for word, filled with `https://la-carte.example/mcp`. `test_site.py` pins the same table for
/// `/connect`: a change here changes the spec, the page and both tests together.
struct ConnectTextsTests {
  static let mcp = URL(string: "https://la-carte.example/mcp")!

  static let signInSteps = [
    "Copy the command and run it in a terminal on your computer.",
    "Sign in to La Carte in the browser that opens.",
  ]
  static let exportSteps = [
    "On your computer, add export LA_CARTE_TOKEN= to ~/.zshrc and paste the token after the =.",
    "Open a new terminal and run the command.",
  ]

  func setup(_ app: ConnectApp, token: Bool) throws -> ConnectSetup {
    try #require(app.setup(for: Self.mcp, token: token))
  }

  /// AC 1: the sections, their rows in order, detail lines and footers.
  @Test func sectionsListTheirClientsInOrder() {
    #expect(ConnectSection.allCases.map(\.title) == ["Apps", "Coding Agents", "Editors"])
    #expect(ConnectSection.apps.apps == [.claude, .chatgpt, .vibe])
    #expect(ConnectSection.codingAgents.apps == [.claudeCode, .codex, .opencode, .pi, .vibeCLI])
    #expect(ConnectSection.editors.apps == [.vscode, .cursor])
    #expect(
      ConnectApp.allCases.map(\.title) == [
        "Claude", "ChatGPT", "Vibe", "Claude Code", "Codex", "OpenCode", "Pi", "Vibe CLI", "VS Code", "Cursor",
      ]
    )
    #expect(
      ConnectApp.allCases.map(\.detail) == [
        "Web, desktop and iPhone", "Web", "Web and app", "Anthropic", "OpenAI", "Anomaly", "pi.dev", "Mistral",
        "Microsoft", "Anysphere",
      ]
    )
    #expect(
      ConnectSection.allCases.map(\.footer) == [
        "Each app asks you to sign in to La Carte. If an app asks for a token instead, create one in Access Tokens.",
        "Run the command on your computer. It opens your browser to sign in to La Carte.",
        "Run the command on your Mac. The editor asks you to confirm, then to sign in to La Carte.",
      ]
    )
  }

  /// AC 9: apps have no command or diff; their pages are still 033's https URLs.
  @Test func claude() {
    let app = ConnectApp.claude
    #expect(app.setup(for: Self.mcp, token: false) == nil)
    #expect(app.page?.absoluteString == "https://claude.ai/customize/connectors")
    #expect(app.buttonTitle == "Copy URL and Open Claude")
    #expect(
      app.steps(token: false) == [
        "Tap Copy URL and Open Claude.",
        "In Connectors, tap + and choose Add custom connector.",
        "Name it La Carte, paste the URL and tap Add.",
        "Tap Connect and sign in to La Carte.",
      ]
    )
    #expect(
      app.note
        == "Add it once: it works in Claude on the web, desktop and iPhone, and in Claude Code. The free plan allows one custom connector. On Team and Enterprise plans, an owner adds it."
    )
  }

  @Test func chatgpt() {
    let app = ConnectApp.chatgpt
    #expect(app.setup(for: Self.mcp, token: false) == nil)
    #expect(app.page?.absoluteString == "https://chatgpt.com/plugins")
    #expect(app.buttonTitle == "Copy URL and Open ChatGPT")
    #expect(
      app.steps(token: false) == [
        "Tap Copy URL and Open ChatGPT.",
        "Tap + and choose Add custom MCP server.",
        "Name it La Carte, paste the URL, choose OAuth and tap Create.",
        "Install the plugin and sign in to La Carte.",
      ]
    )
    #expect(
      app.note
        == "ChatGPT adds MCP servers on the web only. On Business and Enterprise plans, an admin may need to allow it. On Plus and Pro, ChatGPT can't add cards: use Codex, below."
    )
  }

  @Test func vibe() {
    let app = ConnectApp.vibe
    #expect(app.setup(for: Self.mcp, token: false) == nil)
    #expect(app.page?.absoluteString == "https://chat.mistral.ai/chat/")
    #expect(app.buttonTitle == "Copy URL and Open Vibe")
    #expect(
      app.steps(token: false) == [
        "Tap Copy URL and Open Vibe.",
        "Open Connectors in the sidebar.",
        "Tap New connector, choose Custom MCP Connector, name it LaCarte and paste the URL.",
        "Tap Connect, sign in to La Carte, then turn LaCarte on in a chat's tools.",
      ]
    )
    #expect(
      app.note
        == "Add it once: it works in Vibe on the web, the Mac app and your phone. On a Team plan, an admin may need to add it."
    )
  }

  /// AC 5 (the `;` chain) and AC 2.
  @Test func claudeCode() throws {
    let app = ConnectApp.claudeCode
    #expect(app.page == nil)
    #expect(app.buttonTitle == "Copy Command")
    #expect(app.steps(token: false) == Self.signInSteps)
    #expect(
      app.steps(token: true)
        == Self.exportSteps + ["Added la-carte before? Remove it first: claude mcp remove la-carte."]
    )
    #expect(
      app.note
        == "Already added the Claude connector and signed in to Claude Code with the same account? Skip this: Claude Code has it."
    )
    #expect(
      try setup(app, token: false)
        == ConnectSetup(
          command:
            "claude mcp add --transport http --scope user la-carte https://la-carte.example/mcp ; claude mcp login la-carte",
          diff: """
            --- ~/.claude.json
            +++ ~/.claude.json
            @@ "mcpServers" @@
            +  "la-carte": {
            +    "type": "http",
            +    "url": "https://la-carte.example/mcp"
            +  }
            """,
          diffNote:
            "Claude Code adds only this entry to ~/.claude.json, a file it manages. It keeps your sign-in itself, not in this file."
        )
    )
    #expect(
      try setup(app, token: true)
        == ConnectSetup(
          command:
            #"claude mcp add-json --scope user la-carte '{"type":"http","url":"https://la-carte.example/mcp","headers":{"Authorization":"Bearer ${LA_CARTE_TOKEN}"}}'"#,
          diff: """
            --- ~/.claude.json
            +++ ~/.claude.json
            @@ "mcpServers" @@
            +  "la-carte": {
            +    "type": "http",
            +    "url": "https://la-carte.example/mcp",
            +    "headers": {
            +      "Authorization": "Bearer ${LA_CARTE_TOKEN}"
            +    }
            +  }
            """,
          diffNote: "Claude Code adds only this entry to ~/.claude.json. It names LA_CARTE_TOKEN, never the token."
        )
    )
  }

  @Test func codex() throws {
    let app = ConnectApp.codex
    #expect(app.buttonTitle == "Copy Command")
    #expect(app.steps(token: false) == Self.signInSteps + ["Using the IDE extension or the ChatGPT desktop app? Restart it."])
    #expect(
      app.steps(token: true) == Self.exportSteps + ["Added la-carte before? Remove it first: codex mcp remove la-carte."]
    )
    #expect(
      app.note
        == "Works in the Codex CLI, the Codex IDE extension and Codex in the ChatGPT desktop app. Codex in the cloud doesn't use it."
    )
    #expect(
      try setup(app, token: false)
        == ConnectSetup(
          command: "codex mcp add la-carte --url https://la-carte.example/mcp",
          diff: """
            --- ~/.codex/config.toml
            +++ ~/.codex/config.toml
            @@ new table @@
            +[mcp_servers.la-carte]
            +url = "https://la-carte.example/mcp"
            """,
          diffNote:
            "Codex adds only these lines to ~/.codex/config.toml and replaces an older la-carte entry. It keeps your sign-in itself, not in this file."
        )
    )
    #expect(
      try setup(app, token: true)
        == ConnectSetup(
          command: "codex mcp add la-carte --url https://la-carte.example/mcp --bearer-token-env-var LA_CARTE_TOKEN",
          diff: """
            --- ~/.codex/config.toml
            +++ ~/.codex/config.toml
            @@ new table @@
            +[mcp_servers.la-carte]
            +url = "https://la-carte.example/mcp"
            +bearer_token_env_var = "LA_CARTE_TOKEN"
            """,
          diffNote: "Codex adds only these lines to ~/.codex/config.toml. They name LA_CARTE_TOKEN, never the token."
        )
    )
  }

  /// 033e AC 17.
  @Test func opencode() throws {
    let app = ConnectApp.opencode
    #expect(app.buttonTitle == "Copy Command")
    #expect(app.steps(token: false) == Self.signInSteps)
    #expect(app.steps(token: true) == Self.exportSteps)
    #expect(app.note == "For OpenCode 2. On OpenCode 1, leave out --global.")
    #expect(
      try setup(app, token: false)
        == ConnectSetup(
          command:
            "opencode mcp add la-carte --global --url https://la-carte.example/mcp && opencode mcp auth la-carte",
          diff: """
            --- ~/.config/opencode/opencode.json
            +++ ~/.config/opencode/opencode.json
            @@ "mcp" › "servers" @@
            +  "la-carte": {
            +    "type": "remote",
            +    "url": "https://la-carte.example/mcp"
            +  }
            """,
          diffNote:
            "OpenCode adds only this entry to ~/.config/opencode/opencode.json (opencode.jsonc if that is the file you have) and replaces an older la-carte entry. It keeps your comments, and keeps your sign-in itself, not in this file."
        )
    )
    #expect(
      try setup(app, token: true)
        == ConnectSetup(
          command:
            "opencode mcp add la-carte --global --url https://la-carte.example/mcp --header 'Authorization=Bearer {env:LA_CARTE_TOKEN}'",
          diff: """
            --- ~/.config/opencode/opencode.json
            +++ ~/.config/opencode/opencode.json
            @@ "mcp" › "servers" @@
            +  "la-carte": {
            +    "type": "remote",
            +    "url": "https://la-carte.example/mcp",
            +    "headers": {
            +      "Authorization": "Bearer {env:LA_CARTE_TOKEN}"
            +    }
            +  }
            """,
          diffNote:
            "OpenCode adds only this entry to ~/.config/opencode/opencode.json. It names LA_CARTE_TOKEN, never the token."
        )
    )
  }

  /// AC 5 (the `;` chain and `--description`) and AC 2.
  @Test func pi() throws {
    let app = ConnectApp.pi
    #expect(app.buttonTitle == "Copy Command")
    #expect(app.steps(token: false) == Self.signInSteps)
    #expect(app.steps(token: true) == Self.exportSteps + ["Added la-carte before? Remove it first: pi mcp remove la-carte."])
    #expect(app.note == "Needs a recent Pi with built-in MCP. Update Pi if pi mcp isn't found.")
    #expect(
      try setup(app, token: false)
        == ConnectSetup(
          command:
            #"pi mcp add la-carte --url https://la-carte.example/mcp --description "La Carte flashcard deck" ; pi mcp login la-carte"#,
          diff: """
            --- ~/.pi/agent/mcp.json
            +++ ~/.pi/agent/mcp.json
            @@ "mcpServers" @@
            +  "la-carte": {
            +    "url": "https://la-carte.example/mcp",
            +    "description": "La Carte flashcard deck"
            +  }
            """,
          diffNote:
            "Pi adds only this entry to ~/.pi/agent/mcp.json and replaces an older la-carte entry. Signing in saves your sign-in in ~/.pi/agent/mcp-auth.json."
        )
    )
    #expect(
      try setup(app, token: true)
        == ConnectSetup(
          command:
            #"pi mcp add la-carte --url https://la-carte.example/mcp --description "La Carte flashcard deck" --bearer-token-env-var LA_CARTE_TOKEN"#,
          diff: """
            --- ~/.pi/agent/mcp.json
            +++ ~/.pi/agent/mcp.json
            @@ "mcpServers" @@
            +  "la-carte": {
            +    "url": "https://la-carte.example/mcp",
            +    "description": "La Carte flashcard deck",
            +    "headers": {
            +      "Authorization": "Bearer ${LA_CARTE_TOKEN}"
            +    }
            +  }
            """,
          diffNote: "Pi adds only this entry to ~/.pi/agent/mcp.json. It names LA_CARTE_TOKEN, never the token."
        )
    )
  }

  /// AC 4 (`<your token>`), AC 6 (the token command exactly) and AC 2.
  @Test func vibeCLI() throws {
    let app = ConnectApp.vibeCLI
    #expect(app.buttonTitle == "Copy Command")
    #expect(app.steps(token: false) == Self.signInSteps)
    #expect(
      app.steps(token: true) == [
        "Copy the token, then run the command on your computer.",
        "Paste the token when it asks and press Return. It isn't shown.",
        "Added la-carte before? Remove it first: vibe mcp remove la-carte.",
      ]
    )
    #expect(
      app.note
        == "Mistral's terminal agent; the Vibe Mac app's Code sessions share its settings. For Vibe chat, use Vibe under Apps."
    )
    #expect(
      try setup(app, token: false)
        == ConnectSetup(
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
          diffNote:
            "Vibe adds this to ~/.vibe/config.toml and saves the file in its own format, so comments in it aren't kept. It keeps your sign-in in the Keychain."
        )
    )
    #expect(
      try setup(app, token: true)
        == ConnectSetup(
          command:
            #"mkdir -p ~/.vibe && touch ~/.vibe/.env && chmod 600 ~/.vibe/.env && printf 'Paste your La Carte token: ' && read -rs t && printf 'LA_CARTE_TOKEN=%s\n' "$t" >> ~/.vibe/.env && unset t && echo && vibe mcp add la-carte --url https://la-carte.example/mcp --api-key-env LA_CARTE_TOKEN"#,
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
            +type = "static"
            +api_key_env = "LA_CARTE_TOKEN"
            --- ~/.vibe/.env
            +++ ~/.vibe/.env
            @@ end of file @@
            +LA_CARTE_TOKEN=<your token>
            """,
          diffNote:
            "Vibe saves config.toml in its own format, so comments in it aren't kept. The token goes in ~/.vibe/.env, which only you can read."
        )
    )
  }

  /// AC 8: the command is `open '<VS Code link>'`; no token mode.
  @Test func vscode() throws {
    let app = ConnectApp.vscode
    #expect(
      ConnectLinks.vscode(Self.mcp)
        == "vscode:mcp/install?%7B%22name%22%3A%22la-carte%22%2C%22type%22%3A%22http%22%2C%22url%22%3A%22https%3A%2F%2Fla-carte.example%2Fmcp%22%7D"
    )
    #expect(app.page == nil)
    #expect(app.buttonTitle == "Copy Command")
    #expect(
      app.steps(token: false) == [
        "Copy the command and run it in Terminal on your Mac.",
        "VS Code shows La Carte: click Install, then sign in to La Carte when it asks.",
      ]
    )
    #expect(app.note == "Needs VS Code with GitHub Copilot's agent mode.")
    #expect(app.setup(for: Self.mcp, token: true) == nil)
    #expect(
      try setup(app, token: false)
        == ConnectSetup(
          command:
            "open 'vscode:mcp/install?%7B%22name%22%3A%22la-carte%22%2C%22type%22%3A%22http%22%2C%22url%22%3A%22https%3A%2F%2Fla-carte.example%2Fmcp%22%7D'",
          diff: """
            --- ~/Library/Application Support/Code/User/mcp.json
            +++ ~/Library/Application Support/Code/User/mcp.json
            @@ "servers" @@
            +  "la-carte": {
            +    "type": "http",
            +    "url": "https://la-carte.example/mcp"
            +  }
            """,
          diffNote: "VS Code shows this server and asks before adding it to its mcp.json."
        )
    )
  }

  @Test func cursor() throws {
    let app = ConnectApp.cursor
    #expect(
      ConnectLinks.cursor(Self.mcp)
        == "cursor://anysphere.cursor-deeplink/mcp/install?name=la-carte&config=eyJ1cmwiOiJodHRwczovL2xhLWNhcnRlLmV4YW1wbGUvbWNwIn0%3D"
    )
    #expect(app.page == nil)
    #expect(app.buttonTitle == "Copy Command")
    #expect(
      app.steps(token: false) == [
        "Copy the command and run it in Terminal on your Mac.",
        "Cursor shows La Carte: click Install, then Connect, and sign in to La Carte.",
      ]
    )
    #expect(app.note == nil)
    #expect(app.setup(for: Self.mcp, token: true) == nil)
    #expect(
      try setup(app, token: false)
        == ConnectSetup(
          command:
            "open 'cursor://anysphere.cursor-deeplink/mcp/install?name=la-carte&config=eyJ1cmwiOiJodHRwczovL2xhLWNhcnRlLmV4YW1wbGUvbWNwIn0%3D'",
          diff: """
            --- ~/.cursor/mcp.json
            +++ ~/.cursor/mcp.json
            @@ "mcpServers" @@
            +  "la-carte": {
            +    "url": "https://la-carte.example/mcp"
            +  }
            """,
          diffNote: "Cursor shows this server and asks before adding it to ~/.cursor/mcp.json."
        )
    )
  }

  /// AC 6, 033b AC 8, 033d AC 4/18: nothing copied or shared holds a token, a newline or a pipe-to-shell, and the
  /// token variants name `LA_CARTE_TOKEN`.
  @Test(arguments: ConnectApp.allCases)
  func noCopiedTextHoldsATokenOrRunsByItself(app: ConnectApp) {
    for token in [false, true] {
      guard let setup = app.setup(for: Self.mcp, token: token) else { continue }
      for banned in ["lc_pat_", "cat >>", "<<", "curl", "| sh", "\n"] {
        #expect(!setup.command.contains(banned), "\(app) token: \(token) command contains \(banned)")
      }
      #expect(!setup.diff.contains("lc_pat_"))
      if token {
        #expect(setup.command.contains("LA_CARTE_TOKEN"))
      }
    }
  }
}
