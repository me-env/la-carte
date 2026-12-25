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
    case study(StudyFeature.Action)
    case destination(PresentationAction<Destination.Action>)
  }

  @Dependency(\.apiClient) var apiClient
  @Dependency(\.authClient) var authClient
  @Dependency(\.calendar) var calendar
  @Dependency(\.date) var date
  @Dependency(\.reminderClient) var reminderClient

  private enum CancelID { case reminder }

  var body: some ReducerOf<Self> {
    Scope(\.study, action: \.study) {
      StudyFeature()
    }
    // Rebuilds the reminder from each new `/stats` Study gets (its foreground load, a rating's ladder): a request of
    // its own doubled every return to the app, and one sent on the way out hung with the suspended app (backlog 167).
    .onChange(of: \.study.lastStats) { _, state in
      guard state.reminderEnabled, let stats = state.study.lastStats else { return .none }
      return .run { [apiClient, calendar, date, reminderClient, minute = state.reminderMinute] _ in
        await ReminderSync.sync(
          stats: stats, isOn: true, minuteOfDay: minute, now: date.now, calendar: calendar, apiClient: apiClient,
          reminderClient: reminderClient
        )
      }
      .cancellable(id: CancelID.reminder, cancelInFlight: true)
    }
    Reduce { state, action in
      switch action {
      case .onAppear:
        return .run { [authClient] _ in await authClient.mintWidgetTokenIfMissing() }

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
        return presentSignIn(&state, sessionExpired: sessionExpired)

      case .destination(.presented(.settings(.delegate(.signedOut)))):
        return .merge(
          presentSignIn(&state, sessionExpired: false),
          .send(.study(.signedOut))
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

  /// Covers the app unless it already is (a second request mustn't reset a sign-in in progress) and removes the
  /// streak reminder: signed out, there is no streak to remind about (spec 055 AC 12).
  private func presentSignIn(_ state: inout State, sessionExpired: Bool) -> Effect<Action> {
    guard state.destination?.is(\.signIn) != true else { return .none }
    let message: SignInFeature.State.Message? =
      apiClient.baseURL() == nil ? .noServer : sessionExpired ? .sessionExpired : nil
    state.destination = .signIn(SignInFeature.State(message: message))
    return .run { [reminderClient] _ in await reminderClient.update(.none) }
  }
}

extension AppFeature.Destination.State: Equatable {}
