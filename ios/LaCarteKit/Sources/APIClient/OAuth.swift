import Foundation

/// The la-carte server's OAuth endpoints, as its built-in public client `la-carte-ios` (spec 030b): form-encoded
/// requests, no bearer token.
struct OAuth: Sendable {
  static let clientID = "la-carte-ios"
  static let redirectURI = "lacarte://oauth"

  let load: @Sendable (URLRequest) async throws -> (Data, URLResponse)

  func exchange(code: String, verifier: String, baseURL: URL) async throws -> TokenResponse {
    try await token(
      baseURL.appending(path: "token"),
      [
        "grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirectURI,
        "client_id": Self.clientID, "code_verifier": verifier, "resource": Self.resource(baseURL).absoluteString,
      ]
    )
  }

  func refresh(_ session: Session) async throws -> TokenResponse {
    try await token(
      session.baseURL.appending(path: "token"),
      ["grant_type": "refresh_token", "refresh_token": session.refreshToken, "client_id": Self.clientID]
    )
  }

  /// Sign in with Apple (spec 030e): the credential from Apple's sheet and the raw nonce whose SHA-256 hex Apple
  /// signed into the identity token. Answers like `/token`.
  func apple(identityToken: String, authorizationCode: String, nonce: String, baseURL: URL) async throws
    -> TokenResponse
  {
    try await token(
      baseURL.appending(path: "oauth/apple"),
      [
        "client_id": Self.clientID, "identity_token": identityToken, "authorization_code": authorizationCode,
        "nonce": nonce,
      ]
    )
  }

  /// Best effort: the session is deleted locally whatever the answer.
  func revoke(_ token: String, baseURL: URL) async {
    _ = try? await post(baseURL.appending(path: "revoke"), ["token": token, "client_id": Self.clientID])
  }

  /// The protected resource the tokens are for: the server's MCP endpoint, which also covers REST.
  static func resource(_ baseURL: URL) -> URL {
    baseURL.appending(path: "mcp")
  }

  /// A 4xx answer throws its `OAuthError` body (`invalid_grant` for a dead refresh token).
  private func token(_ url: URL, _ form: [String: String]) async throws -> TokenResponse {
    let (data, statusCode) = try await post(url, form)
    guard (200..<300).contains(statusCode) else {
      throw (try? JSONDecoder.api.decode(OAuthError.self, from: data))
        ?? APIError(statusCode: statusCode, message: String(decoding: data, as: UTF8.self))
    }
    return try JSONDecoder.api.decode(TokenResponse.self, from: data)
  }

  private func post(_ url: URL, _ form: [String: String]) async throws -> (Data, Int) {
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.timeoutInterval = APIClient.requestTimeout
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data(Self.formEncoded(form).utf8)
    let (data, response) = try await load(request)
    return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
  }

  static func formEncoded(_ form: [String: String]) -> String {
    let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    return form.sorted { $0.key < $1.key }
      .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
      .joined(separator: "&")
  }
}
