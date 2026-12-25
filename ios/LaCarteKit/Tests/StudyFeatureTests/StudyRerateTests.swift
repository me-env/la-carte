import ActivityClient
@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import Testing

@testable import StudyFeature

/// Spec 038 AC 7-11: going back through the session's rated cards and changing a rating.
@MainActor
@Suite(.dependencies { $0.apiClient.baseURL = { nil } })
struct StudyRerateTests {
  let cards = [Card].fixtures
  let reviewedAt = Date(timeIntervalSince1970: 1_796_202_843)
  let now = LockIsolated(Date(timeIntervalSince1970: 1_796_202_900))
  struct Offline: Error {}

  /// AC 7.
  @Test func backAndForwardStepThroughTheRatedCardsAndLeaveTheLiveCardAlone() async {
    let store = TestStore(initialState: revealed(cards)) {
      StudyFeature()
    } withDependencies: { [reviewedAt] in
      $0.apiClient.stats = { .plain }
      $0.apiClient.review = { id, _ in Reviewed(card: Self.rated(id, at: reviewedAt)) }
      $0.date = .constant(reviewedAt)
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards.removeFirst()
      $0.history = [.init(card: self.rated(0), rating: .good)]
    }
    await store.receive(\.ladderResponse) {
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
    await store.send(.revealTapped) {
      $0.isRevealed = true
      $0.revealedAt = reviewedAt
    }
    await store.send(.ratingTapped(.again)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards.removeFirst()
      $0.history.append(.init(card: self.rated(1), rating: .again))
    }
    await store.receive(\.ladderResponse)
    await store.receive(\.delegate.statsLoaded)

    await store.send(.backSwiped) {
      $0.revisiting = 1
    }
    #expect(store.state.rowEcho == .init(rating: .again, isArmed: true))
    #expect(!store.state.canRate)
    await store.send(.backSwiped) {
      $0.revisiting = 0
    }
    #expect(store.state.revisited == .init(card: rated(0), rating: .good))
    await store.send(.backSwiped)
    await store.send(.forwardSwiped) {
      $0.revisiting = 1
    }
    await store.send(.forwardSwiped) {
      $0.revisiting = nil
    }
    await store.send(.forwardSwiped)
    #expect(store.state.rowEcho == nil)
  }

  /// AC 8.
  @Test func anotherRatingOnAPastCardReratesItAndStudyReturnsLive() async {
    let sent = LockIsolated<[(Card.ID, Rating, Date)]>([])
    let store = TestStore(initialState: revisiting(1)) {
      StudyFeature()
    } withDependencies: { [cards, reviewedAt] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in [cards[2]] }
      $0.apiClient.rerate = { id, rating, at in
        sent.withValue { $0.append((id, rating, at)) }
        return Reviewed(card: Self.rated(id, at: reviewedAt))
      }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isRerating = true
    }
    await store.receive(\.rerateResponse) {
      $0.isRerating = false
      $0.history[1].rating = .good
      $0.revisiting = nil
    }
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
    #expect(sent.value.map(\.0) == [cards[1].id])
    #expect(sent.value.map(\.1) == [.good])
    #expect(sent.value.map(\.2) == [reviewedAt])
  }

  /// AC 8: the button on the given rating's side sends that rating, which keeps it.
  @Test func theGivenRatingKeepsItWithoutARequest() async {
    let store = TestStore(initialState: revisiting(1)) {
      StudyFeature()
    }

    await store.send(.ratingTapped(.again)) {
      $0.revisiting = nil
    }
  }

  /// AC 8.
  @Test func aDragReleasedOnTheGivenRatingKeepsItAndOneInTheDeadZoneDoesNothing() async {
    let store = TestStore(initialState: revisiting(1)) {
      StudyFeature()
    }

    await store.send(.swipeChanged(fraction: 0.02)) {
      $0.swipeEase = StudyFeature.ease(forSwipe: 0.02)
    }
    await store.send(.swipeEnded(fraction: 0.02)) {
      $0.swipeEase = nil
    }
    await store.send(.swipeChanged(fraction: -0.24)) {
      $0.swipeEase = StudyFeature.ease(forSwipe: -0.24)
    }
    await store.send(.swipeEnded(fraction: -0.24)) {
      $0.swipeEase = nil
      $0.revisiting = nil
    }
  }

  /// AC 8.
  @Test func aDragReleasedOnAnotherGradeReratesWithIt() async {
    let sent = LockIsolated<[Rating]>([])
    let store = TestStore(initialState: revisiting(1)) {
      StudyFeature()
    } withDependencies: { [cards, reviewedAt] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in [cards[2]] }
      $0.apiClient.rerate = { id, rating, _ in
        sent.withValue { $0.append(rating) }
        return Reviewed(card: Self.rated(id, at: reviewedAt))
      }
    }

    await store.send(.swipeChanged(fraction: -0.13)) {
      $0.swipeEase = StudyFeature.ease(forSwipe: -0.13)
    }
    #expect(store.state.rowEcho == .init(rating: .hard, isArmed: true))
    await store.send(.swipeEnded(fraction: -0.13)) {
      $0.swipeEase = nil
      $0.releasedRating = .hard
      $0.isRerating = true
    }
    await store.receive(\.rerateResponse) {
      $0.isRerating = false
      $0.releasedRating = nil
      $0.history[1].rating = .hard
      $0.revisiting = nil
    }
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
    #expect(sent.value == [.hard])
  }

  /// A past card with no review date to replace is kept: the released grade's echo doesn't stay armed.
  @Test func aDragOnAnotherGradeKeepsACardWithoutAReviewDateAndDropsItsEcho() async {
    var state = revisiting(1)
    state.history[1].card.lastReview = nil
    let store = TestStore(initialState: state) {
      StudyFeature()
    }

    await store.send(.swipeChanged(fraction: -0.13)) {
      $0.swipeEase = StudyFeature.ease(forSwipe: -0.13)
    }
    await store.send(.swipeEnded(fraction: -0.13)) {
      $0.swipeEase = nil
      $0.revisiting = nil
    }
  }

  /// AC 7: both swipes follow the finger; the forward one starts at 1 and its leftward (negative) pan brings it down.
  @Test func backAndForwardSwipesFollowTheFinger() {
    #expect(PopStep.backProgress(0, width: 400) == 0)
    #expect(PopStep.backProgress(100, width: 400) == 0.25)
    #expect(PopStep.backProgress(-50, width: 400) == 0)
    #expect(PopStep.backProgress(500, width: 400) == 1)
    #expect(PopStep.forwardProgress(0, width: 400) == 1)
    #expect(PopStep.forwardProgress(-100, width: 400) == 0.75)
    #expect(PopStep.forwardProgress(50, width: 400) == 1)
    #expect(PopStep.forwardProgress(-500, width: 400) == 0)
    #expect(PopStep.forwardProgress(-100, width: 0) == 1)
  }

  /// AC 9.
  @Test func aRerateThatCantReachTheServerStaysOnThePastCard() async {
    let clock = TestClock()
    let store = TestStore(initialState: revisiting(1)) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = clock
      $0.apiClient.rerate = { _, _, _ in throw URLError(.notConnectedToInternet) }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isRerating = true
    }
    await store.receive(\.rerateResponse) {
      $0.isRerating = false
      $0.notice = .rerateFailed
    }
    await clock.advance(by: StudyFeature.noticeDuration)
    await store.receive(\.noticeExpired) {
      $0.notice = nil
    }
  }

  /// AC 9.
  @Test(arguments: [404, 409])
  func aRerateRefusedForGoodDropsTheEntryAndReturnsLive(status: Int) async {
    let clock = TestClock()
    let store = TestStore(initialState: revisiting(1)) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = clock
      $0.apiClient.rerate = { _, _, _ in
        throw APIError(statusCode: status, message: #"{"detail":"This review can no longer be changed"}"#)
      }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isRerating = true
    }
    await store.receive(\.rerateResponse) {
      $0.isRerating = false
      $0.history.removeLast()
      $0.revisiting = nil
      $0.notice = .rerateFailed
    }
    await clock.advance(by: StudyFeature.noticeDuration)
    await store.receive(\.noticeExpired) {
      $0.notice = nil
    }
  }

  /// AC 9.
  @Test func anUnauthorizedRerateAsksToSignInAndClearsTheHistory() async {
    let store = TestStore(initialState: revisiting(1)) {
      StudyFeature()
    } withDependencies: {
      $0.apiClient.rerate = { _, _, _ in throw APIError(statusCode: 401, message: "Unauthorized") }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isRerating = true
    }
    await store.receive(\.rerateResponse) {
      $0.isRerating = false
      $0.phase = .unauthorized
      $0.cards = []
      $0.isRevealed = false
      $0.history = []
      $0.revisiting = nil
    }
    await store.receive(\.delegate.signInRequired, true)
  }

  /// AC 9.
  @Test func whileARerateIsInFlightNothingElseHappens() async {
    let store = TestStore(initialState: revisiting(1)) {
      StudyFeature()
    } withDependencies: {
      $0.apiClient.rerate = { _, _, _ in try await Task.never() }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isRerating = true
    }
    await store.send(.ratingTapped(.easy))
    await store.send(.ratingTapped(.again))
    await store.send(.swipeChanged(fraction: 0.24))
    await store.send(.swipeEnded(fraction: 0.24))
    await store.send(.backSwiped)
    await store.send(.forwardSwiped)
    await store.send(.pastCardDismissed)
    await store.send(.autoRefreshFired)
    await store.skipInFlightEffects()
  }

  /// AC 10.
  @Test(arguments: BackBlocker.allCases)
  func backIsOff(while blocker: BackBlocker) async {
    var state = revealed([cards[2]])
    state.history = [.init(card: rated(0), rating: .good)]
    switch blocker {
    case .editing: state.editing = .front
    case .reviewing: state.isReviewing = true
    case .dragging: state.swipeEase = 0.6
    case .reportMenu: state.isReportMenuShown = true
    case .loading: state.phase = .loading
    case .empty: state.phase = .empty
    case .offline: state.phase = .offline
    case .notSetUp: state.phase = .notSetUp
    }
    let store = TestStore(initialState: state) {
      StudyFeature()
    }

    await store.send(.backSwiped)
  }

  enum BackBlocker: CaseIterable, Sendable {
    case editing, reviewing, dragging, reportMenu, loading, empty, offline, notSetUp
  }

  /// AC 10.
  @Test func fromCaughtUpBackShowsTheLastRatedCard() async {
    var state = StudyFeature.State()
    state.phase = .caughtUp(nextDue: nil)
    state.history = [.init(card: rated(0), rating: .good), .init(card: rated(1), rating: .easy)]
    let store = TestStore(initialState: state) {
      StudyFeature()
    }

    await store.send(.backSwiped) {
      $0.revisiting = 1
    }
  }

  /// AC 10.
  @Test func aCardRatedAgainKeepsOnlyItsLatestEntry() async {
    var state = revealed([cards[0]])
    state.history = [.init(card: rated(0), rating: .again), .init(card: rated(1), rating: .good)]
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: { [reviewedAt] in
      $0.continuousClock = TestClock()
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in [] }
      $0.apiClient.review = { id, _ in Reviewed(card: Self.rated(id, at: reviewedAt + 60)) }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards = []
      $0.history = [
        .init(card: self.rated(1), rating: .good),
        .init(card: Self.rated(self.cards[0].id, at: self.reviewedAt + 60), rating: .good),
      ]
    }
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.phase = .caughtUp(nextDue: nil)
      $0.curves = .init()
    }
    await store.receive(\.delegate.statsLoaded)
    await store.skipInFlightEffects()
  }

  /// AC 10.
  @Test func theHistoryKeepsTheLast100Cards() async {
    var state = revealed([cards[0], cards[2]])
    state.history = (1...100).map { index in
      var card = rated(1)
      card.id = UUID(uuidString: String(format: "00000000-0000-0000-0001-%012d", index))!
      return .init(card: card, rating: .good)
    }
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: { [reviewedAt] in
      $0.apiClient.stats = { .plain }
      $0.apiClient.review = { id, _ in Reviewed(card: Self.rated(id, at: reviewedAt)) }
    }
    store.exhaustivity = .off

    await store.send(.ratingTapped(.good))
    await store.receive(\.reviewResponse)
    #expect(store.state.history.count == 100)
    #expect(store.state.history.first?.card.id == UUID(uuidString: "00000000-0000-0000-0001-000000000002"))
    #expect(store.state.history.last?.card.id == cards[0].id)
    await store.skipReceivedActions()
  }

  /// AC 10.
  @Test func signingOutClearsTheHistory() async {
    let store = TestStore(initialState: revisiting(0)) {
      StudyFeature()
    }

    await store.send(.signedOut) {
      $0.phase = .notSetUp
      $0.cards = []
      $0.isRevealed = false
      $0.history = []
      $0.revisiting = nil
    }
  }

  /// AC 11.
  @Test func aRerateLogsReratedWithTheGivenRatingAndNothingElseOfItsOwn() async {
    let (store, logged) = makeStore(revisiting(1)) { [cards, reviewedAt] in
      $0.apiClient.dueCards = { _ in [cards[2]] }
      $0.apiClient.rerate = { id, _, _ in Reviewed(card: Self.rated(id, at: reviewedAt), serverMs: 4) }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isRerating = true
    }
    await store.receive(\.rerateResponse) {
      $0.isRerating = false
      $0.history[1].rating = .good
      $0.revisiting = nil
    }
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
    await store.send(.cardAppeared(cards[2].id))
    await store.finish()

    #expect(
      logged.value == [
        .rerated(cardID: cards[1].id, rating: .good, previousRating: .again, input: .button),
        .queueFetched(
          count: 1, due: 3, new: 3, total: 3, nextDue: nil, ms: 0, trigger: .other, attempts: 1, changed: false
        ),
      ]
    )
  }

  /// AC 11.
  @Test func aDragRerateLogsItsInputAndAFailureLogsTheRequest() async {
    let (store, logged) = makeStore(revisiting(1)) {
      $0.apiClient.rerate = { _, _, _ in throw URLError(.notConnectedToInternet) }
    }

    await store.send(.swipeChanged(fraction: 0.24)) {
      $0.swipeEase = StudyFeature.ease(forSwipe: 0.24)
    }
    await store.send(.swipeEnded(fraction: 0.24)) {
      $0.swipeEase = nil
      $0.releasedRating = .easy
      $0.isRerating = true
    }
    await store.receive(\.rerateResponse) {
      $0.isRerating = false
      $0.releasedRating = nil
      $0.notice = .rerateFailed
    }
    await store.skipInFlightEffects()

    #expect(
      logged.value == [
        .rerated(cardID: cards[1].id, rating: .easy, previousRating: .again, input: .drag),
        .apiError(request: .rerate, cardID: cards[1].id, status: 0, error: "notConnectedToInternet"),
      ]
    )
  }

  /// AC 11.
  @Test func goingBackForwardAndKeepingLogNothing() async {
    let (store, logged) = makeStore(revisiting(1)) { _ in }

    await store.send(.backSwiped) {
      $0.revisiting = 0
    }
    await store.send(.forwardSwiped) {
      $0.revisiting = 1
    }
    await store.send(.ratingTapped(.again)) {
      $0.revisiting = nil
    }
    await store.send(.backSwiped) {
      $0.revisiting = 1
    }
    await store.send(.pastCardDismissed) {
      $0.revisiting = nil
    }
    await store.finish()

    #expect(logged.value.isEmpty)
  }

  /// AC 11: the live card shown after a back swipe is no rating's next screen.
  @Test func aBackSwipeDropsAPendingLatencyMeasure() async {
    let (store, logged) = makeStore(revealed(cards)) { [cards] in
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0], serverMs: 20) }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards.removeFirst()
      $0.history = [.init(card: self.cards[0], rating: .good)]
    }
    await store.receive(\.ladderResponse) {
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
    await store.send(.backSwiped) {
      $0.revisiting = 0
    }
    await store.send(.forwardSwiped) {
      $0.revisiting = nil
    }
    await store.send(.cardAppeared(cards[1].id))
    await store.finish()

    #expect(
      !logged.value.contains {
        if case .studyLatency = $0 { true } else { false }
      }
    )
  }

  // MARK: Helpers

  private func makeStore(
    _ state: StudyFeature.State,
    _ dependencies: @escaping (inout DependencyValues) -> Void
  ) -> (TestStoreOf<StudyFeature>, LockIsolated<[Activity]>) {
    let (activity, logged) = ActivityClient.recording()
    var state = state
    // The live card was shown before the test starts.
    state.activityTrail.shownCardID = state.cards.first?.id
    state.activityTrail.visibleState = state.visibleState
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

  /// A fixture card as a review returns it.
  private func rated(_ index: Int) -> Card {
    Self.rated(cards[index].id, at: reviewedAt)
  }

  private nonisolated static func rated(_ id: Card.ID, at reviewedAt: Date) -> Card {
    var card = [Card].fixtures.first { $0.id == id }!
    card.lastReview = reviewedAt
    return card
  }

  private func revealed(_ cards: [Card]) -> StudyFeature.State {
    var state = StudyFeature.State()
    state.cards = IdentifiedArray(uniqueElements: cards)
    state.phase = .studying
    state.isRevealed = true
    return state
  }

  /// Studying the third card, its answer shown, after rating the first Got it and the second Forgot, back on `index`.
  private func revisiting(_ index: Int) -> StudyFeature.State {
    var state = revealed([cards[2]])
    state.history = [.init(card: rated(0), rating: .good), .init(card: rated(1), rating: .again)]
    state.revisiting = index
    return state
  }
}
