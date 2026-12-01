import AskAIClient
import ComposableArchitecture
import Foundation

/// "Connect an AI App" (specs 033–033e): the deck's MCP connector URL, a guide per client, and the `/connect` page
/// to send to a computer.
@Reducer
public struct ConnectAIFeature {
  @ObservableState
  public struct State: Equatable {
    let mcpURL: URL
    /// The public setup page, shared and handed off to the Mac. Never a query or fragment (033d AC 15).
    let webURL: URL
    var urlCopied = false
    @Presents var guide: ConnectGuideFeature.State?

    init(baseURL: URL) {
      mcpURL = baseURL.appending(path: "mcp")
      webURL = baseURL.appending(path: "connect")
    }
  }

  public enum Action {
    case copyURLButtonTapped
    case appTapped(ConnectApp)
    case guide(PresentationAction<ConnectGuideFeature.Action>)
    case copiedExpired
  }

  enum CancelID { case copied }

  @Dependency(\.askAI) var askAI  // pasteboard: AskAIClient.copy, as in spec 030d
  @Dependency(\.continuousClock) var clock

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .copyURLButtonTapped:
        state.urlCopied = true
        return .run { [askAI, clock, url = state.mcpURL] send in
          askAI.copy(url.absoluteString)
          try await clock.sleep(for: .seconds(2))
          await send(.copiedExpired)
        }
        .cancellable(id: CancelID.copied, cancelInFlight: true)

      case let .appTapped(app):
        state.guide = ConnectGuideFeature.State(app: app, mcpURL: state.mcpURL)
        return .none

      case .guide:
        return .none

      case .copiedExpired:
        state.urlCopied = false
        return .none
      }
    }
    .ifLet(\.$guide, action: \.guide) {
      ConnectGuideFeature()
    }
  }
}
