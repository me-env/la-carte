import AskAIClient
import ComposableArchitecture
import Foundation

/// "Connect an AI App" (spec 033): the deck's MCP connector URL and a short guide per AI app, since none of them
/// opens "add connector" with the URL filled in.
@Reducer
public struct ConnectAIFeature {
  @ObservableState
  public struct State: Equatable {
    let mcpURL: URL
    var guide: ConnectApp?
    var copied: Copied?

    init(baseURL: URL) {
      mcpURL = baseURL.appending(path: "mcp")
    }
  }

  enum Copied: Equatable {
    case url, command
  }

  public enum Action {
    case copyURLButtonTapped
    case appTapped(ConnectApp)
    case guideDismissed
    case openButtonTapped
    case copiedExpired
  }

  enum CancelID { case copied }

  @Dependency(\.askAI) var askAI  // pasteboard: AskAIClient.copy, as in spec 030d
  @Dependency(\.continuousClock) var clock
  @Dependency(\.openURL) var openURL

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .copyURLButtonTapped:
        return copy(state.mcpURL.absoluteString, as: .url, state: &state)

      case let .appTapped(app):
        state.guide = app
        return .none

      case .guideDismissed:
        state.guide = nil
        state.copied = nil
        return .cancel(id: CancelID.copied)

      case .openButtonTapped:
        guard let app = state.guide else { return .none }
        if let command = app.command(for: state.mcpURL) {
          return copy(command, as: .command, state: &state)
        }
        guard let page = app.page else { return .none }
        state.guide = nil
        return .run { [askAI, openURL, url = state.mcpURL] _ in
          askAI.copy(url.absoluteString)
          await openURL(page)
        }

      case .copiedExpired:
        state.copied = nil
        return .none
      }
    }
  }

  /// Copies `text` and shows "Copied" on the button that did it for 2 s.
  private func copy(_ text: String, as copied: Copied, state: inout State) -> Effect<Action> {
    state.copied = copied
    return .run { [askAI, clock] send in
      askAI.copy(text)
      try await clock.sleep(for: .seconds(2))
      await send(.copiedExpired)
    }
    .cancellable(id: CancelID.copied, cancelInFlight: true)
  }
}

/// An AI app that can add the deck as an MCP connector, with the steps to do it (spec 033 decision 4).
public enum ConnectApp: String, CaseIterable, Identifiable, Sendable {
  case claude, chatgpt, vibe, claudeCode

  public var id: Self { self }

  var title: String {
    switch self {
    case .claude: "Claude"
    case .chatgpt: "ChatGPT"
    case .vibe: "Vibe"
    case .claudeCode: "Claude Code"
    }
  }

  /// The row's secondary line: where the app runs.
  var detail: String {
    switch self {
    case .claude: "Web, desktop and iPhone"
    case .chatgpt: "Web"
    case .vibe: "Web and app"
    case .claudeCode: "Terminal"
    }
  }

  var buttonTitle: String {
    switch self {
    case .claude: "Copy URL and Open Claude"
    case .chatgpt: "Copy URL and Open ChatGPT"
    case .vibe: "Copy URL and Open Vibe"
    case .claudeCode: "Copy Command"
    }
  }

  var steps: [String] {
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
        "Open the side panel, then Intelligence › Connectors.",
        "Tap Add Connector, choose Custom MCP Connector, name it LaCarte and paste the URL.",
        "Tap Connect, sign in to La Carte, then turn La Carte on in a chat's tools.",
      ]
    case .claudeCode:
      [
        "Run this command in a terminal.",
        "In Claude Code, type /mcp, choose la-carte and sign in.",
      ]
    }
  }

  var note: String {
    switch self {
    case .claude:
      "Add it once: it works in Claude on the web, desktop and iPhone, and in Claude Code. The free plan allows one "
        + "custom connector. On Team and Enterprise plans, an owner adds it."
    case .chatgpt:
      "ChatGPT adds MCP servers on the web, and not on every plan. On Business and Enterprise plans, an admin may "
        + "need to allow it."
    case .vibe:
      "If Vibe on your phone has no Connectors, do it at chat.mistral.ai on a computer."
    case .claudeCode:
      "Already added the Claude connector? Claude Code has it too."
    }
  }

  /// The app's connector page; nil for Claude Code, which is set up from a terminal.
  var page: URL? {
    switch self {
    case .claude: URL(string: "https://claude.ai/customize/connectors")
    case .chatgpt: URL(string: "https://chatgpt.com/plugins")
    case .vibe: URL(string: "https://chat.mistral.ai/chat/")
    case .claudeCode: nil
    }
  }

  func command(for mcpURL: URL) -> String? {
    self == .claudeCode ? "claude mcp add --transport http la-carte \(mcpURL.absoluteString)" : nil
  }
}
