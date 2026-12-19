import AccessTokensFeature
import ActivityClient
@testable import APIClient
import AskAIClient
import ComposableArchitecture
import DesignSystem
import Foundation
import ReminderClient
import Testing

@testable import SettingsFeature

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SettingsFeatureTests {
  // Alone in its test bundle; see "Main serial executor" in docs/testing.md.
  init() { uncheckedUseMainSerialExecutor = true }

  struct Offline: Error {}
  let me = Me(
    id: UUID(uuidString: "8d1f4c3e-2b6a-4f0e-9c7d-5a3b2e1f0d4c")!, email: "you@example.com", provider: .google,
    createdAt: Date(timeIntervalSince1970: 1_795_000_000)
  )

  @Test func appearingShowsTheSignedInEmailAndProvider() async {
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: { [me] in
      $0.authClient.me = { me }
      $0.apiClient.baseURL = { InMemoryAuth.baseURL }
      $0.reminderClient.permission = { .notDetermined }
    }
    #expect(store.state.accountTitle == "Signed in")
    #expect(store.state.accountDetail == nil)

    await store.send(.onAppear) {
      $0.showsConnect = true
    }
    await store.receive(\.meResponse.success) {
      $0.account = self.me
    }
    await store.receive(\.reminderPermissionResponse, .notDetermined) {
      $0.reminderPermission = .notDetermined
    }
    #expect(store.state.accountTitle == "you@example.com")
    #expect(store.state.accountDetail == "Signed in with Google")
  }

  /// Spec 030f AC 7.
  @Test(arguments: [
    (Me.Provider.apple, "Signed in with Apple"), (.google, "Signed in with Google"), (nil, "Signed in"),
  ])
  func theCaptionNamesTheProvider(provider: Me.Provider?, caption: String) async {
    var account = me
    account.provider = provider
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: { [account] in
      $0.authClient.me = { account }
      $0.apiClient.baseURL = { InMemoryAuth.baseURL }
      $0.reminderClient.permission = { .notDetermined }
    }

    await store.send(.onAppear) {
      $0.showsConnect = true
    }
    await store.receive(\.meResponse.success) {
      $0.account = account
    }
    await store.receive(\.reminderPermissionResponse, .notDetermined) {
      $0.reminderPermission = .notDetermined
    }
    #expect(store.state.accountDetail == caption)
  }

  @Test func offlineTheAccountRowJustSaysSignedIn() async {
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: {
      $0.authClient.me = { throw Offline() }
      $0.apiClient.baseURL = { InMemoryAuth.baseURL }
      $0.reminderClient.permission = { .notDetermined }
    }

    await store.send(.onAppear) {
      $0.showsConnect = true
    }
    await store.receive(\.meResponse.failure)
    await store.receive(\.reminderPermissionResponse, .notDetermined) {
      $0.reminderPermission = .notDetermined
    }
    #expect(store.state.accountTitle == "Signed in")
  }

  @Test func signingOutCallsTheAuthClientThenTellsTheParent() async {
    let signedOut = LockIsolated(false)
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: {
      $0.authClient.signOut = { signedOut.setValue(true) }
    }

    await store.send(.signOutButtonTapped) {
      $0.isSigningOut = true
    }
    await store.receive(\.delegate.signedOut)
    #expect(signedOut.value)
  }

  @Test func aSecondSignOutTapWhileSigningOutDoesNothing() async {
    let signOuts = LockIsolated(0)
    let (release, releaseContinuation) = AsyncStream.makeStream(of: Void.self)
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: {
      $0.authClient.signOut = {
        signOuts.withValue { $0 += 1 }
        for await _ in release { break }
      }
    }

    await store.send(.signOutButtonTapped) {
      $0.isSigningOut = true
    }
    await store.send(.signOutButtonTapped)
    releaseContinuation.yield()
    await store.receive(\.delegate.signedOut)
    #expect(signOuts.value == 1)
  }

  @Test func deletingAsksFirstAndCancelChangesNothing() async {
    // `deleteAccount` is unimplemented: calling it fails the test.
    let store = TestStore(initialState: SettingsFeature.State()) { SettingsFeature() }

    await store.send(.deleteAccountButtonTapped) {
      $0.alert = .confirmDelete
    }
    await store.send(.alertDismissed) {
      $0.alert = nil
    }
  }

  @Test func confirmingDeletesTheAccountAndTheActivityBufferThenTellsTheParent() async {
    let deleted = LockIsolated<[String]>([])
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: {
      $0.authClient.deleteAccount = { deleted.withValue { $0.append("account") } }
      $0.activity.deleteBuffer = { deleted.withValue { $0.append("activity") } }
    }

    await store.send(.deleteAccountButtonTapped) {
      $0.alert = .confirmDelete
    }
    await store.send(.deleteConfirmed) {
      $0.alert = nil
      $0.isDeleting = true
    }
    await store.receive(\.deleteResponse) {
      $0.isDeleting = false
    }
    await store.receive(\.delegate.signedOut)
    #expect(deleted.value == ["account", "activity"])
  }

  @Test func aFailedDeleteSaysSoAndStaysSignedIn() async {
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: {
      $0.authClient.deleteAccount = { throw APIError(statusCode: 500, message: "") }
      $0.activity.deleteBuffer = { Issue.record("activity deleted although the account wasn't") }
    }

    await store.send(.deleteAccountButtonTapped) {
      $0.alert = .confirmDelete
    }
    await store.send(.deleteConfirmed) {
      $0.alert = nil
      $0.isDeleting = true
    }
    await store.receive(\.deleteResponse) {
      $0.isDeleting = false
      $0.alert = .deleteFailed
    }
    await store.send(.alertDismissed) {
      $0.alert = nil
    }
  }

  @Test func privacyOpensTheServersPolicy() async {
    let opened = LockIsolated<URL?>(nil)
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { URL(string: "https://deck.example.com") }
      $0.openURL = OpenURLEffect { opened.setValue($0); return true }
    }

    await store.send(.privacyTapped)
    #expect(opened.value == URL(string: "https://deck.example.com/privacy"))
  }

  @Test func themeDefaultsToSystem() {
    #expect(SettingsFeature.State().theme == .system)
  }

  @Test func tappingAThemeStoresItAndANewLaunchReadsItBack() async {
    await withFreshDefaults { defaults in
      let store = TestStore(initialState: SettingsFeature.State()) {
        SettingsFeature()
      }

      await store.send(.themeTapped(.forest)) {
        $0.$theme.withLock { $0 = .forest }
      }
      await store.send(.themeTapped(.light)) {
        $0.$theme.withLock { $0 = .light }
      }
      #expect(defaults.string(forKey: AppTheme.storageKey) == "light")
      #expect(SettingsFeature.State().theme == .light)
    }
  }

  /// `-theme forest` lands in UserDefaults as the raw string, which is what the key reads.
  @Test func aRawThemeStringInUserDefaultsIsTheStartingTheme() {
    @Dependency(\.defaultAppStorage) var defaults
    defaults.set("forest", forKey: "theme")
    #expect(SettingsFeature.State().theme == .forest)
  }

  /// Spec 041 AC 1: a fresh install draws cards as before.
  @Test func cardFontDefaultsToSystemWithoutTheFirstLetterAccent() {
    let state = SettingsFeature.State()
    #expect(state.cardTypeface == .system)
    #expect(state.cardFirstLetter == false)
    #expect(CardTypeface.allCases.map(\.title) == ["System", "American Typewriter"])
  }

  /// Spec 041 AC 5: each choice is stored on the device and a new launch reads it back.
  @Test func pickingACardFontAndTheFirstLetterStoresThemForTheNextLaunch() async {
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    }

    await store.send(.cardTypefacePicked(.americanTypewriter)) {
      $0.$cardTypeface.withLock { $0 = .americanTypewriter }
    }
    await store.send(.firstLetterToggled(true)) {
      $0.$cardFirstLetter.withLock { $0 = true }
    }
    @Dependency(\.defaultAppStorage) var defaults
    #expect(defaults.string(forKey: "cardFont") == "americanTypewriter")
    #expect(defaults.bool(forKey: "cardFirstLetter"))
    let relaunched = SettingsFeature.State()
    #expect(relaunched.cardTypeface == .americanTypewriter)
    #expect(relaunched.cardFirstLetter)

    await store.send(.cardTypefacePicked(.system)) {
      $0.$cardTypeface.withLock { $0 = .system }
    }
    await store.send(.firstLetterToggled(false)) {
      $0.$cardFirstLetter.withLock { $0 = false }
    }
  }

  /// `-cardFont americanTypewriter -cardFirstLetter "<true/>"` land in UserDefaults as a raw string and a Bool, which
  /// the keys read.
  @Test func launchArgumentValuesAreTheStartingCardStyle() {
    @Dependency(\.defaultAppStorage) var defaults
    defaults.set("americanTypewriter", forKey: "cardFont")
    defaults.set(true, forKey: "cardFirstLetter")
    let state = SettingsFeature.State()
    #expect(state.cardTypeface == .americanTypewriter)
    #expect(state.cardFirstLetter)
  }

  /// Spec 041 AC 12 (iOS side): an unknown stored font reads as the default.
  @Test func anUnknownStoredCardFontIsSystem() {
    @Dependency(\.defaultAppStorage) var defaults
    defaults.set("comicSans", forKey: "cardFont")
    #expect(SettingsFeature.State().cardTypeface == .system)
  }

  @Test func aiAppDefaultsToVibeAndAPickIsStoredForTheNextLaunch() async {
    await withFreshDefaults { defaults in
      #expect(SettingsFeature.State().aiApp == .vibe)
      let store = TestStore(initialState: SettingsFeature.State()) {
        SettingsFeature()
      }

      await store.send(.aiAppPicked(.claude)) {
        $0.$aiApp.withLock { $0 = .claude }
      }
      await store.send(.aiAppPicked(.copyOnly)) {
        $0.$aiApp.withLock { $0 = .copyOnly }
      }
      #expect(defaults.string(forKey: AIApp.storageKey) == "copyOnly")
      #expect(SettingsFeature.State().aiApp == .copyOnly)
    }
  }

  @Test func thePickerListsTheSixChoicesInOrder() {
    #expect(AIApp.allCases.map(\.title) == ["Vibe", "Claude", "ChatGPT", "Perplexity", "Grok", "Copy only"])
  }

  @Test func closeDismisses() async {
    let dismissed = LockIsolated(false)
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: {
      $0.dismiss = DismissEffect { dismissed.setValue(true) }
    }

    await store.send(.closeButtonTapped)
    #expect(dismissed.value)
  }

  /// Spec 030d AC 1: the Access Tokens row pushes the token list.
  @Test func accessTokensRowOpensTheList() async {
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    }

    await store.send(.tokensTapped) {
      $0.tokens = AccessTokensFeature.State()
    }
  }

  /// Runs `body` on a named suite owned by this run: the default test store (a file-path suite, cached per test ID
  /// so shared by repetitions) once read back the previous pick on CI (run 50025731058).
  func withFreshDefaults(_ body: @MainActor (UserDefaults) async -> Void) async {
    let suite = "SettingsFeatureTests-\(UUID().uuidString)"
    await withDependencies {
      $0.defaultAppStorage = UserDefaults(suiteName: suite)!
    } operation: {
      @Dependency(\.defaultAppStorage) var defaults
      await body(defaults)
    }
    UserDefaults.standard.removePersistentDomain(forName: suite)
  }
}
