@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import CurvesFeature
import Foundation
import Testing

@testable import StudyFeature

/// Spec 021 AC 17-19: one queue load fetches cards and stats together, ratings refresh the ladder, step notices.
@MainActor
@Suite(.dependencies { $0.apiClient.baseURL = { nil } })
struct StudyLadderTests {
  let cards = [Card].fixtures
  let nextDue = Date(timeIntervalSince1970: 1_795_217_048)
  struct Offline: Error {}

  func stats(reviews: (Int, Int) = (0, 0), newToday: Int = 0, dueNew: Int = 0, total: Int = 3) -> DeckStats {
    DeckStats(
      total: total, due: 3, new: 0, reviewedToday: 0, nextDue: nextDue, newToday: newToday, dueNew: dueNew,
      reviewsTotal: reviews.1, reviewsDone: reviews.0
    )
  }

  func studying(_ cards: [Card], ladder: DeckStats? = nil) -> StudyFeature.State {
    var state = StudyFeature.State()
    state.cards = IdentifiedArray(uniqueElements: cards)
    state.phase = .studying
    state.isRevealed = true
    state.ladder = ladder.map(Ladder.init)
    return state
  }

  @Test func aLoadFetchesCardsAndStatsConcurrently() async {
    let statsAsked = AsyncStream.makeStream(of: Void.self)
    let stats = stats(reviews: (1, 3))
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.apiClient.isConfigured = { true }
      // Cards answer only once stats was asked: a sequential load would never finish.
      $0.apiClient.dueCards = { _ in
        for await _ in statsAsked.stream { break }
        return cards
      }
      $0.apiClient.stats = {
        statsAsked.continuation.yield()
        return stats
      }
    }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.cards = IdentifiedArray(uniqueElements: self.cards)
      $0.phase = .studying
      $0.ladder = Ladder(stats: stats)
    }
    await store.receive(\.delegate.statsLoaded)
  }

  @Test func noCardsIsCaughtUpFromTheSameStats() async {
    let stats = stats()
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = TestClock()
      $0.date = .constant(nextDue)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [] }
      $0.apiClient.stats = { stats }
      $0.apiClient.upcomingCards = { _, _ in [] }
    }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.phase = .caughtUp(nextDue: self.nextDue)
      $0.curves = CurvesFeature.State()
      $0.ladder = Ladder(stats: stats)
    }
    await store.receive(\.delegate.statsLoaded)
    await store.receive(\.upcomingResponse) { $0.upcoming = .init(at: self.nextDue, cards: []) }
    await store.send(.scenePhaseChanged(.background))
  }

  @Test func failingStatsMakesTheLoadOffline() async {
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.continuousClock = TestClock()
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in cards }
      $0.apiClient.stats = { throw Offline() }
    }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.phase = .offline
    }
    await store.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
  }

  @Test func aRatingRefreshesTheLadderAndShowsTheStepItCompleted() async {
    let clock = TestClock()
    let after = stats(reviews: (3, 3), dueNew: 1)
    let store = TestStore(initialState: studying(cards, ladder: stats(reviews: (2, 3), dueNew: 1))) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.continuousClock = clock
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0]) }
      $0.apiClient.stats = { after }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.history = [.init(card: cards[0], rating: .good)]
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards.removeFirst()
    }
    await store.receive(\.ladderResponse) {
      $0.ladder = Ladder(stats: after)
      $0.notice = .stepDone("Reviews")
    }
    await store.receive(\.delegate.statsLoaded)
    await clock.advance(by: StudyFeature.noticeDuration)
    await store.receive(\.noticeExpired) {
      $0.notice = nil
    }
  }

  /// Backlog 167: the ladder fetched after a rating must not stay in flight while the app is suspended.
  @Test func goingToTheBackgroundCancelsTheLadderInFlight() async {
    let store = TestStore(initialState: studying(cards, ladder: stats(reviews: (1, 3)))) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0]) }
      // Only cancellation ends it: uncancelled, the store would finish with it in flight.
      $0.apiClient.stats = { try await Task.never() }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.history = [.init(card: cards[0], rating: .good)]
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards.removeFirst()
    }
    await store.send(.scenePhaseChanged(.background))
  }

  @Test func aRatingThatCompletesNoStepShowsNoNotice() async {
    let after = stats(reviews: (2, 3))
    let store = TestStore(initialState: studying(cards, ladder: stats(reviews: (1, 3)))) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0]) }
      $0.apiClient.stats = { after }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.history = [.init(card: cards[0], rating: .good)]
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards.removeFirst()
    }
    await store.receive(\.ladderResponse) {
      $0.ladder = Ladder(stats: after)
    }
    await store.receive(\.delegate.statsLoaded)
  }

  @Test func aFailedPostRatingFetchKeepsTheLadderAndThePhase() async {
    let before = stats(reviews: (1, 3))
    let store = TestStore(initialState: studying(cards, ladder: before)) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0]) }
      $0.apiClient.stats = { throw Offline() }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.history = [.init(card: cards[0], rating: .good)]
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards.removeFirst()
    }
    await store.receive(\.ladderResponse)
  }

  @Test func ratingTheLastCardIntoCaughtUpShowsNoStep() async {
    let after = stats(newToday: 15)
    let store = TestStore(initialState: studying([cards[0]], ladder: stats(newToday: 14, dueNew: 1))) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.continuousClock = TestClock()
      $0.date = .constant(nextDue - 3600)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0]) }
      $0.apiClient.dueCards = { _ in [] }
      $0.apiClient.stats = { after }
      $0.apiClient.upcomingCards = { _, _ in [] }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.history = [.init(card: cards[0], rating: .good)]
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards = []
    }
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: after)
      $0.phase = .caughtUp(nextDue: self.nextDue)
      $0.curves = CurvesFeature.State()
    }
    await store.receive(\.delegate.statsLoaded)
    await store.receive(\.upcomingResponse) { $0.upcoming = .init(at: self.nextDue, cards: []) }
    await store.send(.scenePhaseChanged(.background))
  }

  @Test func ratingTheLastCardOfABatchWithMoreToComeShowsTheStep() async {
    let clock = TestClock()
    let after = stats(newToday: 15, dueNew: 2)
    let store = TestStore(initialState: studying([cards[0]], ladder: stats(newToday: 14, dueNew: 3))) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.continuousClock = clock
      $0.apiClient.isConfigured = { true }
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0]) }
      $0.apiClient.dueCards = { _ in Array(cards.dropFirst()) }
      $0.apiClient.stats = { after }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.history = [.init(card: cards[0], rating: .good)]
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards = []
    }
    await store.receive(\.queueResponse) {
      $0.cards = IdentifiedArray(uniqueElements: cards.dropFirst())
      $0.ladder = Ladder(stats: after)
      $0.notice = .stepDone("15 new")
    }
    await store.receive(\.delegate.statsLoaded)
    await clock.advance(by: StudyFeature.noticeDuration)
    await store.receive(\.noticeExpired) {
      $0.notice = nil
    }
  }

  @Test func catchingUpClearsAStepNoticeStillShowing() async {
    var state = studying([], ladder: stats(reviews: (3, 3)))
    state.isRevealed = false
    state.notice = .stepDone("Reviews")
    let after = stats(reviews: (3, 3))
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = TestClock()
      $0.date = .constant(nextDue - 3600)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [] }
      $0.apiClient.stats = { after }
      $0.apiClient.upcomingCards = { _, _ in [] }
    }

    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse) {
      $0.notice = nil
      $0.phase = .caughtUp(nextDue: self.nextDue)
      $0.curves = CurvesFeature.State()
    }
    await store.receive(\.delegate.statsLoaded)
    await store.receive(\.upcomingResponse) { $0.upcoming = .init(at: self.nextDue, cards: []) }
    await store.send(.scenePhaseChanged(.background))
  }

  @Test func aLoadNeverShowsAStepNotice() async {
    let after = stats(reviews: (3, 3), dueNew: 1)
    let store = TestStore(initialState: studying(cards, ladder: stats(reviews: (2, 3), dueNew: 1))) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in cards }
      $0.apiClient.stats = { after }
    }

    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: after)
    }
    await store.receive(\.delegate.statsLoaded)
  }

  @Test func aLoadCancelsAPendingRatingLadderSoItsOlderStatsNeverLand() async {
    let clock = TestClock()
    let stale = stats(reviews: (2, 3))
    let fresh = stats(reviews: (3, 3))
    let statsCalls = LockIsolated(0)
    let store = TestStore(initialState: studying(cards, ladder: stats(reviews: (1, 3)))) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.continuousClock = clock
      $0.apiClient.isConfigured = { true }
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0]) }
      $0.apiClient.dueCards = { _ in Array(cards.dropFirst()) }
      // The rating's ladder answers late; the load's stats right away.
      $0.apiClient.stats = { [clock] in
        let call = statsCalls.withValue { $0 += 1; return $0 }
        guard call == 1 else { return fresh }
        try await clock.sleep(for: .seconds(5))
        return stale
      }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.history = [.init(card: cards[0], rating: .good)]
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards.removeFirst()
    }
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: fresh)
    }
    await store.receive(\.delegate.statsLoaded)
    await clock.advance(by: .seconds(5))
  }

  @Test func tappingTheCounterOpensTheMilestonesOnceALadderIsLoaded() async {
    let noLadder = TestStore(initialState: studying(cards)) { StudyFeature() }
    await noLadder.send(.remainingTapped)

    let store = TestStore(initialState: studying(cards, ladder: stats(reviews: (1, 3)))) { StudyFeature() }
    await store.send(.remainingTapped) {
      $0.isMilestonesShown = true
    }
  }
}
