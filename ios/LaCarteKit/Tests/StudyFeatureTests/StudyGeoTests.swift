import APIClient
import ComposableArchitecture
import Foundation
import Testing

@testable import StudyFeature

/// Spec 056: a place-it location card is answered by pinning the spot on its map: drop, move, confirm, reveal. A
/// name-it card takes no pin.
@MainActor
struct StudyGeoTests {
  let lyon = [Card].geoFixtures[0]
  let brest = [Card].geoFixtures[1]
  let eiffel = [Card].geoFixtures[2]
  let france = AreaMap.franceFixture
  let now = LockIsolated(Date(timeIntervalSince1970: 1_000))
  let near = CGPoint(x: 0.39, y: 0.12)

  /// AC 13: a tap drops the pin there and tints the card; nothing is revealed or sent; another tap moves it.
  @Test func aTapDropsThePinAndAnotherMovesIt() async {
    let store = store(studying())

    await store.send(.geoMapTapped(near)) {
      $0.geoPin = self.near
      $0.geoPinnedAt = Date(timeIntervalSince1970: 1_000)
    }
    #expect(store.state.isPlacePending)
    now.setValue(Date(timeIntervalSince1970: 1_001))
    await store.send(.geoMapTapped(CGPoint(x: 0.5, y: 0))) {
      $0.geoPin = CGPoint(x: 0.5, y: 0)
      $0.geoPinnedAt = Date(timeIntervalSince1970: 1_001)
    }
  }

  /// AC 14, 15: the pin confirms from 0.3 s after it was dropped; sooner (a double tap) nothing happens. The pin stays
  /// as the confirmed pick and the map is frozen.
  @Test func tappingThePinConfirmsAfterAMoment() async {
    let store = store(studying())

    await store.send(.geoPinTapped)
    await store.send(.geoMapTapped(near)) {
      $0.geoPin = self.near
      $0.geoPinnedAt = Date(timeIntervalSince1970: 1_000)
    }
    now.setValue(Date(timeIntervalSince1970: 1_000.29))
    await store.send(.geoPinTapped)
    now.setValue(Date(timeIntervalSince1970: 1_000.3))
    await store.send(.geoPinTapped) {
      $0.isRevealed = true
      $0.revealedAt = Date(timeIntervalSince1970: 1_000.3)
    }
    #expect(!store.state.isPlacePending)
    await store.send(.geoMapTapped(.zero))
    await store.send(.geoPinTapped)
  }

  /// AC 17: Show answer confirms the pin; without one it reveals with no pick (gave up). A tap beside the map reveals
  /// nothing.
  @Test func showAnswerConfirmsThePinOrGivesUp() async {
    let pinned = store(studying())
    await pinned.send(.cardTapped)
    await pinned.send(.geoMapTapped(near)) {
      $0.geoPin = self.near
      $0.geoPinnedAt = Date(timeIntervalSince1970: 1_000)
    }
    await pinned.send(.revealTapped) {
      $0.isRevealed = true
      $0.revealedAt = Date(timeIntervalSince1970: 1_000)
    }

    let none = store(studying())
    await none.send(.revealTapped) {
      $0.isRevealed = true
      $0.revealedAt = Date(timeIntervalSince1970: 1_000)
    }
  }

  /// AC 18: a name-it card takes no pin; nor does a card busy with a request or under the report menu.
  @Test func onlyAHiddenPlaceItCardTakesAPin() async {
    var name = studying()
    name.cards = [brest]
    await store(name).send(.geoMapTapped(near))
    await store(name).send(.cardTapped)

    var busy = studying()
    busy.isReviewing = true
    await store(busy).send(.geoMapTapped(near))

    var menu = studying()
    menu.isReportMenuShown = true
    await store(menu).send(.geoMapTapped(near))
  }

  /// AC 20: the user's rating is sent as given, and the next card starts with no pin.
  @Test func theNextCardStartsWithNoPin() async {
    var state = studying()
    state.geoPin = near
    state.geoPinnedAt = Date(timeIntervalSince1970: 1_000)
    state.isRevealed = true
    let store = store(state) { [lyon] in
      $0.apiClient.review = { id, rating in
        #expect(id == lyon.id)
        #expect(rating == .hard)
        return Reviewed(card: lyon)
      }
      $0.apiClient.stats = { .plain }
    }

    await store.send(.ratingTapped(.hard)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.isReviewing = false
      $0.isRevealed = false
      $0.cards.removeFirst()
      $0.history = [.init(card: self.lyon, rating: .hard)]
      $0.geoPin = nil
      $0.geoPinnedAt = nil
    }
    await store.receive(\.ladderResponse) {
      $0.ladder = Ladder(stats: .plain)
    }
    await store.receive(\.delegate.statsLoaded)
  }

  /// AC 21: two consecutive France cards make one request.
  @Test func anAreaMapIsFetchedOncePerVersion() async {
    let requests = LockIsolated<[String]>([])
    var state = studying()
    state.cards = [lyon, brest]
    state.areaMaps = [:]
    let store = store(state) { [france] in
      $0.apiClient.areaMap = { id in
        requests.withValue { $0.append(id) }
        return france
      }
    }

    // Lyon and Brest share the France map: one request serves both.
    await store.send(.cardAppeared(lyon.id)) {
      $0.areaMapsLoading = [self.france.version]
    }
    await store.receive(\.areaMapResponse) {
      $0.areaMapsLoading = []
      $0.areaMaps = [self.france.version: self.france]
    }
    await store.send(.cardAppeared(lyon.id))
    #expect(requests.value == ["france"])
  }

  /// AC 11: a failed map shows the retry; nothing refetches on its own until it's tapped.
  @Test func aFailedAreaMapIsFetchedAgainOnRetry() async {
    struct Offline: Error {}
    let fails = LockIsolated(true)
    var state = studying()
    state.cards = [lyon]
    state.areaMaps = [:]
    let store = store(state) { [france] in
      $0.apiClient.areaMap = { _ in
        if fails.value { throw Offline() }
        return france
      }
    }

    await store.send(.cardAppeared(lyon.id)) {
      $0.areaMapsLoading = [self.france.version]
    }
    await store.receive(\.areaMapResponse) {
      $0.areaMapsLoading = []
      $0.areaMapFailed = true
    }
    await store.send(.cardAppeared(lyon.id))
    fails.setValue(false)
    await store.send(.areaMapRetryTapped) {
      $0.areaMapFailed = false
      $0.areaMapsLoading = [self.france.version]
    }
    await store.receive(\.areaMapResponse) {
      $0.areaMapsLoading = []
      $0.areaMaps = [self.france.version: self.france]
    }
  }

  /// The Study menu credits the map's data (Natural Earth) on a location card.
  @Test func aLocationCardCreditsItsMapData() {
    #expect(studying().mapAttribution == "Made with Natural Earth.")
  }

  /// Lyon (place it), Brest (name it, same map), then the Eiffel Tower (Paris); their maps already here.
  private func studying() -> StudyFeature.State {
    var state = StudyFeature.State()
    state.cards = [lyon, brest, eiffel]
    state.phase = .studying
    state.areaMaps = [france.version: france, AreaMap.parisFixture.version: .parisFixture]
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
