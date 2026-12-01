import APIClient
import AccessTokensFeature
import AskAIClient
import ComposableArchitecture
import Foundation

/// One client's guide sheet (specs 033, 033b, 033d). A presented child, so dismissing it drops the token and cancels
/// an in-flight `createToken` with no reset code. Never logged: the state can hold a token (033b decision 6).
@Reducer
public struct ConnectGuideFeature {
  @ObservableState
  public struct State: Equatable {
    let app: ConnectApp
    let mcpURL: URL
    var copied: Copied?
    /// Shown once, while the sheet is up: never stored or logged.
    var token: String?
    var isCreatingToken = false
    var tokenError: String?
    var tokenExpiry = TokenExpiry.never

    init(app: ConnectApp, mcpURL: URL) {
      self.app = app
      self.mcpURL = mcpURL
    }

    var setup: ConnectSetup? { app.setup(for: mcpURL, token: token != nil) }

    var steps: [String] { app.steps(token: token != nil) }

    /// The line under a created token (033b decision 4).
    var tokenFootnote: String {
      let lifetime = tokenExpiry == .never ? "It never expires" : "It expires in \(tokenExpiry.title)"
      return "You won't see this token again. \(lifetime); revoke it in Access Tokens. Copies clear from this iPhone "
        + "after 2 minutes."
    }
  }

  enum Copied: Equatable {
    case command, token
  }

  public enum Action {
    case primaryButtonTapped
    case closeButtonTapped
    case tokenExpiryChanged(TokenExpiry)
    case createTokenButtonTapped
    case createTokenResponse(Result<String, any Error>)
    case copyTokenButtonTapped
    case copiedExpired
  }

  enum CancelID { case copied }

  /// `POST /me/tokens` answered without the value it shows once.
  struct MissingTokenValue: Error {}

  @Dependency(\.apiClient) var apiClient  // createToken only (033b AC 12)
  @Dependency(\.askAI) var askAI
  @Dependency(\.continuousClock) var clock
  @Dependency(\.dismiss) var dismiss
  @Dependency(\.openURL) var openURL

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .primaryButtonTapped:
        if let setup = state.setup {
          return copy(setup.command, as: .command, state: &state)
        }
        guard let page = state.app.page else { return .none }
        return .run { [askAI, openURL, dismiss, url = state.mcpURL] _ in
          askAI.copy(url.absoluteString)
          await openURL(page)
          await dismiss()
        }

      case .closeButtonTapped:
        return .run { [dismiss] _ in await dismiss() }

      case let .tokenExpiryChanged(expiry):
        state.tokenExpiry = expiry
        return .none

      case .createTokenButtonTapped:
        guard !state.isCreatingToken, state.token == nil else { return .none }
        state.isCreatingToken = true
        state.tokenError = nil
        return .run { [apiClient, name = state.app.title, days = state.tokenExpiry.days] send in
          await send(
            .createTokenResponse(
              Result {
                guard let value = try await apiClient.createToken(name, days).token else { throw MissingTokenValue() }
                return value
              }
            )
          )
        }

      case let .createTokenResponse(.success(token)):
        state.isCreatingToken = false
        state.token = token
        return .none

      case let .createTokenResponse(.failure(error)):
        state.isCreatingToken = false
        state.tokenError =
          (error as? APIError)?.isTooManyTokens == true
          ? "You have 20 tokens. Revoke one first." : "Couldn't create the token. Try again."
        return .none

      case .copyTokenButtonTapped:
        guard let token = state.token else { return .none }
        return copy(token, as: .token, state: &state)

      case .copiedExpired:
        state.copied = nil
        return .none
      }
    }
  }

  /// Copies `text` and shows "Copied" on the button that did it for 2 s. A token takes the expiring, concealed
  /// pasteboard (033b decision 5); a command holds no secret.
  private func copy(_ text: String, as copied: Copied, state: inout State) -> Effect<Action> {
    state.copied = copied
    return .run { [askAI, clock] send in
      if copied == .token { askAI.copySecret(text) } else { askAI.copy(text) }
      try await clock.sleep(for: .seconds(2))
      await send(.copiedExpired)
    }
    .cancellable(id: CancelID.copied, cancelInFlight: true)
  }
}
