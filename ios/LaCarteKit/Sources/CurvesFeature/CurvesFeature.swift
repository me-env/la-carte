import APIClient
import ComposableArchitecture
import Foundation

/// The caught-up mark that opens onto the memory chart (spec 035): today's curves are prefetched, so a tap on the
/// logo morphs at once; "Show all" fetches every reviewed card once.
@Reducer
public struct CurvesFeature {
  @ObservableState
  public struct State: Equatable {
    var mode: Mode = .today
    var today: MemoryPlot?
    var all: MemoryPlot?
    /// False when nothing was reviewed today: the chart opens on all cards, with no toggle.
    var isShowAllAvailable = true
    var isChartShown = false
    var isLoadingAll = false

    var shown: MemoryPlot? { mode == .today ? today : all }
    var canOpen: Bool { shown != nil }

    public init() {}
  }

  public enum Mode: Equatable, Sendable {
    case today, all
  }

  public enum Action {
    case task
    case logoTapped
    case showAllTapped
    case todayTapped
    case curvesResponse(Result<Curves, any Error>, Mode)
  }

  @Dependency(\.apiClient) var apiClient
  @Dependency(\.calendar) var calendar
  @Dependency(\.date) var date

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .task:
        guard state.today == nil, state.all == nil else { return .none }
        return fetch(.today)

      case .logoTapped:
        guard state.canOpen else { return .none }
        state.isChartShown = true
        return .none

      case .showAllTapped:
        guard state.isShowAllAvailable, !state.isLoadingAll else { return .none }
        guard state.all == nil else {
          state.mode = .all
          return .none
        }
        state.isLoadingAll = true
        return fetch(.all)

      case .todayTapped:
        state.mode = .today
        return .none

      case let .curvesResponse(.success(curves), .today):
        if let plot = MemoryPlot(curves, history: Set(curves.cards.map(\.id)), now: date.now) {
          state.today = plot
          return .none
        }
        state.mode = .all
        state.isShowAllAvailable = false
        state.isLoadingAll = true
        return fetch(.all)

      case let .curvesResponse(.success(curves), .all):
        state.isLoadingAll = false
        state.all = MemoryPlot(curves, history: state.today?.historyIDs ?? [], now: date.now)
        if state.all != nil { state.mode = .all }
        return .none

      case .curvesResponse(.failure, .today):
        return .none

      case .curvesResponse(.failure, .all):
        state.isLoadingAll = false
        return .none
      }
    }
  }

  private enum CancelID: Hashable {
    case fetch(Mode)
  }

  /// Today = cards reviewed since the start of the local day; all = every reviewed card. Reviews from 30 days back.
  private func fetch(_ mode: Mode) -> Effect<Action> {
    let now = date.now
    let since = mode == .today ? calendar.startOfDay(for: now) : nil
    return .run { [apiClient] send in
      await send(.curvesResponse(Result { try await apiClient.curves(since, now - MemoryPlot.span) }, mode))
    }
    .cancellable(id: CancelID.fetch(mode), cancelInFlight: true)
  }
}
