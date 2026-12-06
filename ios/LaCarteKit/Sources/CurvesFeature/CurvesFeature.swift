import APIClient
import ComposableArchitecture
import Foundation

/// The caught-up mark that opens onto the memory chart and closes back to it (spec 035): today's curves are
/// prefetched, so a tap on the logo morphs at once; with nothing reviewed today the chart shows every reviewed card.
@Reducer
public struct CurvesFeature {
  @ObservableState
  public struct State: Equatable {
    var plot: MemoryPlot?
    var isChartShown = false

    var canOpen: Bool { plot != nil }

    public init() {}
  }

  public enum Action {
    case task
    case logoTapped
    case chartTapped
    case todayResponse(Result<Curves, any Error>)
    case allResponse(Result<Curves, any Error>)
  }

  @Dependency(\.apiClient) var apiClient
  @Dependency(\.calendar) var calendar
  @Dependency(\.date) var date

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .task:
        guard state.plot == nil else { return .none }
        return fetch(today: true)

      case .logoTapped:
        guard state.canOpen else { return .none }
        state.isChartShown = true
        return .none

      case .chartTapped:
        state.isChartShown = false
        return .none

      case let .todayResponse(.success(curves)):
        state.plot = MemoryPlot(curves, history: Set(curves.cards.map(\.id)), now: date.now)
        return state.plot == nil ? fetch(today: false) : .none

      case let .allResponse(.success(curves)):
        state.plot = MemoryPlot(curves, history: [], now: date.now)
        return .none

      case .todayResponse(.failure), .allResponse(.failure):
        return .none
      }
    }
  }

  private enum CancelID {
    case fetch
  }

  /// Today = cards reviewed since the start of the local day; otherwise every reviewed card. Reviews from 30 days back.
  private func fetch(today: Bool) -> Effect<Action> {
    let now = date.now
    let since = today ? calendar.startOfDay(for: now) : nil
    return .run { [apiClient] send in
      let result = await Result { try await apiClient.curves(since, now - MemoryPlot.span) }
      await send(today ? .todayResponse(result) : .allResponse(result))
    }
    .cancellable(id: CancelID.fetch, cancelInFlight: true)
  }
}
