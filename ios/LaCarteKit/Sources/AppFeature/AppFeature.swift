import APIClient
import ComposableArchitecture
import DeckFeature
import DesignSystem
import NoteEditorFeature
import ReminderClient
import SettingsFeature
import SignInFeature
import StudyFeature
import SwiftUI

/// Root feature: study is the home; the deck, "add from study" and Settings (specs 008, 046) are sheets over it, and the
/// sign-in screen covers it all while nobody is signed in (spec 030c). Keeps the streak reminder in step with the deck
/// (spec 055).
@Reducer
struct AppFeature {
  @Reducer
  enum Destination {
    case deck(DeckFeature)
    case addNote(NoteEditorFeature)
    case settings(SettingsFeature)
    case signIn(SignInFeature)
  }

  @ObservableState
  struct State: Equatable {
    var study = StudyFeature.State()
    @Shared(.theme) var theme
    @Shared(.cardTypeface) var cardTypeface
    @Shared(.cardFirstLetter) var cardFirstLetter
    @Shared(.appStorage(ReminderSettings.enabledKey)) var reminderEnabled = false
    @Shared(.appStorage(ReminderSettings.minuteKey)) var reminderMinute = ReminderSettings.defaultMinute
    @Presents var destination: Destination.State?

    var cardStyle: CardStyle {
      CardStyle(typeface: cardTypeface, firstLetter: cardFirstLetter)
    }
  }

  enum Action {
    case onAppear
    case scenePhaseChanged(ScenePhase)
    case study(StudyFeature.Action)
    case destination(PresentationAction<Destination.Action>)
  }

  @Dependency(\.apiClient) var apiClient
  @Dependency(\.authClient) var authClient
  @Dependency(\.calendar) var calendar
  @Dependency(\.date) var date
  @Dependency(\.reminderClient) var reminderClient

  var body: some ReducerOf<Self> {
    Scope(\.study, action: \.study) {
      StudyFeature()
    }
    Reduce { state, action in
      switch action {
      case .onAppear:
        return .run { [authClient] _ in await authClient.mintWidgetTokenIfMissing() }

      // Back in the app or leaving it after a session: rebuild the reminder from fresh stats.
      case .scenePhaseChanged(.active), .scenePhaseChanged(.background):
        guard state.reminderEnabled else { return .none }
        return .run { [apiClient, calendar, date, reminderClient, minute = state.reminderMinute] _ in
          await ReminderSync.sync(
            isOn: true, minuteOfDay: minute, now: date.now, calendar: calendar, apiClient: apiClient,
            reminderClient: reminderClient
          )
        }

      case .scenePhaseChanged:
        return .none

      case .study(.delegate(.deckRequested)):
        state.destination = .deck(DeckFeature.State())
        return .none

      case .study(.delegate(.settingsRequested)):
        state.destination = .settings(SettingsFeature.State())
        return .none

      case .study(.delegate(.connectRequested)):
        let settings = apiClient.baseURL().map(SettingsFeature.State.init(connectingTo:)) ?? SettingsFeature.State()
        state.destination = .settings(settings)
        return .none

      case .study(.delegate(.addCardRequested)):
        state.destination = .addNote(NoteEditorFeature.State())
        return .none

      case .destination(.presented(.addNote(.delegate(.saved)))),
        .destination(.presented(.deck(.delegate(.deckChanged)))):
        return .send(.study(.deckChanged))

      case let .study(.delegate(.signInRequired(sessionExpired))),
        let .destination(.presented(.deck(.delegate(.signInRequired(sessionExpired))))):
        presentSignIn(&state, sessionExpired: sessionExpired)
        return .none

      case .destination(.presented(.settings(.delegate(.signedOut)))):
        presentSignIn(&state, sessionExpired: false)
        return .merge(
          .send(.study(.signedOut)),
          .run { [reminderClient] _ in await reminderClient.update(.none) }
        )

      case .destination(.presented(.signIn(.delegate(.signedIn)))):
        state.destination = nil
        return .send(.study(.deckChanged))

      case .study, .destination:
        return .none
      }
    }
    .ifLet(\.$destination, action: \.destination)
  }

  /// Covers the app unless it already is: a second request mustn't reset a sign-in in progress.
  private func presentSignIn(_ state: inout State, sessionExpired: Bool) {
    guard state.destination?.is(\.signIn) != true else { return }
    let message: SignInFeature.State.Message? =
      apiClient.baseURL() == nil ? .noServer : sessionExpired ? .sessionExpired : nil
    state.destination = .signIn(SignInFeature.State(message: message))
  }
}

extension AppFeature.Destination.State: Equatable {}
