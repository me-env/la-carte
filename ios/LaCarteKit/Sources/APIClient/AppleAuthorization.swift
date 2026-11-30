import AuthenticationServices
import Foundation

/// Apple's sign-in sheet (spec 030f decision 1): asks for `scopes` with the hashed `nonce` and returns what the
/// credential carries. A closure so tests answer without the system sheet.
struct AppleAuthorization: Sendable {
  var authorize: @Sendable (_ scopes: [ASAuthorization.Scope], _ nonce: String) async throws -> Credential

  struct Credential: Sendable {
    var identityToken: Data?
    var authorizationCode: Data?
  }
}

extension AppleAuthorization {
  /// `ASAuthorizationController` over the key window. The controller and its delegate are kept until it finishes:
  /// the controller only holds its delegate weakly.
  static let system = AppleAuthorization { @MainActor scopes, nonce in
    let request = ASAuthorizationAppleIDProvider().createRequest()
    request.requestedScopes = scopes
    request.nonce = nonce
    let controller = ASAuthorizationController(authorizationRequests: [request])
    var delegate: AppleSheetDelegate?
    defer { withExtendedLifetime((controller, delegate)) {} }
    return try await withCheckedThrowingContinuation { continuation in
      let started = AppleSheetDelegate(ResumeOnce(continuation))
      delegate = started
      controller.delegate = started
      controller.presentationContextProvider = KeyWindow.shared
      controller.performRequests()
    }
  }
}

/// Hands the sheet's answer to the waiting sign-in.
private final class AppleSheetDelegate: NSObject, ASAuthorizationControllerDelegate {
  private let once: ResumeOnce<AppleAuthorization.Credential>

  init(_ once: ResumeOnce<AppleAuthorization.Credential>) {
    self.once = once
  }

  func authorizationController(
    controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
      once.resume(with: .failure(ASAuthorizationError(.unknown)))
      return
    }
    once.resume(
      with: .success(.init(identityToken: credential.identityToken, authorizationCode: credential.authorizationCode))
    )
  }

  func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: any Error) {
    once.resume(with: .failure(error))
  }
}
