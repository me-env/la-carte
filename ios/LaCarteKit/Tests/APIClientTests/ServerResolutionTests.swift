import Dependencies
import Foundation
import Testing

@testable import APIClient

/// Spec 030c decision 5: the server is fixed at build time (launch env > Info.plist), and a request carries the
/// launch env token > the session > the legacy `api-token`, resolved on every request.
struct ServerResolutionTests {
  static let base = URL(string: "https://deck.example.com")!

  @Test func launchEnvURLWinsOverTheBuildDefault() {
    let url = APIClient.resolvedBaseURL(
      environment: ["LA_CARTE_API_URL": "http://127.0.0.1:8123"], buildDefault: "https://cards.example.com"
    )
    #expect(url == URL(string: "http://127.0.0.1:8123"))
  }

  @Test func theBuildDefaultIsUsedOtherwise() {
    #expect(
      APIClient.resolvedBaseURL(environment: [:], buildDefault: "https://cards.example.com")
        == URL(string: "https://cards.example.com")
    )
    #expect(
      APIClient.resolvedBaseURL(environment: ["LA_CARTE_API_URL": ""], buildDefault: " http://10.0.0.2:8000 ")
        == URL(string: "http://10.0.0.2:8000")
    )
  }

  @Test func missingOrInvalidURLMeansNoServer() {
    // An empty build setting reaches the Info.plist as "".
    for value in [nil, "", "   ", "ftp://x", "localhost", "cards.example.com"] {
      #expect(APIClient.resolvedBaseURL(environment: [:], buildDefault: value) == nil)
      #expect(APIClient.resolvedBaseURL(environment: ["LA_CARTE_API_URL": value ?? ""], buildDefault: nil) == nil)
    }
  }

  @Test func theURLSettingsUsedToStoreIsIgnored() {
    AppGroup.defaults.set("https://cards.example.com", forKey: "apiURL")
    defer { AppGroup.defaults.removeObject(forKey: "apiURL") }
    // The test bundle has no `LaCarteDefaultAPIURL`.
    #expect(APIClient.serverURL(environment: [:]) == nil)
    #expect(APIClient.serverURL(environment: ["LA_CARTE_API_URL": "http://127.0.0.1:8123"]) != nil)
  }

  @Test func theLaunchTokenWinsOverTheSessionAndTheLegacyToken() async throws {
    let (client, requests) = signedIn(environment: ["LA_CARTE_API_TOKEN": "env"], session: true, legacy: "legacy")
    _ = try await client.stats()
    #expect(requests.value.map(\.bearer) == ["env"])
  }

  @Test func theSessionWinsOverTheLegacyToken() async throws {
    let (client, requests) = signedIn(session: true, legacy: "legacy")
    _ = try await client.stats()
    #expect(requests.value.map(\.bearer) == ["lc_at_live"])
  }

  /// AC 14: the owner's phone keeps working on its old token until they sign in.
  @Test func aLegacyTokenAloneKeepsTheAppSignedIn() async throws {
    let (client, requests) = signedIn(legacy: "legacy")
    #expect(client.isConfigured())
    _ = try await client.stats()
    #expect(requests.value.map(\.bearer) == ["legacy"])
  }

  @Test func configuredOnlyWithAURLAndACredential() {
    #expect(!signedIn().client.isConfigured())
    #expect(signedIn(session: true).client.isConfigured())
    #expect(signedIn(environment: ["LA_CARTE_API_TOKEN": "env"]).client.isConfigured())
    #expect(!signedIn(legacy: "").client.isConfigured())
    #expect(!signedIn(session: true, baseURL: nil).client.isConfigured())
    // A session is valid for its own server only.
    #expect(!signedIn(session: true, baseURL: URL(string: "https://other.example.com")).client.isConfigured())
  }

  @Test func theMockDeckIsConfiguredOnlyWhileTheMockIsSignedIn() {
    #expect(APIClient.inMemory(cards: []).isConfigured())
    #expect(APIClient.mockMode(["LA_CARTE_AUTH": "signed-out"]) == "mock")
    #expect(APIClient.mockMode(["LA_CARTE_API": "mock-notes", "LA_CARTE_AUTH": "signed-out"]) == "mock-notes")
    #expect(APIClient.mockMode([:]) == nil)
  }

  @Test func aRequestWithoutAURLThrowsBeforeAnyNetworkCall() async {
    let client = APIClient.live(baseURL: { nil }, token: { "s3" })
    await #expect(throws: URLError(.unsupportedURL)) { try await client.stats() }
  }

  @Test func onlyA401OrA403MeansTheTokenWasRejected() {
    #expect(APIError(statusCode: 401, message: "").isUnauthorized)
    #expect(APIError(statusCode: 403, message: "").isUnauthorized)
    #expect(!APIError(statusCode: 404, message: "").isUnauthorized)
    #expect(!APIError(statusCode: 500, message: "").isUnauthorized)
  }

  private func signedIn(
    environment: [String: String] = [:], session: Bool = false, legacy: String? = nil, baseURL: URL? = base
  ) -> (client: APIClient, requests: LockIsolated<[URLRequest]>) {
    let item = KeychainItem.inMemory()
    let sessions = SessionStore(item: item, now: { Date(timeIntervalSince1970: 0) }) { _ in
      Issue.record("refreshed a fresh session")
      throw URLError(.notConnectedToInternet)
    }
    if session {
      sessions.save(
        Session(baseURL: Self.base, accessToken: "lc_at_live", refreshToken: "lc_rt_1", expiresAt: Date(timeIntervalSince1970: 3600))
      )
    }
    let requests = LockIsolated<[URLRequest]>([])
    let client = APIClient.live(
      baseURL: { baseURL },
      credentials: .app(environment: environment, sessions: sessions, legacy: .inMemory(legacy)),
      load: { request in
        requests.withValue { $0.append(request) }
        return (Data(DeckStats.json.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
      }
    )
    return (client, requests)
  }
}

extension URLRequest {
  /// The bearer token the request carries.
  var bearer: String? {
    value(forHTTPHeaderField: "Authorization").map { String($0.dropFirst("Bearer ".count)) }
  }
}

extension DeckStats {
  static let json = """
    {"total":0,"due":0,"new":0,"reviewed_today":0,"next_due":null,"streak":0,
     "history":"","history_start":"2026-11-01"}
    """
}
