@testable import APIClient
import AccessTokensFeature
import AskAIClient
import ComposableArchitecture
import Foundation
import ReminderClient
import Testing

@testable import SettingsFeature

/// Specs 033–033e. An extension of `SettingsFeatureTests`, so the bundle keeps one suite (main serial executor).
/// `apiClient` is overridden only where a token is created: the screen sends nothing else (033b AC 12).
extension SettingsFeatureTests {
  nonisolated static let base = URL(string: "https://la-carte.example")!
  nonisolated static let mcp = URL(string: "https://la-carte.example/mcp")!

  /// 033 AC 1.
  @Test func withAServerTheConnectRowShowsAndPushesTheScreen() async {
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { Self.base }
      $0.authClient.me = { throw Offline() }
      $0.reminderClient.permission = { .authorized }
    }

    await store.send(.onAppear) {
      $0.showsConnect = true
    }
    await store.receive(\.meResponse.failure)
    await store.receive(\.reminderPermissionResponse, .authorized) {
      $0.reminderPermission = .authorized
    }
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
      $0.reminderClient.permission = { .authorized }
    }

    await store.send(.onAppear)
    await store.receive(\.meResponse.failure)
    await store.receive(\.reminderPermissionResponse, .authorized) {
      $0.reminderPermission = .authorized
    }
    #expect(!store.state.showsConnect)
  }

  /// 033 AC 2, 033c AC 11, 033d AC 15: no double or trailing slash, no query, no fragment.
  @Test(arguments: ["https://la-carte.example", "https://la-carte.example/"])
  func theConnectorAndPageURLsHangOffTheBaseURL(base: String) {
    let state = ConnectAIFeature.State(baseURL: URL(string: base)!)
    #expect(state.mcpURL.absoluteString == "https://la-carte.example/mcp")
    #expect(state.webURL.absoluteString == "https://la-carte.example/connect")
  }

  /// 033 AC 3.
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
      $0.urlCopied = true
    }
    await clock.advance(by: .seconds(1))
    #expect(copied.value == ["https://la-carte.example/mcp"])
    await clock.advance(by: .seconds(1))
    await store.receive(\.copiedExpired) {
      $0.urlCopied = false
    }
  }

  /// 033b AC 2: each row presents its own guide, in OAuth mode with expiry Never (033d AC 19).
  @Test(arguments: ConnectApp.allCases)
  func tappingAClientPresentsItsGuide(app: ConnectApp) async {
    let store = TestStore(initialState: ConnectAIFeature.State(baseURL: Self.base)) {
      ConnectAIFeature()
    }

    await store.send(.appTapped(app)) {
      $0.guide = ConnectGuideFeature.State(app: app, mcpURL: $0.mcpURL)
    }
    #expect(store.state.guide?.token == nil)
    #expect(store.state.guide?.tokenExpiry == .never)
  }

  /// 033 AC 6: copy first, then open, then the sheet goes away.
  @Test(arguments: [
    (ConnectApp.claude, "https://claude.ai/customize/connectors"),
    (.chatgpt, "https://chatgpt.com/plugins"),
    (.vibe, "https://chat.mistral.ai/chat/"),
  ])
  func anAppsButtonCopiesTheURLOpensItsPageAndDismisses(app: ConnectApp, page: String) async {
    let events = LockIsolated<[String]>([])
    var state = ConnectAIFeature.State(baseURL: Self.base)
    state.guide = ConnectGuideFeature.State(app: app, mcpURL: state.mcpURL)
    let store = TestStore(initialState: state) {
      ConnectAIFeature()
    } withDependencies: {
      $0.askAI.copy = { text in events.withValue { $0.append("copy \(text)") } }
      $0.openURL = OpenURLEffect { url in
        events.withValue { $0.append("open \(url.absoluteString)") }
        return true
      }
    }

    await store.send(\.guide.primaryButtonTapped)
    await store.receive(\.guide.dismiss) {
      $0.guide = nil
    }
    #expect(events.value == ["copy https://la-carte.example/mcp", "open \(page)"])
  }

  /// 033b AC 4, 033d AC 8: coding agents and editors copy the shown command, keep the sheet and open nothing
  /// (`openURL` is unimplemented here).
  @Test(arguments: ConnectApp.allCases.filter { $0.section != .apps })
  func copyCommandCopiesTheShownCommandAndSaysCopiedForTwoSeconds(app: ConnectApp) async {
    let copied = LockIsolated<[String]>([])
    let clock = TestClock()
    let store = TestStore(initialState: ConnectGuideFeature.State(app: app, mcpURL: Self.mcp)) {
      ConnectGuideFeature()
    } withDependencies: {
      $0.askAI.copy = { text in copied.withValue { $0.append(text) } }
      $0.continuousClock = clock
    }

    await store.send(.primaryButtonTapped) {
      $0.copied = .command
    }
    await clock.advance(by: .seconds(2))
    await store.receive(\.copiedExpired) {
      $0.copied = nil
    }
    #expect(copied.value == [app.setup(for: Self.mcp, token: false)?.command])
  }

  /// 033b AC 7, 9, 18: Never by default; the token mode's texts; Copy Token uses the concealed, expiring copy.
  @Test func createTokenForCodexSendsNeverShowsTheTokenOnceAndCopiesItAsASecret() async {
    let sent = LockIsolated<[(String, Int?)]>([])
    let secrets = LockIsolated<[String]>([])
    let clock = TestClock()
    let store = TestStore(initialState: ConnectGuideFeature.State(app: .codex, mcpURL: Self.mcp)) {
      ConnectGuideFeature()
    } withDependencies: {
      $0.apiClient.createToken = { name, days in
        sent.withValue { $0.append((name, days)) }
        return PersonalToken.created("lc_pat_mock")
      }
      $0.askAI.copySecret = { text in secrets.withValue { $0.append(text) } }
      $0.continuousClock = clock
    }

    await store.send(.createTokenButtonTapped) {
      $0.isCreatingToken = true
    }
    await store.receive(\.createTokenResponse.success) {
      $0.isCreatingToken = false
      $0.token = "lc_pat_mock"
    }
    #expect(sent.value.map(\.0) == ["Codex"])
    #expect(sent.value.map(\.1) == [nil])
    #expect(store.state.setup == ConnectApp.codex.setup(for: Self.mcp, token: true))
    #expect(store.state.steps == ConnectApp.codex.steps(token: true))
    #expect(
      store.state.tokenFootnote
        == "You won't see this token again. It never expires; revoke it in Access Tokens. Copies clear from this iPhone after 2 minutes."
    )

    await store.send(.copyTokenButtonTapped) {
      $0.copied = .token
    }
    await clock.advance(by: .seconds(2))
    await store.receive(\.copiedExpired) {
      $0.copied = nil
    }
    #expect(secrets.value == ["lc_pat_mock"])
  }

  /// 033b AC 7: each option sends 030d's days, under the client's title.
  @Test(arguments: [(TokenExpiry.days30, 30), (.days90, 90), (.year, 365)])
  func anExpirySendsItsDays(expiry: TokenExpiry, days: Int) async {
    let sent = LockIsolated<[(String, Int?)]>([])
    let store = TestStore(initialState: ConnectGuideFeature.State(app: .vibeCLI, mcpURL: Self.mcp)) {
      ConnectGuideFeature()
    } withDependencies: {
      $0.apiClient.createToken = { name, days in
        sent.withValue { $0.append((name, days)) }
        return PersonalToken.created("lc_pat_mock")
      }
    }

    await store.send(.tokenExpiryChanged(expiry)) {
      $0.tokenExpiry = expiry
    }
    await store.send(.createTokenButtonTapped) {
      $0.isCreatingToken = true
    }
    await store.receive(\.createTokenResponse.success) {
      $0.isCreatingToken = false
      $0.token = "lc_pat_mock"
    }
    #expect(sent.value.map(\.0) == ["Vibe CLI"])
    #expect(sent.value.map(\.1) == [days])
    #expect(store.state.tokenFootnote.contains("It expires in \(expiry.title); revoke it in Access Tokens."))
  }

  /// 033b AC 10: 030d's messages; the button is enabled again.
  @Test(arguments: [
    (APIError(statusCode: 422, message: "At most 20 access tokens: revoke one first") as any Error,
     "You have 20 tokens. Revoke one first."),
    (APIError(statusCode: 422, message: "name: too long"), "Couldn't create the token. Try again."),
    (Offline(), "Couldn't create the token. Try again."),
  ])
  func aFailedCreateSaysWhy(error: any Error, message: String) async {
    let store = TestStore(initialState: ConnectGuideFeature.State(app: .pi, mcpURL: Self.mcp)) {
      ConnectGuideFeature()
    } withDependencies: {
      $0.apiClient.createToken = { _, _ in throw error }
    }

    await store.send(.createTokenButtonTapped) {
      $0.isCreatingToken = true
    }
    await store.receive(\.createTokenResponse.failure) {
      $0.isCreatingToken = false
      $0.tokenError = message
    }
  }

  /// 033b AC 11, 033d AC 19: closing drops the token and cancels an in-flight create (the store fails on a
  /// leftover effect); reopening starts in OAuth mode.
  @Test func closingTheGuideCancelsAnInFlightCreateAndReopeningStartsOver() async {
    let store = TestStore(initialState: ConnectAIFeature.State(baseURL: Self.base)) {
      ConnectAIFeature()
    } withDependencies: {
      $0.apiClient.createToken = { _, _ in try await Task.never() }
    }

    await store.send(.appTapped(.codex)) {
      $0.guide = ConnectGuideFeature.State(app: .codex, mcpURL: $0.mcpURL)
    }
    await store.send(\.guide.tokenExpiryChanged, .year) {
      $0.guide?.tokenExpiry = .year
    }
    await store.send(\.guide.createTokenButtonTapped) {
      $0.guide?.isCreatingToken = true
    }
    await store.send(\.guide.closeButtonTapped)
    await store.receive(\.guide.dismiss) {
      $0.guide = nil
    }
    await store.send(.appTapped(.codex)) {
      $0.guide = ConnectGuideFeature.State(app: .codex, mcpURL: $0.mcpURL)
    }
  }

  /// 033b AC 11: a swipe with a token shown drops it.
  @Test func swipingTheGuideAwayDropsTheToken() async {
    var state = ConnectAIFeature.State(baseURL: Self.base)
    state.guide = ConnectGuideFeature.State(app: .claudeCode, mcpURL: state.mcpURL)
    state.guide?.token = "lc_pat_mock"
    state.guide?.copied = .token
    let store = TestStore(initialState: state) {
      ConnectAIFeature()
    }

    await store.send(.guide(.dismiss)) {
      $0.guide = nil
    }
  }
}

extension PersonalToken {
  fileprivate static func created(_ value: String) -> Self {
    PersonalToken(id: UUID(), name: "x", token: value, createdAt: Date(timeIntervalSince1970: 0))
  }
}
