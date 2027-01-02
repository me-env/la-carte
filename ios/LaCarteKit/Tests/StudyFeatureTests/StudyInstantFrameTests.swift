import ActivityClient
@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import CurvesFeature
import Foundation
import Testing

@testable import StudyFeature

/// Spec 040: Study shows what it already knows on the first frame (the server's answer for the next due time, or the
/// last queue on disk) and lets the next load reconcile it.
@MainActor
@Suite(.dependencies { $0.apiClient.baseURL = { nil } })
struct StudyInstantFrameTests {
  let cards = [Card].fixtures
  let now = Date(timeIntervalSince1970: 1_767_225_600)
  let server = URL(string: "https://deck.example")!
  struct Offline: Error {}

  // MARK: AC 4, asking ahead

  @Test func caughtUpAsksOnceForTheCardsDueAtNextDue() async {
    let nextDues = LockIsolated<[Date]>([now + 60, now + 60, now + 120])
    let asked = LockIsolated<[Date]>([])
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.continuousClock = TestClock()
      $0.date = .constant(now)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [] }
      $0.apiClient.stats = { Self.stats(nextDue: nextDues.withValue { $0.removeFirst() }) }
      $0.apiClient.upcomingCards = { at, limit in
        #expect(limit == 100)
        asked.withValue { $0.append(at) }
        return [cards[0]]
      }
    }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: Self.stats(nextDue: self.now + 60))
      $0.phase = .caughtUp(nextDue: self.now + 60)
      $0.curves = CurvesFeature.State()
    }
    await store.receive(\.delegate.statsLoaded)
    await store.receive(\.upcomingResponse) {
      $0.upcoming = .init(at: self.now + 60, cards: [self.cards[0]])
    }

    await store.send(.deckChanged)
    await store.receive(\.queueResponse)
    await store.receive(\.delegate.statsLoaded)

    await store.send(.deckChanged)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: Self.stats(nextDue: self.now + 120))
      $0.phase = .caughtUp(nextDue: self.now + 120)
      $0.upcoming = nil
    }
    await store.receive(\.delegate.statsLoaded)
    await store.receive(\.upcomingResponse) {
      $0.upcoming = .init(at: self.now + 120, cards: [self.cards[0]])
    }
    #expect(asked.value == [now + 60, now + 120])
    await store.send(.scenePhaseChanged(.background))
  }

  @Test(arguments: [
    ([Card].fixtures, StudyInstantFrameTests.stats(nextDue: nil)),
    ([], StudyInstantFrameTests.stats(nextDue: nil)),
    ([], DeckStats(total: 0, due: 0, new: 0, reviewedToday: 0, nextDue: nil)),
  ])
  func anyOtherAnswerForgetsTheUpcomingCardsAndAsksNothing(due: [Card], stats: DeckStats) async {
    var state = caughtUp(nextDue: now + 60, upcoming: [cards[0]])
    state.ladder = Ladder(stats: stats)
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: { [now] in
      $0.continuousClock = TestClock()
      $0.date = .constant(now)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in due }
      $0.apiClient.stats = { stats }
    }

    await store.send(.deckChanged)
    await store.receive(\.queueResponse) {
      $0.cards = IdentifiedArray(uniqueElements: due)
      $0.phase = !due.isEmpty ? .studying : stats.total == 0 ? .empty : .caughtUp(nextDue: nil)
      $0.upcoming = nil
    }
    await store.receive(\.delegate.statsLoaded)
    await store.send(.scenePhaseChanged(.background))
  }

  @Test func anAnswerForAnotherMomentOrAFailureChangesNothing() async {
    let store = TestStore(initialState: caughtUp(nextDue: now + 60, upcoming: nil)) { StudyFeature() }

    await store.send(.upcomingResponse(.success([cards[0]]), at: now + 30))
    await store.send(.upcomingResponse(.failure(Offline()), at: now + 60))
  }

  // MARK: AC 5-6, promotion

  @Test func becomingActivePromotesTheUpcomingCardsBeforeAnyResponse() async {
    let store = TestStore(initialState: caughtUp(nextDue: now - 1, upcoming: [cards[0], cards[1]])) {
      StudyFeature()
    } withDependencies: { [cards, now] in
      $0.date = .constant(now)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [cards[0], cards[1]] }
      $0.apiClient.stats = { .plain }
    }

    // The state changes inside the send itself: the first frame after `.active` already shows the card.
    await store.send(.scenePhaseChanged(.active)) {
      $0.phase = .studying
      $0.cards = [self.cards[0], self.cards[1]]
      $0.isProvisional = true
      $0.upcoming = nil
    }
    await store.receive(\.queueResponse) {
      $0.isProvisional = false
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
  }

  @Test func theTimerPromotesThenLoads() async {
    let store = TestStore(initialState: caughtUp(nextDue: now - 1, upcoming: [cards[0]])) {
      StudyFeature()
    } withDependencies: { [cards, now] in
      $0.date = .constant(now)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [cards[0]] }
      $0.apiClient.stats = { .plain }
    }

    await store.send(.autoRefreshFired) {
      $0.phase = .studying
      $0.cards = [self.cards[0]]
      $0.isProvisional = true
      $0.upcoming = nil
    }
    await store.receive(\.queueResponse) {
      $0.isProvisional = false
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
  }

  @Test func inactivePromotesAndFetchesNothing() async {
    let store = TestStore(initialState: caughtUp(nextDue: now - 1, upcoming: [cards[0], cards[1]])) {
      StudyFeature()
    } withDependencies: { [now] in
      $0.date = .constant(now)
    }

    await store.send(.scenePhaseChanged(.inactive)) {
      $0.phase = .studying
      $0.cards = [self.cards[0], self.cards[1]]
      $0.isProvisional = true
      $0.upcoming = nil
    }
  }

  @Test func nothingIsPromotedEarlyForAnotherMomentEmptyOrWhileBusy() async {
    var rerating = caughtUp(nextDue: now - 1, upcoming: [cards[0]])
    rerating.isRerating = true
    var reviewing = caughtUp(nextDue: now - 1, upcoming: [cards[0]])
    reviewing.isReviewing = true
    var otherMoment = caughtUp(nextDue: now - 1, upcoming: [cards[0]])
    otherMoment.upcoming?.at = now - 2
    let states = [
      caughtUp(nextDue: now + 1, upcoming: [cards[0]]), otherMoment, caughtUp(nextDue: now - 1, upcoming: []),
      rerating, reviewing,
    ]
    for state in states {
      let store = TestStore(initialState: state) {
        StudyFeature()
      } withDependencies: { [now] in
        $0.date = .constant(now)
      }
      await store.send(.scenePhaseChanged(.inactive))
    }
  }

  @Test func beforeItsTimeBecomingActiveLoadsAsBefore() async {
    let nextDue = now + 60
    let store = TestStore(initialState: caughtUp(nextDue: nextDue, upcoming: [cards[0]])) {
      StudyFeature()
    } withDependencies: { [now] in
      $0.continuousClock = TestClock()
      $0.date = .constant(now)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [] }
      $0.apiClient.stats = { Self.stats(nextDue: nextDue) }
    }

    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: Self.stats(nextDue: nextDue))
    }
    await store.receive(\.delegate.statsLoaded)
    await store.send(.scenePhaseChanged(.background))
  }

  // MARK: AC 7, reconciliation

  @Test func theVisibleCardStaysWithTheServersContentAndItsReveal() async {
    var edited = cards[0]
    edited.back = "found by chance"
    let store = TestStore(initialState: provisional([cards[0], cards[1]], revealed: true)) {
      StudyFeature()
    } withDependencies: { [cards, edited] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [cards[1], edited] }
      $0.apiClient.stats = { .plain }
    }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.cards = [edited, self.cards[1]]
      $0.isProvisional = false
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
  }

  @Test func aVisibleCardNoLongerServedIsReplacedUnrevealed() async {
    let store = TestStore(initialState: provisional([cards[0], cards[1]], revealed: true)) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [cards[2]] }
      $0.apiClient.stats = { .plain }
    }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.cards = [self.cards[2]]
      $0.isRevealed = false
      $0.isProvisional = false
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
  }

  @Test func anEmptyAnswerIsCaughtUpAndAFailureIsOffline() async {
    var offline = provisional([cards[0]], revealed: false)
    offline.ladder = nil
    let store = TestStore(initialState: provisional([cards[0]], revealed: true)) {
      StudyFeature()
    } withDependencies: { [now] in
      $0.continuousClock = TestClock()
      $0.date = .constant(now)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [] }
      $0.apiClient.stats = { Self.stats(nextDue: nil) }
    }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.cards = []
      $0.isRevealed = false
      $0.isProvisional = false
      $0.phase = .caughtUp(nextDue: nil)
      $0.curves = CurvesFeature.State()
      $0.ladder = Ladder(stats: Self.stats(nextDue: nil))
    }
    await store.receive(\.delegate.statsLoaded)

    let failingStore = TestStore(initialState: offline) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = TestClock()
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in throw Offline() }
      $0.apiClient.stats = { .plain }
    }
    await failingStore.send(.onAppear)
    await failingStore.receive(\.queueResponse) {
      $0.phase = .offline
    }
    await failingStore.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
    await store.send(.scenePhaseChanged(.background))
  }

  // MARK: AC 8-9, rating a provisional card

  @Test func ratingAProvisionalCardReviewsAtOnceThenReconcilesAndMeasuresTheNextCard() async {
    let (activity, logged) = ActivityClient.recording()
    let clock = LockIsolated(now)
    let (served, serve) = AsyncStream.makeStream(of: Void.self)
    let store = TestStore(initialState: provisional([cards[0], cards[1]], revealed: true)) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.activity = activity
      $0.activity.now = { clock.value }
      $0.apiClient.isConfigured = { true }
      $0.apiClient.review = { _, _ in
        clock.withValue { $0 += 0.3 }
        return Reviewed(card: cards[0])
      }
      $0.apiClient.dueCards = { _ in
        for await _ in served { break }
        return [cards[1]]
      }
      $0.apiClient.stats = { .plain }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.history = [.init(card: self.cards[0], rating: .good)]
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards = [self.cards[1]]
    }
    await store.send(.cardAppeared(cards[1].id))
    serve.yield()
    await store.receive(\.queueResponse) {
      $0.isProvisional = false
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)

    let latencies = logged.value.filter { if case .studyLatency = $0 { true } else { false } }
    #expect(
      latencies == [
        .studyLatency(
          outcome: .nextCard, totalMs: 300, requestMs: 300, reviewMs: 300, refillMs: nil, serverMs: nil, renderMs: 0
        )
      ]
    )
  }

  @Test func promotionAndItsReconciliationMeasureNothing() async {
    let (activity, logged) = ActivityClient.recording()
    let store = TestStore(initialState: caughtUp(nextDue: now - 1, upcoming: [cards[0]])) {
      StudyFeature()
    } withDependencies: { [cards, now] in
      $0.activity = activity
      $0.date = .constant(now)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [cards[0]] }
      $0.apiClient.stats = { .plain }
    }

    await store.send(.scenePhaseChanged(.active)) {
      $0.phase = .studying
      $0.cards = [self.cards[0]]
      $0.isProvisional = true
      $0.upcoming = nil
    }
    await store.receive(\.queueResponse) {
      $0.isProvisional = false
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
    await store.send(.cardAppeared(cards[0].id))
    #expect(!logged.value.contains { if case .studyLatency = $0 { true } else { false } })
  }

  // MARK: AC 10, the snapshot follows Study

  @Test func theSnapshotFollowsLoadsRatingsReportsSkipsEditsAndStats() async {
    @Shared(.studySnapshot) var snapshot
    let after = DeckStats(total: 3, due: 2, new: 2, reviewedToday: 1, nextDue: nil)
    let clock = LockIsolated(now)
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: { [cards, server] in
      $0.continuousClock = TestClock()
      $0.date = DateGenerator { clock.value }
      $0.apiClient.isConfigured = { true }
      $0.apiClient.baseURL = { server }
      $0.apiClient.dueCards = { _ in cards }
      $0.apiClient.stats = { .plain }
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0]) }
      $0.apiClient.reportCard = { _, reason, _ in
        // The refetch after a broken photo's report would bring the cards back.
        if reason == .brokenPhoto { try await Task.never() }
      }
      $0.apiClient.updateCard = { id, front, back in
        var card = cards[2]
        card.setText(back, for: .back)
        return card
      }
    }
    store.exhaustivity = .off

    await store.send(.onAppear)
    await store.receive(\.queueResponse)
    await store.receive(\.delegate.statsLoaded)
    #expect(snapshot == StudySnapshot(baseURL: server, cards: cards, stats: .plain, upcoming: nil))

    await store.send(.revealTapped)
    store.dependencies.apiClient.stats = { after }
    await store.send(.ratingTapped(.good))
    await store.receive(\.reviewResponse)
    #expect(snapshot?.cards == [cards[1], cards[2]])
    await store.receive(\.ladderResponse)
    await store.receive(\.delegate.statsLoaded)
    #expect(snapshot?.stats == after)

    await store.send(.revealTapped)
    await store.send(.reportReasonTapped(.drop))
    await store.receive(\.reportResponse)
    #expect(snapshot?.cards == [cards[2]])
    await store.receive(\.ladderResponse)
    await store.receive(\.delegate.statsLoaded)

    await store.send(.revealTapped)
    clock.withValue { $0 += 1 }
    await store.send(.editRequested(.back))
    await store.send(.draftChanged("lasting a moment"))
    await store.send(.editEnded)
    #expect(snapshot?.cards.first?.back == "lasting a moment")
    await store.receive(\.editSaveResponse)

    await store.send(
      .photoLoadFailed(cardID: cards[2].id, url: "https://example.com/x.jpg", side: .front, isNoConnection: false)
    )
    #expect(snapshot?.cards == [])
    await store.skipInFlightEffects()
  }

  @Test func theUpcomingCardsAreSavedThenLeaveOnPromotion() async {
    @Shared(.studySnapshot) var snapshot
    let nextDue = now - 1
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: { [cards, now] in
      $0.continuousClock = TestClock()
      $0.date = .constant(now)
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [] }
      $0.apiClient.stats = { Self.stats(nextDue: nextDue) }
      $0.apiClient.upcomingCards = { _, _ in [cards[0]] }
    }
    store.exhaustivity = .off

    await store.send(.onAppear)
    await store.receive(\.queueResponse)
    await store.receive(\.delegate.statsLoaded)
    await store.receive(\.upcomingResponse)
    #expect(snapshot?.upcoming == .init(at: nextDue, cards: [cards[0]]))

    await store.send(.scenePhaseChanged(.inactive))
    #expect(snapshot?.upcoming == nil)
    #expect(snapshot?.cards == [cards[0]])
    await store.skipInFlightEffects()
  }

  // MARK: AC 11, restore

  @Test func aSnapshotWithCardsRestoresThemProvisionally() {
    let state = restored(StudySnapshot(cards: [cards[1], cards[2]], stats: .plain))
    #expect(state.phase == .studying)
    #expect(state.cards == [cards[1], cards[2]])
    #expect(!state.isRevealed)
    #expect(state.isProvisional)
    #expect(state.ladder == Ladder(stats: .plain))
  }

  @Test func aSnapshotCaughtUpUntilLaterRestoresCaughtUpWithItsUpcomingCards() {
    let upcoming = StudyFeature.State.Upcoming(at: now + 60, cards: [cards[0]])
    let state = restored(StudySnapshot(cards: [], stats: Self.stats(nextDue: now + 60), upcoming: upcoming))
    #expect(state.phase == .caughtUp(nextDue: now + 60))
    #expect(state.upcoming == upcoming)
    #expect(state.curves == CurvesFeature.State())
    #expect(!state.isProvisional)
  }

  @Test func aSnapshotCaughtUpUntilNowRestoresItsUpcomingCards() {
    let upcoming = StudyFeature.State.Upcoming(at: now - 60, cards: [cards[0]])
    let state = restored(StudySnapshot(cards: [], stats: Self.stats(nextDue: now - 60), upcoming: upcoming))
    #expect(state.phase == .studying)
    #expect(state.cards == [cards[0]])
    #expect(state.isProvisional)
    #expect(state.upcoming == nil)
    #expect(state.curves == nil)
  }

  @Test func stationCardsKeepTheirStripThroughTheSnapshotFile() throws {
    let stations = [Card].transitFixtures
    let upcoming = StudyFeature.State.Upcoming(at: now + 60, cards: stations)
    let snapshot = StudySnapshot(cards: stations, stats: .plain, upcoming: upcoming)
    let decoded = try JSONDecoder().decode(StudySnapshot.self, from: JSONEncoder().encode(snapshot))
    #expect(decoded.cards == stations)
    #expect(decoded.upcoming == upcoming)
    #expect(stations.allSatisfy { $0.transit != nil })
  }

  @Test func anEmptyDeckRestoresEmpty() {
    let empty = DeckStats(total: 0, due: 0, new: 0, reviewedToday: 0, nextDue: nil)
    #expect(restored(StudySnapshot(cards: [], stats: empty)).phase == .empty)
  }

  @Test func noSnapshotLoadsAsBefore() {
    #expect(StudyFeature.State().phase == .loading)
  }

  // MARK: AC 12, one account, one snapshot

  @Test func anotherServersSnapshotIsDroppedOnAppear() async {
    @Shared(.studySnapshot) var snapshot
    let state = restored(
      StudySnapshot(baseURL: URL(string: "https://other.example"), cards: [cards[0]], stats: .plain)
    )
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: { [server] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.baseURL = { server }
      $0.apiClient.dueCards = { _ in try await Task.never() }
      $0.apiClient.stats = { .plain }
    }

    await store.send(.onAppear) {
      $0.phase = .loading
      $0.cards = []
      $0.isProvisional = false
      $0.ladder = nil
    }
    #expect(snapshot == nil)
    await store.skipInFlightEffects()
  }

  @Test func notSetUpSignedOutAndAnExpiredSessionClearTheSnapshot() async {
    @Shared(.studySnapshot) var snapshot
    let saved = StudySnapshot(cards: [cards[0]], stats: .plain)

    let notSetUp = TestStore(initialState: StudyFeature.State.withoutRestoring(saved)) {
      StudyFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { false }
    }
    await notSetUp.send(.onAppear) {
      $0.phase = .notSetUp
    }
    #expect(snapshot == nil)
    await notSetUp.receive(\.delegate.signInRequired, false)

    let signedOut = TestStore(initialState: StudyFeature.State.withoutRestoring(saved)) { StudyFeature() }
    await signedOut.send(.signedOut) {
      $0.phase = .notSetUp
    }
    #expect(snapshot == nil)

    let expired = TestStore(initialState: StudyFeature.State.withoutRestoring(saved)) { StudyFeature() }
    await expired.send(.queueResponse(.failure(APIError(statusCode: 401, message: "")), afterRating: false, attempts: 1)) {
      $0.phase = .unauthorized
    }
    #expect(snapshot == nil)
    await expired.receive(\.delegate.signInRequired, true)
  }

  @Test func afterSigningOutNothingOfTheAccountIsPromotedOrRefreshed() async {
    @Shared(.studySnapshot) var snapshot
    let clock = TestClock()
    let date = LockIsolated(now)
    let configured = LockIsolated(true)
    let nextDue = now + 60
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.continuousClock = clock
      $0.date = DateGenerator { date.value }
      $0.apiClient.isConfigured = { configured.value }
      $0.apiClient.dueCards = { _ in [] }
      $0.apiClient.stats = { Self.stats(nextDue: nextDue) }
      $0.apiClient.upcomingCards = { _, _ in [cards[0]] }
    }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: Self.stats(nextDue: nextDue))
      $0.phase = .caughtUp(nextDue: nextDue)
      $0.curves = CurvesFeature.State()
    }
    await store.receive(\.delegate.statsLoaded)
    await store.receive(\.upcomingResponse) { $0.upcoming = .init(at: nextDue, cards: [self.cards[0]]) }

    configured.setValue(false)
    await store.send(.signedOut) {
      $0.phase = .notSetUp
      $0.upcoming = nil
      $0.ladder = nil
      $0.curves = nil
    }
    #expect(snapshot == nil)
    date.setValue(nextDue + 60)
    await store.send(.scenePhaseChanged(.inactive))
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.delegate.signInRequired, false)
    // The timer armed while caught up is gone: nothing fires.
    await clock.advance(by: .seconds(300))
  }

  @Test func aQueueAnswerInFlightAtSignOutNeverLands() async {
    @Shared(.studySnapshot) var snapshot
    let (answers, answer) = AsyncStream.makeStream(of: Void.self)
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in
        for await _ in answers { return cards }
        return cards
      }
      $0.apiClient.stats = { .plain }
    }

    await store.send(.onAppear)
    await store.send(.signedOut) {
      $0.phase = .notSetUp
    }
    answer.yield()
    await store.finish()
    #expect(snapshot == nil)
  }

  // MARK: Helpers

  nonisolated static func stats(nextDue: Date?) -> DeckStats {
    DeckStats(total: 3, due: 0, new: 0, reviewedToday: 3, nextDue: nextDue)
  }

  private func caughtUp(nextDue: Date, upcoming: [Card]?) -> StudyFeature.State {
    var state = StudyFeature.State()
    state.phase = .caughtUp(nextDue: nextDue)
    state.curves = CurvesFeature.State()
    state.upcoming = upcoming.map { .init(at: nextDue, cards: $0) }
    return state
  }

  private func provisional(_ cards: [Card], revealed: Bool) -> StudyFeature.State {
    var state = StudyFeature.State()
    state.cards = IdentifiedArray(uniqueElements: cards)
    state.phase = .studying
    state.isRevealed = revealed
    state.isProvisional = true
    state.ladder = Ladder(stats: .plain)
    return state
  }

  /// The state a launch creates with `snapshot` on disk, at `now`.
  private func restored(_ snapshot: StudySnapshot) -> StudyFeature.State {
    @Shared(.studySnapshot) var saved
    $saved.withLock { $0 = snapshot }
    return withDependencies { [now] in
      $0.date = .constant(now)
    } operation: {
      StudyFeature.State()
    }
  }
}

extension StudyFeature.State {
  /// A fresh state while `snapshot` is on disk, for the tests about clearing it.
  fileprivate static func withoutRestoring(_ snapshot: StudySnapshot) -> Self {
    let state = Self()
    state.saved.$value.withLock { $0 = snapshot }
    return state
  }
}
