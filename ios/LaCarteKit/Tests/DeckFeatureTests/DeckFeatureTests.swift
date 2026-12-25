import ActivityClient
@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import Testing

@testable import DeckFeature
@testable import NoteEditorFeature
@testable import SettingsFeature

@MainActor
// Loads time their request on the clock (spec 058); tests that care set a TestClock.
@Suite(.timeLimit(.minutes(1)), .dependency(\.continuousClock, ImmediateClock()))
struct DeckFeatureTests {
  // Alone in its test bundle; see "Main serial executor" in docs/testing.md.
  init() { uncheckedUseMainSerialExecutor = true }

  let notes = [Note].fixtures
  struct Offline: Error {}

  @Test func appearLoadsEveryNoteInAPIOrder() async {
    let store = TestStore(initialState: DeckFeature.State()) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { query, _ in
        #expect(query == nil)
        return notes
      }
    }

    await store.send(.onAppear)
    await store.receive(\.notesResponse.success) {
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
      $0.deck = IdentifiedArray(uniqueElements: self.notes)
      $0.phase = .loaded
    }
    #expect(store.state.message == nil)
  }

  @Test func queueLabelSaysWhatStudyDoesWithTheNote() {
    var paris = Calendar(identifier: .gregorian)
    paris.timeZone = TimeZone(identifier: "Europe/Paris")!
    func date(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11) -> Date {
      paris.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
    let now = date(25, 15)
    let reviewCard = Note.Card(id: UUID(), prompt: ["front"], answer: ["back"], state: .review, due: now)
    let newCard = Note.Card(id: UUID(), prompt: ["back"], answer: ["front"], state: .new, due: now)
    func label(_ card: Note.Card? = nil, readyAt: Date?, now: Date = now) -> String {
      let card = card ?? reviewCard
      let note = Note(
        id: UUID(), type: .basic, fields: [:], cards: [reviewCard, newCard],
        next: readyAt.map { Note.Next(cardId: card.id, readyAt: $0) }, createdAt: now, updatedAt: now
      )
      return note.queueLabel(now: now, calendar: paris)
    }

    #expect(label(readyAt: nil) == "Reported")
    #expect(label(newCard, readyAt: now) == "New")
    #expect(label(readyAt: now - 60) == "In queue")
    #expect(label(newCard, readyAt: now + 60) == "Later today")
    #expect(label(readyAt: date(26, 0, 30), now: date(25, 23, 30)) == "Tomorrow")
    #expect(label(readyAt: date(25, 23, 50), now: date(25, 0, 10)) == "Later today")
    #expect(label(readyAt: date(28, 9)) == "In 3 days")
    #expect(label(readyAt: date(15, 9, month: 12)) == "In 2 weeks")
    #expect(label(readyAt: paris.date(byAdding: .day, value: 125, to: now)!) == "In 4 months")
    #expect(label(readyAt: paris.date(byAdding: .day, value: 400, to: now)!) == "In 1 year")
    #expect(label(readyAt: paris.date(byAdding: .day, value: 800, to: now)!) == "In 2 years")
  }

  @Test func queueLabelWithoutNextFromAnOlderServer() throws {
    var paris = Calendar(identifier: .gregorian)
    paris.timeZone = TimeZone(identifier: "Europe/Paris")!
    let now = paris.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 15))!
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    decoder.dateDecodingStrategy = .iso8601
    func label(_ cards: String) throws -> String {
      let json = """
        {"id":"0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21","type":"basic","fields":{"front":"bonjour","back":"hello"},
         "cards":[\(cards)],"created_at":"2026-11-20T22:14:52Z","updated_at":"2026-11-20T22:14:52Z"}
        """
      return try decoder.decode(Note.self, from: Data(json.utf8)).queueLabel(now: now, calendar: paris)
    }
    func card(_ state: String, due: String) -> String {
      #"{"id":"\#(UUID())","prompt":["front"],"answer":["back"],"state":"\#(state)","due":"\#(due)"}"#
    }

    #expect(try label(card("review", due: "2026-11-28T09:00:00Z")) == "In 3 days")
    let later = card("review", due: "2026-12-01T09:00:00Z")
    let past = card("review", due: "2026-11-25T10:00:00Z")
    #expect(try label("\(later),\(past)") == "In queue")
    #expect(try label(card("new", due: "2026-11-20T22:14:52Z")) == "New")
  }

  @Test func mockLabelsDeckShowsOneRowPerLabel() async throws {
    var paris = Calendar(identifier: .gregorian)
    paris.timeZone = TimeZone(identifier: "Europe/Paris")!
    let now = paris.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 15))!
    let client = APIClient.inMemory(
      notes: .labelFixtures(now: now, calendar: paris), now: now, held: [[Note].labelFixturesReported]
    )
    let labels = try await client.notes(nil, nil).map { $0.queueLabel(now: now, calendar: paris) }
    #expect(
      labels == [
        "In queue", "New", "Later today", "Tomorrow", "In 3 days", "In 2 weeks", "In 4 months", "Reported",
      ]
    )
  }

  @Test func searchIsDebouncedAndClearingShowsEveryNote() async {
    let clock = TestClock()
    let queries = LockIsolated<[String?]>([])
    var state = loaded(notes)
    state.isSearching = true
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.continuousClock = clock
      $0.apiClient.notes = { query, _ in
        queries.withValue { $0.append(query) }
        return query == "ser" ? [notes[0]] : notes
      }
    }

    await store.send(\.binding.query, "s") {
      $0.query = "s"
    }
    await clock.advance(by: .seconds(0.2))
    await store.send(\.binding.query, "ser") {
      $0.query = "ser"
    }
    await clock.advance(by: .seconds(0.29))
    #expect(queries.value.isEmpty)
    await clock.advance(by: .seconds(0.01))
    await store.receive(\.notesResponse.success) {
      $0.notes = [self.notes[0]]
    }

    await store.send(\.binding.query, "") {
      $0.query = ""
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
    }
    await store.receive(\.notesResponse.success)
    #expect(queries.value == ["ser", nil])
  }

  /// Bug: clearing a search with no matches flashed "No cards yet" until the reload landed.
  @Test func clearingASearchWithNoMatchesShowsTheDeckAtOnce() async {
    let clock = TestClock()
    let reload = AsyncStream.makeStream(of: Void.self)
    var state = loaded(notes)
    state.isSearching = true
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.continuousClock = clock
      $0.apiClient.notes = { query, _ in
        guard query == nil else { return [] }
        for await _ in reload.stream {}
        return notes
      }
    }

    await store.send(\.binding.query, "zzz") {
      $0.query = "zzz"
    }
    await clock.advance(by: .seconds(0.3))
    await store.receive(\.notesResponse.success) {
      $0.notes = []
    }
    #expect(store.state.message == .noMatches)

    await store.send(\.binding.query, "") {
      $0.query = ""
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
    }
    #expect(store.state.message == nil)
    reload.continuation.finish()
    await store.receive(\.notesResponse.success)
  }

  /// QA ci-ios26-triage D1: deleting "ser" quickly must end on every note, never on the "s" results.
  @Test func deletingTheQueryQuicklyCancelsPendingSearchesAndShowsEveryNote() async {
    let clock = TestClock()
    let queries = LockIsolated<[String?]>([])
    // Typed before the first load came back: no unfiltered deck to show yet.
    var state = loaded([notes[0]])
    state.isSearching = true
    state.query = "ser"
    state.deck = nil
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.continuousClock = clock
      $0.apiClient.notes = { query, _ in
        queries.withValue { $0.append(query) }
        return query == "s" ? [notes[0], notes[2]] : notes
      }
    }

    await store.send(\.binding.query, "se") {
      $0.query = "se"
    }
    await clock.advance(by: .seconds(0.1))
    await store.send(\.binding.query, "s") {
      $0.query = "s"
    }
    await clock.advance(by: .seconds(0.29))
    await store.send(\.binding.query, "") {
      $0.query = ""
      $0.notes = []
      $0.phase = .loading
    }
    await store.receive(\.notesResponse.success) {
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
      $0.deck = IdentifiedArray(uniqueElements: self.notes)
      $0.phase = .loaded
    }
    #expect(queries.value == [nil])
  }

  @Test func emptyListsSayWhy() async {
    var state = DeckFeature.State()
    #expect(state.message == nil)
    state.phase = .loaded
    #expect(state.message == .noCards)
    state.query = "zzz"
    #expect(state.message == .noMatches)

    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { _, _ in throw Offline() }
    }

    await store.send(.onAppear)
    await store.receive(\.notesResponse.failure) {
      $0.notes = []
      $0.deck = nil
      $0.phase = .offline
    }
    #expect(store.state.message == .offline)
  }

  @Test func retryReloadsAfterGoingOffline() async {
    var state = DeckFeature.State()
    state.phase = .offline
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { [notes] _, _ in notes }
    }

    await store.send(.retryButtonTapped) {
      $0.phase = .loading
    }
    await store.receive(\.notesResponse.success) {
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
      $0.deck = IdentifiedArray(uniqueElements: self.notes)
      $0.phase = .loaded
    }
  }

  @Test func swipingDeletesTheRowAndTellsTheParent() async {
    let deck = LockIsolated(notes)
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      $0.apiClient.deleteNote = { id in deck.withValue { $0.removeAll { $0.id == id } } }
      $0.apiClient.notes = { _, _ in deck.value }
    }

    await store.send(.rowSwipedToDelete(notes[1].id)) {
      $0.notes.remove(id: self.notes[1].id)
      $0.deck?.remove(id: self.notes[1].id)
      $0.deletions = 1
    }
    await store.receive(\.deleteResponse.success)
    await store.receive(\.delegate.deckChanged)
    await store.receive(\.notesResponse.success)
    #expect(deck.value.map(\.id) == [notes[0].id, notes[2].id, notes[3].id])
  }

  /// Spec 009a #5: each message keeps its copy and gets its system symbol.
  @Test func messagesHaveTheirTitleAndSymbol() {
    let expected: [(DeckFeature.State.Message, String, String)] = [
      (.noCards, "No cards yet", "rectangle.stack"),
      (.offline, "Can't reach your deck", "wifi.slash"),
      (.signedOut, "Sign in to get your deck.", "person.crop.circle"),
    ]
    for (message, title, symbol) in expected {
      #expect(message.title == title)
      #expect(message.systemImage == symbol)
    }
  }

  /// Spec 009a #7: every delete, from the swipe or the context menu, bumps the light-impact haptic trigger.
  @Test func everyDeleteBumpsTheHapticTrigger() async {
    let deck = LockIsolated(notes)
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      $0.apiClient.deleteNote = { id in deck.withValue { $0.removeAll { $0.id == id } } }
      $0.apiClient.notes = { _, _ in deck.value }
    }

    for (index, note) in notes.prefix(2).enumerated() {
      await store.send(.rowSwipedToDelete(note.id)) {
        $0.notes.remove(id: note.id)
        $0.deck?.remove(id: note.id)
        $0.deletions = index + 1
      }
      await store.receive(\.deleteResponse.success)
      await store.receive(\.delegate.deckChanged)
      await store.receive(\.notesResponse.success)
    }
  }

  @Test func failedDeleteReloadsTheList() async {
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.deleteNote = { _ in throw Offline() }
      $0.apiClient.notes = { _, _ in notes }
    }

    await store.send(.rowSwipedToDelete(notes[1].id)) {
      $0.notes.remove(id: self.notes[1].id)
      $0.deck?.remove(id: self.notes[1].id)
      $0.deletions = 1
    }
    await store.receive(\.deleteResponse.failure)
    await store.receive(\.notesResponse.success) {
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
      $0.deck = IdentifiedArray(uniqueElements: self.notes)
    }
  }

  @Test func swipingCancelsALoadInFlightSoTheRowCantComeBack() async {
    let deck = LockIsolated(notes)
    let loads = LockIsolated(0)
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      // Only cancellation ends the first load: if the swipe didn't cancel it, the store would finish with it in flight.
      $0.apiClient.notes = { _, _ in
        let load = loads.withValue { $0 += 1; return $0 }
        if load == 1 { try await Task.never() }
        return deck.value
      }
      $0.apiClient.deleteNote = { id in deck.withValue { $0.removeAll { $0.id == id } } }
    }

    await store.send(.onAppear)
    await store.send(.rowSwipedToDelete(notes[1].id)) {
      $0.notes.remove(id: self.notes[1].id)
      $0.deck?.remove(id: self.notes[1].id)
      $0.deletions = 1
    }
    await store.receive(\.deleteResponse.success)
    await store.receive(\.delegate.deckChanged)
    await store.receive(\.notesResponse.success)
    #expect(store.state.notes.ids == [notes[0].id, notes[2].id, notes[3].id])
    #expect(loads.value == 2)
  }

  /// Backlog 167: a load left in flight would be suspended with the app and time out minutes later.
  @Test func goingToTheBackgroundCancelsTheLoadInFlight() async {
    let store = TestStore(initialState: DeckFeature.State()) {
      DeckFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      // Only cancellation ends it: uncancelled, the store would finish with it in flight.
      $0.apiClient.notes = { _, _ in try await Task.never() }
    }

    await store.send(.onAppear)
    await store.send(.scenePhaseChanged(.background))
  }

  @Test func deletingDuringAPendingSearchShowsResultsForTheField() async {
    let clock = TestClock()
    let queries = LockIsolated<[String?]>([])
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.continuousClock = clock
      $0.apiClient.notes = { query, _ in
        queries.withValue { $0.append(query) }
        return query == "ser" ? [notes[0]] : notes
      }
      $0.apiClient.deleteNote = { _ in }
    }

    await store.send(\.binding.query, "ser") {
      $0.query = "ser"
    }
    await store.send(.rowSwipedToDelete(notes[1].id)) {
      $0.notes.remove(id: self.notes[1].id)
      $0.deck?.remove(id: self.notes[1].id)
      $0.deletions = 1
    }
    await store.receive(\.deleteResponse.success)
    await store.receive(\.delegate.deckChanged)
    await store.receive(\.notesResponse.success) {
      $0.notes = [self.notes[0]]
    }
    #expect(queries.value == ["ser"])
  }

  @Test func signingOutInSettingsAsksTheParentForASignIn() async {
    var state = loaded(notes)
    state.destination = .settings(SettingsFeature.State())
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: {
      $0.authClient.signOut = {}
    }

    await store.send(\.destination.settings.signOutButtonTapped) {
      $0.destination?.modify(\.settings) { $0.isSigningOut = true }
    }
    await store.receive(\.destination.settings.delegate.signedOut)
    await store.receive(\.delegate.signInRequired, false)
  }

  @Test func signedOutTheDeckAsksToSignInWithoutARequest() async {
    // `notes` is unimplemented: calling it fails the test.
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { false }
    }

    await store.send(.onAppear) {
      $0.notes = []
      $0.deck = nil
      $0.phase = .notSetUp
    }
    await store.receive(\.delegate.signInRequired, false)
    #expect(store.state.message == .signedOut)
    #expect(store.state.message?.detail == nil)
  }

  @Test func aRejectedTokenAsksToSignIn() async {
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { _, _ in throw APIError(statusCode: 403, message: "Forbidden") }
    }

    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.notesResponse.failure) {
      $0.notes = []
      $0.deck = nil
      $0.phase = .unauthorized
    }
    await store.receive(\.delegate.signInRequired, true)
    #expect(store.state.message == .signedOut)
  }

  @Test func closingTheEditorDoesNotReload() async {
    var state = loaded(notes)
    state.destination = .editor(NoteEditorFeature.State())
    // `notes` is unimplemented: a reload fails the test.
    let store = TestStore(initialState: state) { DeckFeature() }

    await store.send(\.destination.dismiss) {
      $0.destination = nil
    }
  }

  @Test func tappingARowEditsItAndSavingReplacesTheRow() async {
    var updated = notes[1]
    updated.fields["back"] = "the menu"
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: { [updated] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.updateNote = { _, _ in updated }
    }

    await store.send(.rowTapped(notes[1].id)) {
      $0.destination = .editor(NoteEditorFeature.State(note: self.notes[1]))
    }
    await store.send(\.destination.editor.fieldChanged, ("back", "the menu")) {
      $0.destination?.modify(\.editor) { $0.fields["back"] = "the menu" }
    }
    await store.send(\.destination.editor.saveButtonTapped) {
      $0.destination?.modify(\.editor) { $0.isSaving = true }
    }
    await store.receive(\.destination.editor.saveResponse.success)
    await store.receive(\.destination.editor.delegate.saved) {
      $0.notes[id: updated.id] = updated
      $0.deck?[id: updated.id] = updated
    }
    await store.receive(\.delegate.deckChanged)
    await store.receive(\.destination.dismiss) {
      $0.destination = nil
    }
    #expect(store.state.notes.ids == IdentifiedArray(uniqueElements: notes).ids)
  }

  @Test func addingANotePutsItAtTheTop() async {
    let date = Date(timeIntervalSince1970: 1_795_000_000)
    let new = Note(
      id: UUID(0xA1), type: .basic, fields: ["front": "chat", "back": "cat"],
      cards: [Note.Card(id: UUID(0xA2), prompt: ["front"], answer: ["back"], due: date)],
      createdAt: date, updatedAt: date
    )
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      $0.apiClient.addNote = { _ in new }
    }

    await store.send(.addButtonTapped) {
      $0.destination = .editor(NoteEditorFeature.State())
    }
    await store.send(\.destination.editor.fieldChanged, ("front", "chat")) {
      $0.destination?.modify(\.editor) {
        $0.fields["front"] = "chat"
        $0.directions = [Direction(prompt: ["front"], answer: []), Direction(prompt: ["back"], answer: ["front"])]
      }
    }
    await store.send(\.destination.editor.fieldChanged, ("back", "cat")) {
      $0.destination?.modify(\.editor) {
        $0.fields["back"] = "cat"
        $0.directions = [Direction(prompt: ["front"], answer: ["back"]), Direction(prompt: ["back"], answer: ["front"])]
      }
    }
    await store.send(\.destination.editor.saveButtonTapped) {
      $0.destination?.modify(\.editor) { $0.isSaving = true }
    }
    await store.receive(\.destination.editor.saveResponse.success)
    await store.receive(\.destination.editor.delegate.saved) {
      $0.notes.insert(new, at: 0)
      $0.deck?.insert(new, at: 0)
    }
    await store.receive(\.delegate.deckChanged)
    await store.receive(\.destination.dismiss) {
      $0.destination = nil
    }
  }

  @Test func onlyBecomingActiveReloadsWithTheQuery() async {
    let queries = LockIsolated<[String?]>([])
    var state = loaded([notes[0]])
    state.query = "ser"
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { query, _ in
        queries.withValue { $0.append(query) }
        return notes
      }
    }

    await store.send(.scenePhaseChanged(.inactive))
    await store.send(.scenePhaseChanged(.background))
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.notesResponse.success) {
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
    }
    #expect(queries.value == ["ser"])
  }

  @Test func rowsShowTheKeyFieldTheAnswerOrRoleAndHowManyDirections() {
    let person = notes[0]
    #expect(person.title == "Ada Example")
    #expect(person.subtitle == "runs the bakery")
    #expect(person.stateText == "3 directions")
    #expect(person.photoURL != nil)

    let basic = notes[1]
    #expect(basic.title == "serendipity")
    #expect(basic.subtitle == "finding something good without looking for it")
    #expect(basic.stateText == nil)
    #expect(basic.photoURL == nil)
    #expect(notes[2].stateText == "2 directions")
  }

  /// Spec 039 AC 24: a station row is its name, then its network.
  @Test func aStationRowShowsItsNameThenItsNetwork() {
    let chatelet = [Note].transitFixtures[0]
    #expect(chatelet.title == "Châtelet")
    #expect(chatelet.subtitle == "Paris metro")
    #expect(chatelet.stateText == "2 cards")
    #expect([Note].transitFixtures[1].stateText == nil)
  }

  /// Spec 056 AC 27: a location row is its name, then its map's display name; the "Places" filter shows only them.
  @Test func aLocationRowShowsItsNameThenItsMap() {
    let lyon = [Note].geoFixtures[0]
    #expect(lyon.title == "Lyon")
    #expect(lyon.subtitle == "France")
    #expect([Note].geoFixtures[4].subtitle == "World")
    #expect(NoteType.location.filterName == "Places")
    #expect(lyon.isShown(by: .location))
    #expect(![Note].transitFixtures[0].isShown(by: .location))
  }

  /// Spec 045 AC 3, 6, 13: the rows of the type stay at once, one request asks for that type, and the cached deck
  /// keeps every note.
  @Test func pickingATypeShowsOnlyThoseNotesAndKeepsTheFullDeck() async {
    let requests = LockIsolated<[Request]>([])
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { query, type in
        requests.withValue { $0.append(Request(query: query, type: type)) }
        return notes.filter { type == nil || $0.type == type }
      }
    }

    await store.send(\.binding.filter, .person) {
      $0.filter = .person
      $0.notes = [self.notes[0]]
    }
    await store.receive(\.notesResponse.success)
    await store.send(\.binding.filter, .basic) {
      $0.filter = .basic
      $0.notes = IdentifiedArray(uniqueElements: self.notes.dropFirst())
    }
    await store.receive(\.notesResponse.success)
    await store.send(\.binding.filter, nil) {
      $0.filter = nil
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
    }
    await store.receive(\.notesResponse.success)
    #expect(requests.value == [.init(type: .person), .init(type: .basic), .init()])
  }

  /// Spec 045 AC 6: picking All with an empty search shows the cached deck before the reload lands.
  @Test func pickingAllShowsTheCachedDeckAtOnce() async {
    let reload = AsyncStream.makeStream(of: Void.self)
    var state = loaded(notes)
    state.filter = .station
    state.notes = []
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { _, _ in
        for await _ in reload.stream {}
        return notes
      }
    }
    #expect(store.state.message == .noneOfType(.station))

    await store.send(\.binding.filter, nil) {
      $0.filter = nil
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
    }
    #expect(store.state.message == nil)
    reload.continuation.finish()
    await store.receive(\.notesResponse.success)
  }

  /// Spec 045 AC 5: a search and a filter make one request; a filter change skips the debounce, cancels the pending
  /// search, and a slower earlier answer never lands.
  @Test func filterAndSearchCombineAndAFilterChangeLoadsAtOnce() async {
    let clock = TestClock()
    let requests = LockIsolated<[Request]>([])
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.continuousClock = clock
      $0.apiClient.notes = { query, type in
        requests.withValue { $0.append(Request(query: query, type: type)) }
        if type == .basic { try await Task.never() }
        return type == .person ? [notes[0]] : []
      }
    }

    await store.send(\.binding.query, "bak") {
      $0.query = "bak"
    }
    await clock.advance(by: .seconds(0.1))
    await store.send(\.binding.filter, .basic) {
      $0.filter = .basic
      $0.notes = IdentifiedArray(uniqueElements: self.notes.dropFirst())
    }
    await store.send(\.binding.filter, .person) {
      $0.filter = .person
      $0.notes = []
    }
    await store.receive(\.notesResponse.success) {
      $0.notes = [self.notes[0]]
    }
    await clock.advance(by: .seconds(1))
    #expect(requests.value == [.init(query: "bak", type: .basic), .init(query: "bak", type: .person)])

    await store.send(\.binding.query, "baker") {
      $0.query = "baker"
    }
    await clock.advance(by: .seconds(0.3))
    await store.receive(\.notesResponse.success)
    #expect(requests.value.last == .init(query: "baker", type: .person))
  }

  /// Spec 045 AC 7: "No Stations", and Show All goes back to the whole deck.
  @Test func showAllLeavesAnEmptyType() async {
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { _, type in notes.filter { type == nil || $0.type == type } }
    }

    await store.send(\.binding.filter, .station) {
      $0.filter = .station
      $0.notes = []
    }
    await store.receive(\.notesResponse.success)
    let message = store.state.message
    #expect(message == .noneOfType(.station))
    #expect(message?.title == "No Stations")
    #expect(message?.detail == "Show all cards to see the rest of your deck.")

    await store.send(.showAllButtonTapped) {
      $0.filter = nil
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
    }
    await store.receive(\.notesResponse.success)
  }

  /// Spec 045 AC 8: no hits of the type; Search All Cards keeps the text and searches every type.
  @Test func searchAllCardsKeepsTheSearch() async {
    let requests = LockIsolated<[Request]>([])
    var state = loaded(notes)
    state.query = "serendipity"
    state.notes = [notes[1]]
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { query, type in
        requests.withValue { $0.append(Request(query: query, type: type)) }
        return type == nil ? [notes[1]] : []
      }
    }

    await store.send(\.binding.filter, .person) {
      $0.filter = .person
      $0.notes = []
    }
    await store.receive(\.notesResponse.success)
    let message = store.state.message
    #expect(message == .noFilteredMatches(.person, query: "serendipity"))
    #expect(message?.title == #"No Results for "serendipity""#)
    #expect(message?.detail == "in People")

    await store.send(.showAllButtonTapped) {
      $0.filter = nil
    }
    await store.receive(\.notesResponse.success) {
      $0.notes = [self.notes[1]]
    }
    #expect(requests.value == [.init(query: "serendipity", type: .person), .init(query: "serendipity")])
  }

  /// Spec 045 AC 10, decision 11: cancelling the search resets the hidden filter and shows the cached deck at once.
  @Test func cancellingTheSearchResetsTheFilter() async {
    let reload = AsyncStream.makeStream(of: Void.self)
    let requests = LockIsolated<[Request]>([])
    var state = loaded(notes)
    state.isSearching = true
    state.filter = .person
    state.query = "bak"
    state.notes = [notes[0]]
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { query, type in
        requests.withValue { $0.append(Request(query: query, type: type)) }
        for await _ in reload.stream {}
        return notes
      }
    }

    await store.send(\.binding.isSearching, false) {
      $0.isSearching = false
      $0.filter = nil
      $0.query = ""
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
    }
    reload.continuation.finish()
    await store.receive(\.notesResponse.success)
    #expect(requests.value == [.init()])
  }

  /// The order SwiftUI sends Close's two bindings in: the field first, as the app does (each sent twice), or the end
  /// of the search first. A busy device can space them by a second or more: the tests wait between them.
  enum CloseOrder: CaseIterable {
    case fieldFirst, searchFirst
  }

  /// Spec 058 AC 8: Close with a query and All: the rows go from the results to the deck once, one request.
  @Test(arguments: CloseOrder.allCases)
  func closingASearchShowsTheDeckOnceWithOneRequest(order: CloseOrder) async {
    let clock = TestClock()
    let requests = LockIsolated<[Request]>([])
    var state = loaded(notes)
    state.isSearching = true
    state.query = "ser"
    state.notes = [notes[0]]
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.continuousClock = clock
      $0.apiClient.notes = { query, type in
        requests.withValue { $0.append(Request(query: query, type: type)) }
        return notes
      }
    }

    switch order {
    case .fieldFirst:
      await store.send(\.binding.query, "") {
        $0.query = ""
        $0.notes = IdentifiedArray(uniqueElements: self.notes)
      }
      await store.receive(\.notesResponse.success)
      await clock.advance(by: .seconds(0.5))
      await store.send(\.binding.isSearching, false) {
        $0.isSearching = false
      }
      await store.send(\.binding.query, "")
      await store.send(\.binding.isSearching, false)
    case .searchFirst:
      await store.send(\.binding.isSearching, false) {
        $0.isSearching = false
        $0.query = ""
        $0.notes = IdentifiedArray(uniqueElements: self.notes)
      }
      await store.receive(\.notesResponse.success)
      await clock.advance(by: .seconds(0.5))
      await store.send(\.binding.query, "")
    }
    await clock.run()
    #expect(requests.value == [.init()])
  }

  /// Spec 058 AC 9: Close with People and a query with no match: the message goes and the deck shows; one request.
  /// The field first (the app's order) shows the cached People until the search ends: that binding can't tell a Close
  /// from the field's clear button (AC 11). It loads the whole deck, so the end of the search, even 1.5 s later, needs
  /// no second load. On screen the close recordings show the message, then the full deck, with no People-only frame.
  @Test(arguments: CloseOrder.allCases)
  func closingAFilteredSearchWithNoMatchShowsTheDeckWithOneRequest(order: CloseOrder) async {
    let clock = TestClock()
    let requests = LockIsolated<[Request]>([])
    var state = loaded(notes)
    state.isSearching = true
    state.filter = .person
    state.query = "zzz"
    state.notes = []
    #expect(state.message == .noFilteredMatches(.person, query: "zzz"))
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.continuousClock = clock
      $0.apiClient.notes = { query, type in
        requests.withValue { $0.append(Request(query: query, type: type)) }
        return notes
      }
    }

    switch order {
    case .fieldFirst:
      await store.send(\.binding.query, "") {
        $0.query = ""
        $0.notes = IdentifiedArray(uniqueElements: self.notes.filter { $0.type == .person })
        $0.isWholeDeckRequested = true
      }
      await store.receive(\.notesResponse.success)
      await clock.advance(by: .seconds(1.5))
      await store.send(\.binding.isSearching, false) {
        $0.isSearching = false
        $0.filter = nil
        $0.notes = IdentifiedArray(uniqueElements: self.notes)
      }
      await store.send(\.binding.query, "")
      await store.send(\.binding.isSearching, false)
    case .searchFirst:
      await store.send(\.binding.isSearching, false) {
        $0.isSearching = false
        $0.filter = nil
        $0.query = ""
        $0.notes = IdentifiedArray(uniqueElements: self.notes)
      }
      await store.receive(\.notesResponse.success)
      await clock.advance(by: .seconds(0.5))
      await store.send(\.binding.query, "")
    }
    #expect(store.state.message == nil)
    await clock.run()
    #expect(requests.value == [.init()])
  }

  /// Spec 058 AC 9 / 045 AC 10: Close on People with nothing typed sends no field binding, so the end of the search
  /// loads the whole deck itself.
  @Test func closingAScopeWithNothingTypedLoadsTheDeck() async {
    let requests = LockIsolated<[Request]>([])
    var state = loaded(notes)
    state.isSearching = true
    state.filter = .person
    state.notes = IdentifiedArray(uniqueElements: notes.filter { $0.type == .person })
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { query, type in
        requests.withValue { $0.append(Request(query: query, type: type)) }
        return notes
      }
    }

    await store.send(\.binding.isSearching, false) {
      $0.isSearching = false
      $0.filter = nil
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
    }
    await store.receive(\.notesResponse.success)
    #expect(requests.value == [.init()])
  }

  /// Spec 058: a response with a repeated note id keeps the first instead of trapping.
  @Test func aRepeatedNoteIDKeepsTheFirst() async {
    let store = TestStore(initialState: DeckFeature.State()) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { _, _ in
        var copy = notes[0]
        copy.fields["front"] = "copy"
        return [notes[0], copy, notes[1]]
      }
    }

    await store.send(.onAppear)
    await store.receive(\.notesResponse.success) {
      $0.notes = [self.notes[0], self.notes[1]]
      $0.deck = [self.notes[0], self.notes[1]]
      $0.phase = .loaded
    }
  }

  /// Spec 058 AC 11: the field's clear button keeps the scope: its cached notes at once, then one request for the whole
  /// deck, which the scope shows a slice of.
  @Test func clearingTheFieldKeepsTheScope() async {
    let clock = TestClock()
    let requests = LockIsolated<[Request]>([])
    var state = loaded(notes)
    state.isSearching = true
    state.filter = .person
    state.query = "bak"
    state.notes = []
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.continuousClock = clock
      $0.apiClient.notes = { query, type in
        requests.withValue { $0.append(Request(query: query, type: type)) }
        return notes.filter { $0.isShown(by: type) }
      }
    }

    await store.send(\.binding.query, "") {
      $0.query = ""
      $0.notes = IdentifiedArray(uniqueElements: self.notes.filter { $0.type == .person })
      $0.isWholeDeckRequested = true
    }
    await store.receive(\.notesResponse.success)
    #expect(store.state.filter == .person)
    #expect(requests.value == [.init()])
  }

  /// Spec 058 AC 4-6: the spinner is `phase == .loading`: the first load, never with a cached deck (AC 7, Retry:
  /// `retryReloadsAfterGoingOffline`).
  @Test func onlyALoadWithNoRowsToShowIsLoading() async {
    let store = TestStore(initialState: DeckFeature.State()) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { _, type in notes.filter { $0.isShown(by: type) } }
    }
    #expect(store.state.phase == .loading)
    #expect(store.state.message == nil)

    await store.send(.onAppear)
    await store.receive(\.notesResponse.success) {
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
      $0.deck = IdentifiedArray(uniqueElements: self.notes)
      $0.phase = .loaded
    }
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.notesResponse.success)
    await store.send(\.binding.filter, .person) {
      $0.filter = .person
      $0.notes = IdentifiedArray(uniqueElements: self.notes.filter { $0.type == .person })
    }
    await store.receive(\.notesResponse.success)
    #expect(store.state.phase == .loaded)
  }

  /// Spec 045 AC 10: Close sends the empty field (a load of People) and the reset (a load of All) in the same instant;
  /// their effects start in any order, so the People load can cancel the All one and answer last. Its notes are
  /// dropped and the deck asked again: the list ends on every note, not on People.
  @Test func aLateAnswerForTheClosedFilterIsDroppedAndTheDeckReloaded() async {
    let requests = LockIsolated<[Request]>([])
    let (activity, logged) = ActivityClient.recording()
    var state = loaded(notes)
    state.notes = [notes[0]]
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { query, type in
        requests.withValue { $0.append(Request(query: query, type: type)) }
        return notes
      }
      $0.activity = activity
    }

    await store.send(.notesResponse(.success(.init(query: "", filter: .person, notes: [notes[1]], ms: 0))))
    await store.receive(\.notesResponse.success) {
      $0.notes = IdentifiedArray(uniqueElements: self.notes)
    }
    #expect(requests.value == [.init()])
    #expect(logged.value == [.deckLoaded(count: notes.count, query: false, ms: 0)])
  }

  /// Spec 045 decision 11: starting a search, or ending one with All, changes nothing and loads nothing.
  @Test func searchingWithoutAFilterLoadsNothing() async {
    let store = TestStore(initialState: loaded(notes)) {
      DeckFeature()
    }

    await store.send(\.binding.isSearching, true) {
      $0.isSearching = true
    }
    await store.send(\.binding.isSearching, false) {
      $0.isSearching = false
    }
  }

  /// Spec 045 AC 9: with All, every empty state is as before.
  @Test func filteredEmptyStatesOnlyWithAFilterOn() {
    var state = DeckFeature.State()
    state.phase = .loaded
    #expect(state.message == .noCards)
    state.filter = .basic
    #expect(state.message == .noneOfType(.basic))
    #expect(state.message?.title == "No Q&A")
    state.query = "zzz"
    #expect(state.message == .noFilteredMatches(.basic, query: "zzz"))
    state.filter = nil
    #expect(state.message == .noMatches)
    state.phase = .offline
    state.filter = .person
    #expect(state.message == .offline)
    state.phase = .unauthorized
    #expect(state.message == .signedOut)
  }

  /// Spec 045 AC 11: a saved note joins the list only if it is of the filter's type; the cached deck gets it anyway.
  @Test func aSavedNoteShowsOnlyIfOfTheFilteredType() async {
    var state = loaded(notes)
    state.filter = .person
    state.notes = [notes[0]]
    state.destination = .editor(NoteEditorFeature.State())
    let store = TestStore(initialState: state) { DeckFeature() }
    let date = Date(timeIntervalSince1970: 1_795_000_000)
    func note(_ id: Int, _ type: NoteType, _ fields: [String: String]) -> Note {
      Note(id: UUID(id), type: type, fields: fields, cards: [], createdAt: date, updatedAt: date)
    }
    let basic = note(0xB1, .basic, ["front": "chat"])
    let person = note(0xB2, .person, ["name": "Bo"])

    await store.send(\.destination.editor.delegate.saved, basic) {
      $0.deck?.insert(basic, at: 0)
    }
    await store.receive(\.delegate.deckChanged)
    await store.send(\.destination.editor.delegate.saved, person) {
      $0.notes.insert(person, at: 0)
      $0.deck?.insert(person, at: 0)
    }
    await store.receive(\.delegate.deckChanged)
  }

  /// Spec 045 AC 12: a delete while filtered keeps the filter and reloads that type.
  @Test func deletingWhileFilteredKeepsTheFilter() async {
    let types = LockIsolated<[NoteType?]>([])
    var state = loaded(notes)
    state.filter = .basic
    state.notes = IdentifiedArray(uniqueElements: notes.dropFirst())
    let store = TestStore(initialState: state) {
      DeckFeature()
    } withDependencies: { [notes] in
      $0.apiClient.isConfigured = { true }
      $0.apiClient.deleteNote = { _ in }
      $0.apiClient.notes = { _, type in
        types.withValue { $0.append(type) }
        return [notes[2], notes[3]]
      }
    }

    await store.send(.rowSwipedToDelete(notes[1].id)) {
      $0.notes.remove(id: self.notes[1].id)
      $0.deck?.remove(id: self.notes[1].id)
      $0.deletions = 1
    }
    await store.receive(\.deleteResponse.success)
    await store.receive(\.delegate.deckChanged)
    await store.receive(\.notesResponse.success)
    #expect(store.state.filter == .basic)
    #expect(types.value == [.basic])
  }

  private struct Request: Equatable {
    var query: String?
    var type: NoteType?
  }

  private func loaded(_ notes: [Note]) -> DeckFeature.State {
    var state = DeckFeature.State()
    state.notes = IdentifiedArray(uniqueElements: notes)
    state.deck = state.notes
    state.phase = .loaded
    return state
  }
}
