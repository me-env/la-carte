@testable import APIClient
import ComposableArchitecture
import DependenciesTestSupport
@testable import DeckFeature
import DesignSystem
import Foundation
import ReminderClient
import Testing

@testable import AppFeature
@testable import NoteEditorFeature
@testable import SettingsFeature
@testable import SignInFeature
@testable import StudyFeature

@MainActor
@Suite(
  .timeLimit(.minutes(1)),
  .dependencies {
    $0.apiClient.baseURL = { nil }
    // The deck times its loads (spec 058).
    $0.continuousClock = ImmediateClock()
  }
)
struct AppFeatureTests {
  // Alone in its test bundle; see "Main serial executor" in docs/testing.md.
  init() { uncheckedUseMainSerialExecutor = true }

  @Test func studyIsTheHomeScreen() async {
    let card = [Card].fixtures[0]
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.stats = { .plain }
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [card] }
    }

    await store.send(\.study.onAppear)
    await store.receive(\.study.queueResponse) {
      $0.study.ladder = Ladder(stats: .plain)
      $0.study.cards = [card]
      $0.study.phase = .studying
    }
    await store.receive(\.study.delegate.statsLoaded)
  }

  @Test func deckButtonPresentsTheDeck() async {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }

    await store.send(\.study.deckButtonTapped)
    await store.receive(\.study.delegate.deckRequested) {
      $0.destination = .deck(DeckFeature.State())
    }
  }

  /// Spec 046 AC 15: Settings from the Study menu is the `.settings` sheet; the card under it stays.
  @Test func settingsFromTheStudyMenuPresentsSettings() async {
    var state = AppFeature.State()
    state.study.isReportMenuShown = true
    let store = TestStore(initialState: state) { AppFeature() }

    await store.send(\.study.settingsTapped) {
      $0.study.isReportMenuShown = false
    }
    await store.receive(\.study.delegate.settingsRequested) {
      $0.destination = .settings(SettingsFeature.State())
    }
  }

  /// Spec 046 AC 16: Connect from the Study menu opens Settings with Connect already pushed.
  @Test func connectFromTheStudyMenuOpensSettingsOnConnect() async throws {
    let baseURL = try #require(URL(string: "https://deck.example.com"))
    var state = AppFeature.State()
    state.study.isReportMenuShown = true
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { baseURL }
    }

    await store.send(\.study.connectTapped) {
      $0.study.isReportMenuShown = false
    }
    await store.receive(\.study.delegate.connectRequested) {
      $0.destination = .settings(SettingsFeature.State(connectingTo: baseURL))
    }
    #expect(store.state.destination?.settings?.showsConnect == true)
    #expect(store.state.destination?.settings?.connect?.mcpURL == baseURL.appending(path: "mcp"))
  }

  /// Without a server URL there is nothing to connect to: plain Settings.
  @Test func connectWithoutAServerOpensPlainSettings() async {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }

    await store.send(\.study.connectTapped)
    await store.receive(\.study.delegate.connectRequested) {
      $0.destination = .settings(SettingsFeature.State())
    }
  }

  @Test func addingFromStudyShowsTheNewCardWhenCaughtUp() async {
    let date = Date(timeIntervalSince1970: 1_795_000_000)
    let new = Card(id: UUID(1), front: "chat", back: "cat", due: date, createdAt: date, updatedAt: date)
    let note = Note(
      id: new.id, type: .basic, fields: new.fields,
      cards: [Note.Card(id: new.id, prompt: ["front"], answer: ["back"], due: date)],
      createdAt: date, updatedAt: date
    )
    var state = AppFeature.State()
    state.study.phase = .caughtUp(nextDue: nil)
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.stats = { .plain }
      $0.apiClient.isConfigured = { true }
      $0.apiClient.addNote = { _ in note }
      $0.apiClient.dueCards = { _ in [new] }
    }

    await store.send(\.study.addButtonTapped)
    await store.receive(\.study.delegate.addCardRequested) {
      $0.destination = .addNote(NoteEditorFeature.State())
    }
    await store.send(\.destination.addNote.fieldChanged, ("front", "chat")) {
      $0.destination?.modify(\.addNote) {
        $0.fields["front"] = "chat"
        $0.directions = [Direction(prompt: ["front"], answer: []), Direction(prompt: ["back"], answer: ["front"])]
      }
    }
    await store.send(\.destination.addNote.fieldChanged, ("back", "cat")) {
      $0.destination?.modify(\.addNote) {
        $0.fields["back"] = "cat"
        $0.directions = [Direction(prompt: ["front"], answer: ["back"]), Direction(prompt: ["back"], answer: ["front"])]
      }
    }
    await store.send(\.destination.addNote.saveButtonTapped) {
      $0.destination?.modify(\.addNote) { $0.isSaving = true }
    }
    await store.receive(\.destination.addNote.saveResponse.success)
    await store.receive(\.destination.addNote.delegate.saved)
    await store.receive(\.study.deckChanged)
    await store.receive(\.destination.dismiss) {
      $0.destination = nil
    }
    await store.receive(\.study.queueResponse) {
      $0.study.ladder = Ladder(stats: .plain)
      $0.study.cards = [new]
      $0.study.phase = .studying
    }
    await store.receive(\.study.delegate.statsLoaded)
  }

  @Test func deletingFromTheDeckRefreshesStudy() async {
    let cards = [Card].fixtures
    let notes = [Note].fixtures
    let (deckReload, releaseDeckReload) = AsyncStream.makeStream(of: Void.self)
    var state = AppFeature.State()
    state.study.cards = IdentifiedArray(uniqueElements: cards)
    state.study.phase = .studying
    state.destination = .deck(DeckFeature.State())
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.stats = { .plain }
      $0.apiClient.isConfigured = { true }
      $0.apiClient.deleteNote = { _ in }
      // The deck's reload waits for the test's go so the two reloads arrive in a fixed order.
      $0.apiClient.notes = { _, _ in
        for await _ in deckReload { break }
        return Array(notes.dropFirst())
      }
      $0.apiClient.dueCards = { _ in Array(cards.dropFirst()) }
    }

    await store.send(\.destination.deck.rowSwipedToDelete, notes[0].id) {
      $0.destination?.modify(\.deck) { $0.deletions = 1 }
    }
    await store.receive(\.destination.deck.deleteResponse.success)
    await store.receive(\.destination.deck.delegate.deckChanged)
    await store.receive(\.study.deckChanged)
    await store.receive(\.study.queueResponse) {
      $0.study.ladder = Ladder(stats: .plain)
      $0.study.cards = IdentifiedArray(uniqueElements: cards.dropFirst())
    }
    await store.receive(\.study.delegate.statsLoaded)
    releaseDeckReload.yield()
    await store.receive(\.destination.deck.notesResponse.success) {
      $0.destination?.modify(\.deck) {
        $0.notes = IdentifiedArray(uniqueElements: notes.dropFirst())
        $0.deck = IdentifiedArray(uniqueElements: notes.dropFirst())
        $0.phase = .loaded
      }
    }
  }

  @Test func withoutACredentialSignInCoversStudyAndSigningInReloadsIt() async {
    let card = [Card].fixtures[0]
    let signedIn = LockIsolated(false)
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { URL(string: "https://deck.example.com") }
      $0.apiClient.isConfigured = { signedIn.value }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in [card] }
      $0.authClient.signIn = { _ in signedIn.setValue(true) }
      $0.reminderClient.update = { _ in }
    }

    await store.send(\.study.onAppear) {
      $0.study.phase = .notSetUp
    }
    await store.receive(\.study.delegate.signInRequired, false) {
      $0.destination = .signIn(SignInFeature.State())
    }
    await store.send(\.destination.signIn.googleButtonTapped) {
      $0.destination?.modify(\.signIn) { $0.status = .signingIn(.google) }
    }
    await store.receive(\.destination.signIn.signInResponse) {
      $0.destination?.modify(\.signIn) { $0.status = .signedIn }
    }
    await store.receive(\.destination.signIn.delegate.signedIn) {
      $0.destination = nil
    }
    await store.receive(\.study.deckChanged)
    await store.receive(\.study.queueResponse) {
      $0.study.ladder = Ladder(stats: .plain)
      $0.study.cards = [card]
      $0.study.phase = .studying
    }
    await store.receive(\.study.delegate.statsLoaded)
  }

  @Test func aRejectedSessionSaysYouWereSignedOut() async {
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { URL(string: "https://deck.example.com") }
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { .plain }
      $0.apiClient.dueCards = { _ in throw APIError(statusCode: 401, message: "Unauthorized") }
      $0.reminderClient.update = { _ in }
    }

    await store.send(\.study.onAppear)
    await store.receive(\.study.queueResponse) {
      $0.study.phase = .unauthorized
    }
    await store.receive(\.study.delegate.signInRequired, true) {
      $0.destination = .signIn(SignInFeature.State(message: .sessionExpired))
    }
  }

  @Test func aBuildWithoutAServerSaysSoOnTheSignInScreen() async {
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { nil }
      $0.apiClient.isConfigured = { false }
      $0.reminderClient.update = { _ in }
    }

    await store.send(\.study.onAppear) {
      $0.study.phase = .notSetUp
    }
    await store.receive(\.study.delegate.signInRequired, false) {
      $0.destination = .signIn(SignInFeature.State(message: .noServer))
    }
  }

  @Test func anotherSignInRequestKeepsTheSignInInProgress() async {
    var state = AppFeature.State()
    var signIn = SignInFeature.State()
    signIn.status = .signingIn(.google)
    state.destination = .signIn(signIn)
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { URL(string: "https://deck.example.com") }
      $0.apiClient.isConfigured = { false }
    }

    await store.send(\.study.scenePhaseChanged, .active) {
      $0.study.phase = .notSetUp
    }
    await store.receive(\.study.delegate.signInRequired, false)
  }

  @Test func aRejectedSessionInTheDeckCoversItWithSignIn() async {
    var state = AppFeature.State()
    state.destination = .deck(DeckFeature.State())
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { URL(string: "https://deck.example.com") }
      $0.apiClient.isConfigured = { true }
      $0.apiClient.notes = { _, _ in throw APIError(statusCode: 401, message: "Unauthorized") }
      $0.reminderClient.update = { _ in }
    }

    await store.send(\.destination.deck.onAppear)
    await store.receive(\.destination.deck.notesResponse.failure) {
      $0.destination?.modify(\.deck) { $0.phase = .unauthorized }
    }
    await store.receive(\.destination.deck.delegate.signInRequired, true) {
      $0.destination = .signIn(SignInFeature.State(message: .sessionExpired))
    }
  }

  /// Also spec 055 AC 12: signing out removes the pending reminder and the refresh request.
  @Test func signingOutInSettingsShowsTheSignInScreen() async {
    let signedOut = LockIsolated(false)
    let updates = LockIsolated<[ReminderPlan]>([])
    var state = AppFeature.State()
    state.destination = .settings(SettingsFeature.State())
    // Spec 040 AC 12: the last queue leaves with the account.
    @Shared(.studySnapshot) var snapshot
    $snapshot.withLock { $0 = StudySnapshot(cards: [], stats: DeckStats(total: 1, due: 0, new: 0, reviewedToday: 0, nextDue: nil)) }
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { URL(string: "https://deck.example.com") }
      $0.authClient.signOut = { signedOut.setValue(true) }
      $0.reminderClient.update = { plan in updates.withValue { $0.append(plan) } }
    }

    await store.send(\.destination.settings.signOutButtonTapped) {
      $0.destination?.modify(\.settings) { $0.isSigningOut = true }
    }
    await store.receive(\.destination.settings.delegate.signedOut) {
      $0.destination = .signIn(SignInFeature.State())
    }
    await store.receive(\.study.signedOut) {
      $0.study.phase = .notSetUp
    }
    await store.finish()
    #expect(signedOut.value)
    #expect(snapshot == nil)
    #expect(updates.value == [.none])
  }

  /// Spec 055 AC 12: signing out from the Deck sheet's Settings removes the reminder too.
  @Test func signingOutFromTheDeckRemovesTheReminder() async {
    let updates = LockIsolated<[ReminderPlan]>([])
    var deck = DeckFeature.State()
    deck.destination = .settings(SettingsFeature.State())
    var state = AppFeature.State()
    state.destination = .deck(deck)
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { URL(string: "https://deck.example.com") }
      $0.authClient.signOut = {}
      $0.reminderClient.update = { plan in updates.withValue { $0.append(plan) } }
    }

    await store.send(\.destination.deck.destination.settings.signOutButtonTapped) {
      $0.destination?.modify(\.deck) { $0.destination?.modify(\.settings) { $0.isSigningOut = true } }
    }
    await store.receive(\.destination.deck.destination.settings.delegate.signedOut)
    await store.receive(\.destination.deck.delegate.signInRequired, false) {
      $0.destination = .signIn(SignInFeature.State())
    }
    await store.finish()
    #expect(updates.value == [.none])
  }

  @Test func deletingTheAccountShowsTheSignInScreen() async {
    var state = AppFeature.State()
    state.destination = .settings(SettingsFeature.State())
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { URL(string: "https://deck.example.com") }
      $0.authClient.deleteAccount = {}
      $0.reminderClient.update = { _ in }
    }

    await store.send(\.destination.settings.deleteAccountButtonTapped) {
      $0.destination?.modify(\.settings) { $0.alert = .confirmDelete }
    }
    await store.send(\.destination.settings.deleteConfirmed) {
      $0.destination?.modify(\.settings) {
        $0.alert = nil
        $0.isDeleting = true
      }
    }
    await store.receive(\.destination.settings.deleteResponse) {
      $0.destination?.modify(\.settings) { $0.isDeleting = false }
    }
    await store.receive(\.destination.settings.delegate.signedOut) {
      $0.destination = .signIn(SignInFeature.State())
    }
    await store.receive(\.study.signedOut) {
      $0.study.phase = .notSetUp
    }
  }

  /// Backlog 167: a return to the app sends one `/cards/due` and one `/stats`, and the reminder is rebuilt from
  /// Study's stats (spec 055 AC 11).
  @Test func aForegroundSendsOneQueueLoadAndTheReminderReusesItsStats() async {
    let card = [Card].fixtures[0]
    let stats = Self.reminderStats
    let requests = LockIsolated<[String]>([])
    let updates = LockIsolated<[ReminderPlan]>([])
    var state = AppFeature.State()
    state.$reminderEnabled.withLock { $0 = true }
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in
        requests.withValue { $0.append("/cards/due") }
        return [card]
      }
      $0.apiClient.stats = {
        requests.withValue { $0.append("/stats") }
        return stats
      }
      $0.calendar = Self.paris
      $0.date.now = Self.now
      $0.reminderClient.permission = { .authorized }
      $0.reminderClient.update = { plan in updates.withValue { $0.append(plan) } }
    }

    await store.send(\.study.scenePhaseChanged, .active)
    await store.receive(\.study.queueResponse) {
      $0.study.ladder = Ladder(stats: stats)
      $0.study.cards = [card]
      $0.study.phase = .studying
    }
    await store.receive(\.study.delegate.statsLoaded, stats)
    await store.finish()
    #expect(requests.value.sorted() == ["/cards/due", "/stats"])
    let plan = ReminderPlan.plan(
      stats: stats, isOn: true, permission: .authorized, minuteOfDay: 20 * 60, now: Self.now, calendar: Self.paris
    )
    let eightPM = Self.paris.date(bySettingHour: 20, minute: 0, second: 0, of: Self.now)!
    #expect(plan.reminder == StreakReminder(date: eightPM, streak: 12))
    #expect(updates.value == [plan])

    // The same stats again still rebuild it: allowed in iOS Settings meanwhile, the reminder is scheduled now.
    await store.send(\.study.scenePhaseChanged, .active)
    await store.receive(\.study.queueResponse)
    await store.receive(\.study.delegate.statsLoaded, stats)
    await store.finish()
    #expect(requests.value.count == 4)
    #expect(updates.value == [plan, plan])
  }

  /// Backlog 167: a rating's ladder `/stats` rebuilds the reminder, so studying today moves it to tomorrow.
  @Test func aRatingsLadderRebuildsTheReminder() async {
    let cards = [Card].fixtures
    let studied = DeckStats(
      total: 10, due: 1, new: 0, reviewedToday: 1, nextDue: nil, streak: 13, history: "ssss",
      historyStart: Self.reminderStats.historyStart
    )
    let updates = LockIsolated<[ReminderPlan]>([])
    var state = AppFeature.State()
    state.$reminderEnabled.withLock { $0 = true }
    state.study.cards = IdentifiedArray(uniqueElements: cards)
    state.study.phase = .studying
    state.study.isRevealed = true
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      $0.apiClient.review = { _, _ in Reviewed(card: cards[0]) }
      $0.apiClient.stats = { studied }
      $0.calendar = Self.paris
      $0.date.now = Self.now
      $0.reminderClient.permission = { .authorized }
      $0.reminderClient.update = { plan in updates.withValue { $0.append(plan) } }
    }

    await store.send(\.study.ratingTapped, .good) {
      $0.study.isReviewing = true
    }
    await store.receive(\.study.reviewResponse) {
      $0.study.history = [.init(card: cards[0], rating: .good)]
      $0.study.isReviewing = false
      $0.study.isRevealed = false
      $0.study.cards.removeFirst()
    }
    await store.receive(\.study.ladderResponse) {
      $0.study.ladder = Ladder(stats: studied)
    }
    await store.receive(\.study.delegate.statsLoaded, studied)
    await store.finish()
    let plan = ReminderPlan.plan(
      stats: studied, isOn: true, permission: .authorized, minuteOfDay: 20 * 60, now: Self.now, calendar: Self.paris
    )
    #expect(plan.reminder?.date == Self.paris.date(bySettingHour: 20, minute: 0, second: 0, of: Self.tomorrow))
    #expect(updates.value == [plan])
  }

  /// Backlog 167: leaving the app sends no request (it would hang with the suspended app); the reminder already
  /// follows the last stats Study loaded.
  @Test func goingToTheBackgroundSendsNoRequest() async {
    var state = AppFeature.State()
    state.$reminderEnabled.withLock { $0 = true }
    // `apiClient.stats` and `reminderClient` stay unimplemented: any call fails the test.
    let store = TestStore(initialState: state) { AppFeature() }

    await store.send(\.study.scenePhaseChanged, .inactive)
    await store.send(\.study.scenePhaseChanged, .background)
  }

  /// Spec 055 AC 2: with the switch off, new stats neither read the permission nor schedule anything.
  @Test func withTheReminderOffTheAppDoesNothing() async {
    let card = [Card].fixtures[0]
    let stats = Self.reminderStats
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.apiClient.isConfigured = { true }
      $0.apiClient.dueCards = { _ in [card] }
      $0.apiClient.stats = { stats }
    }

    await store.send(\.study.onAppear)
    await store.receive(\.study.queueResponse) {
      $0.study.ladder = Ladder(stats: stats)
      $0.study.cards = [card]
      $0.study.phase = .studying
    }
    await store.receive(\.study.delegate.statsLoaded)
  }

  static let paris: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    return calendar
  }()
  /// 2026-12-16 09:00 in Paris, today pending with a 12-day streak.
  static let now = paris.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!
  static let tomorrow = paris.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 9))!
  static let reminderStats = DeckStats(
    total: 10, due: 2, new: 0, reviewedToday: 0, nextDue: nil, streak: 12, history: "sssp",
    historyStart: paris.date(from: DateComponents(year: 2026, month: 12, day: 13))!
  )

  @Test func launchRetriesTheWidgetToken() async {
    let retried = LockIsolated(false)
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.authClient.mintWidgetTokenIfMissing = { retried.setValue(true) }
    }

    await store.send(.onAppear)
    await store.finish()
    #expect(retried.value)
  }

  @Test func themePickedInSettingsReachesTheRoot() async {
    var deck = DeckFeature.State()
    deck.destination = .settings(SettingsFeature.State())
    var state = AppFeature.State()
    state.destination = .deck(deck)
    let store = TestStore(initialState: state) { AppFeature() }
    #expect(store.state.theme == .system)

    await store.send(\.destination.deck.destination.settings.themeTapped, .dark) {
      $0.$theme.withLock { $0 = .dark }
    }
  }

  /// Spec 041 AC 5: the card style Study draws with follows Settings without a relaunch.
  @Test func cardStylePickedInSettingsReachesTheRoot() async {
    var deck = DeckFeature.State()
    deck.destination = .settings(SettingsFeature.State())
    var state = AppFeature.State()
    state.destination = .deck(deck)
    let store = TestStore(initialState: state) { AppFeature() }
    #expect(store.state.cardStyle == .standard)

    await store.send(\.destination.deck.destination.settings.cardTypefacePicked, .americanTypewriter) {
      $0.$cardTypeface.withLock { $0 = .americanTypewriter }
    }
    await store.send(\.destination.deck.destination.settings.firstLetterToggled, true) {
      $0.$cardFirstLetter.withLock { $0 = true }
    }
    #expect(store.state.cardStyle == CardStyle(typeface: .americanTypewriter, firstLetter: true))
  }
}

extension DeckStats {
  /// Study's stats when the test isn't about its ladder: no step.
  static let plain = DeckStats(total: 3, due: 3, new: 3, reviewedToday: 0, nextDue: nil)
}

/// Spec 040 AC 13: the last queue sits in the app's Caches, and test or dev launches start without it.
struct StudySnapshotBootstrapTests {
  @Test func theSnapshotIsInTheAppsCachesNotTheAppGroup() {
    #expect(StudySnapshot.fileURL == URL.cachesDirectory.appending(component: "study-queue.json"))
  }

  @Test(arguments: [
    ([:], true),
    (["LA_CARTE_API": "mock"], false),
    (["LA_CARTE_API_URL": "http://localhost:8000"], false),
    (["LA_CARTE_API_TOKEN": "t"], false),
    (["LA_CARTE_API": "mock", "LA_CARTE_KEEP_QUEUE": "1"], true),
    (["LA_CARTE_THEME": "dark"], true),
  ])
  func aLaunchNamingAServerOrATokenStartsWithoutIt(environment: [String: String], keeps: Bool) {
    #expect(keepsStudySnapshot(environment) == keeps)
  }
}
