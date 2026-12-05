import AccessTokensFeature
import APIClient
import ActivityClient
import AskAIClient
import ComposableArchitecture
import DesignSystem
import Foundation

/// The account (sign out, delete, privacy: spec 030c; access tokens: spec 030d), connecting an AI app (spec 033), the theme
/// (spec 004), the card font (spec 041) and the AI app "Ask about this card" opens (spec 016b).
@Reducer
public struct SettingsFeature {
  @ObservableState
  public struct State: Equatable {
    @Shared(.theme) var theme
    @Shared(.cardTypeface) var cardTypeface
    @Shared(.cardFirstLetter) var cardFirstLetter
    @Shared(.appStorage(AIApp.storageKey)) var aiApp: AIApp = .vibe
    /// Nil while `GET /me` loads or when it failed (offline).
    var account: Me?
    var isSigningOut = false
    var isDeleting = false
    var alert: Alert?
    @Presents var tokens: AccessTokensFeature.State?
    /// The "Connect an AI App" row needs the server URL, which a signed-in app always has (spec 030c).
    var showsConnect = false
    @Presents var connect: ConnectAIFeature.State?

    public init() {}

    /// Settings with "Connect an AI App" already pushed: Back shows the list (spec 046).
    public init(connectingTo baseURL: URL) {
      showsConnect = true
      connect = ConnectAIFeature.State(baseURL: baseURL)
    }

    enum Alert: Equatable {
      case confirmDelete, deleteFailed
    }

    var accountTitle: String {
      account?.email ?? "Signed in"
    }

    /// Which provider the account signs in with (spec 030f decision 5); nothing until `/me` answers.
    var accountDetail: String? {
      guard let account else { return nil }
      return switch account.provider {
      case .google: "Signed in with Google"
      case .apple: "Signed in with Apple"
      case nil: "Signed in"
      }
    }
  }

  public enum Action {
    case onAppear
    case themeTapped(AppTheme)
    case cardTypefacePicked(CardTypeface)
    case firstLetterToggled(Bool)
    case aiAppPicked(AIApp)
    case closeButtonTapped
    case tokensTapped
    case connectTapped
    case signOutButtonTapped
    case privacyTapped
    case deleteAccountButtonTapped
    case deleteConfirmed
    case alertDismissed
    case meResponse(Result<Me, any Error>)
    case deleteResponse(Result<Void, any Error>)
    case tokens(PresentationAction<AccessTokensFeature.Action>)
    case connect(PresentationAction<ConnectAIFeature.Action>)
    case delegate(Delegate)

    @CasePathable
    public enum Delegate {
      case signedOut
    }
  }

  @Dependency(\.activity) var activity
  @Dependency(\.apiClient) var apiClient
  @Dependency(\.authClient) var authClient
  @Dependency(\.dismiss) var dismiss
  @Dependency(\.openURL) var openURL

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .onAppear:
        state.showsConnect = apiClient.baseURL() != nil
        return .run { [authClient] send in
          await send(.meResponse(Result { try await authClient.me() }))
        }

      case let .themeTapped(theme):
        state.$theme.withLock { $0 = theme }
        return .none

      case let .cardTypefacePicked(typeface):
        state.$cardTypeface.withLock { $0 = typeface }
        return .none

      case let .firstLetterToggled(isOn):
        state.$cardFirstLetter.withLock { $0 = isOn }
        return .none

      case let .aiAppPicked(app):
        state.$aiApp.withLock { $0 = app }
        return .none

      case .closeButtonTapped:
        return .run { [dismiss] _ in await dismiss() }

      case .tokensTapped:
        state.tokens = AccessTokensFeature.State()
        return .none

      case .connectTapped:
        guard let baseURL = apiClient.baseURL() else { return .none }
        state.connect = ConnectAIFeature.State(baseURL: baseURL)
        return .none

      case .signOutButtonTapped:
        guard !state.isSigningOut else { return .none }
        state.isSigningOut = true
        return .run { [authClient] send in
          await authClient.signOut()
          await send(.delegate(.signedOut))
        }

      case .privacyTapped:
        guard let url = apiClient.baseURL()?.appending(path: "privacy") else { return .none }
        return .run { [openURL] _ in await openURL(url) }

      case .deleteAccountButtonTapped:
        state.alert = .confirmDelete
        return .none

      case .deleteConfirmed:
        state.alert = nil
        state.isDeleting = true
        return .run { [authClient] send in
          await send(.deleteResponse(Result { try await authClient.deleteAccount() }))
        }

      case .alertDismissed:
        state.alert = nil
        return .none

      case let .meResponse(.success(account)):
        state.account = account
        return .none

      case .meResponse(.failure):
        return .none

      case .deleteResponse(.success):
        state.isDeleting = false
        return .run { [activity] send in
          activity.deleteBuffer()
          await send(.delegate(.signedOut))
        }

      case .deleteResponse(.failure):
        state.isDeleting = false
        state.alert = .deleteFailed
        return .none

      case .tokens, .connect, .delegate:
        return .none
      }
    }
    .ifLet(\.$tokens, action: \.tokens) {
      AccessTokensFeature()
    }
    .ifLet(\.$connect, action: \.connect) {
      ConnectAIFeature()
    }
  }
}

extension SharedKey where Self == AppStorageKey<AppTheme>.Default {
  /// The theme picked in Settings. Also read from the `-theme <value>` launch argument (UserDefaults argument domain).
  public static var theme: Self {
    Self[.appStorage(AppTheme.storageKey), default: .system]
  }
}

extension SharedKey where Self == AppStorageKey<CardTypeface>.Default {
  /// The card font picked in Settings (spec 041). Also read from the `-cardFont <value>` launch argument.
  public static var cardTypeface: Self {
    Self[.appStorage("cardFont"), default: .system]
  }
}

extension SharedKey where Self == AppStorageKey<Bool>.Default {
  /// "Heavier first letter" in Settings (spec 041). Also read from the `-cardFirstLetter "<true/>"` launch argument.
  public static var cardFirstLetter: Self {
    Self[.appStorage("cardFirstLetter"), default: false]
  }
}
