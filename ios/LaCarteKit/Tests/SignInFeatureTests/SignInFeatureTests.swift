import APIClient
import ComposableArchitecture
import Foundation
import Testing

@testable import SignInFeature

/// Spec 030c AC 2-6: the sign-in screen's states and messages.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SignInFeatureTests {
  // Alone in its test bundle; see "Main serial executor" in docs/testing.md.
  init() { uncheckedUseMainSerialExecutor = true }

  nonisolated static let base = URL(string: "https://deck.example.com")!

  @Test func signingInShowsProgressThenTellsTheParent() async {
    let signedInTo = LockIsolated<URL?>(nil)
    let store = TestStore(initialState: SignInFeature.State()) {
      SignInFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { Self.base }
      $0.authClient.signIn = { signedInTo.setValue($0) }
    }

    await store.send(.googleButtonTapped) {
      $0.status = .signingIn
    }
    #expect(store.state.isSigningIn)
    await store.receive(\.signInResponse) {
      $0.status = .signedIn
    }
    await store.receive(\.delegate.signedIn)
    #expect(signedInTo.value == Self.base)
  }

  @Test(arguments: [
    (SignInError.notAllowed, SignInFeature.State.Message.notAllowed, "This account can't be used yet."),
    (.unverifiedEmail, .unverifiedEmail, "Use a Google account with a verified email."),
    (.failed, .failed, "Couldn't sign in. Try again."),
  ])
  func aRefusalShowsItsMessageAndStays(error: SignInError, message: SignInFeature.State.Message, text: String) async {
    let store = TestStore(initialState: SignInFeature.State()) {
      SignInFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { Self.base }
      $0.authClient.signIn = { _ in throw error }
    }

    await store.send(.googleButtonTapped) {
      $0.status = .signingIn
    }
    await store.receive(\.signInResponse) {
      $0.status = .failed(message)
    }
    #expect(store.state.message?.text == text)
    #expect(store.state.hasServer)
  }

  @Test func noMessageMentionsInvites() {
    let messages: [SignInFeature.State.Message] = [.notAllowed, .unverifiedEmail, .failed, .sessionExpired, .noServer]
    for message in messages {
      #expect(!message.text.localizedCaseInsensitiveContains("invit"))
      #expect(!message.text.localizedCaseInsensitiveContains("list"))
    }
  }

  @Test func aCancelledSheetReturnsToIdleWithoutAMessage() async {
    let store = TestStore(initialState: SignInFeature.State()) {
      SignInFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { Self.base }
      $0.authClient.signIn = { _ in throw SignInError.cancelled }
    }

    await store.send(.googleButtonTapped) {
      $0.status = .signingIn
    }
    await store.receive(\.signInResponse) {
      $0.status = .idle
    }
    #expect(store.state.message == nil)
  }

  @Test func anUnexpectedErrorCountsAsFailed() async {
    let store = TestStore(initialState: SignInFeature.State()) {
      SignInFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { Self.base }
      $0.authClient.signIn = { _ in throw URLError(.notConnectedToInternet) }
    }

    await store.send(.googleButtonTapped) {
      $0.status = .signingIn
    }
    await store.receive(\.signInResponse) {
      $0.status = .failed(.failed)
    }
  }

  @Test func aSecondTapWhileSigningInDoesNothing() async {
    var state = SignInFeature.State()
    state.status = .signingIn
    // `signIn` is unimplemented: a second sign-in fails the test.
    let store = TestStore(initialState: state) {
      SignInFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { Self.base }
    }

    await store.send(.googleButtonTapped)
  }

  @Test func aNewTapClearsTheMessage() async {
    let store = TestStore(initialState: SignInFeature.State(message: .sessionExpired)) {
      SignInFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { Self.base }
      $0.authClient.signIn = { _ in throw SignInError.cancelled }
    }
    #expect(store.state.message?.text == "You were signed out. Sign in again.")

    await store.send(.googleButtonTapped) {
      $0.status = .signingIn
    }
    #expect(store.state.message == nil)
    await store.receive(\.signInResponse) {
      $0.status = .idle
    }
  }

  @Test func withoutAServerSignInIsDisabledAndSaysSo() async {
    let store = TestStore(initialState: SignInFeature.State(message: .noServer)) {
      SignInFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { nil }
    }
    #expect(!store.state.hasServer)
    #expect(store.state.message?.text == "This build has no server set.")

    await store.send(.googleButtonTapped)
    await store.send(.privacyTapped)
  }

  @Test func aServerThatDisappearedSaysThereIsNone() async {
    let store = TestStore(initialState: SignInFeature.State()) {
      SignInFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { nil }
    }

    await store.send(.googleButtonTapped) {
      $0.status = .failed(.noServer)
    }
  }

  @Test func privacyOpensTheServersPolicy() async {
    let opened = LockIsolated<URL?>(nil)
    let store = TestStore(initialState: SignInFeature.State()) {
      SignInFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { Self.base }
      $0.openURL = OpenURLEffect { opened.setValue($0); return true }
    }

    await store.send(.privacyTapped)
    #expect(opened.value == URL(string: "https://deck.example.com/privacy"))
  }
}
