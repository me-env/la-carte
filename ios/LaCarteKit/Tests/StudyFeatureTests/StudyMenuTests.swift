@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import Testing

@testable import StudyFeature

/// Spec 046: the long press opens the Study menu, whose app section offers Settings, Connect and Send Feedback.
@MainActor
@Suite(.dependencies { $0.apiClient.baseURL = { nil } })
struct StudyMenuTests {
  let cards = [Card].fixtures
  struct Offline: Error {}

  /// AC 6: on the revealed card the menu holds the card section too.
  @Test func aLongPressOnTheRevealedCardOpensTheFullMenu() async {
    let store = TestStore(initialState: revealed()) { StudyFeature() }

    await store.send(.longPressed) {
      $0.isReportMenuShown = true
    }
    #expect(store.state.canReport)
  }

  /// AC 7: a hidden card gets only the app section, and the long press's lift never reveals it.
  @Test func aLongPressOnAHiddenCardOpensTheAppSectionAndKeepsItHidden() async {
    let store = TestStore(initialState: studying()) { StudyFeature() }

    await store.send(.longPressed) {
      $0.isReportMenuShown = true
    }
    #expect(!store.state.canReport)
    await store.send(.cardTapped)
    await store.send(.binding(.set(\.isReportMenuShown, false))) {
      $0.isReportMenuShown = false
    }
  }

  /// AC 8: caught up, empty, offline, loading and a past card open the menu; signed out never does.
  @Test func aLongPressOpensTheMenuWhereverStudyShows() async {
    var past = revealed()
    past.history = [.init(card: cards[1], rating: .good)]
    past.revisiting = 0
    var phases: [StudyFeature.State] = [past]
    for phase: StudyFeature.State.Phase in [.caughtUp(nextDue: nil), .empty, .offline, .loading] {
      var state = StudyFeature.State()
      state.phase = phase
      phases.append(state)
    }
    for state in phases {
      let store = TestStore(initialState: state) { StudyFeature() }
      await store.send(.longPressed) {
        $0.isReportMenuShown = true
      }
      #expect(!store.state.canReport)
    }
    for phase: StudyFeature.State.Phase in [.notSetUp, .unauthorized] {
      var state = StudyFeature.State()
      state.phase = phase
      let store = TestStore(initialState: state) { StudyFeature() }
      await store.send(.longPressed)
    }
  }

  /// AC 14: not while editing, while a rating drag is held, or with the menu already open.
  @Test func aLongPressDoesNothingWhileEditingDraggingOrInTheMenu() async {
    var editing = revealed()
    editing.editing = .back
    var dragging = revealed()
    dragging.swipeEase = 0.6
    var menu = revealed()
    menu.isReportMenuShown = true
    for state in [editing, dragging, menu] {
      let store = TestStore(initialState: state) { StudyFeature() }
      await store.send(.longPressed)
    }
  }

  @Test func settingsAndConnectCloseTheMenuAndAskTheParent() async {
    var state = studying()
    state.isReportMenuShown = true
    let store = TestStore(initialState: state) { StudyFeature() }

    await store.send(.settingsTapped) {
      $0.isReportMenuShown = false
    }
    await store.receive(\.delegate.settingsRequested)
    await store.send(.longPressed) {
      $0.isReportMenuShown = true
    }
    await store.send(.connectTapped) {
      $0.isReportMenuShown = false
    }
    await store.receive(\.delegate.connectRequested)
  }

  /// AC 18: the trimmed message is sent once; the alert and the menu close; "Feedback sent" shows for 2 s.
  @Test func feedbackIsSentTrimmedAndSaysSo() async {
    let sent = LockIsolated<[String]>([])
    let clock = TestClock()
    var state = studying()
    state.isReportMenuShown = true
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = clock
      $0.apiClient.sendFeedback = { message in sent.withValue { $0.append(message) } }
    }

    await store.send(.feedbackTapped) {
      $0.isFeedbackShown = true
    }
    await store.send(.binding(.set(\.feedbackMessage, "  "))) {
      $0.feedbackMessage = "  "
    }
    await store.send(.feedbackSubmitted)
    await store.send(.binding(.set(\.feedbackMessage, " Widget is late "))) {
      $0.feedbackMessage = " Widget is late "
    }
    await store.send(.feedbackSubmitted) {
      $0.isFeedbackShown = false
      $0.isReportMenuShown = false
    }
    await store.receive(\.feedbackResponse) {
      $0.feedbackMessage = ""
      $0.notice = .feedbackSent
    }
    #expect(sent.value == ["Widget is late"])
    #expect(StudyView.text(.feedbackSent) == "Feedback sent")
    await clock.advance(by: .seconds(2))
    await store.receive(\.noticeExpired) {
      $0.notice = nil
    }
  }

  /// AC 19: a failed send says so and keeps the text for the next try.
  @Test func aFailedFeedbackSaysSoAndKeepsTheText() async {
    let clock = TestClock()
    var state = studying()
    state.isReportMenuShown = true
    state.feedbackMessage = "Widget is late"
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.continuousClock = clock
      $0.apiClient.sendFeedback = { _ in throw Offline() }
    }

    await store.send(.feedbackSubmitted) {
      $0.isReportMenuShown = false
    }
    await store.receive(\.feedbackResponse) {
      $0.notice = .feedbackFailed
    }
    #expect(StudyView.text(.feedbackFailed) == "Couldn't send the feedback")
    await store.send(.longPressed) {
      $0.isReportMenuShown = true
    }
    await store.send(.feedbackTapped) {
      $0.isFeedbackShown = true
    }
    #expect(store.state.feedbackMessage == "Widget is late")
    await clock.advance(by: .seconds(2))
    await store.receive(\.noticeExpired) {
      $0.notice = nil
    }
  }

  /// Cancelling the alert closes the menu too, as the report comment does.
  @Test func cancellingFeedbackSendsNothingAndClosesTheMenu() async {
    var state = studying()
    state.isReportMenuShown = true
    let store = TestStore(initialState: state) { StudyFeature() }

    await store.send(.feedbackTapped) {
      $0.isFeedbackShown = true
    }
    await store.send(.binding(.set(\.isFeedbackShown, false))) {
      $0.isFeedbackShown = false
      $0.isReportMenuShown = false
    }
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
    return state
  }
}
