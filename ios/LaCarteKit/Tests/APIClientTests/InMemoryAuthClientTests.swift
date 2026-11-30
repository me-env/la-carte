import Dependencies
import Foundation
import Testing

@testable import APIClient

/// Spec 030f decision 7: the mock modes UI tests run Sign in with Apple against.
struct InMemoryAuthClientTests {
  static let base = URL(string: "https://la-carte.example")!

  @Test func appleSignsInAndMeSaysApple() async throws {
    let isSignedIn = LockIsolated(false)
    let client = AuthClient.inMemory(mode: "signed-out", isSignedIn: isSignedIn)
    try await client.signInWithApple(Self.base)
    #expect(isSignedIn.value)
    #expect(try await client.me().provider == .apple)
  }

  @Test func useGoogleRefusesAppleButNotGoogle() async throws {
    let isSignedIn = LockIsolated(false)
    let client = AuthClient.inMemory(mode: "use-google", isSignedIn: isSignedIn)
    await #expect(throws: SignInError.useGoogle) { try await client.signInWithApple(Self.base) }
    #expect(!isSignedIn.value)
    try await client.signIn(Self.base)
    #expect(try await client.me().provider == .google)
  }
}
