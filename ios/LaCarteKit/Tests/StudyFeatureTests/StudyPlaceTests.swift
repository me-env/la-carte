import APIClient
import ComposableArchitecture
import Foundation
import Testing

@testable import StudyFeature

/// Spec 051: a place card is answered by tapping its station on the network's map: select, move, confirm, reveal.
@MainActor
struct StudyPlaceTests {
  let laDefense = [Card].placeFixtures[0]
  let chatelet = [Card].placeFixtures[1]
  let map = NetworkMap.parisFixture
  let version = "4540716ed56d"
  let now = LockIsolated(Date(timeIntervalSince1970: 1_000))

  /// AC 13: the first tap selects (the card takes the tint); nothing is revealed and nothing is sent.
  @Test func tappingADotSelectsIt() async {
    let store = store(studying())

    await store.send(.placeStationTapped("Châtelet")) {
      $0.placePick = "Châtelet"
      $0.placePickedAt = Date(timeIntervalSince1970: 1_000)
    }
    #expect(store.state.isPlacePending)
  }

  /// AC 14: another dot moves the selection and restarts its timer.
  @Test func tappingAnotherDotMovesTheSelection() async {
    let store = store(studying())

    await store.send(.placeStationTapped("Châtelet")) {
      $0.placePick = "Châtelet"
      $0.placePickedAt = Date(timeIntervalSince1970: 1_000)
    }
    now.setValue(Date(timeIntervalSince1970: 1_001))
    await store.send(.placeStationTapped("Les Halles")) {
      $0.placePick = "Les Halles"
      $0.placePickedAt = Date(timeIntervalSince1970: 1_001)
    }
  }

  /// AC 15: the selected dot again confirms from 0.3 s on; sooner (a double tap) it does nothing.
  @Test func tappingTheSelectedDotAgainConfirmsAfterAMoment() async {
    let store = store(studying())

    await store.send(.placeStationTapped("Les Halles")) {
      $0.placePick = "Les Halles"
      $0.placePickedAt = Date(timeIntervalSince1970: 1_000)
    }
    now.setValue(Date(timeIntervalSince1970: 1_000.29))
    await store.send(.placeStationTapped("Les Halles"))
    now.setValue(Date(timeIntervalSince1970: 1_000.3))
    await store.send(.placeStationTapped("Les Halles")) {
      $0.isRevealed = true
      $0.revealedAt = Date(timeIntervalSince1970: 1_000.3)
    }
    #expect(!store.state.isPlacePending)
    // Frozen: a tap on the revealed map changes nothing.
    await store.send(.placeStationTapped("Châtelet"))
  }

  /// AC 18: Show answer confirms the selection; without one it reveals with no pick (gave up).
  @Test func showAnswerConfirmsTheSelectionOrGivesUp() async {
    let selected = store(studying())
    await selected.send(.placeStationTapped("Les Halles")) {
      $0.placePick = "Les Halles"
      $0.placePickedAt = Date(timeIntervalSince1970: 1_000)
    }
    await selected.send(.revealTapped) {
      $0.isRevealed = true
      $0.revealedAt = Date(timeIntervalSince1970: 1_000)
    }

    let none = store(studying())
    await none.send(.revealTapped) {
      $0.isRevealed = true
      $0.revealedAt = Date(timeIntervalSince1970: 1_000)
    }
  }

  /// AC 20: a tap beside the map reveals nothing; a tap is ignored while a request is in flight, under the report menu
  /// or on another card.
  @Test func onlyAHiddenPlaceCardTakesTaps() async {
    let place = store(studying())
    await place.send(.cardTapped)

    var busy = studying()
    busy.isReviewing = true
    await store(busy).send(.placeStationTapped("Châtelet"))

    var strip = studying()
    strip.cards = [[Card].transitFixtures[0]]
    await store(strip).send(.placeStationTapped("Châtelet"))

    // The report menu open: a tap under it neither selects nor confirms.
    var menu = studying()
    menu.isReportMenuShown = true
    await store(menu).send(.placeStationTapped("Châtelet"))
  }

  /// AC 19: rating is unchanged, and the next card starts unselected.
  @Test func theNextCardStartsUnselected() async {
    var state = studying()
    state.placePick = "Les Halles"
    state.placePickedAt = Date(timeIntervalSince1970: 1_000)
    state.isRevealed = true
    let store = store(state) { [laDefense] in
      $0.apiClient.review = { id, rating in
        #expect(id == laDefense.id)
        #expect(rating == .again)
        return Reviewed(card: laDefense)
      }
      $0.apiClient.stats = { .plain }
    }

    await store.send(.ratingTapped(.again)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards.removeFirst()
      $0.history = [.init(card: self.laDefense, rating: .again)]
      $0.placePick = nil
      $0.placePickedAt = nil
    }
    await store.receive(\.ladderResponse) {
      $0.ladder = Ladder(stats: .plain)
    }
  }

  /// AC 21: the current and the next card share their network's map: one request for both.
  @Test func aNetworkMapIsFetchedOncePerVersion() async {
    let requests = LockIsolated<[UUID]>([])
    var state = studying()
    state.networkMaps = [:]
    let store = store(state) { [map, laDefense] in
      $0.apiClient.networkMap = { id in
        requests.withValue { $0.append(id) }
        return map
      }
      $0.apiClient.review = { _, _ in Reviewed(card: laDefense) }
      $0.apiClient.stats = { .plain }
    }

    await store.send(.cardAppeared(laDefense.id)) {
      $0.networkMapsLoading = [self.version]
    }
    await store.receive(\.networkMapResponse) {
      $0.networkMapsLoading = []
      $0.networkMaps = [self.version: self.map]
    }
    await store.send(.placeStationTapped("La Défense")) {
      $0.placePick = "La Défense"
      $0.placePickedAt = Date(timeIntervalSince1970: 1_000)
    }
    await store.send(.revealTapped) {
      $0.isRevealed = true
      $0.revealedAt = Date(timeIntervalSince1970: 1_000)
    }
    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards.removeFirst()
      $0.history = [.init(card: self.laDefense, rating: .good)]
      $0.placePick = nil
      $0.placePickedAt = nil
    }
    await store.receive(\.ladderResponse) {
      $0.ladder = Ladder(stats: .plain)
    }
    #expect(requests.value == [laDefense.transit?.place?.networkId])
  }

  /// AC 11: a failed map shows the retry; nothing refetches on its own until it's tapped.
  @Test func aFailedMapIsFetchedAgainOnRetry() async {
    struct Offline: Error {}
    let fails = LockIsolated(true)
    var state = studying()
    state.networkMaps = [:]
    let store = store(state) { [map] in
      $0.apiClient.networkMap = { _ in
        if fails.value { throw Offline() }
        return map
      }
    }

    await store.send(.cardAppeared(laDefense.id)) {
      $0.networkMapsLoading = [self.version]
    }
    await store.receive(\.networkMapResponse) {
      $0.networkMapsLoading = []
      $0.networkMapFailed = true
    }
    await store.send(.cardAppeared(laDefense.id))
    fails.setValue(false)
    await store.send(.networkMapRetryTapped) {
      $0.networkMapFailed = false
      $0.networkMapsLoading = [self.version]
    }
    await store.receive(\.networkMapResponse) {
      $0.networkMapsLoading = []
      $0.networkMaps = [self.version: self.map]
    }
  }

  /// The Study menu credits the map's data on a place card too (spec 049 decision 17).
  @Test func aPlaceCardCreditsItsMapData() {
    #expect(studying().mapAttribution == map.attribution)
    var loading = studying()
    loading.networkMaps = [:]
    #expect(loading.mapAttribution == nil)
  }

  /// La Défense then Châtelet, their network's map already here.
  private func studying() -> StudyFeature.State {
    var state = StudyFeature.State()
    state.cards = [laDefense, chatelet]
    state.phase = .studying
    state.networkMaps = [version: map]
    return state
  }

  private func store(
    _ state: StudyFeature.State, dependencies: @escaping (inout DependencyValues) -> Void = { _ in }
  ) -> TestStoreOf<StudyFeature> {
    TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: { [now] in
      $0.date = DateGenerator { now.value }
      $0.apiClient.isConfigured = { true }
      dependencies(&$0)
    }
  }
}
