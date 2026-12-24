import ActivityClient
@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import Testing

@testable import DeckFeature

/// Spec 029 AC 28: what the deck logs, never the search text.
@MainActor
// Loads time their request on the clock (spec 058); tests that care set a TestClock.
@Suite(.timeLimit(.minutes(1)), .dependency(\.continuousClock, ImmediateClock()))
struct DeckActivityTests {
  // Alone in its test bundle; see "Main serial executor" in docs/testing.md.
  init() { uncheckedUseMainSerialExecutor = true }

  let notes = [Note].fixtures

  /// Spec 058 AC 12: `ms` is the request's time on the clock, from after the typing debounce to the response.
  @Test func aLoadAndASearchLogTheCountWhetherAQueryWasActiveAndTheRequestTime() async {
    let clock = TestClock()
    let (store, logged) = makeStore { [notes] in
      $0.continuousClock = clock
      $0.apiClient.notes = { query, _ in
        try await clock.sleep(for: .milliseconds(query == nil ? 250 : 40))
        return query == nil ? notes : [notes[0]]
      }
    }

    await store.send(.onAppear)
    await clock.advance(by: .milliseconds(250))
    await store.receive(\.notesResponse.success) {
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
      $0.deck = IdentifiedArray(uniqueElements: self.notes)
      $0.phase = .loaded
    }
    await store.send(\.binding.query, "ser") {
      $0.query = "ser"
    }
    await clock.advance(by: .seconds(0.3))
    await clock.advance(by: .milliseconds(40))
    await store.receive(\.notesResponse.success) {
      $0.notes = [self.notes[0]]
    }

    #expect(
      logged.value == [
        screen(.loading), .deckLoaded(count: notes.count, query: false, ms: 250),
        screen(.list, previous: .loading, ms: 0), .deckLoaded(count: 1, query: true, ms: 40),
      ]
    )
  }

  @Test func aDeleteLogsTheDeletedNote() async {
    var state = DeckFeature.State()
    state.notes = IdentifiedArray(uniqueElements: notes)
    state.phase = .loaded
    let (store, logged) = makeStore(state) { [notes] in
      $0.apiClient.deleteNote = { _ in }
      $0.apiClient.notes = { _, _ in Array(notes.dropFirst()) }
    }

    await store.send(.rowSwipedToDelete(notes[0].id)) {
      $0.notes.remove(id: self.notes[0].id)
      $0.deletions = 1
    }
    await store.receive(\.deleteResponse.success)
    await store.receive(\.delegate.deckChanged)
    await store.receive(\.notesResponse.success) {
      $0.deck = IdentifiedArray(uniqueElements: self.notes.dropFirst())
    }

    #expect(logged.value == [.noteDeleted(noteID: notes[0].id), .deckLoaded(count: notes.count - 1, query: false, ms: 0)])
  }

  /// Spec 060 AC 20: the spinner, then the rows with how long the spinner showed.
  @Test func aFirstLoadLogsLoadingThenTheListWithTheSpinnersTime() async {
    let now = LockIsolated(Date(timeIntervalSince1970: 1_795_598_043))
    let (store, logged) = makeStore { [notes] in
      $0.activity.now = { now.value }
      $0.apiClient.notes = { _, _ in
        now.withValue { $0 += 0.55 }
        return notes
      }
    }

    await store.send(.onAppear)
    await store.receive(\.notesResponse.success) {
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
      $0.deck = IdentifiedArray(uniqueElements: self.notes)
      $0.phase = .loaded
    }

    #expect(logged.value.filter(\.isScreenState) == [screen(.loading), screen(.list, previous: .loading, ms: 550)])
  }

  /// Spec 060 AC 20.
  @Test func anEmptyDeckLogsEmptyAndAFailureOffline() async {
    let (empty, emptyLogged) = makeStore { $0.apiClient.notes = { _, _ in [] } }
    await empty.send(.onAppear)
    await empty.receive(\.notesResponse.success) {
      $0.deck = []
      $0.phase = .loaded
    }
    #expect(emptyLogged.value.filter(\.isScreenState) == [screen(.loading), screen(.empty, previous: .loading, ms: 0)])

    let (failing, failingLogged) = makeStore { $0.apiClient.notes = { _, _ in throw URLError(.notConnectedToInternet) } }
    await failing.send(.onAppear)
    await failing.receive(\.notesResponse.failure) {
      $0.phase = .offline
    }
    #expect(
      failingLogged.value.filter(\.isScreenState) == [screen(.loading), screen(.offline, previous: .loading, ms: 0)]
    )
  }

  /// Spec 060 AC 20: a filter showing cached rows keeps the list on screen, so it logs no `screen_state`.
  @Test func aFilterShowingCachedRowsLogsNoScreenState() async {
    let people = notes.filter { $0.type == .person }
    let (store, logged) = makeStore { [notes] in
      $0.apiClient.notes = { _, type in notes.filter { $0.isShown(by: type) } }
    }
    await store.send(.onAppear)
    await store.receive(\.notesResponse.success) {
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
      $0.deck = IdentifiedArray(uniqueElements: self.notes)
      $0.phase = .loaded
    }

    await store.send(\.binding.filter, .person) {
      $0.filter = .person
      $0.notes = IdentifiedArray(uniqueElements: people)
    }
    await store.receive(\.notesResponse.success)

    #expect(!people.isEmpty)
    #expect(logged.value.filter(\.isScreenState) == [screen(.loading), screen(.list, previous: .loading, ms: 0)])
  }

  private func screen(
    _ state: Activity.VisibleState, previous: Activity.VisibleState? = nil, ms: Int? = nil
  ) -> Activity {
    .screenState(screen: .cards, state: state, previous: previous, previousMs: ms, provisional: false)
  }

  private func makeStore(
    _ state: DeckFeature.State = DeckFeature.State(),
    _ dependencies: @escaping (inout DependencyValues) -> Void
  ) -> (TestStoreOf<DeckFeature>, LockIsolated<[Activity]>) {
    let (activity, logged) = ActivityClient.recording()
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      $0.activity = activity
      dependencies(&$0)
    }
    return (store, logged)
  }
}

extension Activity {
  fileprivate var isScreenState: Bool {
    if case .screenState = self { true } else { false }
  }
}
