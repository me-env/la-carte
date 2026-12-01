import APIClient
import ComposableArchitecture
import Foundation
import Testing

@testable import CurvesFeature

/// Spec 035 #8–#10, #13: prefetching today's curves, opening the chart, Show all / Show today.
@MainActor
struct CurvesFeatureTests {
  let now = Date(timeIntervalSince1970: 1_796_000_000)  // 2026-11-30T00:53:20Z
  let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    return calendar
  }()
  struct Offline: Error {}

  var today: Curves { Curves(decay: 0.1542, cards: [curve(1, hoursAgo: 0.1), curve(2, hoursAgo: 0.5)]) }
  var all: Curves { Curves(decay: 0.1542, cards: today.cards + [curve(3, hoursAgo: 100)]) }

  func curve(_ n: Int, hoursAgo: Double) -> CardCurve {
    let reviewed = now - hoursAgo * 3600
    return CardCurve(
      id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(n)")!, stability: 2.5, lastReview: reviewed,
      reviews: [CurveReview(reviewedAt: reviewed, rating: .good)]
    )
  }

  func store(
    _ initialState: CurvesFeature.State = CurvesFeature.State(),
    requests: LockIsolated<[Date?]> = LockIsolated([]),
    curves: @escaping @Sendable (Date?) throws -> Curves
  ) -> TestStoreOf<CurvesFeature> {
    TestStore(initialState: initialState) {
      CurvesFeature()
    } withDependencies: { [now, calendar] in
      $0.date = .constant(now)
      $0.calendar = calendar
      $0.apiClient.curves = { since, from in
        #expect(from == now - 30 * 86_400)
        requests.withValue { $0.append(since) }
        return try curves(since)
      }
    }
  }

  @Test func prefetchesTodaysCurvesSinceTheStartOfTheLocalDay() async {
    let requests = LockIsolated<[Date?]>([])
    let store = store(requests: requests) { [today] _ in today }

    await store.send(.logoTapped)
    await store.send(.task)
    await store.receive(\.curvesResponse) {
      $0.today = MemoryPlot(self.today, history: Set(self.today.cards.map(\.id)), now: self.now)
    }
    // 00:53 UTC is 01:53 in Paris: the local day started at 23:00 UTC the evening before.
    #expect(requests.value == [now - 53 * 60 - 20 - 3600])
    await store.send(.logoTapped) {
      $0.isChartShown = true
    }
  }

  @Test func aSecondTaskCancelsTheFetchInFlight() async {
    let calls = LockIsolated(0)
    let store = TestStore(initialState: CurvesFeature.State()) {
      CurvesFeature()
    } withDependencies: { [now, calendar, today] in
      $0.date = .constant(now)
      $0.calendar = calendar
      $0.apiClient.curves = { _, _ in
        let call = calls.withValue { $0 += 1; return $0 }
        if call == 1 { try await Task.never() }
        return today
      }
    }

    await store.send(.task)
    await store.send(.task)
    await store.receive(\.curvesResponse) {
      $0.today = MemoryPlot(self.today, history: Set(self.today.cards.map(\.id)), now: self.now)
    }
    #expect(calls.value == 2)
  }

  @Test func nothingReviewedTodayOpensOnAllCardsWithoutTheToggle() async {
    let requests = LockIsolated<[Date?]>([])
    let store = store(requests: requests) { [all] since in
      since == nil ? Curves(decay: 0.1542, cards: [all.cards[2]]) : Curves(decay: 0.1542, cards: [])
    }

    await store.send(.task)
    await store.receive(\.curvesResponse) {
      $0.mode = .all
      $0.isShowAllAvailable = false
      $0.isLoadingAll = true
    }
    await store.receive(\.curvesResponse) {
      $0.isLoadingAll = false
      $0.all = MemoryPlot(Curves(decay: 0.1542, cards: [self.all.cards[2]]), history: [], now: self.now)
    }
    #expect(requests.value.count == 2)
    #expect(requests.value[1] == nil)
    await store.send(.showAllTapped)
    await store.send(.logoTapped) {
      $0.isChartShown = true
    }
  }

  @Test func noCurvesAtAllLeavesTheMarkAsItIs() async {
    let store = store { _ in Curves(decay: 0.1542, cards: []) }

    await store.send(.task)
    await store.receive(\.curvesResponse) {
      $0.mode = .all
      $0.isShowAllAvailable = false
      $0.isLoadingAll = true
    }
    await store.receive(\.curvesResponse) {
      $0.isLoadingAll = false
    }
    await store.send(.logoTapped)
  }

  @Test func aFailedFetchLeavesTheMarkAsItIs() async {
    let store = store { _ in throw Offline() }

    await store.send(.task)
    await store.receive(\.curvesResponse)
    await store.send(.logoTapped)
  }

  @Test func showAllFetchesOnceThenTogglesFromTheCache() async {
    let requests = LockIsolated<[Date?]>([])
    var state = CurvesFeature.State()
    state.today = MemoryPlot(today, history: Set(today.cards.map(\.id)), now: now)
    state.isChartShown = true
    let store = store(state, requests: requests) { [all] _ in all }

    await store.send(.showAllTapped) {
      $0.isLoadingAll = true
    }
    await store.receive(\.curvesResponse) {
      $0.isLoadingAll = false
      $0.all = MemoryPlot(self.all, history: Set(self.today.cards.map(\.id)), now: self.now)
      $0.mode = .all
    }
    #expect(store.state.all?.today.count == 1)
    #expect(store.state.all?.older.count == 1)
    await store.send(.todayTapped) {
      $0.mode = .today
    }
    await store.send(.showAllTapped) {
      $0.mode = .all
    }
    #expect(requests.value == [nil])
  }

  @Test func showAllFailureKeepsTodaysLines() async {
    var state = CurvesFeature.State()
    state.today = MemoryPlot(today, history: Set(today.cards.map(\.id)), now: now)
    state.isChartShown = true
    let store = store(state) { _ in throw Offline() }

    await store.send(.showAllTapped) {
      $0.isLoadingAll = true
    }
    await store.receive(\.curvesResponse) {
      $0.isLoadingAll = false
    }
    #expect(store.state.mode == .today)
  }
}
