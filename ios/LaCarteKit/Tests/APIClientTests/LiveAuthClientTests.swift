import AuthenticationServices
import Dependencies
import Foundation
import Testing

@testable import APIClient

/// Spec 030c AC 7, 13, 14 and 030f AC 5, 6: the PKCE flow and Sign in with Apple against a stubbed server, browser
/// sheet and Apple sheet, the widget's token, sign-out and deletion.
struct LiveAuthClientTests {
  static let base = URL(string: "https://deck.example.com")!
  static let now = Date(timeIntervalSince1970: 1_795_000_000)
  static let widgetID = UUID(uuidString: "3f2a1b0c-9d8e-4f7a-8b6c-5d4e3f2a1b0c")!
  static let stats = DeckStats(total: 3, due: 1, new: 1, reviewedToday: 2, nextDue: nil)

  @Test func signInRunsPKCEAndStoresTheSessionTheWidgetTokenAndDropsTheLegacyToken() async throws {
    let harness = Harness(legacy: "legacy")
    try await harness.client.signIn(Self.base)

    let authorize = try #require(harness.authorizeURL.value)
    let query = Self.query(authorize)
    #expect(authorize.path() == "/authorize")
    #expect(query["response_type"] == "code")
    #expect(query["client_id"] == "la-carte-ios")
    #expect(query["redirect_uri"] == "lacarte://oauth")
    #expect(query["code_challenge_method"] == "S256")
    #expect(query["scope"] == "deck")
    #expect(query["resource"] == "https://deck.example.com/mcp")
    #expect((query["state"] ?? "").count >= 16)

    let token = try #require(harness.requests.value.first { $0.url?.path() == "/token" })
    let form = Self.form(token)
    #expect(token.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
    #expect(form["grant_type"] == "authorization_code")
    #expect(form["code"] == "lc_ac_1")
    #expect(form["redirect_uri"] == "lacarte://oauth")
    #expect(form["client_id"] == "la-carte-ios")
    #expect(form["resource"] == "https://deck.example.com/mcp")
    let verifier = try #require(form["code_verifier"])
    #expect(verifier.count == 43)
    #expect(AuthClient.challenge(verifier) == query["code_challenge"])

    #expect(
      SessionRefreshTests.stored(harness.session)
        == Session(baseURL: Self.base, accessToken: "lc_at_1", refreshToken: "lc_rt_1", expiresAt: Self.now.addingTimeInterval(3600))
    )
    #expect(harness.legacy.load() == nil)

    let mint = try #require(harness.requests.value.first { $0.url?.path() == "/me/tokens" })
    #expect(mint.httpMethod == "POST")
    #expect(mint.bearer == "lc_at_1")
    #expect(try JSONSerialization.jsonObject(with: mint.httpBody ?? Data()) as? [String: String] == ["name": "Widget", "scope": "stats"])
    #expect(harness.widgetTokenValue == WidgetToken(id: Self.widgetID, token: "lc_pat_widget"))
    #expect(harness.reloads.value == 1)
  }

  @Test func aCallbackWithAnotherStateIsRefused() async {
    let harness = Harness(callback: { _ in "lacarte://oauth?code=lc_ac_1&state=forged&iss=https://deck.example.com" })
    await #expect(throws: SignInError.failed) { try await harness.client.signIn(Self.base) }
    #expect(harness.requests.value.isEmpty)
    #expect(harness.session.load() == nil)
  }

  @Test func aCallbackFromAnotherIssuerIsRefused() async {
    let harness = Harness(callback: { "lacarte://oauth?code=lc_ac_1&state=\($0)&iss=https://evil.example.com" })
    await #expect(throws: SignInError.failed) { try await harness.client.signIn(Self.base) }
    #expect(harness.requests.value.isEmpty)
  }

  @Test(arguments: [
    ("not_allowed", SignInError.notAllowed), ("unverified_email", .unverifiedEmail), ("cancelled", .cancelled),
    ("use_apple", .useApple), ("sign_in_failed", .failed),
  ])
  func aRefusalMapsToItsError(description: String, expected: SignInError) async {
    let harness = Harness(callback: {
      "lacarte://oauth?error=access_denied&error_description=\(description)&state=\($0)"
    })
    await #expect(throws: expected) { try await harness.client.signIn(Self.base) }
    #expect(harness.requests.value.isEmpty)
  }

  @Test func signInWithAppleSendsTheCredentialAndNonceThenStoresTheSessionLikeGoogle() async throws {
    let harness = Harness(legacy: "legacy")
    try await harness.client.signInWithApple(Self.base)

    let (scopes, hashedNonce) = try #require(harness.appleRequest.value)
    #expect(scopes == [.email])
    let request = try #require(harness.requests.value.first)
    #expect(request.url?.path() == "/oauth/apple")
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
    var form = Self.form(request)
    let nonce = try #require(form["nonce"])
    form["nonce"] = nil
    #expect(nonce.count == 43)
    #expect(AuthClient.sha256Hex(nonce) == hashedNonce)
    #expect(hashedNonce.count == 64)
    #expect(form == ["client_id": "la-carte-ios", "identity_token": "eyJ.apple.jwt", "authorization_code": "c_apple_1"])

    #expect(
      SessionRefreshTests.stored(harness.session)
        == Session(baseURL: Self.base, accessToken: "lc_at_1", refreshToken: "lc_rt_1", expiresAt: Self.now.addingTimeInterval(3600))
    )
    #expect(harness.widgetTokenValue == WidgetToken(id: Self.widgetID, token: "lc_pat_widget"))
    #expect(harness.legacy.load() == nil)
    #expect(harness.reloads.value == 1)
  }

  @Test func theNonceIsTheSHA256HexOfTheRawOne() {
    #expect(AuthClient.sha256Hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
  }

  @Test(arguments: [
    (#"{"error":"access_denied","error_description":"use_google"}"#, SignInError.useGoogle),
    (#"{"error":"access_denied","error_description":"not_allowed"}"#, .notAllowed),
    (#"{"error":"invalid_grant","error_description":"sign_in_failed"}"#, .failed),
    (#"{"error":"temporarily_unavailable"}"#, .failed),
  ])
  func anAppleRefusalMapsToItsError(body: String, expected: SignInError) async {
    let harness = Harness(appleReply: (400, body))
    await #expect(throws: expected) { try await harness.client.signInWithApple(Self.base) }
    #expect(harness.session.load() == nil)
    #expect(harness.legacy.load() == nil)
  }

  @Test(arguments: [
    AppleAuthorization.Credential(identityToken: nil, authorizationCode: Data("c_apple_1".utf8)),
    AppleAuthorization.Credential(identityToken: Data("eyJ.apple.jwt".utf8), authorizationCode: nil),
  ])
  func anAppleCredentialWithoutTokenOrCodeFailsWithoutARequest(credential: AppleAuthorization.Credential) async {
    let harness = Harness(appleCredential: credential)
    await #expect(throws: SignInError.failed) { try await harness.client.signInWithApple(Self.base) }
    #expect(harness.requests.value.isEmpty)
  }

  @Test func closingTheAppleSheetIsACancelAndOtherSheetErrorsFail() async {
    let cancelled = Harness(appleError: ASAuthorizationError(.canceled))
    await #expect(throws: SignInError.cancelled) { try await cancelled.client.signInWithApple(Self.base) }
    let failed = Harness(appleError: ASAuthorizationError(.failed))
    await #expect(throws: SignInError.failed) { try await failed.client.signInWithApple(Self.base) }
    #expect(cancelled.requests.value.isEmpty && failed.requests.value.isEmpty)
  }

  @Test func anOfflineAppleSignInFails() async {
    let harness = Harness()
    harness.offline.setValue(true)
    await #expect(throws: SignInError.failed) { try await harness.client.signInWithApple(Self.base) }
  }

  @Test func closingTheSheetIsACancel() async {
    let harness = Harness(webAuthError: ASWebAuthenticationSessionError(.canceledLogin))
    await #expect(throws: SignInError.cancelled) { try await harness.client.signIn(Self.base) }
  }

  @Test func aFailedCodeExchangeFails() async {
    let harness = Harness(tokenStatus: 400)
    await #expect(throws: SignInError.failed) { try await harness.client.signIn(Self.base) }
    #expect(harness.session.load() == nil)
  }

  @Test func aFailedWidgetTokenStillSignsInAndLaunchRetriesIt() async throws {
    let harness = Harness(mintStatus: 500)
    try await harness.client.signIn(Self.base)
    #expect(harness.session.load() != nil)
    #expect(harness.widgetToken.load() == nil)

    harness.mintStatus.setValue(201)
    await harness.client.mintWidgetTokenIfMissing()
    #expect(harness.widgetTokenValue?.token == "lc_pat_widget")

    // Already there: no second token.
    await harness.client.mintWidgetTokenIfMissing()
    #expect(harness.requests.value.filter { $0.url?.path() == "/me/tokens" }.count == 2)
  }

  @Test func withoutASessionLaunchMintsNothing() async {
    let harness = Harness(legacy: "legacy")
    await harness.client.mintWidgetTokenIfMissing()
    #expect(harness.requests.value.isEmpty)
  }

  @Test func signOutRevokesTheWidgetTokenAndTheSessionThenForgetsEverything() async throws {
    let harness = Harness()
    try await harness.client.signIn(Self.base)
    harness.legacy.save("legacy")
    WidgetStatsCache.save(Self.stats, in: harness.statsCache)
    harness.requests.setValue([])

    await harness.client.signOut()

    let deleteToken = try #require(harness.requests.value.first)
    #expect(deleteToken.httpMethod == "DELETE")
    #expect(deleteToken.url?.path() == "/me/tokens/\(Self.widgetID)")
    let revoke = try #require(harness.requests.value.last)
    #expect(revoke.url?.path() == "/revoke")
    #expect(Self.form(revoke) == ["token": "lc_rt_1", "client_id": "la-carte-ios"])
    #expect(harness.session.load() == nil)
    #expect(harness.widgetToken.load() == nil)
    #expect(harness.legacy.load() == nil)
    #expect(WidgetStatsCache.load(from: harness.statsCache) == nil)
    #expect(harness.reloads.value == 2)
  }

  @Test func signOutForgetsEverythingEvenOffline() async throws {
    let harness = Harness()
    try await harness.client.signIn(Self.base)
    harness.offline.setValue(true)

    await harness.client.signOut()

    #expect(harness.session.load() == nil)
    #expect(harness.widgetToken.load() == nil)
  }

  @Test func deletingTheAccountCallsDeleteMeThenForgetsEverything() async throws {
    let harness = Harness()
    try await harness.client.signIn(Self.base)
    harness.requests.setValue([])
    WidgetStatsCache.save(Self.stats, in: harness.statsCache)

    try await harness.client.deleteAccount()

    #expect(harness.requests.value.map { "\($0.httpMethod ?? "") \($0.url?.path() ?? "")" } == ["DELETE /me"])
    #expect(harness.session.load() == nil)
    #expect(harness.widgetToken.load() == nil)
    #expect(WidgetStatsCache.load(from: harness.statsCache) == nil)
  }

  @Test func aRefusedDeletionKeepsEverything() async throws {
    let harness = Harness()
    try await harness.client.signIn(Self.base)
    harness.deleteStatus.setValue(500)

    await #expect(throws: APIError.self) { try await harness.client.deleteAccount() }
    #expect(harness.session.load() != nil)
    #expect(harness.widgetToken.load() != nil)
  }

  @Test func meReadsTheSignedInAccount() async throws {
    let harness = Harness()
    try await harness.client.signIn(Self.base)
    let me = try await harness.client.me()
    #expect(me.email == "you@example.com")
    #expect(me.provider == .google)
  }

  /// The browser sheet's continuation survives a second answer (a failed `start()` followed by the handler).
  @Test func aSecondResumeIsIgnored() async throws {
    let url = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, any Error>) in
      let once = ResumeOnce(continuation)
      once.resume(with: .success(Self.base))
      once.resume(with: .failure(URLError(.cannotLoadFromNetwork)))
    }
    #expect(url == Self.base)
  }

  /// AC 13: the widget prefers its own token, then the legacy one; the launch env wins over both.
  @Test func theWidgetsTokenResolution() throws {
    let widget = KeychainItem.inMemory(
      String(decoding: try JSONEncoder().encode(WidgetToken(id: Self.widgetID, token: "lc_pat_widget")), as: UTF8.self)
    )
    #expect(APIClient.widgetToken(environment: [:], widgetToken: widget, legacy: .inMemory("legacy")) == "lc_pat_widget")
    #expect(APIClient.widgetToken(environment: [:], widgetToken: .inMemory(), legacy: .inMemory("legacy")) == "legacy")
    #expect(
      APIClient.widgetToken(environment: ["LA_CARTE_API_TOKEN": "env"], widgetToken: widget, legacy: .inMemory()) == "env"
    )
    #expect(APIClient.widgetToken(environment: [:], widgetToken: .inMemory(), legacy: .inMemory()) == nil)
  }

  static func query(_ url: URL) -> [String: String] {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
  }

  static func form(_ request: URLRequest) -> [String: String] {
    query(URL(string: "x:?" + String(decoding: request.httpBody ?? Data(), as: UTF8.self))!)
  }
}

/// A live `AuthClient` over in-memory Keychain items, a fake browser sheet and a fake server.
private struct Harness {
  let session = KeychainItem.inMemory()
  let widgetToken = KeychainItem.inMemory()
  /// This test's own widget stats cache: tests run in parallel and must not share the App Group's.
  let statsSuite = "LiveAuthClientTests.\(UUID())"
  let legacy: KeychainItem
  let requests = LockIsolated<[URLRequest]>([])
  let authorizeURL = LockIsolated<URL?>(nil)
  let reloads = LockIsolated(0)
  let mintStatus: LockIsolated<Int>
  let deleteStatus = LockIsolated(204)
  let offline = LockIsolated(false)
  let appleRequest = LockIsolated<([ASAuthorization.Scope], String)?>(nil)
  let client: AuthClient

  init(
    legacy: String? = nil,
    callback: @escaping @Sendable (_ state: String) -> String = {
      "lacarte://oauth?code=lc_ac_1&state=\($0)&iss=https://deck.example.com"
    },
    webAuthError: (any Error & Sendable)? = nil,
    tokenStatus: Int = 200,
    mintStatus: Int = 201,
    appleCredential: AppleAuthorization.Credential = .init(
      identityToken: Data("eyJ.apple.jwt".utf8), authorizationCode: Data("c_apple_1".utf8)
    ),
    appleError: (any Error & Sendable)? = nil,
    appleReply: (Int, String) = (
      200, #"{"access_token":"lc_at_1","token_type":"Bearer","expires_in":3600,"refresh_token":"lc_rt_1","scope":"deck"}"#
    )
  ) {
    self.legacy = .inMemory(legacy)
    self.mintStatus = LockIsolated(mintStatus)
    let base = LiveAuthClientTests.base
    let (requests, authorizeURL, reloads, mint, delete, offline, appleRequest) = (
      self.requests, self.authorizeURL, self.reloads, self.mintStatus, deleteStatus, self.offline, self.appleRequest
    )
    let load: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { request in
      guard !offline.value else { throw URLError(.notConnectedToInternet) }
      requests.withValue { $0.append(request) }
      let (status, body): (Int, String) =
        switch (request.httpMethod ?? "", request.url?.path() ?? "") {
        case ("POST", "/token"):
          tokenStatus == 200
            ? (200, #"{"access_token":"lc_at_1","token_type":"Bearer","expires_in":3600,"refresh_token":"lc_rt_1","scope":"deck"}"#)
            : (tokenStatus, #"{"error":"invalid_grant","error_description":"bad code"}"#)
        case ("POST", "/oauth/apple"): appleReply
        case ("POST", "/me/tokens"):
          (
            mint.value,
            #"{"id":"\#(LiveAuthClientTests.widgetID)","name":"Widget","scope":"stats","token":"lc_pat_widget","created_at":"2026-11-28T10:00:00Z","expires_at":null,"last_used_at":null}"#
          )
        case ("GET", "/me"):
          (200, #"{"id":"8d1f4c3e-2b6a-4f0e-9c7d-5a3b2e1f0d4c","email":"you@example.com","provider":"google","created_at":"2026-11-28T10:00:00Z"}"#)
        case ("DELETE", "/me"): (delete.value, "")
        default: (200, "")
        }
      return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
    let sessions = SessionStore(item: session, now: { LiveAuthClientTests.now }) { _ in throw URLError(.unknown) }
    client = .live(
      baseURL: { base },
      environment: [:],
      sessions: sessions,
      legacyToken: self.legacy,
      widgetToken: widgetToken,
      webAuth: WebAuthSession { url, scheme in
        #expect(scheme == "lacarte")
        authorizeURL.setValue(url)
        if let webAuthError { throw webAuthError }
        return URL(string: callback(LiveAuthClientTests.query(url)["state"] ?? ""))!
      },
      apple: AppleAuthorization { scopes, nonce in
        appleRequest.setValue((scopes, nonce))
        if let appleError { throw appleError }
        return appleCredential
      },
      reloadWidgets: { reloads.withValue { $0 += 1 } },
      clearStatsCache: { [statsSuite] in WidgetStatsCache.clear(in: UserDefaults(suiteName: statsSuite)!) },
      load: load
    )
  }

  var statsCache: UserDefaults { UserDefaults(suiteName: statsSuite)! }

  var widgetTokenValue: WidgetToken? {
    widgetToken.load().flatMap { try? JSONDecoder().decode(WidgetToken.self, from: Data($0.utf8)) }
  }
}
