import Foundation

/// Keeps the sign-in session fresh (spec 030c decision 4). One per process: refresh tokens rotate, and a second
/// refresh with the old one would make the server revoke the whole session.
actor SessionStore {
  nonisolated let item: KeychainItem
  private let now: @Sendable () -> Date
  /// `POST /token` with `grant_type=refresh_token`.
  private let refresh: @Sendable (Session) async throws -> TokenResponse
  /// The refresh in flight, shared by every request that needs it.
  private var refreshing: Task<Session, any Error>?
  /// Bumped by `signOut()`: a refresh that started before it must not write its session back.
  private var generation = 0

  /// The process's store over the Keychain item `session`.
  static let live = SessionStore(item: .session, now: { Date() }) { session in
    try await OAuth(load: { try await URLSession.shared.data(for: $0) }).refresh(session)
  }

  init(
    item: KeychainItem,
    now: @escaping @Sendable () -> Date,
    refresh: @escaping @Sendable (Session) async throws -> TokenResponse
  ) {
    self.item = item
    self.now = now
    self.refresh = refresh
  }

  /// The stored session if it belongs to `baseURL`.
  nonisolated func session(for baseURL: URL) -> Session? {
    guard let json = item.load(), let session = try? JSONDecoder().decode(Session.self, from: Data(json.utf8))
    else { return nil }
    return session.baseURL == baseURL ? session : nil
  }

  nonisolated func save(_ session: Session?) {
    item.save(session.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) })
  }

  @discardableResult
  func save(_ tokens: TokenResponse, for baseURL: URL) -> Session {
    let session = Session(
      baseURL: baseURL, accessToken: tokens.accessToken, refreshToken: tokens.refreshToken,
      expiresAt: now().addingTimeInterval(TimeInterval(tokens.expiresIn))
    )
    save(session)
    return session
  }

  /// The access token for a request, refreshed first when it expires within 60 s; nil without a session.
  func accessToken(for baseURL: URL) async throws -> String? {
    guard let session = session(for: baseURL) else { return nil }
    guard session.expiresAt.timeIntervalSince(now()) <= 60 else { return session.accessToken }
    return try await refreshed(session).accessToken
  }

  /// The token to retry with once after `rejected` got a 401: a newer one if another request already refreshed,
  /// else a refreshed one; nil without a session.
  func accessToken(after rejected: String, for baseURL: URL) async throws -> String? {
    guard let session = session(for: baseURL) else { return nil }
    guard session.accessToken == rejected else { return session.accessToken }
    return try await refreshed(session).accessToken
  }

  /// Deletes the session. A refresh still in flight is cancelled and keeps its tokens to itself.
  func signOut() {
    generation += 1
    refreshing?.cancel()
    refreshing = nil
    save(nil)
  }

  /// A dead refresh token (`invalid_grant`) deletes the session and fails like a rejected token; any other failure
  /// (offline, a server error) keeps the session for the next request.
  private func refreshed(_ session: Session) async throws -> Session {
    if let refreshing { return try await refreshing.value }
    let started = generation
    let task = Task {
      do {
        let tokens = try await refresh(session)
        guard generation == started else { throw APIError(statusCode: 401, message: "Signed out") }
        return save(tokens, for: session.baseURL)
      } catch let error as OAuthError where error.error == "invalid_grant" {
        if generation == started { save(nil) }
        throw APIError(statusCode: 401, message: "Session expired")
      }
    }
    refreshing = task
    defer { if generation == started { refreshing = nil } }
    return try await task.value
  }
}
