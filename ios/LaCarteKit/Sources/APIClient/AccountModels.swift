import Foundation

/// `GET /me` (spec 030a): who is signed in. `provider` is nil for the migrated owner before their first sign-in.
public struct Me: Codable, Equatable, Sendable {
  public var id: UUID
  public var email: String
  public var provider: Provider?
  public var createdAt: Date

  public enum Provider: String, Codable, Sendable {
    case apple, google
  }
}

/// `POST /token` (spec 030b): a new access and refresh token pair, both opaque.
struct TokenResponse: Decodable, Equatable, Sendable {
  var accessToken: String
  var tokenType: String
  var expiresIn: Int
  var refreshToken: String
  var scope: String
}

/// An OAuth error body, `{error, error_description}` (`/token`, and the callback's query items).
struct OAuthError: Error, Decodable, Equatable {
  var error: String
  var errorDescription: String?
}

/// `POST /me/tokens` (spec 030b): a personal access token; `token` is only in the creation reply.
struct PersonalToken: Decodable, Equatable, Sendable {
  var id: UUID
  var name: String
  var scope: String
  var token: String?
  var createdAt: Date
  var expiresAt: Date?
  var lastUsedAt: Date?
}

/// The signed-in session, kept in the Keychain item `session` (spec 030c decision 3); valid for `baseURL` only.
struct Session: Codable, Equatable, Sendable {
  var baseURL: URL
  var accessToken: String
  var refreshToken: String
  var expiresAt: Date
}

/// The widget's `stats` PAT in the Keychain item `widget-token`: the id is kept to revoke it on sign-out.
struct WidgetToken: Codable, Equatable, Sendable {
  var id: UUID
  var token: String
}

/// Why a sign-in ended without a session (specs 030c decision 2, 030f decision 2).
public enum SignInError: Error, Equatable, Sendable {
  /// The server refused the account (sign-up allowlist).
  case notAllowed
  case unverifiedEmail
  /// The email already belongs to an account of the other provider.
  case useGoogle, useApple
  /// The user closed the browser sheet or the Apple sheet: not an error to show.
  case cancelled
  case failed
}
