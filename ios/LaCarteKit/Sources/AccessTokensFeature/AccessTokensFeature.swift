import APIClient
import ComposableArchitecture
import Foundation

/// Settings → Access tokens (spec 030d): the user's personal access tokens for scripts and MCP clients, minus the
/// widget's own; create one, revoke one.
@Reducer
public struct AccessTokensFeature {
  @ObservableState
  public struct State: Equatable {
    var tokens: IdentifiedArrayOf<PersonalToken> = []
    var isLoading = false
    var loadFailed = false
    @Presents var destination: Destination.State?

    public init() {}
  }

  @Reducer
  public enum Destination {
    case create(CreateTokenFeature)
    @ReducerCaseIgnored
    case alert(AlertState<Never>)
  }

  public enum Action {
    case onAppear
    case tokensResponse(Result<[PersonalToken], any Error>)
    case addButtonTapped
    case revokeSwiped(PersonalToken.ID)
    case revokeResponse(PersonalToken, Result<Void, any Error>)
    case destination(PresentationAction<Destination.Action>)
  }

  @Dependency(\.apiClient) var apiClient

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .onAppear:
        state.isLoading = true
        return .run { [apiClient] send in
          await send(.tokensResponse(Result { try await apiClient.listTokens() }))
        }

      case let .tokensResponse(.success(tokens)):
        state.isLoading = false
        state.loadFailed = false
        state.tokens = IdentifiedArray(uniqueElements: tokens.filter { $0.scope != "stats" })
        return .none

      case .tokensResponse(.failure):
        state.isLoading = false
        state.loadFailed = state.tokens.isEmpty
        return .none

      case .addButtonTapped:
        state.destination = .create(CreateTokenFeature.State())
        return .none

      case let .revokeSwiped(id):
        guard let token = state.tokens.remove(id: id) else { return .none }
        return .run { [apiClient] send in
          await send(.revokeResponse(token, Result { try await apiClient.revokeToken(id) }))
        }

      case .revokeResponse(_, .success):
        return .none

      case let .revokeResponse(token, .failure):
        state.tokens.append(token)
        state.tokens.sort { $0.createdAt > $1.createdAt }
        state.destination = .alert(AlertState { TextState("Couldn't revoke the token. Try again.") })
        return .none

      case let .destination(.presented(.create(.delegate(.created(token))))):
        state.tokens.insert(token, at: 0)
        return .none

      case .destination:
        return .none
      }
    }
    .ifLet(\.$destination, action: \.destination)
  }
}

extension AccessTokensFeature.Destination.State: Equatable {}
