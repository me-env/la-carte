import ActivityClient
@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import CurvesFeature
import Foundation
import Testing

@testable import StudyFeature

/// Spec 037 AC 7-9: a rating's `study_latency`, timed on the activity clock. State assertions are unchanged.
@MainActor
@Suite(.dependencies { $0.apiClient.baseURL = { nil } })
struct StudyLatencyTests {
  let cards = [Card].fixtures
  let now = LockIsolated(Date(timeIntervalSince1970: 1_795_598_043))
  struct Offline: Error {}

  @Test func ratingWithACardLeftEndsWhenTheNextCardAppears() async {
    let (store, logged) = makeStore(revealed(cards)) { [cards, now] in
      $0.apiClient.review = { _, _ in
        now.withValue { $0 += 0.3 }
        return Reviewed(card: cards[0], serverMs: 20)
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
    await store.receive(\.ladderResponse) {
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
    now.withValue { $0 += 0.04 }
    await store.send(.cardAppeared(cards[1].id))
    await store.finish()

    #expect(
      logged.value == [
        .rated(cardID: cards[0].id, rating: .good, input: .button, msToReveal: nil, msToRate: nil),
        shown(cards[0]),
        shown(cards[1]),
        .studyLatency(
          outcome: .nextCard, totalMs: 340, requestMs: 300, reviewMs: 300, refillMs: nil, serverMs: 20, renderMs: 40
        ),
      ]
    )
  }

  @Test func ratingTheLastCardEndsWhenCaughtUpAppears() async {
    let (store, logged) = makeStore(revealed([cards[0]])) { [cards, now] in
      $0.apiClient.review = { _, _ in
        now.withValue { $0 += 0.3 }
        return Reviewed(card: cards[0], serverMs: nil)
      }
      $0.apiClient.dueCards = { _ in
        now.withValue { $0 += 0.15 }
        return []
      }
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
      $0.ladder = Ladder(stats: .plain)
      $0.phase = .caughtUp(nextDue: nil)
      $0.curves = CurvesFeature.State()
    }
    await store.receive(\.delegate.statsLoaded)
    now.withValue { $0 += 0.03 }
    await store.send(.caughtUpAppeared)
    await store.skipInFlightEffects()

    #expect(
      latencies(logged) == [
        .studyLatency(
          outcome: .caughtUp, totalMs: 480, requestMs: 450, reviewMs: 300, refillMs: 150, serverMs: nil, renderMs: 30
        )
      ]
    )
  }

  @Test func aRefillThatBringsCardsEndsOnTheNextCard() async {
    let (store, logged) = makeStore(revealed([cards[0]])) { [cards, now] in
      $0.apiClient.review = { _, _ in
        now.withValue { $0 += 0.3 }
        return Reviewed(card: cards[0], serverMs: 12)
      }
      $0.apiClient.dueCards = { _ in
        now.withValue { $0 += 0.1 }
        return [cards[1]]
      }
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
      $0.ladder = Ladder(stats: .plain)
      $0.cards = [self.cards[1]]
    }
    await store.receive(\.delegate.statsLoaded)
    now.withValue { $0 += 0.02 }
    await store.send(.cardAppeared(cards[1].id))
    await store.finish()

    #expect(
      latencies(logged) == [
        .studyLatency(
          outcome: .nextCard, totalMs: 420, requestMs: 400, reviewMs: 300, refillMs: 100, serverMs: 12, renderMs: 20
        )
      ]
    )
  }

  @Test func aDragRatingStartsAMeasure() async {
    let (store, logged) = makeStore(revealed(cards)) { [cards, now] in
      $0.apiClient.review = { _, _ in
        now.withValue { $0 += 0.2 }
        return Reviewed(card: cards[0], serverMs: 5)
      }
    }

    await store.send(.swipeChanged(fraction: 0.24)) {
      $0.swipeEase = StudyFeature.ease(forSwipe: 0.24)
    }
    await store.send(.swipeEnded(fraction: 0.24)) {
      $0.swipeEase = nil
      $0.isReviewing = true
      $0.releasedRating = .easy
    }
    await store.receive(\.reviewResponse) {
      $0.history = [.init(card: cards[0], rating: .easy)]
      $0.isReviewing = false
      $0.isRevealed = false
      $0.releasedRating = nil
      $0.cards.removeFirst()
    }
    await store.receive(\.ladderResponse) {
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
    now.withValue { $0 += 0.01 }
    await store.send(.cardAppeared(cards[1].id))
    await store.finish()

    #expect(
      latencies(logged) == [
        .studyLatency(
          outcome: .nextCard, totalMs: 210, requestMs: 200, reviewMs: 200, refillMs: nil, serverMs: 5, renderMs: 10
        )
      ]
    )
  }

  @Test func aFailedReviewLogsNoLatency() async {
    let (store, logged) = makeStore(revealed(cards)) {
      $0.apiClient.review = { _, _ in throw Offline() }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.isReviewing = false
      $0.phase = .offline
    }
    await store.send(.cardAppeared(cards[0].id))
    await store.skipInFlightEffects()

    #expect(latencies(logged).isEmpty)
  }

  @Test func aFailedRefillLogsNoLatency() async {
    let (store, logged) = makeStore(revealed([cards[0]])) { [cards] in
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0], serverMs: 5) }
      $0.apiClient.dueCards = { _ in throw Offline() }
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
      $0.phase = .offline
    }
    await store.send(.caughtUpAppeared)
    await store.skipInFlightEffects()

    #expect(latencies(logged).isEmpty)
  }

  @Test func goingToTheBackgroundBeforeTheEndLogsNoLatency() async {
    let (store, logged) = makeStore(revealed(cards)) { [cards] in
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0], serverMs: 5) }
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
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
    await store.send(.scenePhaseChanged(.background))
    await store.send(.cardAppeared(cards[1].id))
    await store.finish()

    #expect(latencies(logged).isEmpty)
  }

  @Test func overSixtySecondsLogsNoLatency() async {
    let (store, logged) = makeStore(revealed(cards)) { [cards] in
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0], serverMs: 5) }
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
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
    now.withValue { $0 += 60.001 }
    await store.send(.cardAppeared(cards[1].id))
    await store.finish()

    #expect(latencies(logged).isEmpty)
  }

  @Test func aCardAppearingWithoutARatingLogsNothing() async {
    let (store, logged) = makeStore { [cards] in
      $0.apiClient.dueCards = { _ in cards }
    }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.cards = IdentifiedArray(uniqueElements: self.cards)
      $0.phase = .studying
    }
    await store.receive(\.delegate.statsLoaded)
    await store.send(.cardAppeared(cards[0].id))
    await store.send(.deckChanged)
    await store.receive(\.queueResponse)
    await store.receive(\.delegate.statsLoaded)
    await store.send(.cardAppeared(cards[0].id))
    await store.finish()

    #expect(latencies(logged).isEmpty)
  }

  // MARK: Helpers

  private func makeStore(
    _ state: StudyFeature.State = StudyFeature.State(),
    _ dependencies: @escaping (inout DependencyValues) -> Void
  ) -> (TestStoreOf<StudyFeature>, LockIsolated<[Activity]>) {
    let (activity, logged) = ActivityClient.recording()
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: { [now] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.continuousClock = TestClock()
      $0.activity = activity
      $0.activity.now = { now.value }
      dependencies(&$0)
    }
    return (store, logged)
  }

  private func latencies(_ logged: LockIsolated<[Activity]>) -> [Activity] {
    logged.value.filter {
      if case .studyLatency = $0 { true } else { false }
    }
  }

  private func shown(_ card: Card) -> Activity {
    .cardShown(cardID: card.id, noteID: card.noteId, type: card.type, prompt: card.prompt)
  }

  private func revealed(_ cards: [Card]) -> StudyFeature.State {
    var state = StudyFeature.State()
    state.cards = IdentifiedArray(uniqueElements: cards)
    state.phase = .studying
    state.isRevealed = true
    return state
  }
}
