import Foundation

/// A group of rows on Connect an AI App (spec 033d): the view lists `allCases`, so a new client only needs a case.
enum ConnectSection: CaseIterable {
  case apps, codingAgents, editors

  var title: String {
    switch self {
    case .apps: "Apps"
    case .codingAgents: "Coding Agents"
    case .editors: "Editors"
    }
  }

  var footer: String {
    switch self {
    case .apps:
      "Each app asks you to sign in to La Carte. If an app asks for a token instead, create one in Access Tokens."
    case .codingAgents: "Run the command on your computer. It opens your browser to sign in to La Carte."
    case .editors: "Run the command on your Mac. The editor asks you to confirm, then to sign in to La Carte."
    }
  }

  var apps: [ConnectApp] { ConnectApp.allCases.filter { $0.section == self } }
}

/// A client that can add the deck as an MCP connector, with its guide's texts (specs 033, 033d, 033e). The texts
/// are 033d's "Source of truth" table, word for word: `ConnectTextsTests` pins them.
public enum ConnectApp: String, CaseIterable, Identifiable, Sendable {
  case claude, chatgpt, vibe, claudeCode, codex, opencode, pi, vibeCLI, vscode, cursor

  public var id: Self { self }

  var section: ConnectSection {
    switch self {
    case .claude, .chatgpt, .vibe: .apps
    case .claudeCode, .codex, .opencode, .pi, .vibeCLI: .codingAgents
    case .vscode, .cursor: .editors
    }
  }

  /// Also the name of a token created from the guide.
  var title: String {
    switch self {
    case .claude: "Claude"
    case .chatgpt: "ChatGPT"
    case .vibe: "Vibe"
    case .claudeCode: "Claude Code"
    case .codex: "Codex"
    case .opencode: "OpenCode"
    case .pi: "Pi"
    case .vibeCLI: "Vibe CLI"
    case .vscode: "VS Code"
    case .cursor: "Cursor"
    }
  }

  /// The row's secondary line: where an app runs, or who makes a coding agent or editor.
  var detail: String {
    switch self {
    case .claude: "Web, desktop and iPhone"
    case .chatgpt: "Web"
    case .vibe: "Web and app"
    case .claudeCode: "Anthropic"
    case .codex: "OpenAI"
    case .opencode: "Anomaly"
    case .pi: "pi.dev"
    case .vibeCLI: "Mistral"
    case .vscode: "Microsoft"
    case .cursor: "Anysphere"
    }
  }

  var buttonTitle: String {
    switch self {
    case .claude: "Copy URL and Open Claude"
    case .chatgpt: "Copy URL and Open ChatGPT"
    case .vibe: "Copy URL and Open Vibe"
    case .claudeCode, .codex, .opencode, .pi, .vibeCLI, .vscode, .cursor: "Copy Command"
    }
  }

  func steps(token: Bool) -> [String] {
    switch self {
    case .claude:
      [
        "Tap Copy URL and Open Claude.",
        "In Connectors, tap + and choose Add custom connector.",
        "Name it La Carte, paste the URL and tap Add.",
        "Tap Connect and sign in to La Carte.",
      ]
    case .chatgpt:
      [
        "Tap Copy URL and Open ChatGPT.",
        "Tap + and choose Add custom MCP server.",
        "Name it La Carte, paste the URL, choose OAuth and tap Create.",
        "Install the plugin and sign in to La Carte.",
      ]
    case .vibe:
      [
        "Tap Copy URL and Open Vibe.",
        "Open Connectors in the sidebar.",
        "Tap New connector, choose Custom MCP Connector, name it LaCarte and paste the URL.",
        "Tap Connect, sign in to La Carte, then turn LaCarte on in a chat's tools.",
      ]
    case .claudeCode, .codex, .opencode, .pi, .vibeCLI:
      token ? tokenSteps : signInSteps
    case .vscode:
      [
        "Copy the command and run it in Terminal on your Mac.",
        "VS Code shows La Carte: click Install, then sign in to La Carte when it asks.",
      ]
    case .cursor:
      [
        "Copy the command and run it in Terminal on your Mac.",
        "Cursor shows La Carte: click Install, then Connect, and sign in to La Carte.",
      ]
    }
  }

  private var signInSteps: [String] {
    let steps = [
      "Copy the command and run it in a terminal on your computer.",
      "Sign in to La Carte in the browser that opens.",
    ]
    return self == .codex ? steps + ["Using the IDE extension or the ChatGPT desktop app? Restart it."] : steps
  }

  private var tokenSteps: [String] {
    let export = [
      "On your computer, add export LA_CARTE_TOKEN= to ~/.zshrc and paste the token after the =.",
      "Open a new terminal and run the command.",
    ]
    switch self {
    case .claudeCode: return export + ["Added la-carte before? Remove it first: claude mcp remove la-carte."]
    case .codex: return export + ["Added la-carte before? Remove it first: codex mcp remove la-carte."]
    case .pi: return export + ["Added la-carte before? Remove it first: pi mcp remove la-carte."]
    case .vibeCLI:
      return [
        "Copy the token, then run the command on your computer.",
        "Paste the token when it asks and press Return. It isn't shown.",
        "Added la-carte before? Remove it first: vibe mcp remove la-carte.",
      ]
    case .opencode: return export  // `add` replaces an older entry.
    case .claude, .chatgpt, .vibe, .vscode, .cursor: return []  // Not coding agents: no token setup.
    }
  }

  var note: String? {
    switch self {
    case .claude:
      "Add it once: it works in Claude on the web, desktop and iPhone, and in Claude Code. The free plan allows one "
        + "custom connector. On Team and Enterprise plans, an owner adds it."
    case .chatgpt:
      "ChatGPT adds MCP servers on the web only. On Business and Enterprise plans, an admin may need to allow it. On "
        + "Plus and Pro, ChatGPT can't add cards: use Codex, below."
    case .vibe:
      "Add it once: it works in Vibe on the web, the Mac app and your phone. On a Team plan, an admin may need to add it."
    case .claudeCode:
      "Already added the Claude connector and signed in to Claude Code with the same account? Skip this: Claude Code "
        + "has it."
    case .codex:
      "Works in the Codex CLI, the Codex IDE extension and Codex in the ChatGPT desktop app. Codex in the cloud "
        + "doesn't use it."
    case .opencode: "For OpenCode 2. On OpenCode 1, leave out --global."
    case .pi: "Needs a recent Pi with built-in MCP. Update Pi if pi mcp isn't found."
    case .vibeCLI:
      "Mistral's terminal agent; the Vibe Mac app's Code sessions share its settings. For Vibe chat, use Vibe under "
        + "Apps."
    case .vscode: "Needs VS Code with GitHub Copilot's agent mode."
    case .cursor: nil
    }
  }

  /// The app's connector page, opened from the iPhone; nil for coding agents and editors, which run on a computer.
  var page: URL? {
    switch self {
    case .claude: URL(string: "https://claude.ai/customize/connectors")
    case .chatgpt: URL(string: "https://chatgpt.com/plugins")
    case .vibe: URL(string: "https://chat.mistral.ai/chat/")
    default: nil
    }
  }

  /// What to run on the computer and what it changes there; nil for apps, and for editors in token mode (they have
  /// none). One literal per client and mode, from 033d's table.
  func setup(for mcpURL: URL, token: Bool) -> ConnectSetup? {
    let url = mcpURL.absoluteString
    switch (self, token) {
    case (.claude, _), (.chatgpt, _), (.vibe, _), (.vscode, true), (.cursor, true):
      return nil

    case (.claudeCode, false):
      return ConnectSetup(
        command: "claude mcp add --transport http --scope user la-carte \(url) ; claude mcp login la-carte",
        diff: """
          --- ~/.claude.json
          +++ ~/.claude.json
          @@ "mcpServers" @@
          +  "la-carte": {
          +    "type": "http",
          +    "url": "\(url)"
          +  }
          """,
        diffNote: "Claude Code adds only this entry to ~/.claude.json, a file it manages. It keeps your sign-in itself, "
          + "not in this file."
      )
    case (.claudeCode, true):
      return ConnectSetup(
        command: #"claude mcp add-json --scope user la-carte '{"type":"http","url":"\#(url)","headers":{"Authorization":"Bearer ${LA_CARTE_TOKEN}"}}'"#,
        diff: """
          --- ~/.claude.json
          +++ ~/.claude.json
          @@ "mcpServers" @@
          +  "la-carte": {
          +    "type": "http",
          +    "url": "\(url)",
          +    "headers": {
          +      "Authorization": "Bearer ${LA_CARTE_TOKEN}"
          +    }
          +  }
          """,
        diffNote: "Claude Code adds only this entry to ~/.claude.json. It names LA_CARTE_TOKEN, never the token."
      )

    case (.codex, false):
      return ConnectSetup(
        command: "codex mcp add la-carte --url \(url)",
        diff: """
          --- ~/.codex/config.toml
          +++ ~/.codex/config.toml
          @@ new table @@
          +[mcp_servers.la-carte]
          +url = "\(url)"
          """,
        diffNote: "Codex adds only these lines to ~/.codex/config.toml and replaces an older la-carte entry. It keeps "
          + "your sign-in itself, not in this file."
      )
    case (.codex, true):
      return ConnectSetup(
        command: "codex mcp add la-carte --url \(url) --bearer-token-env-var LA_CARTE_TOKEN",
        diff: """
          --- ~/.codex/config.toml
          +++ ~/.codex/config.toml
          @@ new table @@
          +[mcp_servers.la-carte]
          +url = "\(url)"
          +bearer_token_env_var = "LA_CARTE_TOKEN"
          """,
        diffNote: "Codex adds only these lines to ~/.codex/config.toml. They name LA_CARTE_TOKEN, never the token."
      )

    case (.opencode, false):
      return ConnectSetup(
        command: "opencode mcp add la-carte --global --url \(url) && opencode mcp auth la-carte",
        diff: """
          --- ~/.config/opencode/opencode.json
          +++ ~/.config/opencode/opencode.json
          @@ "mcp" › "servers" @@
          +  "la-carte": {
          +    "type": "remote",
          +    "url": "\(url)"
          +  }
          """,
        diffNote: "OpenCode adds only this entry to ~/.config/opencode/opencode.json (opencode.jsonc if that is the "
          + "file you have) and replaces an older la-carte entry. It keeps your comments, and keeps your sign-in "
          + "itself, not in this file."
      )
    case (.opencode, true):
      return ConnectSetup(
        command: "opencode mcp add la-carte --global --url \(url) --header 'Authorization=Bearer {env:LA_CARTE_TOKEN}'",
        diff: """
          --- ~/.config/opencode/opencode.json
          +++ ~/.config/opencode/opencode.json
          @@ "mcp" › "servers" @@
          +  "la-carte": {
          +    "type": "remote",
          +    "url": "\(url)",
          +    "headers": {
          +      "Authorization": "Bearer {env:LA_CARTE_TOKEN}"
          +    }
          +  }
          """,
        diffNote: "OpenCode adds only this entry to ~/.config/opencode/opencode.json. It names LA_CARTE_TOKEN, never "
          + "the token."
      )

    case (.pi, false):
      return ConnectSetup(
        command: #"pi mcp add la-carte --url \#(url) --description "La Carte flashcard deck" ; pi mcp login la-carte"#,
        diff: """
          --- ~/.pi/agent/mcp.json
          +++ ~/.pi/agent/mcp.json
          @@ "mcpServers" @@
          +  "la-carte": {
          +    "url": "\(url)",
          +    "description": "La Carte flashcard deck"
          +  }
          """,
        diffNote: "Pi adds only this entry to ~/.pi/agent/mcp.json and replaces an older la-carte entry. Signing in "
          + "saves your sign-in in ~/.pi/agent/mcp-auth.json."
      )
    case (.pi, true):
      return ConnectSetup(
        command: #"pi mcp add la-carte --url \#(url) --description "La Carte flashcard deck" --bearer-token-env-var LA_CARTE_TOKEN"#,
        diff: """
          --- ~/.pi/agent/mcp.json
          +++ ~/.pi/agent/mcp.json
          @@ "mcpServers" @@
          +  "la-carte": {
          +    "url": "\(url)",
          +    "description": "La Carte flashcard deck",
          +    "headers": {
          +      "Authorization": "Bearer ${LA_CARTE_TOKEN}"
          +    }
          +  }
          """,
        diffNote: "Pi adds only this entry to ~/.pi/agent/mcp.json. It names LA_CARTE_TOKEN, never the token."
      )

    case (.vibeCLI, false):
      return ConnectSetup(
        command: "vibe mcp add la-carte --url \(url)",
        diff: """
          --- ~/.vibe/config.toml
          +++ ~/.vibe/config.toml
          @@ end of file @@
          +[[mcp_servers]]
          +name = "la-carte"
          +transport = "streamable-http"
          +url = "\(url)"
          +
          +[mcp_servers.auth]
          +type = "oauth"
          +scopes = []
          """,
        diffNote: "Vibe adds this to ~/.vibe/config.toml and saves the file in its own format, so comments in it "
          + "aren't kept. It keeps your sign-in in the Keychain."
      )
    case (.vibeCLI, true):
      return ConnectSetup(
        command: #"mkdir -p ~/.vibe && touch ~/.vibe/.env && chmod 600 ~/.vibe/.env && printf 'Paste your La Carte token: ' && read -rs t && printf 'LA_CARTE_TOKEN=%s\n' "$t" >> ~/.vibe/.env && unset t && echo && vibe mcp add la-carte --url \#(url) --api-key-env LA_CARTE_TOKEN"#,
        diff: """
          --- ~/.vibe/config.toml
          +++ ~/.vibe/config.toml
          @@ end of file @@
          +[[mcp_servers]]
          +name = "la-carte"
          +transport = "streamable-http"
          +url = "\(url)"
          +
          +[mcp_servers.auth]
          +type = "static"
          +api_key_env = "LA_CARTE_TOKEN"
          --- ~/.vibe/.env
          +++ ~/.vibe/.env
          @@ end of file @@
          +LA_CARTE_TOKEN=<your token>
          """,
        diffNote: "Vibe saves config.toml in its own format, so comments in it aren't kept. The token goes in "
          + "~/.vibe/.env, which only you can read."
      )

    case (.vscode, false):
      return ConnectSetup(
        command: "open '\(ConnectLinks.vscode(mcpURL))'",
        diff: """
          --- ~/Library/Application Support/Code/User/mcp.json
          +++ ~/Library/Application Support/Code/User/mcp.json
          @@ "servers" @@
          +  "la-carte": {
          +    "type": "http",
          +    "url": "\(url)"
          +  }
          """,
        diffNote: "VS Code shows this server and asks before adding it to its mcp.json."
      )
    case (.cursor, false):
      return ConnectSetup(
        command: "open '\(ConnectLinks.cursor(mcpURL))'",
        diff: """
          --- ~/.cursor/mcp.json
          +++ ~/.cursor/mcp.json
          @@ "mcpServers" @@
          +  "la-carte": {
          +    "url": "\(url)"
          +  }
          """,
        diffNote: "Cursor shows this server and asks before adding it to ~/.cursor/mcp.json."
      )
    }
  }
}

/// A coding agent's or editor's command, and the change it makes to a config file on the computer (spec 033d
/// decision 2). None of them holds a token.
struct ConnectSetup: Equatable, Sendable {
  let command: String
  let diff: String
  let diffNote: String
}

/// The editors' install links (spec 033d "Links"); `site.py` builds the same for `/connect`.
enum ConnectLinks {
  static func vscode(_ mcpURL: URL) -> String {
    "vscode:mcp/install?" + percentEncoded(#"{"name":"la-carte","type":"http","url":"\#(mcpURL.absoluteString)"}"#)
  }

  static func cursor(_ mcpURL: URL) -> String {
    let config = Data(#"{"url":"\#(mcpURL.absoluteString)"}"#.utf8).base64EncodedString()
    return "cursor://anysphere.cursor-deeplink/mcp/install?name=la-carte&config=" + percentEncoded(config)
  }

  /// Every byte but RFC 3986's unreserved characters, as Python's `quote(s, safe="")`.
  private static func percentEncoded(_ text: String) -> String {
    let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    return text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
  }
}
