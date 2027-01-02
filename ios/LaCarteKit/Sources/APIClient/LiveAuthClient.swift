import AuthenticationServices
import CryptoKit
import Dependencies
import Foundation
import Security
import WidgetKit

/// Opens `url` in a browser sheet and returns the callback URL of `callbackScheme` (spec 030c decision 1).
/// A closure so tests answer with a callback of their own.
struct WebAuthSession: Sendable {
  var authenticate: @Sendable (_ url: URL, _ callbackScheme: String) async throws -> URL
}

extension AuthClient {
  /// PKCE (S256) authorization code flow against the la-carte server as client `la-carte-ios` (spec 030b/030c).
  static func live(
    baseURL: @escaping @Sendable () -> URL?,
    environment: [String: String],
    sessions: SessionStore,
    legacyToken: KeychainItem,
    widgetToken: KeychainItem,
    webAuth: WebAuthSession,
    apple: AppleAuthorization,
    reloadWidgets: @escaping @Sendable () -> Void,
    clearStatsCache: @escaping @Sendable () -> Void = { WidgetStatsCache.clear() },
    load: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
      try await URLSession.shared.data(for: $0)
    }
  ) -> AuthClient {
    let http = HTTP(
      baseURL: baseURL, credentials: .app(environment: environment, sessions: sessions, legacy: legacyToken),
      load: load, trace: .shared, timeout: APIClient.requestTimeout
    )
    let oauth = OAuth(load: load)

    @Sendable func storedWidgetToken() -> WidgetToken? {
      widgetToken.load().flatMap { try? JSONDecoder().decode(WidgetToken.self, from: Data($0.utf8)) }
    }

    /// Best effort: without it the widget shows "Sign in to see your streak" until the next launch retries.
    @Sendable func mintWidgetToken() async {
      guard
        let minted: PersonalToken = try? await http.send(
          "POST", "me/tokens", body: ["name": "Widget", "scope": "stats"]
        ),
        let token = minted.token,
        let json = try? JSONEncoder().encode(WidgetToken(id: minted.id, token: token))
      else { return }
      widgetToken.save(String(decoding: json, as: UTF8.self))
      reloadWidgets()
    }

    @Sendable func forgetCredentials() async {
      await sessions.signOut()
      widgetToken.save(nil)
      legacyToken.save(nil)
      clearStatsCache()
      reloadWidgets()
    }

    @Sendable func signIn(_ baseURL: URL) async throws(SignInError) {
      let verifier = randomString(bytes: 32)
      let state = randomString(bytes: 16)
      let callback: URL
      do {
        callback = try await webAuth.authenticate(
          authorizeURL(baseURL: baseURL, challenge: challenge(verifier), state: state), "lacarte"
        )
      } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
        throw .cancelled
      } catch {
        throw .failed
      }
      let code = try authorizationCode(callback, state: state, baseURL: baseURL)
      let tokens: TokenResponse
      do {
        tokens = try await oauth.exchange(code: code, verifier: verifier, baseURL: baseURL)
      } catch {
        throw .failed
      }
      await keep(tokens, for: baseURL)
    }

    @Sendable func signInWithApple(_ baseURL: URL) async throws(SignInError) {
      let nonce = randomString(bytes: 32)
      let credential: AppleAuthorization.Credential
      do {
        credential = try await apple.authorize([.email], sha256Hex(nonce))
      } catch let error as ASAuthorizationError where error.code == .canceled {
        throw .cancelled
      } catch {
        throw .failed
      }
      guard
        let identityToken = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }),
        let code = credential.authorizationCode.flatMap({ String(data: $0, encoding: .utf8) })
      else { throw .failed }
      let tokens: TokenResponse
      do {
        tokens = try await oauth.apple(
          identityToken: identityToken, authorizationCode: code, nonce: nonce, baseURL: baseURL
        )
      } catch let error as OAuthError {
        switch (error.error, error.errorDescription) {
        case ("access_denied", "use_google"): throw .useGoogle
        case ("access_denied", "not_allowed"): throw .notAllowed
        default: throw .failed
        }
      } catch {
        throw .failed
      }
      await keep(tokens, for: baseURL)
    }

    /// Both providers end here (spec 030c decisions 3, 5, 6): the session, then the widget's token, then no legacy one.
    @Sendable func keep(_ tokens: TokenResponse, for baseURL: URL) async {
      await sessions.save(tokens, for: baseURL)
      legacyToken.save(nil)
      await mintWidgetToken()
    }

    return AuthClient(
      signIn: signIn,
      signInWithApple: signInWithApple,
      signOut: {
        if let baseURL = baseURL() {
          if let widget = storedWidgetToken() {
            _ = try? await http.data("DELETE", "me/tokens/\(widget.id)")
          }
          if let session = sessions.session(for: baseURL) {
            await oauth.revoke(session.refreshToken, baseURL: baseURL)
          }
        }
        await forgetCredentials()
      },
      deleteAccount: {
        _ = try await http.data("DELETE", "me")
        await forgetCredentials()
      },
      me: {
        try await http.send("GET", "me")
      },
      mintWidgetTokenIfMissing: {
        guard storedWidgetToken() == nil, let baseURL = baseURL(), sessions.session(for: baseURL) != nil else { return }
        await mintWidgetToken()
      }
    )
  }

  static func authorizeURL(baseURL: URL, challenge: String, state: String) -> URL {
    baseURL.appending(path: "authorize").appending(queryItems: [
      URLQueryItem(name: "response_type", value: "code"),
      URLQueryItem(name: "client_id", value: OAuth.clientID),
      URLQueryItem(name: "redirect_uri", value: OAuth.redirectURI),
      URLQueryItem(name: "code_challenge", value: challenge),
      URLQueryItem(name: "code_challenge_method", value: "S256"),
      URLQueryItem(name: "state", value: state),
      URLQueryItem(name: "scope", value: "deck"),
      URLQueryItem(name: "resource", value: OAuth.resource(baseURL).absoluteString),
    ])
  }

  /// The code of a callback that answers our `state` from our server's issuer (RFC 9207), or why there is none.
  static func authorizationCode(_ callback: URL, state: String, baseURL: URL) throws(SignInError) -> String {
    let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
    guard value("state") == state else { throw .failed }
    if let error = value("error") {
      switch (error, value("error_description")) {
      case ("access_denied", "not_allowed"): throw .notAllowed
      case ("access_denied", "unverified_email"): throw .unverifiedEmail
      case ("access_denied", "use_apple"): throw .useApple
      case ("access_denied", "cancelled"): throw .cancelled
      default: throw .failed
      }
    }
    guard let issuer = value("iss"), origin(issuer) == origin(baseURL.absoluteString), let code = value("code")
    else { throw .failed }
    return code
  }

  /// `scheme://host[:port]`, so `https://a.example/` and `https://a.example` match.
  private static func origin(_ string: String) -> String? {
    guard let components = URLComponents(string: string), let scheme = components.scheme, let host = components.host
    else { return nil }
    return "\(scheme)://\(host)" + (components.port.map { ":\($0)" } ?? "")
  }

  /// The S256 code challenge of a PKCE verifier.
  static func challenge(_ verifier: String) -> String {
    base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
  }

  /// The form of the nonce Apple signs into the identity token; the server checks the raw one against it.
  static func sha256Hex(_ string: String) -> String {
    SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  /// `bytes` random bytes, base64url: 32 bytes make a 43-character PKCE verifier or Apple nonce.
  private static func randomString(bytes: Int) -> String {
    var data = Data(count: bytes)
    let status = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, bytes, $0.baseAddress!) }
    precondition(status == errSecSuccess, "No random bytes for PKCE")
    return base64URL(data)
  }

  private static func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }
}

/// Every Home Screen widget re-reads its token and stats.
@Sendable func reloadWidgetTimelines() {
  WidgetCenter.shared.reloadAllTimelines()
}

extension WebAuthSession {
  /// `ASWebAuthenticationSession`, ephemeral: no shared Safari cookies, and no "wants to use … to sign in" alert.
  /// The session is kept until it finishes: nothing else retains it once `start()` returns.
  static let browser = WebAuthSession { @MainActor url, callbackScheme in
    var session: ASWebAuthenticationSession?
    defer { withExtendedLifetime(session) {} }
    return try await withCheckedThrowingContinuation { continuation in
      let once = ResumeOnce(continuation)
      let started = ASWebAuthenticationSession(url: url, callback: .customScheme(callbackScheme)) { callback, error in
        once.resume(with: callback.map { .success($0) } ?? .failure(error ?? URLError(.unknown)))
      }
      started.prefersEphemeralWebBrowserSession = true
      started.presentationContextProvider = KeyWindow.shared
      session = started
      if !started.start() {
        once.resume(with: .failure(URLError(.cannotLoadFromNetwork)))
      }
    }
  }
}

/// Resumes a continuation at most once: when `start()` fails, the session may still call its completion handler.
struct ResumeOnce<Value: Sendable>: Sendable {
  private let continuation: LockIsolated<CheckedContinuation<Value, any Error>?>

  init(_ continuation: CheckedContinuation<Value, any Error>) {
    self.continuation = LockIsolated(continuation)
  }

  func resume(with result: Result<Value, any Error>) {
    continuation.withValue { $0.take() }?.resume(with: result)
  }
}

/// Presents the browser sheet and Apple's sheet over the app's key window.
@MainActor
final class KeyWindow: NSObject, ASWebAuthenticationPresentationContextProviding,
  ASAuthorizationControllerPresentationContextProviding
{
  static let shared = KeyWindow()

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    anchor
  }

  func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    anchor
  }

  private var anchor: ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    if let window = scenes.lazy.compactMap(\.keyWindow).first { return window }
    // Only the app's own screen starts a sign-in, so there is always a scene.
    guard let scene = scenes.first else { preconditionFailure("No window scene for the sign-in sheet") }
    return ASPresentationAnchor(windowScene: scene)
  }
}
