import APIClient
import ActivityClient
import ComposableArchitecture
import Foundation
import NoteEditorFeature
import SettingsFeature
import SwiftUI

/// Every note in the deck: search, filter by type, swipe to delete, tap to edit, add (specs 002, 014c, 045); hosts
/// Settings (spec 003).
@Reducer
public struct DeckFeature {
  @Reducer
  public enum Destination {
    case editor(NoteEditorFeature)
    case settings(SettingsFeature)
  }

  @ObservableState
  public struct State: Equatable {
    var notes: IdentifiedArrayOf<Note> = []
    var query = ""
    /// The type of note shown, nil for All (spec 045). Not persisted: each Cards screen starts on All.
    var filter: NoteType?
    /// Bound to the search field: the filter's scope bar only shows while searching, so ending the search resets it.
    var isSearching = false
    /// The last load with no search and no filter: clearing the search shows it at once instead of an empty list.
    var deck: IdentifiedArrayOf<Note>?
    var phase: Phase = .loading
    /// The last load asked for the whole deck while a scope was on (the field emptied during a search): a Close right
    /// after needs no second load (spec 058).
    var isWholeDeckRequested = false
    /// Haptic trigger: bumps on every row deleted (spec 009a).
    var deletions = 0
    @Presents var destination: Destination.State?
    @ObservationStateIgnored var activityTrail = ActivityTrail()

    public init() {}

    /// What the screen showed after the previous action, and since when (spec 060). Always equal, so logging never
    /// changes the state tests compare.
    struct ActivityTrail: Equatable {
      var visibleState: Activity.VisibleState = .loading
      /// Nil before `onAppear` and in the background.
      var visibleSince: Date?

      static func == (_: Self, _: Self) -> Bool { true }
    }

    /// What the screen shows, for `screen_state`: the spinner, rows, or a message.
    var visibleState: Activity.VisibleState {
      switch phase {
      case .offline: .offline
      case .notSetUp, .unauthorized: .signedOut
      case .loading, .loaded:
        if !notes.isEmpty { .list } else if phase == .loading { .loading } else { .empty }
      }
    }

    enum Phase: Equatable {
      case loading, loaded, offline, notSetUp, unauthorized
    }

    enum Message: Equatable {
      case noCards, noMatches, offline, signedOut
      /// Filter on, empty search, no note of that type.
      case noneOfType(NoteType)
      /// Filter on, a search with no hits of that type.
      case noFilteredMatches(NoteType, query: String)

      var title: String {
        switch self {
        case .noCards: "No cards yet"
        case .noMatches: "No matches"
        case let .noneOfType(type): "No \(type.filterName)"
        case let .noFilteredMatches(_, query): "No Results for \"\(query)\""
        case .offline: "Can't reach your deck"
        case .signedOut: "Sign in to get your deck."
        }
      }

      /// The same detail line Study shows for the same message.
      var detail: String? {
        switch self {
        case .noCards: "Ask your agent to add some"
        case .noneOfType: "Show all cards to see the rest of your deck."
        case let .noFilteredMatches(type, _): "in \(type.filterName)"
        case .noMatches, .offline, .signedOut: nil
        }
      }

      var systemImage: String {
        switch self {
        case .noCards: "rectangle.stack"
        case .noMatches, .noFilteredMatches: "magnifyingglass"
        case .noneOfType: "line.3.horizontal.decrease.circle"
        case .offline: "wifi.slash"
        case .signedOut: "person.crop.circle"
        }
      }
    }

    /// What to say instead of rows, if anything.
    var message: Message? {
      switch phase {
      case .loading: nil
      case .offline: .offline
      case .notSetUp, .unauthorized: .signedOut
      case .loaded where notes.isEmpty:
        switch (filter, query.isEmpty) {
        case (nil, true): .noCards
        case (nil, false): .noMatches
        case let (type?, true): .noneOfType(type)
        case let (type?, false): .noFilteredMatches(type, query: query)
        }
      case .loaded: nil
      }
    }
  }

  public enum Action: BindableAction {
    case binding(BindingAction<State>)
    case onAppear
    case addButtonTapped
    case settingsButtonTapped
    case rowTapped(Note.ID)
    case rowSwipedToDelete(Note.ID)
    case retryButtonTapped
    /// "Show All" / "Search All Cards" in a filtered empty state: back to every type, search kept.
    case showAllButtonTapped
    case scenePhaseChanged(ScenePhase)
    case notesResponse(Result<Loaded, any Error>)
    case deleteResponse(Result<Note.ID, any Error>)
    case destination(PresentationAction<Destination.Action>)
    case delegate(Delegate)

    @CasePathable
    public enum Delegate {
      case deckChanged
      /// No credential, the server rejected it after a refresh, or Settings signed out (spec 030c).
      case signInRequired(sessionExpired: Bool)
    }
  }

  /// The notes of one load with the search and filter it asked for: a reply to an older request can arrive last.
  public struct Loaded: Equatable, Sendable {
    var query: String
    var filter: NoteType?
    var notes: [Note]
    /// The request's time, for the activity log (spec 058).
    var ms: Int

    /// Whether these notes are what the screen asks for: its search and scope, or the whole deck for an empty search
    /// (the scope's notes are a slice of it).
    func answers(_ state: State) -> Bool {
      query == state.query && (filter == state.filter || query.isEmpty && filter == nil)
    }
  }

  @Dependency(\.activity) var activity
  @Dependency(\.apiClient) var apiClient
  @Dependency(\.continuousClock) var clock

  private enum CancelID { case load }

  /// How long typing waits before asking the server.
  static let debounce = Duration.seconds(0.3)

  public init() {}

  public var body: some ReducerOf<Self> {
    BindingReducer()
    Reduce { state, action in
      switch action {
      case .binding(\.query):
        guard state.query.isEmpty else { return loadNotes(&state, after: Self.debounce) }
        showCachedDeck(&state)
        // Close empties the field before or after ending the search (spec 058), sometimes twice, and the end of the
        // search can come a second later on a busy device. Emptying the field loads the whole deck whatever the
        // scope, so a Close that empties the field first needs no second load.
        guard state.isSearching else { return .none }
        return loadNotes(&state, wholeDeck: true)

      case .binding(\.filter):
        return filterChanged(&state)

      // Close: back to the whole deck in one step and one load, unless emptying the field already asked for it.
      case .binding(\.isSearching):
        guard !state.isSearching, state.filter != nil || !state.query.isEmpty else { return .none }
        let isRequested = state.query.isEmpty && state.isWholeDeckRequested
        state.filter = nil
        state.query = ""
        showCachedDeck(&state)
        return isRequested ? .none : loadNotes(&state)

      case .showAllButtonTapped:
        state.filter = nil
        return filterChanged(&state)

      case .onAppear, .scenePhaseChanged(.active):
        return loadNotes(&state)

      // Left in flight, a load is suspended with the app and times out minutes later (backlog 167); `.active` reloads.
      case .scenePhaseChanged(.background):
        return .cancel(id: CancelID.load)

      case .scenePhaseChanged:
        return .none

      case .retryButtonTapped:
        state.phase = .loading
        return loadNotes(&state)

      case .addButtonTapped:
        state.destination = .editor(NoteEditorFeature.State())
        return .none

      case .settingsButtonTapped:
        state.destination = .settings(SettingsFeature.State())
        return .none

      case let .rowTapped(id):
        guard let note = state.notes[id: id] else { return .none }
        state.destination = .editor(NoteEditorFeature.State(note: note))
        return .none

      case let .rowSwipedToDelete(id):
        state.notes.remove(id: id)
        state.deck?.remove(id: id)
        state.deletions += 1
        // A load still in flight may predate the delete and would bring the row back.
        return .merge(
          .cancel(id: CancelID.load),
          .run { [apiClient] send in
            await send(
              .deleteResponse(
                Result {
                  try await apiClient.deleteNote(id)
                  return id
                }
              )
            )
          }
        )

      case let .notesResponse(.success(loaded)):
        guard loaded.answers(state) else {
          // Loads sent in the same instant start in any order, so the cancel-in-flight can keep an older one and
          // cancel the current one: ask again for what the screen shows.
          return loadNotes(&state)
        }
        // A repeated id would trap `uniqueElements`: keep the first.
        let notes = IdentifiedArray(loaded.notes, uniquingIDsWith: { first, _ in first })
        state.phase = .loaded
        if loaded.filter == nil, state.query.isEmpty {
          state.deck = notes
          let filter = state.filter
          state.notes = notes.filter { $0.isShown(by: filter) }
        } else {
          state.notes = notes
        }
        return .none

      case let .notesResponse(.failure(error)):
        state.notes = []
        state.deck = nil
        guard (error as? APIError)?.isUnauthorized != true else {
          state.phase = .unauthorized
          return .send(.delegate(.signInRequired(sessionExpired: true)))
        }
        state.phase = .offline
        return .none

      case .deleteResponse(.success):
        // The swipe cancelled any load in flight, including a debounced search: catch up with the field.
        return .merge(
          loadNotes(&state),
          .send(.delegate(.deckChanged))
        )

      case .deleteResponse(.failure):
        return loadNotes(&state)

      case let .destination(.presented(.editor(.delegate(.saved(note))))):
        if note.isShown(by: state.filter) {
          state.notes.updateOrInsert(note, at: 0)
        }
        state.deck?.updateOrInsert(note, at: 0)
        return .send(.delegate(.deckChanged))

      case .destination(.presented(.settings(.delegate(.signedOut)))):
        return .send(.delegate(.signInRequired(sessionExpired: false)))

      case .binding, .destination, .delegate:
        return .none
      }
    }
    .ifLet(\.$destination, action: \.destination)
    Reduce { state, action in
      let event = activityEvent(action, state)
      let events = [event, screenStateEvent(action, &state)].compactMap { $0 }
      guard !events.isEmpty else { return .none }
      return .run { [activity] _ in
        for event in events { activity.log(event) }
      }
    }
  }

  /// Spec 060: `screen_state` when Cards (re)appears, or when what it shows changed while on screen.
  private func screenStateEvent(_ action: Action, _ state: inout State) -> Activity? {
    let previous = state.activityTrail.visibleState
    let current = state.visibleState
    state.activityTrail.visibleState = current
    switch action {
    case .onAppear, .scenePhaseChanged(.active):
      state.activityTrail.visibleSince = activity.now()
      return .screenState(screen: .cards, state: current, previous: nil, previousMs: nil, provisional: false)
    case .scenePhaseChanged(.background):
      state.activityTrail.visibleSince = nil
      return nil
    default:
      guard current != previous, let since = state.activityTrail.visibleSince else { return nil }
      let now = activity.now()
      state.activityTrail.visibleSince = now
      let ms = Int((now.timeIntervalSince(since) * 1000).rounded())
      return .screenState(screen: .cards, state: current, previous: previous, previousMs: ms, provisional: false)
    }
  }

  /// Spec 029: what a deck action tells the activity log; never the search text.
  private func activityEvent(_ action: Action, _ state: State) -> Activity? {
    switch action {
    case let .notesResponse(.success(loaded)) where !loaded.answers(state): nil
    case let .notesResponse(.success(loaded)):
      .deckLoaded(count: loaded.notes.count, query: !loaded.query.isEmpty, ms: loaded.ms)
    case let .notesResponse(.failure(error)): .failed(.notes, error)
    case let .deleteResponse(.success(id)): .noteDeleted(noteID: id)
    case let .deleteResponse(.failure(error)): .failed(.deleteNote, error)
    default: nil
    }
  }

  /// Spec 045 decision 8: the rows of the new type show at once (the cached deck when the search is empty), then the
  /// server's answer replaces them, with no wait for the typing debounce.
  private func filterChanged(_ state: inout State) -> Effect<Action> {
    if state.query.isEmpty {
      showCachedDeck(&state)
    } else {
      let filter = state.filter
      state.notes = state.notes.filter { $0.isShown(by: filter) }
    }
    return loadNotes(&state)
  }

  /// With an empty search, shows the cached deck of the filter's type at once; without one, the spinner alone.
  private func showCachedDeck(_ state: inout State) {
    guard let deck = state.deck else {
      state.notes = []
      state.phase = .loading
      return
    }
    let filter = state.filter
    state.notes = deck.filter { $0.isShown(by: filter) }
  }

  /// Loads the notes matching the search field and the filter (`wholeDeck`: every type); without a server URL and a
  /// credential, asks to sign in (spec 030c).
  /// Every load shares one cancel id, so a slow response never overwrites a newer one; loads sent in the same instant
  /// can still cancel the wrong one, which `notesResponse` catches.
  private func loadNotes(
    _ state: inout State, after delay: Duration = .zero, wholeDeck: Bool = false
  ) -> Effect<Action> {
    guard apiClient.isConfigured() else {
      state.notes = []
      state.deck = nil
      state.phase = .notSetUp
      return .merge(.cancel(id: CancelID.load), .send(.delegate(.signInRequired(sessionExpired: false))))
    }
    let query = state.query
    let filter = wholeDeck ? nil : state.filter
    state.isWholeDeckRequested = wholeDeck && state.filter != nil
    return .run { [apiClient, clock] send in
      if delay > .zero {
        try await clock.sleep(for: delay)
      }
      var notes: Result<[Note], any Error> = .success([])
      let elapsed = await clock.measure {
        notes = await Result { try await apiClient.notes(query.isEmpty ? nil : query, filter) }
      }
      let ms = Int((elapsed / .milliseconds(1)).rounded())
      await send(.notesResponse(notes.map { Loaded(query: query, filter: filter, notes: $0, ms: ms) }))
    }
    .cancellable(id: CancelID.load, cancelInFlight: true)
  }
}

extension DeckFeature.Destination.State: Equatable {}

extension NoteType {
  /// The scope bar's name for the type (spec 045). Short (spec 058): with spec 056's Places the bar holds five scopes,
  /// and "Questions" was cut to "Questio…" on a 402 pt wide iPhone.
  var filterName: String {
    switch self {
    case .basic: "Q&A"
    case .person: "People"
    case .station: "Stations"
    case .location: "Places"
    }
  }
}

/// What a deck row shows for a note (spec 014c #2).
extension Note {
  /// Whether the filter (nil = All) shows this note (spec 045).
  func isShown(by filter: NoteType?) -> Bool {
    filter == nil || filter == type
  }

  /// The key field: `front`, or a person's, station's or location's `name`.
  var title: String {
    fields[type == .basic ? "front" : "name"] ?? ""
  }

  var subtitle: String {
    switch type {
    case .basic: fields["back"] ?? ""
    case .person: fields["description"] ?? ""
    case .station: fields["network"] ?? ""
    case .location: Geo.mapName(fields["map"] ?? "")
    }
  }

  var photoURL: URL? {
    fields["photo"].flatMap(URL.init(string:))
  }

  /// How many directions (a station's angles: cards) it's studied in; nothing for a one-card note.
  var stateText: String? {
    guard cards.count > 1 else { return nil }
    return "\(cards.count) \(type == .station ? "cards" : "directions")"
  }

  /// What Study does with the note, from the server's `next` (spec 028): in the queue now, or which calendar day it
  /// comes back.
  func queueLabel(now: Date, calendar: Calendar) -> String {
    guard let next else { return "Reported" }
    if next.readyAt <= now {
      return cards.first { $0.id == next.cardId }?.state == .new ? "New" : "In queue"
    }
    let days =
      calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: next.readyAt))
      .day ?? 0
    switch days {
    case ...0: return "Later today"
    case 1: return "Tomorrow"
    case 2...13: return "In \(days) days"
    case 14...59: return "In \(days / 7) weeks"
    case 60...364: return "In \(days / 30) months"
    default: return days < 730 ? "In 1 year" : "In \(days / 365) years"
    }
  }
}
