import Dependencies
import Foundation
import Testing

@testable import APIClient

/// Spec 030c AC 8: the session's access token is refreshed before it expires and once after a 401; concurrent
/// requests share one refresh; a dead refresh token signs out, a network error doesn't; a refresh never outlives a
/// sign-out.
struct SessionRefreshTests {
  static let base = URL(string: "https://deck.example.com")!
  static let now = Date(timeIntervalSince1970: 1_795_000_000)
  let fresh = TokenResponse(
    accessToken: "lc_at_2", tokenType: "Bearer", expiresIn: 3600, refreshToken: "lc_rt_2", scope: "deck"
  )

  @Test func aTokenExpiringIn30SecondsIsRefreshedBeforeTheRequest() async throws {
    let refreshed = LockIsolated<[Session]>([])
    let item = Self.sessionItem(expiresIn: 30)
    let (client, requests) = Self.client(item: item, responses: [200]) { [fresh] session in
      refreshed.withValue { $0.append(session) }
      return fresh
    }

    _ = try await client.stats()

    #expect(refreshed.value.map(\.refreshToken) == ["lc_rt_1"])
    #expect(requests.value.map(\.bearer) == ["lc_at_2"])
    #expect(
      Self.stored(item)
        == Session(
          baseURL: Self.base, accessToken: "lc_at_2", refreshToken: "lc_rt_2", expiresAt: Self.now.addingTimeInterval(3600)
        )
    )
  }

  @Test func a401GetsExactlyOneRefreshAndOneRetry() async throws {
    let refreshes = LockIsolated(0)
    let (client, requests) = Self.client(item: Self.sessionItem(expiresIn: 3600), responses: [401, 200]) { [fresh] _ in
      refreshes.withValue { $0 += 1 }
      return fresh
    }

    _ = try await client.stats()

    #expect(refreshes.value == 1)
    #expect(requests.value.map(\.bearer) == ["lc_at_1", "lc_at_2"])
  }

  @Test func a401AfterTheRetryFailsWithoutAnotherRefresh() async {
    let refreshes = LockIsolated(0)
    let (client, requests) = Self.client(item: Self.sessionItem(expiresIn: 3600), responses: [401, 401]) { [fresh] _ in
      refreshes.withValue { $0 += 1 }
      return fresh
    }

    await #expect(throws: APIError.self) { try await client.stats() }
    #expect(refreshes.value == 1)
    #expect(requests.value.count == 2)
  }

  @Test func twoConcurrentRequestsShareOneRefresh() async throws {
    let refreshes = LockIsolated(0)
    let (release, releaseContinuation) = AsyncStream.makeStream(of: Void.self)
    let (client, requests) = Self.client(item: Self.sessionItem(expiresIn: 10), responses: [200, 200]) { [fresh] _ in
      refreshes.withValue { $0 += 1 }
      for await _ in release { break }
      return fresh
    }

    async let first = client.stats()
    async let second = client.stats()
    // Both requests are waiting on the refresh by then; the refresh is shared whatever the timing.
    try await Task.sleep(for: .milliseconds(100))
    releaseContinuation.yield()
    _ = try await (first, second)

    #expect(refreshes.value == 1)
    #expect(requests.value.map(\.bearer) == ["lc_at_2", "lc_at_2"])
  }

  @Test func aDeadRefreshTokenDeletesTheSessionAndTheRequestFailsUnauthorized() async {
    let item = Self.sessionItem(expiresIn: 3600)
    let (client, _) = Self.client(item: item, responses: [401]) { _ in
      throw OAuthError(error: "invalid_grant", errorDescription: nil)
    }

    await #expect {
      try await client.stats()
    } throws: { error in
      (error as? APIError)?.isUnauthorized == true
    }
    #expect(item.load() == nil)
    #expect(!client.isConfigured())
  }

  @Test func aNetworkErrorDuringRefreshKeepsTheSession() async {
    let item = Self.sessionItem(expiresIn: 30)
    let (client, requests) = Self.client(item: item, responses: []) { _ in
      throw URLError(.notConnectedToInternet)
    }

    await #expect(throws: URLError(.notConnectedToInternet)) { try await client.stats() }
    #expect(requests.value.isEmpty)
    #expect(Self.stored(item)?.refreshToken == "lc_rt_1")
    #expect(client.isConfigured())
  }

  @Test func aRefreshInFlightDuringSignOutDoesNotWriteTheSessionBack() async {
    let item = Self.sessionItem(expiresIn: 10)
    let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
    let (release, releaseContinuation) = AsyncStream.makeStream(of: Void.self)
    let sessions = SessionStore(item: item, now: { Self.now }) { [fresh] _ in
      startedContinuation.yield()
      for await _ in release { break }
      return fresh
    }

    let request = Task { try await sessions.accessToken(for: Self.base) }
    for await _ in started { break }
    await sessions.signOut()
    releaseContinuation.yield()

    await #expect(throws: APIError.self) { try await request.value }
    #expect(item.load() == nil)
  }

  static func sessionItem(expiresIn: TimeInterval) -> KeychainItem {
    let item = KeychainItem.inMemory()
    SessionStore(item: item, now: { now }) { _ in throw URLError(.unknown) }.save(
      Session(baseURL: base, accessToken: "lc_at_1", refreshToken: "lc_rt_1", expiresAt: now.addingTimeInterval(expiresIn))
    )
    return item
  }

  static func stored(_ item: KeychainItem) -> Session? {
    item.load().flatMap { try? JSONDecoder().decode(Session.self, from: Data($0.utf8)) }
  }

  /// A signed-in client whose server answers `/stats` with `responses` in turn.
  static func client(
    item: KeychainItem,
    responses: [Int],
    refresh: @escaping @Sendable (Session) async throws -> TokenResponse
  ) -> (APIClient, LockIsolated<[URLRequest]>) {
    let sessions = SessionStore(item: item, now: { now }, refresh: refresh)
    let requests = LockIsolated<[URLRequest]>([])
    let client = APIClient.live(
      baseURL: { base },
      credentials: .app(environment: [:], sessions: sessions, legacy: .inMemory()),
      load: { request in
        let index = requests.withValue {
          $0.append(request)
          return $0.count - 1
        }
        let status = index < responses.count ? responses[index] : 500
        return (
          Data((status == 200 ? DeckStats.json : #"{"detail":"Unauthorized"}"#).utf8),
          HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        )
      }
    )
    return (client, requests)
  }
}
