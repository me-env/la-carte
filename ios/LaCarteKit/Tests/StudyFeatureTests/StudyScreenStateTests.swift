import ActivityClient
@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import Testing

@testable import StudyFeature

/// Spec 060 AC 15-19: Study's `screen_state` and the timing, trigger and attempts of `queue_fetched`.
@MainActor
@Suite(.dependencies { $0.apiClient.baseURL = { nil } })
struct StudyScreenStateTests {
  let cards = [Card].fixtures
  let now = LockIsolated(Date(timeIntervalSince1970: 1_795_598_043))

  /// AC 15.
  @Test func aFirstLoadLogsLoadingThenStudyingWithTheLoadsTime() async {
    let (store, logged) = makeStore { [cards, now] in
      $0.apiClient.dueCards = { _ in
        now.withValue { $0 += 1.5 }
        return cards
      }
    }

    await load(store)
    await store.finish()

    #expect(
      logged.value == [
        screen(.loading),
        fetched(ms: 1_500, trigger: .appear, changed: true),
        screen(.studying, previous: .loading, ms: 1_500),
        shown(cards[0]),
      ]
    )
  }

  /// AC 16.
  @Test func theSnapshotsCardIsProvisionalAndALoadServingItChangesNothing() async {
    let (store, logged) = makeStore(provisional()) { [cards] in
      $0.apiClient.dueCards = { _ in cards }
    }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.isProvisional = false
    }
    await store.receive(\.delegate.statsLoaded)
    await store.finish()

    #expect(
      logged.value == [
        screen(.studying, provisional: true), shown(cards[0]), fetched(trigger: .appear, changed: false),
      ]
    )
  }

  /// AC 16.
  @Test func aLoadServingAnotherCardThanTheSnapshotsChanged() async {
    let (store, logged) = makeStore(provisional()) { [cards] in
      $0.apiClient.dueCards = { _ in Array(cards.dropFirst()) }
    }

    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.isProvisional = false
      $0.cards = IdentifiedArray(uniqueElements: self.cards.dropFirst())
    }
    await store.receive(\.delegate.statsLoaded)
    await store.finish()

    #expect(
      logged.value == [
        screen(.studying, provisional: true), shown(cards[0]), fetched(count: 2, trigger: .appear, changed: true),
        shown(cards[1]),
      ]
    )
  }

  /// AC 17: time in the background never counts.
  @Test func theReturnFromTheBackgroundRestartsTheClock() async {
    let calls = LockIsolated(0)
    let failure = APIError(statusCode: 500, message: "")
    let (store, logged) = makeStore { [cards, now] in
      $0.apiClient.dueCards = { _ in
        let call = calls.withValue {
          $0 += 1
          return $0
        }
        guard call > 1 else { return cards }
        now.withValue { $0 += 0.5 }
        throw failure
      }
    }
    await load(store)

    now.withValue { $0 += 60 }
    await store.send(.scenePhaseChanged(.background))
    now.withValue { $0 += 600 }
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse) {
      $0.phase = .offline
    }
    await store.skipInFlightEffects()

    #expect(
      logged.value.dropFirst(4) == [
        .appBackground, .appForeground, screen(.studying), .failed(.queue, failure),
        screen(.offline, previous: .studying, ms: 500),
      ]
    )
  }

  /// AC 18.
  @Test func eachLoadNamesWhatStartedIt() async {
    var reviewed = cards[0]
    reviewed.lastReview = now.value
    let (store, logged) = makeStore { [cards, reviewed] in
      $0.apiClient.dueCards = { _ in [cards[0]] }
      $0.apiClient.review = { _, _ in Reviewed(card: reviewed) }
      $0.apiClient.rerate = { _, _, _ in Reviewed(card: reviewed) }
    }
    store.exhaustivity = .off(showSkippedAssertions: false)

    await store.send(.onAppear)
    await store.receive(\.queueResponse)
    await store.receive(\.delegate.statsLoaded)
    for action: StudyFeature.Action in [.scenePhaseChanged(.active), .deckChanged, .autoRefreshFired, .retryButtonTapped] {
      await store.send(action)
      await store.receive(\.queueResponse)
      await store.receive(\.delegate.statsLoaded)
    }
    await store.send(.revealTapped)
    await store.send(.ratingTapped(.good))
    await store.receive(\.reviewResponse)
    await store.receive(\.queueResponse)
    await store.receive(\.delegate.statsLoaded)
    await store.send(.backSwiped)
    await store.send(.ratingTapped(.again))
    await store.receive(\.rerateResponse)
    await store.receive(\.queueResponse)
    await store.receive(\.delegate.statsLoaded)
    await store.finish()

    let triggers = logged.value.compactMap { activity -> Activity.LoadTrigger? in
      guard case let .queueFetched(_, _, _, _, _, _, trigger, _, _) = activity else { return nil }
      return trigger
    }
    #expect(triggers == [.appear, .foreground, .deckChanged, .autoRefresh, .retry, .rating, .other])
  }

  /// Backlog 167: launch's `.active` lets the load `onAppear` started answer, so `/cards/due` goes out once; the load
  /// keeps `appear`, timed from `onAppear` (spec 060).
  @Test func launchSendsOneQueueLoadForAppearAndActive() async {
    let clock = TestClock()
    let requests = LockIsolated(0)
    let (store, logged) = makeStore { [cards] in
      $0.continuousClock = clock
      $0.apiClient.dueCards = { _ in
        requests.withValue { $0 += 1 }
        try await clock.sleep(for: .seconds(1))
        return cards
      }
    }

    await store.send(.onAppear)
    now.withValue { $0 += 0.2 }
    await store.send(.scenePhaseChanged(.active))
    now.withValue { $0 += 0.14 }
    await clock.advance(by: .seconds(1))
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.cards = IdentifiedArray(uniqueElements: self.cards)
      $0.phase = .studying
    }
    await store.receive(\.delegate.statsLoaded)
    await store.finish()

    #expect(fetchedEvents(logged.value) == [fetched(ms: 340, trigger: .appear, changed: true)])
    #expect(requests.value == 1)
  }

  /// A finished load is not replaced: the next `.active` is its own load.
  @Test func aLoadAfterAFinishedOneNamesItsOwnTrigger() async {
    let (store, logged) = makeStore { [cards, now] in
      $0.apiClient.dueCards = { _ in
        now.withValue { $0 += 0.25 }
        return cards
      }
    }
    await load(store)

    now.withValue { $0 += 60 }
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.queueResponse)
    await store.receive(\.delegate.statsLoaded)
    await store.finish()

    #expect(
      fetchedEvents(logged.value) == [
        fetched(ms: 250, trigger: .appear, changed: true), fetched(ms: 250, trigger: .foreground, changed: false),
      ]
    )
  }

  /// AC 19: the quiet retry's wait counts in the load's time.
  @Test func aQuickFailureThenSuccessIsOneLoadOfTwoAttempts() async {
    let clock = TestClock()
    let calls = LockIsolated(0)
    let (store, logged) = makeStore { [cards, now] in
      $0.continuousClock = clock
      $0.apiClient.dueCards = { _ in
        let call = calls.withValue {
          $0 += 1
          return $0
        }
        guard call > 1 else { throw URLError(.notConnectedToInternet) }
        now.withValue { $0 += 1.2 }
        return cards
      }
    }

    await store.send(.onAppear)
    await clock.advance(by: .seconds(1))
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.cards = IdentifiedArray(uniqueElements: self.cards)
      $0.phase = .studying
    }
    await store.receive(\.delegate.statsLoaded)
    await store.finish()

    #expect(
      logged.value == [
        screen(.loading),
        fetched(ms: 1_200, trigger: .appear, attempts: 2, changed: true),
        screen(.studying, previous: .loading, ms: 1_200),
        shown(cards[0]),
      ]
    )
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
      $0.date = DateGenerator { now.value }
      dependencies(&$0)
    }
    return (store, logged)
  }

  private func load(_ store: TestStoreOf<StudyFeature>) async {
    await store.send(.onAppear)
    await store.receive(\.queueResponse) {
      $0.ladder = Ladder(stats: .plain)
      $0.cards = IdentifiedArray(uniqueElements: self.cards)
      $0.phase = .studying
    }
    await store.receive(\.delegate.statsLoaded)
  }

  /// The last queue on screen at launch (spec 040): the fixtures, studying, provisional.
  private func provisional() -> StudyFeature.State {
    var state = StudyFeature.State()
    state.cards = IdentifiedArray(uniqueElements: cards)
    state.phase = .studying
    state.isProvisional = true
    return state
  }

  private func fetchedEvents(_ logged: [Activity]) -> [Activity] {
    logged.filter {
      guard case .queueFetched = $0 else { return false }
      return true
    }
  }

  private func fetched(
    count: Int = 3, ms: Int = 0, trigger: Activity.LoadTrigger, attempts: Int = 1, changed: Bool
  ) -> Activity {
    let stats = DeckStats.plain
    return .queueFetched(
      count: count, due: stats.due, new: stats.new, total: stats.total, nextDue: stats.nextDue, ms: ms,
      trigger: trigger, attempts: attempts, changed: changed
    )
  }

  private func screen(
    _ state: Activity.VisibleState, previous: Activity.VisibleState? = nil, ms: Int? = nil, provisional: Bool = false
  ) -> Activity {
    .screenState(screen: .study, state: state, previous: previous, previousMs: ms, provisional: provisional)
  }

  private func shown(_ card: Card) -> Activity {
    .cardShown(cardID: card.id, noteID: card.noteId, type: card.type, prompt: card.prompt)
  }
}
