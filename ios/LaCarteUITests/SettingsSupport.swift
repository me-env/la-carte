import XCTest

/// Shared by `SettingsUITests` and `SignInUITests` (separate classes so parallel workers can split them): stub
/// server with a token guard, a stub OAuth server (spec 030c), Settings navigation and sign-in helpers. Holds no
/// tests.
class SettingsTestCase: XCTestCase {
  static let goodToken = "qa-good-token"
  /// Spec 030c copy.
  static let notAllowed = "This account can't be used yet."
  static let noServer = "This build has no server set."
  static let deleteFailed = "Couldn't delete your account. Try again."
  static let deleteTitle = "Delete your account?"
  static let deleteMessage =
    "Your deck, reviews, activity and feedback are deleted from the server. This can't be undone."
  /// Mock `AuthClient`'s account (spec 030c decision 10).
  static let mockEmail = "you@example.com"
  /// Removed by spec 030c: none of these may exist anywhere.
  static let removedIDs = ["settings.token", "settings.token.reveal", "settings.url", "settings.test",
                           "settings.status", "signIn.server", "signIn.serverURL", "study.openSettings",
                           "deck.openSettings"]

  /// Spec 030f copy.
  static let useGoogle = "This email already has an account. Use Continue with Google."
  /// 030f runs: light and dark (device appearance, `-theme system`) and forest (`-theme forest`, dark scheme).
  static let themes: [(name: String, appearance: XCUIDevice.Appearance, theme: String)] =
    [("light", .light, "system"), ("dark", .dark, "system"), ("forest", .dark, "forest")]

  override func setUp() {
    continueAfterFailure = false
  }

  func uuid(_ suffix: String) -> String {
    "00000000-0000-0000-0000-" + String(repeating: "0", count: 12 - suffix.count) + suffix.uppercased()
  }

  func card(_ id: String, _ front: String, _ back: String) -> StubDeck.Card {
    .init(id: uuid(id), front: front, back: back)
  }

  /// Wraps a stub deck: any request without `Bearer <token>` gets a 401 (like the API); `/stats` can be slow.
  static func guarded(_ deck: StubDeck, token: String, statsDelay: TimeInterval)
    -> @Sendable (StubAPIServer.Request) -> StubAPIServer.Response {
    { request in
      guard request.headers["authorization"] == "Bearer \(token)" else {
        return .init(status: 401, body: #"{"detail":"Invalid token"}"#)
      }
      var response = deck.handle(request)
      if StubDeck.route(request.path) == "/stats" { response.delay = statsDelay }
      return response
    }
  }

  func startStub(_ deck: StubDeck, token: String, statsDelay: TimeInterval = 0) throws -> StubAPIServer {
    let server = StubAPIServer(handler: Self.guarded(deck, token: token, statsDelay: statsDelay))
    try server.start()
    return server
  }

  /// `-theme system` launch, signed out through the mock `AuthClient` (`LA_CARTE_AUTH`, spec 030c decision 10).
  @MainActor
  func launchSignedOut(_ mode: String = "signed-out") -> XCUIApplication {
    launch(api: .stored, environment: ["LA_CARTE_AUTH": mode])
  }

  @MainActor
  func openDeck(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let button = el(app, "study.deck")
    XCTAssertTrue(button.waitFor(timeout: 10), "study.deck missing", file: file, line: line)
    button.tap()
    waitForDeckTitle(app, file: file, line: line)
  }

  @MainActor
  func openSettings(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let gear = el(app, "deck.settings")
    XCTAssertTrue(gear.waitFor(timeout: 5), "deck.settings missing", file: file, line: line)
    gear.tap()
    waitForSheet(app, "Settings", file: file, line: line)
  }

  /// The sign-in cover is up: `signIn.google` on screen and hittable, nothing of Study or the deck reachable, no
  /// server UI. `message`: the `signIn.error` line ("" = idle, the slot holds a blank line).
  @MainActor
  func assertSignInScreen(_ app: XCUIApplication, message: String = "", hasServer: Bool = true, timeout: TimeInterval = 10,
                          file: StaticString = #filePath, line: UInt = #line) {
    let google = el(app, "signIn.google")
    XCTAssertTrue(google.waitFor(timeout: timeout), "signIn.google missing", file: file, line: line)
    // After the web-auth sheet, it can take longer than 5 s on CI before the sheet's view is gone: wait on `timeout`.
    XCTAssertTrue(poll(timeout: max(5, timeout)) { google.isHittable }, "signIn.google not hittable", file: file, line: line)
    XCTAssertEqual(google.isEnabled, hasServer, "signIn.google enabled = \(google.isEnabled)", file: file, line: line)
    XCTAssertEqual(el(app, "signIn.privacy").exists, hasServer, "signIn.privacy shown = \(!hasServer)",
                   file: file, line: line)
    let error = el(app, "signIn.error")
    let matched = poll(timeout: 5) {
      let shown = error.exists ? error.label.trimmingCharacters(in: .whitespaces) : ""
      return shown == message
    }
    XCTAssertTrue(matched, "signIn.error is '\(error.exists ? error.label : "<absent>")', expected '\(message)'",
                  file: file, line: line)
    for id in ["study.deck", "study.add", "study.card", "deck.settings"] {
      XCTAssertFalse(el(app, id).exists && el(app, id).isHittable, "\(id) reachable under the sign-in screen",
                     file: file, line: line)
    }
    assertNoServerUI(app, file: file, line: line)
    // Logo block, button, error line and Privacy stay centred on the window.
    let window = app.windows.firstMatch.frame
    XCTAssertEqual(google.frame.midX, window.midX, accuracy: 1, "signIn.google not centred: \(google.frame)",
                   file: file, line: line)
    XCTAssertGreaterThanOrEqual(google.frame.height, 44, "signIn.google under 44 pt: \(google.frame)", file: file, line: line)
    if hasServer {
      let privacy = el(app, "signIn.privacy").frame
      XCTAssertGreaterThanOrEqual(privacy.height, 44, "signIn.privacy under 44 pt: \(privacy)", file: file, line: line)
      XCTAssertGreaterThan(privacy.minY, google.frame.maxY, "Privacy not under the button", file: file, line: line)
    }
  }

  /// AC 1 / decision 7: no server URL, host, "Change" control or removed setup element anywhere.
  @MainActor
  func assertNoServerUI(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    for id in Self.removedIDs {
      XCTAssertFalse(el(app, id).exists, "\(id) still exists", file: file, line: line)
    }
    let serverish = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS[c] 'http' OR label CONTAINS[c] '127.0.0.1' OR label CONTAINS[c] 'server URL' "
        + "OR label ==[c] 'Change' OR label CONTAINS[c] 'la-carte.example' "
        // Spec 030d adds Settings → Account → "Access Tokens" (`settings.tokens`): the only allowed "token" text.
        + "OR (label CONTAINS[c] 'token' AND NOT label ==[c] 'Access Tokens')"))
    XCTAssertEqual(serverish.count, 0, "server/token UI on screen: \(serverish.allElementsBoundByIndex.map(\.label))",
                   file: file, line: line)
  }

  /// No text on screen mentions invites (AC 3).
  @MainActor
  func assertNoInviteText(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let invites = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'invit'"))
    XCTAssertEqual(invites.count, 0, "invite text: \(invites.allElementsBoundByIndex.map(\.label))", file: file, line: line)
  }

  /// The Delete Account alert's destructive button: by identifier when iOS exposes it on the alert button, else by
  /// its label. Records which one was found (030c asks for `settings.deleteAccount.confirm` on that button).
  @MainActor
  func deleteConfirmButton(_ app: XCUIApplication) -> (button: XCUIElement, byID: Bool) {
    let byID = app.alerts.buttons.matching(identifier: "settings.deleteAccount.confirm").firstMatch
    if byID.exists { return (byID, true) }
    return (app.alerts.buttons["Delete Account"].firstMatch, false)
  }

  @MainActor
  func waitUntil(_ what: String, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line,
                 _ condition: () -> Bool) {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition(), Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
    XCTAssertTrue(condition(), "timed out waiting for: \(what)", file: file, line: line)
  }

  /// A full-screen screenshot named `<name>-<light|dark|forest>`.
  @MainActor
  func shot(_ name: String, _ theme: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = "\(name)-\(theme)"
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  /// Notes a fact in the test's activity log (kept in the .xcresult and logs/, cited by the QA report).
  func note(_ text: String) {
    XCTContext.runActivity(named: text) { _ in }
    print("QA: \(text)")
  }
}

/// A stub la-carte server with the spec 030b OAuth endpoints, for the real `ASWebAuthenticationSession` path:
/// `/authorize` answers with a page (so the browser sheet stays up), or redirects to `lacarte://oauth` with a code
/// or with `access_denied`/`not_allowed`; `/token` hands out `accessToken`; deck routes need that token.
final class StubAccountServer: @unchecked Sendable {
  enum Authorize { case page, grant, notAllowed }

  static let accessToken = "qa-access-token"
  static let email = "qa-stub@example.com"
  static let widgetTokenID = "6f1e2d3c-4b5a-4968-8776-655443322110"

  let server = StubAPIServer()
  let deck: StubDeck
  private let lock = NSLock()
  private var _authorize = Authorize.page
  private var _deleteStatus = 500

  var url: String { server.url }
  var authorize: Authorize {
    get { lock.withLock { _authorize } }
    set { lock.withLock { _authorize = newValue } }
  }
  var deleteStatus: Int {
    get { lock.withLock { _deleteStatus } }
    set { lock.withLock { _deleteStatus = newValue } }
  }

  /// While held, `DELETE /me` stays open so the in-progress row (spinner, disabled) can be captured; `releaseDelete()`
  /// answers it.
  private let deleteGate = DispatchGroup()
  private var _deleteHeld = false

  func holdDelete() {
    lock.withLock {
      guard !_deleteHeld else { return }
      _deleteHeld = true
      deleteGate.enter()
    }
  }

  func releaseDelete() {
    lock.withLock {
      guard _deleteHeld else { return }
      _deleteHeld = false
      deleteGate.leave()
    }
  }

  init(deck: StubDeck) throws {
    self.deck = deck
    try server.start()
    server.handler = { [unowned self] in self.handle($0) }
  }

  func stop() {
    releaseDelete()
    server.stop()
  }

  func requests(_ method: String, _ route: String) -> [StubAPIServer.Request] {
    server.requests.filter { $0.method == method && StubDeck.route($0.path) == route }
  }

  private func handle(_ request: StubAPIServer.Request) -> StubAPIServer.Response {
    let route = StubDeck.route(request.path)
    switch (request.method, route) {
    case ("GET", "/authorize"):
      let query = URLComponents(string: "http://stub" + request.path)?.queryItems ?? []
      let state = query.first { $0.name == "state" }?.value ?? ""
      switch authorize {
      case .page:
        return .init(body: "<html><body style='font: 24px -apple-system'><h1>Stub Google</h1>"
                       + "<p>QA stub sign-in page.</p></body></html>", contentType: "text/html")
      case .grant:
        return redirect("lacarte://oauth?code=qa-code&state=\(state)&iss=\(url)")
      case .notAllowed:
        return redirect("lacarte://oauth?error=access_denied&error_description=not_allowed&state=\(state)")
      }
    case ("POST", "/token"):
      return .init(body: #"{"access_token":"\#(Self.accessToken)","token_type":"Bearer","expires_in":3600,"#
                     + #""refresh_token":"qa-refresh","scope":"deck"}"#)
    case ("POST", "/revoke"):
      return .init(body: "{}")
    case ("GET", "/privacy"):
      return .init(body: "<html><body><h1>Privacy</h1></body></html>", contentType: "text/html")
    default:
      break
    }
    guard request.headers["authorization"] == "Bearer \(Self.accessToken)" else {
      return .init(status: 401, body: #"{"detail":"Invalid token"}"#)
    }
    switch (request.method, route) {
    case ("GET", "/me"):
      return .init(body: #"{"id":"8d1f4c3e-2b6a-4f0e-9c7d-5a3b2e1f0d4c","email":"\#(Self.email)","#
                     + #""provider":"google","created_at":"2026-11-01T10:00:00Z"}"#)
    case ("POST", "/me/tokens"):
      return .init(status: 201, body: #"{"id":"\#(Self.widgetTokenID)","name":"Widget","scope":"stats","#
                     + #""token":"qa-widget-token","created_at":"2026-11-01T10:00:00Z","expires_at":null,"#
                     + #""last_used_at":null}"#)
    case ("DELETE", "/me"):
      let status = deleteStatus
      var response = StubAPIServer.Response(status: status, body: status == 204 ? "" : #"{"detail":"boom"}"#)
      response.hold = deleteGate
      return response
    case ("DELETE", _) where route.hasPrefix("/me/tokens/"):
      return .init(status: 204)
    default:
      return deck.handle(request)
    }
  }

  private func redirect(_ location: String) -> StubAPIServer.Response {
    .init(status: 302, body: "", contentType: "text/plain", headers: ["Location": location])
  }
}
