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

/// A personal access token (specs 030a/b, `/me/tokens`); `token` is only in the creation reply.
public struct PersonalToken: Decodable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var name: String?
  /// `deck` (made by the user) or `stats` (the widget's own).
  public var scope: String
  public var token: String?
  public var createdAt: Date
  public var expiresAt: Date?
  public var lastUsedAt: Date?

  public init(
    id: UUID, name: String?, scope: String = "deck", token: String? = nil, createdAt: Date, expiresAt: Date? = nil,
    lastUsedAt: Date? = nil
  ) {
    self.id = id
    self.name = name
    self.scope = scope
    self.token = token
    self.createdAt = createdAt
    self.expiresAt = expiresAt
    self.lastUsedAt = lastUsedAt
  }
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
