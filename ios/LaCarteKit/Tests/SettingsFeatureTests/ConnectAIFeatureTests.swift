import AskAIClient
import ComposableArchitecture
import Foundation
import Testing

@testable import SettingsFeature

/// Spec 033. An extension of `SettingsFeatureTests`, so the bundle keeps one suite (main serial executor).
/// No `apiClient` endpoint is overridden: the screen sends no request (AC 9).
extension SettingsFeatureTests {
  nonisolated static let base = URL(string: "https://la-carte.example")!

  /// AC 1.
  @Test func withAServerTheConnectRowShowsAndPushesTheScreen() async {
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { Self.base }
      $0.authClient.me = { throw Offline() }
    }

    await store.send(.onAppear) {
      $0.showsConnect = true
    }
    await store.receive(\.meResponse.failure)
    await store.send(.connectTapped) {
      $0.connect = ConnectAIFeature.State(baseURL: Self.base)
    }
  }

  @Test func withoutAServerTheConnectRowIsHidden() async {
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { nil }
      $0.authClient.me = { throw Offline() }
    }

    await store.send(.onAppear)
    await store.receive(\.meResponse.failure)
    #expect(!store.state.showsConnect)
  }

  /// AC 2.
  @Test(arguments: ["https://la-carte.example", "https://la-carte.example/"])
  func theConnectorURLIsTheBaseURLSlashMCP(base: String) {
    let state = ConnectAIFeature.State(baseURL: URL(string: base)!)
    #expect(state.mcpURL.absoluteString == "https://la-carte.example/mcp")
  }

  /// AC 3.
  @Test func copyURLCopiesTheConnectorURLAndSaysCopiedForTwoSeconds() async {
    let copied = LockIsolated<[String]>([])
    let clock = TestClock()
    let store = TestStore(initialState: ConnectAIFeature.State(baseURL: Self.base)) {
      ConnectAIFeature()
    } withDependencies: {
      $0.askAI.copy = { text in copied.withValue { $0.append(text) } }
      $0.continuousClock = clock
    }

    await store.send(.copyURLButtonTapped) {
      $0.copied = .url
    }
    await clock.advance(by: .seconds(1))
    #expect(copied.value == ["https://la-carte.example/mcp"])
    await clock.advance(by: .seconds(1))
    await store.receive(\.copiedExpired) {
      $0.copied = nil
    }
  }

  /// AC 4: the rows and their secondary lines, in order.
  @Test func theAppsAreListedInOrder() {
    #expect(ConnectApp.allCases.map(\.title) == ["Claude", "ChatGPT", "Vibe", "Claude Code"])
    #expect(ConnectApp.allCases.map(\.detail) == ["Web, desktop and iPhone", "Web", "Web and app", "Terminal"])
    #expect(ConnectApp.allCases.map(\.rawValue) == ["claude", "chatgpt", "vibe", "claudeCode"])
  }

  /// AC 5.
  @Test(arguments: ConnectApp.allCases)
  func tappingAnAppPresentsItsGuide(app: ConnectApp) async {
    let store = TestStore(initialState: ConnectAIFeature.State(baseURL: Self.base)) {
      ConnectAIFeature()
    }

    await store.send(.appTapped(app)) {
      $0.guide = app
    }
  }

  /// AC 5: word for word, decision 4.
  @Test func theClaudeGuideReadsAsTheSpecSays() {
    #expect(ConnectApp.claude.buttonTitle == "Copy URL and Open Claude")
    #expect(
      ConnectApp.claude.steps == [
        "Tap Copy URL and Open Claude.",
        "In Connectors, tap + and choose Add custom connector.",
        "Name it La Carte, paste the URL and tap Add.",
        "Tap Connect and sign in to La Carte.",
      ]
    )
    #expect(
      ConnectApp.claude.note
        == "Add it once: it works in Claude on the web, desktop and iPhone, and in Claude Code. The free plan allows one custom connector. On Team and Enterprise plans, an owner adds it."
    )
  }

  /// AC 5: word for word, decision 4.
  @Test func theChatGPTGuideReadsAsTheSpecSays() {
    #expect(ConnectApp.chatgpt.buttonTitle == "Copy URL and Open ChatGPT")
    #expect(
      ConnectApp.chatgpt.steps == [
        "Tap Copy URL and Open ChatGPT.",
        "Tap + and choose Add custom MCP server.",
        "Name it La Carte, paste the URL, choose OAuth and tap Create.",
        "Install the plugin and sign in to La Carte.",
      ]
    )
    #expect(
      ConnectApp.chatgpt.note
        == "ChatGPT adds MCP servers on the web, and not on every plan. On Business and Enterprise plans, an admin may need to allow it."
    )
  }

  /// AC 5: word for word, decision 4.
  @Test func theVibeGuideReadsAsTheSpecSays() {
    #expect(ConnectApp.vibe.buttonTitle == "Copy URL and Open Vibe")
    #expect(
      ConnectApp.vibe.steps == [
        "Tap Copy URL and Open Vibe.",
        "Open the side panel, then Intelligence › Connectors.",
        "Tap Add Connector, choose Custom MCP Connector, name it LaCarte and paste the URL.",
        "Tap Connect, sign in to La Carte, then turn La Carte on in a chat's tools.",
      ]
    )
    #expect(ConnectApp.vibe.note == "If Vibe on your phone has no Connectors, do it at chat.mistral.ai on a computer.")
  }

  /// AC 6: copy first, then open; the sheet goes away.
  @Test(arguments: [
    (ConnectApp.claude, "https://claude.ai/customize/connectors"),
    (.chatgpt, "https://chatgpt.com/plugins"),
    (.vibe, "https://chat.mistral.ai/chat/"),
  ])
  func openCopiesTheURLDismissesAndOpensTheAppsPage(app: ConnectApp, page: String) async {
    let events = LockIsolated<[String]>([])
    var state = ConnectAIFeature.State(baseURL: Self.base)
    state.guide = app
    let store = TestStore(initialState: state) {
      ConnectAIFeature()
    } withDependencies: {
      $0.askAI.copy = { text in events.withValue { $0.append("copy \(text)") } }
      $0.openURL = OpenURLEffect { url in
        events.withValue { $0.append("open \(url.absoluteString)") }
        return true
      }
    }

    await store.send(.openButtonTapped) {
      $0.guide = nil
    }
    await store.finish()
    #expect(events.value == ["copy https://la-carte.example/mcp", "open \(page)"])
  }

  /// AC 7: `openURL` is unimplemented here, so opening anything fails the test.
  @Test func claudeCodeCopiesTheCommandKeepsTheSheetAndSaysCopiedForTwoSeconds() async {
    let copied = LockIsolated<[String]>([])
    let clock = TestClock()
    var state = ConnectAIFeature.State(baseURL: Self.base)
    state.guide = .claudeCode
    let store = TestStore(initialState: state) {
      ConnectAIFeature()
    } withDependencies: {
      $0.askAI.copy = { text in copied.withValue { $0.append(text) } }
      $0.continuousClock = clock
    }

    #expect(
      ConnectApp.claudeCode.command(for: store.state.mcpURL)
        == "claude mcp add --transport http la-carte https://la-carte.example/mcp"
    )
    await store.send(.openButtonTapped) {
      $0.copied = .command
    }
    await clock.advance(by: .seconds(2))
    await store.receive(\.copiedExpired) {
      $0.copied = nil
    }
    #expect(copied.value == ["claude mcp add --transport http la-carte https://la-carte.example/mcp"])
  }

  /// AC 8: `askAI.copy` and `openURL` are unimplemented here; a pending "Copied" goes with the sheet.
  @Test func closingTheGuideCopiesAndOpensNothing() async {
    var state = ConnectAIFeature.State(baseURL: Self.base)
    state.guide = .claudeCode
    state.copied = .command
    let store = TestStore(initialState: state) {
      ConnectAIFeature()
    }

    await store.send(.guideDismissed) {
      $0.guide = nil
      $0.copied = nil
    }
  }
}
