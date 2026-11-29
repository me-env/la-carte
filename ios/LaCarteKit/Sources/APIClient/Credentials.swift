import Foundation

/// Where a request's bearer token comes from, and the one fresh token to retry with after a 401.
struct Credentials: Sendable {
  var token: @Sendable (_ baseURL: URL) async throws -> String?
  /// Nil when there is nothing to refresh: the 401 stands.
  var refreshed: @Sendable (_ rejected: String, _ baseURL: URL) async throws -> String?
  /// Whether a request would carry a token, without refreshing anything.
  var exist: @Sendable (_ baseURL: URL) -> Bool

  static func fixed(_ token: @escaping @Sendable () -> String?) -> Credentials {
    Credentials(token: { _ in token() }, refreshed: { _, _ in nil }, exist: { _ in token() != nil })
  }

  /// Spec 030c decision 5: launch env token > session (refreshed) > the legacy `api-token`.
  static func app(environment: [String: String], sessions: SessionStore, legacy: KeychainItem) -> Credentials {
    let launchToken = nonEmpty(environment["LA_CARTE_API_TOKEN"])
    return Credentials(
      token: { baseURL in
        if let launchToken { return launchToken }
        if let token = try await sessions.accessToken(for: baseURL) { return token }
        return nonEmpty(legacy.load())
      },
      refreshed: { rejected, baseURL in
        guard launchToken == nil else { return nil }
        return try await sessions.accessToken(after: rejected, for: baseURL)
      },
      exist: { baseURL in
        launchToken != nil || sessions.session(for: baseURL) != nil || nonEmpty(legacy.load()) != nil
      }
    )
  }
}

func nonEmpty(_ string: String?) -> String? {
  string.flatMap { $0.isEmpty ? nil : $0 }
}
