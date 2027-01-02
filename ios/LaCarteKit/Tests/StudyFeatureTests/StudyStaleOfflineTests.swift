import ActivityClient
@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import Testing

@testable import StudyFeature

/// Spec 059: a load that fails while the app is away never greets the return, and a quick network hiccup is
/// retried once before "Can't reach your deck".
@MainActor
@Suite(.dependencies { $0.apiClient.baseURL = { nil } })
struct StudyStaleOfflineTests {
  let cards = [Card].fixtures
  struct Offline: Error {}

  /// Backlog 167: `.active` only skips its reload while a load is in flight; the one `.background` cancelled is sent again.
  @Test func aLoadCancelledByTheBackgroundIsSentAgainOnReturn() async {
    let loads = LockIsolated(0)
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in
        // Only cancellation ends the first load: uncancelled, the store would finish with it in flight.
        if loads.withValue({ $0 += 1; return $0 }) == 1 { try await Task.never() }
        return [cards[0]]
      }
    }

    await store.send(.onAppear)
    await store.send(.scenePhaseChanged(.background))
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.cards = [self.cards[0]]
      $0.phase = .studying
    }
    await store.receive(\.delegate.statsLoaded, .plain)
    #expect(loads.value == 2)
  }

  // AC 1
  @Test func backgroundCancelsTheLoadInFlight() async {
    let (activity, logged) = ActivityClient.recording()
    let (failNow, fail) = AsyncStream.makeStream(of: Void.self)
    var state = StudyFeature.State()
    state.cards = [cards[0]]
    state.phase = .studying
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.activity = activity
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in
        for await _ in failNow {}
        throw URLError(.timedOut)
      }
    }

    await store.send(.deckChanged)
    await store.send(.scenePhaseChanged(.background))
    fail.finish()
    await store.finish()
    let errors = logged.value.filter(\.isAPIError)
    #expect(errors.isEmpty)
  }

  // AC 2
  @Test func backgroundTurnsOfflineIntoLoading() async {
    var state = StudyFeature.State()
    state.phase = .offline
    let store = TestStore(initialState: state) { StudyFeature() }

    await store.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
  }

  // AC 2
  @Test(arguments: [StudyFeature.State.Phase.studying, .caughtUp(nextDue: nil), .empty])
  func backgroundKeepsAnyOtherPhase(phase: StudyFeature.State.Phase) async {
    var state = StudyFeature.State()
    state.cards = phase == .studying ? [cards[0]] : []
    state.phase = phase
    let store = TestStore(initialState: state) { StudyFeature() }

    await store.send(.scenePhaseChanged(.background))
  }

  // AC 3
  @Test func theReturnFromOfflineGoesStraightToTheCard() async {
    var state = StudyFeature.State()
    state.phase = .offline
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.date = .constant(Date(timeIntervalSince1970: 1_767_225_600))
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in cards }
    }

    await store.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
    await store.send(.scenePhaseChanged(.inactive))
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.cards = IdentifiedArray(uniqueElements: self.cards)
      $0.phase = .studying
    }
    await store.receive(\.delegate.statsLoaded)
  }

  // AC 3
  @Test func theReturnStillShowsOfflineWhenTheServerIsDown() async {
    var state = StudyFeature.State()
    state.phase = .offline
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = TestClock()
      $0.date = .constant(Date(timeIntervalSince1970: 1_767_225_600))
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in throw Offline() }
    }

    await store.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
    await store.send(.scenePhaseChanged(.inactive))
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse) {
      $0.phase = .offline
    }
    await store.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
  }

  // AC 4
  @Test(arguments: [URLError.Code.networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost])
  func aQuickNetworkFailureIsRetriedQuietlyAfterOneSecond(code: URLError.Code) async {
    let clock = TestClock()
    let (activity, logged) = ActivityClient.recording()
    let loads = LockIsolated(0)
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.activity = activity
      $0.continuousClock = clock
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in
        guard loads.withValue({ $0 += 1; return $0 }) > 1 else { throw URLError(code) }
        return cards
      }
    }

    await store.send(.onAppear)
    await clock.advance(by: .milliseconds(900))
    #expect(loads.value == 1)
    await clock.advance(by: .milliseconds(100))
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.cards = IdentifiedArray(uniqueElements: self.cards)
      $0.phase = .studying
    }
    await store.receive(\.delegate.statsLoaded)
    #expect(loads.value == 2)
    let errors = logged.value.filter(\.isAPIError)
    #expect(errors.isEmpty)
  }

  // AC 4
  @Test func aFailedRetryShowsOfflineAndLogsOneError() async {
    let clock = TestClock()
    let (activity, logged) = ActivityClient.recording()
    let loads = LockIsolated(0)
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: {
      $0.activity = activity
      $0.continuousClock = clock
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in
        loads.withValue { $0 += 1 }
        throw URLError(.networkConnectionLost)
      }
    }

    await store.send(.onAppear)
    await clock.advance(by: .seconds(1))
    await store.receive(\.queueResponse) {
      $0.phase = .offline
      $0.isNoConnection = true
    }
    #expect(loads.value == 2)
    #expect(logged.value.filter(\.isAPIError) == [.failed(.queue, URLError(.networkConnectionLost))])
    await store.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
  }

  // AC 5
  @Test func otherFailuresAreNotRetried() async {
    let errors: [any Error] = [
      URLError(.timedOut),
      APIError(statusCode: 500, message: "Internal error."),
      DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Bad JSON.")),
    ]
    for error in errors {
      let clock = TestClock()
      let loads = LockIsolated(0)
      let store = TestStore(initialState: StudyFeature.State()) {
        StudyFeature()
      } withDependencies: {
        $0.continuousClock = clock
        $0.apiClient.isConfigured = { true }
        $0.apiClient.stats = { .plain }
        $0.apiClient.dueCards = { _ in
          loads.withValue { $0 += 1 }
          throw error
        }
      }

      await store.send(.onAppear)
      await store.receive(\.queueResponse) {
        $0.phase = .offline
        $0.isNoConnection = error is URLError
      }
      await clock.advance(by: .seconds(5))
      #expect(loads.value == 1)
      await store.send(.scenePhaseChanged(.background)) {
        $0.phase = .loading
      }
    }
  }

  // AC 5
  @Test func aReviewFailureIsNotRetried() async {
    let reviews = LockIsolated(0)
    var state = StudyFeature.State()
    state.cards = IdentifiedArray(uniqueElements: cards)
    state.phase = .studying
    state.isRevealed = true
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = TestClock()
      $0.apiClient.isConfigured = { true }
      $0.apiClient.review = { _, _ in
        reviews.withValue { $0 += 1 }
        throw URLError(.networkConnectionLost)
      }
    }

    await store.send(.ratingTapped(.again)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.isReviewing = false
      $0.phase = .offline
      $0.isNoConnection = true
    }
    #expect(reviews.value == 1)
    await store.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
  }

  // AC 6
  @Test func backgroundCancelsAPendingRetry() async {
    let clock = TestClock()
    let loads = LockIsolated(0)
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = clock
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in
        loads.withValue { $0 += 1 }
        throw URLError(.networkConnectionLost)
      }
    }

    await store.send(.onAppear)
    await clock.advance(by: .milliseconds(500))
    await store.send(.scenePhaseChanged(.background))
    await clock.advance(by: .seconds(5))
    await store.finish()
    #expect(loads.value == 1)
  }

  // AC 6
  @Test func aNewerLoadCancelsAPendingRetry() async {
    let clock = TestClock()
    let loads = LockIsolated(0)
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.continuousClock = clock
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in
        guard loads.withValue({ $0 += 1; return $0 }) > 1 else { throw URLError(.networkConnectionLost) }
        return cards
      }
    }

    await store.send(.onAppear)
    await clock.advance(by: .milliseconds(500))
    await store.send(.deckChanged)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.cards = IdentifiedArray(uniqueElements: self.cards)
      $0.phase = .studying
    }
    await store.receive(\.delegate.statsLoaded)
    await clock.advance(by: .seconds(5))
    #expect(loads.value == 2)
  }

  // AC 6
  @Test func signingOutCancelsAPendingRetry() async {
    let clock = TestClock()
    let loads = LockIsolated(0)
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = clock
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in
        loads.withValue { $0 += 1 }
        throw URLError(.networkConnectionLost)
      }
    }

    await store.send(.onAppear)
    await clock.advance(by: .milliseconds(500))
    await store.send(.signedOut) {
      $0.phase = .notSetUp
    }
    await clock.advance(by: .seconds(5))
    await store.finish()
    #expect(loads.value == 1)
  }

  // AC 2: `.inactive` comes before the app-switcher snapshot, so the snapshot never shows the error.
  @Test func inactiveTurnsOfflineIntoLoading() async {
    var state = StudyFeature.State()
    state.phase = .offline
    let store = TestStore(initialState: state) { StudyFeature() }

    await store.send(.scenePhaseChanged(.inactive)) {
      $0.phase = .loading
    }
  }

  // AC 2: Control Center or a banner, no background: the return reloads.
  @Test func inactiveThenActiveReloadsToTheCard() async {
    var state = StudyFeature.State()
    state.phase = .offline
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.date = .constant(Date(timeIntervalSince1970: 1_767_225_600))
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in cards }
    }

    await store.send(.scenePhaseChanged(.inactive)) {
      $0.phase = .loading
    }
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.cards = IdentifiedArray(uniqueElements: self.cards)
      $0.phase = .studying
    }
    await store.receive(\.delegate.statsLoaded)
  }

  // AC 2: still down, the error comes back and the 30 s retry timer runs again.
  @Test func inactiveThenActiveWhileDownShowsOfflineAndKeepsRetrying() async {
    let clock = TestClock()
    let loads = LockIsolated(0)
    var state = StudyFeature.State()
    state.phase = .offline
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = clock
      $0.date = .constant(Date(timeIntervalSince1970: 1_767_225_600))
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in
        loads.withValue { $0 += 1 }
        throw Offline()
      }
    }

    await store.send(.scenePhaseChanged(.inactive)) {
      $0.phase = .loading
    }
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse) {
      $0.phase = .offline
    }
    await clock.advance(by: StudyFeature.autoRefreshInterval)
    await store.receive(\.autoRefreshFired)
    await store.receive(\.queueResponse)
    #expect(loads.value == 2)
    await store.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
  }

  // AC 2: `.active` skips its reload while an edit saves; the save's response loads instead, so the return never
  // stays on loading.
  @Test func anEditSavedDuringTheReturnStartsTheLoad() async {
    var state = StudyFeature.State()
    state.cards = [cards[0]]
    state.phase = .offline
    state.isSavingEdit = true
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.date = .constant(Date(timeIntervalSince1970: 1_767_225_600))
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in cards }
    }

    await store.send(.scenePhaseChanged(.inactive)) {
      $0.phase = .loading
    }
    await store.send(.scenePhaseChanged(.active))
    await store.send(.editSaveResponse(.success(cards[0]), previous: cards[0])) {
      $0.isSavingEdit = false
    }
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.cards = IdentifiedArray(uniqueElements: self.cards)
      $0.phase = .studying
    }
    await store.receive(\.delegate.statsLoaded)
  }

  // AC 2: the full trip through the background.
  @Test func inactiveBackgroundActiveReloadsToTheCard() async {
    var state = StudyFeature.State()
    state.phase = .offline
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: { [cards] in
      $0.date = .constant(Date(timeIntervalSince1970: 1_767_225_600))
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in cards }
    }

    await store.send(.scenePhaseChanged(.inactive)) {
      $0.phase = .loading
    }
    await store.send(.scenePhaseChanged(.background))
    await store.send(.scenePhaseChanged(.inactive))
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.cards = IdentifiedArray(uniqueElements: self.cards)
      $0.phase = .studying
    }
    await store.receive(\.delegate.statsLoaded)
  }
}

extension Activity {
  fileprivate var isAPIError: Bool {
    if case .apiError = self { true } else { false }
  }
}
