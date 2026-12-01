import APIClient
import AskAIClient
import ComposableArchitecture
import Foundation

/// The "New Token" sheet (spec 030d decisions 2–4): a name and an expiry, then the token's value shown once.
@Reducer
public struct CreateTokenFeature {
  @ObservableState
  public struct State: Equatable {
    var name = ""
    var expiry = TokenExpiry.never
    var isCreating = false
    var errorMessage: String?
    /// The new token, shown on this screen only: never stored on the device or logged.
    var value: String?
    var isCopied = false

    var canCreate: Bool {
      !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isCreating
    }

    var isDismissDisabled: Bool { isCreating || value != nil }
  }

  public enum Action: BindableAction {
    case binding(BindingAction<State>)
    case cancelButtonTapped
    case createButtonTapped
    case createResponse(Result<PersonalToken, any Error>)
    case copyButtonTapped
    case doneButtonTapped
    case delegate(Delegate)

    @CasePathable
    public enum Delegate {
      /// The new token as the list shows it: without its value.
      case created(PersonalToken)
    }
  }

  static let maxNameLength = 60

  @Dependency(\.apiClient) var apiClient
  @Dependency(\.askAI) var askAI  // pasteboard: AskAIClient.copySecret, spec 033b decision 5
  @Dependency(\.dismiss) var dismiss

  public var body: some ReducerOf<Self> {
    BindingReducer()
    Reduce { state, action in
      switch action {
      case .binding(\.name):
        state.name = String(String.UnicodeScalarView(state.name.unicodeScalars.prefix(Self.maxNameLength)))
        return .none

      case .binding:
        return .none

      case .cancelButtonTapped, .doneButtonTapped:
        return .run { [dismiss] _ in await dismiss() }

      case .createButtonTapped:
        guard state.canCreate else { return .none }
        state.isCreating = true
        state.errorMessage = nil
        let name = state.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return .run { [apiClient, days = state.expiry.days] send in
          await send(.createResponse(Result { try await apiClient.createToken(name, days) }))
        }

      case let .createResponse(.success(token)):
        state.isCreating = false
        state.value = token.token
        var listed = token
        listed.token = nil
        return .send(.delegate(.created(listed)))

      case let .createResponse(.failure(error)):
        state.isCreating = false
        state.errorMessage =
          (error as? APIError)?.isTooManyTokens == true
          ? "You have 20 tokens. Revoke one first." : "Couldn't create the token. Try again."
        return .none

      case .copyButtonTapped:
        guard let value = state.value else { return .none }
        state.isCopied = true
        return .run { [askAI] _ in askAI.copySecret(value) }

      case .delegate:
        return .none
      }
    }
  }
}
