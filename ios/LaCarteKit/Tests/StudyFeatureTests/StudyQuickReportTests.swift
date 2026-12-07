@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import Testing

@testable import StudyFeature

/// Spec 050: a double tap on the revealed card opens the quick report; the long press keeps the full menu.
@MainActor
@Suite(.dependencies { $0.apiClient.baseURL = { nil } })
struct StudyQuickReportTests {
  let cards = [Card].fixtures
  let revealedAt = Date(timeIntervalSince1970: 1_000)

  /// AC 4: off on a hidden card, and within 0.5 s of the reveal (a nervous triple tap only reveals).
  @Test func aDoubleTapRightAfterTheRevealIsStillTheReveal() async {
    let now = LockIsolated(revealedAt)
    let store = TestStore(initialState: studying()) {
      StudyFeature()
    } withDependencies: {
      $0.date = DateGenerator { now.value }
    }

    await store.send(.cardDoubleTapped)
    await store.send(.cardTapped) {
      $0.isRevealed = true
      $0.revealedAt = revealedAt
    }
    now.setValue(revealedAt.addingTimeInterval(0.4))
    await store.send(.cardDoubleTapped)
    now.setValue(revealedAt.addingTimeInterval(0.6))
    await store.send(.cardDoubleTapped) {
      $0.isQuickReport = true
      $0.isReportMenuShown = true
    }
  }

  /// AC 10: not while editing, with a review or report in flight, on a past card or with the menu open.
  @Test func aDoubleTapDoesNothingWhileEditingSendingOnAPastCardOrInTheMenu() async {
    var editing = revealed()
    editing.editing = .back
    var sending = revealed()
    sending.isReviewing = true
    var past = revealed()
    past.history = [.init(card: cards[1], rating: .good)]
    past.revisiting = 0
    var menu = revealed()
    menu.isReportMenuShown = true
    for state in [editing, sending, past, menu] {
      let store = TestStore(initialState: state) { StudyFeature() } withDependencies: { $0.date.now = revealedAt + 1 }
      await store.send(.cardDoubleTapped)
    }
  }

  /// AC 10: a tap-then-hold opens one sheet: the long press after the quick report changes nothing.
  @Test func aLongPressWhileTheQuickReportIsOpenChangesNothing() async {
    let store = TestStore(initialState: revealed()) { StudyFeature() } withDependencies: { $0.date.now = revealedAt + 1 }

    await store.send(.cardDoubleTapped) {
      $0.isQuickReport = true
      $0.isReportMenuShown = true
    }
    await store.send(.longPressed)
  }

  /// AC 11: the long press and VoiceOver's "Report" always open the full menu, even after a quick report.
  @Test func theLongPressAndTheReportActionOpenTheFullMenuAfterAQuickReport() async {
    let store = TestStore(initialState: revealed()) { StudyFeature() } withDependencies: { $0.date.now = revealedAt + 1 }

    await store.send(.cardDoubleTapped) {
      $0.isQuickReport = true
      $0.isReportMenuShown = true
    }
    await store.send(.binding(.set(\.isReportMenuShown, false))) {
      $0.isReportMenuShown = false
    }
    await store.send(.longPressed) {
      $0.isQuickReport = false
      $0.isReportMenuShown = true
    }
    await store.send(.binding(.set(\.isReportMenuShown, false))) {
      $0.isReportMenuShown = false
    }
    await store.send(.cardDoubleTapped) {
      $0.isQuickReport = true
      $0.isReportMenuShown = true
    }
    await store.send(.binding(.set(\.isReportMenuShown, false))) {
      $0.isReportMenuShown = false
    }
    await store.send(.reportActionTapped) {
      $0.isQuickReport = false
      $0.isReportMenuShown = true
    }
  }

  /// AC 2: a reason from the quick report goes through the report flow, as from the full menu.
  @Test func aReasonFromTheQuickReportReportsTheCard() async {
    let store = TestStore(initialState: revealed()) {
      StudyFeature()
    } withDependencies: {
      $0.date.now = revealedAt + 1
      $0.apiClient.reportCard = { _, _, _ in try await Task.never() }
    }

    await store.send(.cardDoubleTapped) {
      $0.isQuickReport = true
      $0.isReportMenuShown = true
    }
    let task = await store.send(.reportReasonTapped(.wrong)) {
      $0.isReportMenuShown = false
      $0.isReviewing = true
    }
    await task.cancel()
  }

  private func studying() -> StudyFeature.State {
    var state = StudyFeature.State()
    state.cards = IdentifiedArray(uniqueElements: cards)
    state.phase = .studying
    return state
  }

  private func revealed() -> StudyFeature.State {
    var state = studying()
    state.isRevealed = true
    state.revealedAt = revealedAt
    return state
  }
}
