import APIClient
import ComposableArchitecture
import Foundation
import Testing

@testable import StudyFeature

/// Spec 052: a "where is it" map card is drawn on its network's map, fetched as a place card's is.
@MainActor
struct StudyStationMapZoomTests {
  let chateletMap = [Card].stationMapFixtures[0]
  let chateletLines = [Card].stationMapFixtures[1]
  let laDefenseMap = [Card].stationMapFixtures[2]
  let chateletPlace = [Card].placeFixtures[1]
  let map = NetworkMap.parisFixture
  let version = "1ed318636b85"

  /// AC 12: two map cards and a place card of the same network make one `networkMap` request.
  @Test func mapAndPlaceCardsShareOneNetworkMapRequest() async {
    let requests = LockIsolated<[UUID]>([])
    var state = StudyFeature.State()
    state.cards = [chateletMap, chateletPlace, laDefenseMap]
    state.phase = .studying
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: { [map, chateletMap] in
      $0.date = DateGenerator { Date(timeIntervalSince1970: 1_000) }
      $0.apiClient.isConfigured = { true }
      $0.apiClient.networkMap = { id in
        requests.withValue { $0.append(id) }
        return map
      }
      $0.apiClient.review = { _, _ in Reviewed(card: chateletMap) }
      $0.apiClient.stats = { .plain }
    }

    await store.send(.cardAppeared(chateletMap.id)) {
      $0.networkMapsLoading = [self.version]
    }
    await store.receive(\.networkMapResponse) {
      $0.networkMapsLoading = []
      $0.networkMaps = [self.version: self.map]
    }
    // A tap on the hidden map reveals it (AC 8).
    await store.send(.cardTapped) {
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
      $0.history = [.init(card: self.chateletMap, rating: .good)]
    }
    await store.receive(\.ladderResponse) {
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
    #expect(requests.value == [chateletMap.transit?.map?.zoom?.networkId])
  }

  /// AC 12: a lines card on the map, and a map card from a server before spec 052 (no `zoom`), fetch nothing: they
  /// keep 049's map.
  @Test func cardsWithoutZoomFetchNoNetworkMap() async {
    var old = chateletMap
    old.transit?.map?.zoom = nil
    var state = StudyFeature.State()
    state.cards = [chateletLines, old]
    state.phase = .studying
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
    }

    await store.send(.cardAppeared(chateletLines.id))
  }

  /// AC 12: a failed map leaves the card on 049's map; the next map card doesn't refetch on its own.
  @Test func aFailedNetworkMapIsNotRefetched() async {
    struct Offline: Error {}
    var state = StudyFeature.State()
    state.cards = [chateletMap, laDefenseMap]
    state.phase = .studying
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      $0.apiClient.networkMap = { _ in throw Offline() }
    }

    await store.send(.cardAppeared(chateletMap.id)) {
      $0.networkMapsLoading = [self.version]
    }
    await store.receive(\.networkMapResponse) {
      $0.networkMapsLoading = []
      $0.networkMapFailed = true
    }
    await store.send(.cardAppeared(chateletMap.id))
  }
}
