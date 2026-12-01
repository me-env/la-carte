@testable import APIClient
import AskAIClient
import ComposableArchitecture
import Foundation
import Testing

@testable import AccessTokensFeature

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AccessTokensFeatureTests {
  // Alone in its test bundle; see "Main serial executor" in docs/testing.md.
  init() { uncheckedUseMainSerialExecutor = true }

  struct Offline: Error {}
  static let now = Date(timeIntervalSince1970: 1_795_000_000)
  let widget = PersonalToken(id: UUID(1), name: "Widget", scope: "stats", createdAt: now)
  let script = PersonalToken(id: UUID(2), name: "laptop script", createdAt: now - 60, expiresAt: now + 86_400)
  let ci = PersonalToken(id: UUID(3), name: "CI", createdAt: now - 120, lastUsedAt: now - 30)

  /// AC 1.
  @Test func appearingListsTheTokensButTheWidgets() async {
    let store = TestStore(initialState: AccessTokensFeature.State()) {
      AccessTokensFeature()
    } withDependencies: { [widget, script, ci] in
      $0.apiClient.listTokens = { [widget, script, ci] }
    }

    await store.send(.onAppear) {
      $0.isLoading = true
    }
    await store.receive(\.tokensResponse.success) {
      $0.isLoading = false
      $0.tokens = [self.script, self.ci]
    }
  }

  @Test func aFailedLoadSaysSo() async {
    let store = TestStore(initialState: AccessTokensFeature.State()) {
      AccessTokensFeature()
    } withDependencies: {
      $0.apiClient.listTokens = { throw Offline() }
    }

    await store.send(.onAppear) {
      $0.isLoading = true
    }
    await store.receive(\.tokensResponse.failure) {
      $0.isLoading = false
      $0.loadFailed = true
    }
  }

  /// AC 2, 3, 4 (033b AC 13: the copy is `copySecret`): create sends the name and expiry, shows the value once,
  /// copies it, and the list gains the token without its value.
  @Test func creatingShowsTheTokenOnceAndAddsItToTheList() async {
    let created = PersonalToken(id: UUID(4), name: "laptop", token: "lc_pat_secret", createdAt: Self.now)
    let sent = LockIsolated<[(String, Int?)]>([])
    let copied = LockIsolated<[String]>([])
    var state = AccessTokensFeature.State()
    state.tokens = [script]
    let store = TestStore(initialState: state) {
      AccessTokensFeature()
    } withDependencies: {
      $0.apiClient.createToken = { name, days in
        sent.withValue { $0.append((name, days)) }
        return created
      }
      $0.askAI.copySecret = { text in copied.withValue { $0.append(text) } }
    }

    await store.send(.addButtonTapped) {
      $0.destination = .create(CreateTokenFeature.State())
    }
    await store.send(\.destination.create.binding.name, "  laptop ") {
      $0.destination?.modify(\.create) { $0.name = "  laptop " }
    }
    await store.send(\.destination.create.binding.expiry, .days30) {
      $0.destination?.modify(\.create) { $0.expiry = .days30 }
    }
    await store.send(\.destination.create.createButtonTapped) {
      $0.destination?.modify(\.create) { $0.isCreating = true }
    }
    await store.receive(\.destination.create.createResponse.success) {
      $0.destination?.modify(\.create) {
        $0.isCreating = false
        $0.value = "lc_pat_secret"
      }
    }
    var listed = created
    listed.token = nil
    await store.receive(\.destination.create.delegate.created) {
      $0.tokens = [listed, self.script]
    }
    #expect(sent.value.map(\.0) == ["laptop"])
    #expect(sent.value.map(\.1) == [30])

    await store.send(\.destination.create.copyButtonTapped) {
      $0.destination?.modify(\.create) { $0.isCopied = true }
    }
    #expect(copied.value == ["lc_pat_secret"])

    await store.send(\.destination.create.doneButtonTapped)
    await store.receive(\.destination.dismiss) {
      $0.destination = nil
    }
    #expect(store.state.tokens.allSatisfy { $0.token == nil })
  }

  /// Backlog #82: the form opens on Never, which sends no expiry.
  @Test func theFormOpensOnNeverWhichSendsNoExpiry() async {
    let sent = LockIsolated<[Int?]>([])
    var state = CreateTokenFeature.State()
    #expect(state.expiry == .never)
    state.name = "CI"
    let store = TestStore(initialState: state) {
      CreateTokenFeature()
    } withDependencies: { [ci] in
      $0.apiClient.createToken = { _, days in
        sent.withValue { $0.append(days) }
        return ci
      }
    }

    await store.send(.createButtonTapped) {
      $0.isCreating = true
    }
    await store.receive(\.createResponse.success) {
      $0.isCreating = false
    }
    await store.receive(\.delegate.created)
    #expect(sent.value == [nil])
  }

  /// AC 6: Create is disabled with an empty name.
  @Test func createNeedsAName() async {
    var state = CreateTokenFeature.State()
    state.name = "   "
    #expect(!state.canCreate)
    let store = TestStore(initialState: state) {
      CreateTokenFeature()
    }

    await store.send(.createButtonTapped)
    await store.send(\.binding.name, "a") {
      $0.name = "a"
    }
    #expect(store.state.canCreate)
  }

  @Test func theNameStopsAt60Characters() async {
    let store = TestStore(initialState: CreateTokenFeature.State()) {
      CreateTokenFeature()
    }

    await store.send(\.binding.name, String(repeating: "a", count: 61)) {
      $0.name = String(repeating: "a", count: 60)
    }
    // The API counts code points: a flag emoji is two.
    await store.send(\.binding.name, String(repeating: "a", count: 59) + "🇫🇷") {
      $0.name = String(repeating: "a", count: 59) + "\u{1F1EB}"
    }
  }

  @Test func theSheetCannotBeSwipedAwayWhileCreatingOrShowingTheValue() async {
    var state = CreateTokenFeature.State()
    state.name = "laptop"
    #expect(!state.isDismissDisabled)
    state.isCreating = true
    #expect(state.isDismissDisabled)
    state.isCreating = false
    state.value = "lc_pat_secret"
    #expect(state.isDismissDisabled)
  }

  /// AC 6: the 20-token cap and any other failure (a validation 422 included) each say what to do.
  @Test(arguments: [
    (422, #"{"detail":"At most 20 access tokens: revoke one first"}"#, "You have 20 tokens. Revoke one first."),
    (422, #"{"detail":[{"type":"string_too_long"}]}"#, "Couldn't create the token. Try again."),
    (500, "", "Couldn't create the token. Try again."),
  ])
  func aFailedCreateSaysWhy(statusCode: Int, body: String, message: String) async {
    var state = CreateTokenFeature.State()
    state.name = "laptop"
    let store = TestStore(initialState: state) {
      CreateTokenFeature()
    } withDependencies: {
      $0.apiClient.createToken = { _, _ in throw APIError(statusCode: statusCode, message: body) }
    }

    await store.send(.createButtonTapped) {
      $0.isCreating = true
    }
    await store.receive(\.createResponse.failure) {
      $0.isCreating = false
      $0.errorMessage = message
    }
  }

  /// AC 5: revoking removes the row and sends `DELETE`.
  @Test func revokingRemovesTheRow() async {
    let revoked = LockIsolated<[PersonalToken.ID]>([])
    var state = AccessTokensFeature.State()
    state.tokens = [script, ci]
    let store = TestStore(initialState: state) {
      AccessTokensFeature()
    } withDependencies: {
      $0.apiClient.revokeToken = { id in revoked.withValue { $0.append(id) } }
    }

    await store.send(.revokeSwiped(script.id)) {
      $0.tokens = [self.ci]
    }
    await store.receive(\.revokeResponse)
    #expect(revoked.value == [script.id])
  }

  /// AC 5: a failed revoke puts the row back in its place and says so.
  @Test func aFailedRevokeRestoresTheRow() async {
    var state = AccessTokensFeature.State()
    state.tokens = [script, ci]
    let store = TestStore(initialState: state) {
      AccessTokensFeature()
    } withDependencies: {
      $0.apiClient.revokeToken = { _ in throw Offline() }
    }

    await store.send(.revokeSwiped(script.id)) {
      $0.tokens = [self.ci]
    }
    await store.receive(\.revokeResponse) {
      $0.tokens = [self.script, self.ci]
      $0.destination = .alert(AlertState { TextState("Couldn't revoke the token. Try again.") })
    }
  }
}

extension UUID {
  fileprivate init(_ suffix: Int) {
    self.init(uuidString: "00000000-0000-0000-0000-\(String(format: "%012d", suffix))")!
  }
}
