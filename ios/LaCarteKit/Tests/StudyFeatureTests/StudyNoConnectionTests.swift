import ActivityClient
@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import Testing

@testable import StudyFeature

/// Spec 067: the offline screen says whether the phone has no network or the server can't be reached, and a photo
/// that failed for lack of network is not a broken photo.
@MainActor
@Suite(.dependencies { $0.apiClient.baseURL = { nil } })
struct StudyNoConnectionTests {
  let cards = [Card].fixtures
  let person = [Note].fixtures[0]

  // AC 2, 3: `timedOut` is never retried (059 AC 5); the other network codes are, once.
  @Test(arguments: [
    (URLError(.timedOut) as any Error, 1, true),
    (URLError(.notConnectedToInternet), 2, true),
    (URLError(.networkConnectionLost), 2, true),
    (URLError(.dataNotAllowed), 2, true),
    (URLError(.internationalRoamingOff), 2, true),
    (URLError(.cannotFindHost), 2, true),
    (URLError(.dnsLookupFailed), 2, true),
    (URLError(.cannotConnectToHost), 2, false),
    (APIError(statusCode: 500, message: "Internal error."), 1, false),
  ])
  func aFailedLoadSaysWhetherTheNetworkIsMissing(error: any Error, loads: Int, isNoConnection: Bool) async {
    let clock = TestClock()
    let attempts = LockIsolated(0)
    let store = TestStore(initialState: StudyFeature.State()) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = clock
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in
        attempts.withValue { $0 += 1 }
        throw error
      }
    }

    await store.send(.onAppear)
    await clock.advance(by: .seconds(1))
    await store.receive(\.queueResponse) {
      $0.phase = .offline
      $0.isNoConnection = isNoConnection
    }
    #expect(attempts.value == loads)
    await store.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
  }

  // AC 4
  @Test(arguments: [
    (URLError(.notConnectedToInternet) as any Error, true),
    (APIError(statusCode: 500, message: "Internal error."), false),
  ])
  func aFailedRatingSaysWhetherTheNetworkIsMissing(error: any Error, isNoConnection: Bool) async {
    var state = StudyFeature.State()
    state.cards = IdentifiedArray(uniqueElements: cards)
    state.phase = .studying
    state.isRevealed = true
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = TestClock()
      $0.apiClient.isConfigured = { true }
      $0.apiClient.review = { _, _ in throw error }
    }

    await store.send(.ratingTapped(.good)) {
      $0.isReviewing = true
    }
    await store.receive(\.reviewResponse) {
      $0.isReviewing = false
      $0.phase = .offline
      $0.isNoConnection = isNoConnection
    }
    await store.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
  }

  // AC 3: a server failure after a network one says so again.
  @Test func aServerFailureAfterANetworkOneClearsTheFlag() async {
    var state = StudyFeature.State()
    state.phase = .offline
    state.isNoConnection = true
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = TestClock()
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in throw APIError(statusCode: 503, message: "") }
    }

    await store.send(.retryButtonTapped) {
      $0.phase = .loading
    }
    await store.receive(\.queueResponse) {
      $0.phase = .offline
      $0.isNoConnection = false
    }
    await store.send(.scenePhaseChanged(.background)) {
      $0.phase = .loading
    }
  }

  // AC 12: no report (the API client is unimplemented here), no skip, no phase change; still logged.
  @Test(arguments: [StudyFeature.State.Field.front, .back])
  func aPhotoFailingForLackOfNetworkKeepsTheCard(side: StudyFeature.State.Field) async {
    let (activity, logged) = ActivityClient.recording()
    let photoCard = Card(note: person, card: person.cards[0])
    var state = StudyFeature.State()
    state.cards = [photoCard]
    state.phase = .studying
    state.isProvisional = true
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.activity = activity
    }

    await store.send(
      .photoLoadFailed(cardID: photoCard.id, url: "https://example.org/a.jpg", side: side, isNoConnection: true)
    )
    #expect(logged.value.first == .photoFailed(cardID: photoCard.id, side: side == .front ? .front : .back))
  }
}
