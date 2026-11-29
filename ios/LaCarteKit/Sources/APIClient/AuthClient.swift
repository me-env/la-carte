import Dependencies
import DependenciesMacros
import Foundation

/// Signing in and out of the la-carte server, and the account itself (spec 030c). The session it creates is what
/// the live `APIClient` sends; the reducers only see success or a `SignInError`.
@DependencyClient
public struct AuthClient: Sendable {
  /// Google through the server's `/authorize` in a browser sheet, then `/token`; also mints the widget's token.
  /// Throws a `SignInError` (untyped: `@DependencyClient` can't build typed-throws endpoints).
  public var signIn: @Sendable (_ baseURL: URL) async throws -> Void
  /// Apple's native sheet, then `POST /oauth/apple` (spec 030f); stores the session like `signIn`. Throws a
  /// `SignInError`.
  public var signInWithApple: @Sendable (_ baseURL: URL) async throws -> Void
  /// Revokes what it can on the server (best effort), then forgets the session and the widget and legacy tokens.
  public var signOut: @Sendable () async -> Void
  /// `DELETE /me`, then the same local cleanup as `signOut`. Throws and keeps everything when the server refuses.
  public var deleteAccount: @Sendable () async throws -> Void
  public var me: @Sendable () async throws -> Me
  /// Retries minting the widget's token at launch when the one after sign-in failed (spec 030c decision 6).
  public var mintWidgetTokenIfMissing: @Sendable () async -> Void
}

extension AuthClient: DependencyKey {
  public static var liveValue: AuthClient {
    let environment = ProcessInfo.processInfo.environment
    if APIClient.mockMode(environment) != nil {
      return .inMemory(mode: environment["LA_CARTE_AUTH"], isSignedIn: InMemoryAuth.isSignedIn)
    }
    return .live(
      baseURL: { APIClient.serverURL(environment: environment) },
      environment: environment,
      sessions: .live,
      legacyToken: .apiToken,
      widgetToken: .widgetToken,
      webAuth: .browser,
      apple: .system,
      reloadWidgets: reloadWidgetTimelines
    )
  }

  public static let testValue = AuthClient()

  public static var previewValue: AuthClient {
    .inMemory(mode: nil, isSignedIn: LockIsolated(true))
  }

  /// The mock sign-in of `LA_CARTE_AUTH` (specs 030c decision 10, 030f decision 7): no browser or Apple sheet; after
  /// 0.3 s `not-allowed` is refused, `use-google` refuses Apple only, and any other mode signs in with the provider
  /// tapped. `isSignedIn` is what the mock deck's `isConfigured` reads.
  static func inMemory(mode: String?, isSignedIn: LockIsolated<Bool>) -> AuthClient {
    let provider = LockIsolated(Me.Provider.google)
    @Sendable func signIn(with signedInProvider: Me.Provider) async throws {
      try? await Task.sleep(for: .seconds(0.3))
      guard mode != "not-allowed" else { throw SignInError.notAllowed }
      guard mode != "use-google" || signedInProvider != .apple else { throw SignInError.useGoogle }
      provider.setValue(signedInProvider)
      isSignedIn.setValue(true)
    }
    return AuthClient(
      signIn: { _ in try await signIn(with: .google) },
      signInWithApple: { _ in try await signIn(with: .apple) },
      signOut: { isSignedIn.setValue(false) },
      deleteAccount: { isSignedIn.setValue(false) },
      me: {
        Me(
          id: UUID(uuidString: "8d1f4c3e-2b6a-4f0e-9c7d-5a3b2e1f0d4c")!, email: "you@example.com",
          provider: provider.value, createdAt: Date(timeIntervalSince1970: 1_795_000_000)
        )
      },
      mintWidgetTokenIfMissing: {}
    )
  }
}

/// The mock modes' shared sign-in state: one value for `AuthClient` and the mock deck's `APIClient`.
enum InMemoryAuth {
  /// `LA_CARTE_API=mock*` alone starts signed in; any `LA_CARTE_AUTH` mode starts signed out.
  static let isSignedIn = LockIsolated(ProcessInfo.processInfo.environment["LA_CARTE_AUTH"] == nil)
  /// A reserved domain: the mock has no server, but the privacy links need a base URL.
  static let baseURL = URL(string: "https://la-carte.example")!
}

extension DependencyValues {
  public var authClient: AuthClient {
    get { self[AuthClient.self] }
    set { self[AuthClient.self] = newValue }
  }
}
