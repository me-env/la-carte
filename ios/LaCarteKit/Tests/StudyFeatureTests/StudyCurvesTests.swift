@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import Testing

@testable import CurvesFeature
@testable import StudyFeature

/// Spec 035 #8: caught up starts from the logo; leaving it keeps the curves while the screen fades out (spec 040).
@MainActor
@Suite(.dependencies { $0.apiClient.baseURL = { nil } })
struct StudyCurvesTests {
  let card = [Card].fixtures[0]
  let now = Date(timeIntervalSince1970: 1_767_225_600)

  @Test func curvesStartFromTheLogoEachTimeStudyIsCaughtUp() async {
    let cards = LockIsolated<[[Card]]>([[], [], [card], []])
    let nextDues = LockIsolated<[Date?]>([now + 60, now + 120, nil, now + 60])
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: { [now] in
      $0.continuousClock = TestClock()
      $0.date = .constant(now)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in cards.withValue { $0.removeFirst() } }
      $0.apiClient.stats = {
        DeckStats(total: 3, due: 0, new: 0, reviewedToday: 3, nextDue: nextDues.withValue { $0.removeFirst() })
      }
      $0.apiClient.upcomingCards = { _, _ in [] }
    }
    let stats = { (nextDue: Date?) in DeckStats(total: 3, due: 0, new: 0, reviewedToday: 3, nextDue: nextDue) }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: stats(self.now + 60))
      $0.phase = .caughtUp(nextDue: self.now + 60)
      $0.curves = CurvesFeature.State()
    }
    await store.receive(\.delegate.statsLoaded)
    await store.receive(\.upcomingResponse) { $0.upcoming = .init(at: self.now + 60, cards: []) }

    // Caught up again with a new next due: the chart the user opened stays.
    let curves = Curves(
      decay: 0.1542, cards: [CardCurve(id: card.id, stability: 2.5, lastReview: now - 60, reviews: [])]
    )
    await store.send(.curves(.todayResponse(.success(curves)))) {
      $0.curves?.plot = MemoryPlot(curves, history: [self.card.id], now: self.now)
    }
    await store.send(.curves(.logoTapped)) {
      $0.curves?.isChartShown = true
    }
    await store.send(.deckChanged)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: stats(self.now + 120))
      $0.phase = .caughtUp(nextDue: self.now + 120)
      $0.upcoming = nil
    }
    await store.receive(\.delegate.statsLoaded)
    await store.receive(\.upcomingResponse) { $0.upcoming = .init(at: self.now + 120, cards: []) }

    await store.send(.deckChanged)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: stats(nil))
      $0.cards = [self.card]
      $0.phase = .studying
      $0.upcoming = nil
    }
    await store.receive(\.delegate.statsLoaded)

    await store.send(.deckChanged)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: stats(self.now + 60))
      $0.cards = []
      $0.phase = .caughtUp(nextDue: self.now + 60)
      $0.curves = CurvesFeature.State()
    }
    await store.receive(\.delegate.statsLoaded)
    await store.receive(\.upcomingResponse) { $0.upcoming = .init(at: self.now + 60, cards: []) }
    await store.skipInFlightEffects()
  }
}
