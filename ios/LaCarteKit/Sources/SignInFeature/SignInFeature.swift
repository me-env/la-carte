import APIClient
import ComposableArchitecture
import Foundation

/// The full-screen sign-in shown while nobody is signed in (spec 030c): one button per identity provider, one line
/// for what went wrong, and the privacy policy.
@Reducer
public struct SignInFeature {
  @ObservableState
  public struct State: Equatable {
    var status: Status

    /// `message` is what the screen opens with: an expired session, or a build without a server.
    public init(message: Message? = nil) {
      status = message.map(Status.failed) ?? .idle
    }

    public enum Status: Equatable {
      case idle, failed(Message), signedIn
      /// The provider tapped: its button shows the spinner (spec 030f decision 4).
      case signingIn(Me.Provider)
    }

    public enum Message: Equatable, Sendable {
      case notAllowed, unverifiedEmail, useGoogle, useApple, failed, sessionExpired, noServer

      var text: String {
        switch self {
        case .notAllowed: "This account can't be used yet."
        case .unverifiedEmail: "Use a Google account with a verified email."
        case .useGoogle: "This email already has an account. Use Continue with Google."
        case .useApple: "This email already has an account. Use Continue with Apple."
        case .failed: "Couldn't sign in. Try again."
        case .sessionExpired: "You were signed out. Sign in again."
        case .noServer: "This build has no server set."
        }
      }
    }

    var message: Message? {
      if case let .failed(message) = status { message } else { nil }
    }

    /// Without a server (a from-source build without `LA_CARTE_DEFAULT_API_URL`) there is nothing to sign in to.
    var hasServer: Bool { message != .noServer }
    var signingInWith: Me.Provider? {
      if case let .signingIn(provider) = status { provider } else { nil }
    }
  }

  public enum Action {
    case appleButtonTapped
    case googleButtonTapped
    case privacyTapped
    case signInResponse(Result<Void, SignInError>)
    case delegate(Delegate)

    @CasePathable
    public enum Delegate {
      case signedIn
    }
  }

  @Dependency(\.apiClient) var apiClient
  @Dependency(\.authClient) var authClient
  @Dependency(\.openURL) var openURL

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .appleButtonTapped:
        return signIn(with: .apple, state: &state)

      case .googleButtonTapped:
        return signIn(with: .google, state: &state)

      case .privacyTapped:
        guard let url = apiClient.baseURL()?.appending(path: "privacy") else { return .none }
        return .run { [openURL] _ in await openURL(url) }

      case .signInResponse(.success):
        state.status = .signedIn
        return .send(.delegate(.signedIn))

      case .signInResponse(.failure(.cancelled)):
        state.status = .idle
        return .none

      case let .signInResponse(.failure(error)):
        state.status = .failed(Self.message(error))
        return .none

      case .delegate:
        return .none
      }
    }
  }

  private func signIn(with provider: Me.Provider, state: inout State) -> Effect<Action> {
    guard state.signingInWith == nil, state.hasServer else { return .none }
    guard let baseURL = apiClient.baseURL() else {
      state.status = .failed(.noServer)
      return .none
    }
    state.status = .signingIn(provider)
    let signIn = provider == .apple ? authClient.signInWithApple : authClient.signIn
    return .run { send in
      do {
        try await signIn(baseURL)
        await send(.signInResponse(.success(())))
      } catch {
        await send(.signInResponse(.failure(error as? SignInError ?? .failed)))
      }
    }
  }

  private static func message(_ error: SignInError) -> State.Message {
    switch error {
    case .notAllowed: .notAllowed
    case .unverifiedEmail: .unverifiedEmail
    case .useGoogle: .useGoogle
    case .useApple: .useApple
    case .cancelled, .failed: .failed
    }
  }
}
