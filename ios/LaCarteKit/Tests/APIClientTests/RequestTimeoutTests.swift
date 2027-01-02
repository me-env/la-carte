import Dependencies
import Foundation
import Testing

@testable import APIClient

/// Spec 067 AC 1: the app's requests give up after 10 s without data; the widget's and the uploader's keep their own.
struct RequestTimeoutTests {
  let base = URL(string: "https://deck.example")!
  let id = UUID(uuidString: "0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21")!

  @Test func everyAppRequestTimesOutAfter10Seconds() async throws {
    let requests = LockIsolated<[URLRequest]>([])
    let client = APIClient.live(
      environment: ["LA_CARTE_API_TOKEN": "token"], baseURL: { base }, load: capture(requests), trace: nil
    )
    let draft = NoteDraft(type: .basic, fields: ["front": "a", "back": "b"], directions: [])
    let now = Date(timeIntervalSince1970: 0)
    // The answers don't decode: only the requests matter here.
    _ = try? await client.dueCards(100)
    _ = try? await client.upcomingCards(now, 100)
    _ = try? await client.updateCard(id, "a", "b")
    _ = try? await client.review(id, .good)
    _ = try? await client.rerate(id, .good, now)
    _ = try? await client.reportCard(id, .wrong, nil)
    _ = try? await client.sendFeedback("hi")
    _ = try? await client.stats()
    _ = try? await client.curves(nil, now)
    _ = try? await client.notes(nil, nil)
    _ = try? await client.addNote(draft)
    _ = try? await client.updateNote(id, draft)
    _ = try? await client.deleteNote(id)
    _ = try? await client.networkMap(id)
    _ = try? await client.areaMap("france")
    _ = try? await client.sendActivity([])
    _ = try? await client.listTokens()
    _ = try? await client.createToken("laptop", nil)
    _ = try? await client.revokeToken(id)

    #expect(requests.value.count == 19)
    #expect(requests.value.allSatisfy { $0.timeoutInterval == 10 })
  }

  @Test func theSessionRefreshTimesOutAfter10Seconds() async throws {
    let requests = LockIsolated<[URLRequest]>([])
    let session = Session(baseURL: base, accessToken: "at", refreshToken: "rt", expiresAt: .distantFuture)
    _ = try? await OAuth(load: capture(requests)).refresh(session)

    #expect(requests.value.map(\.timeoutInterval) == [10])
  }

  @Test func theWidgetAndTheActivityUploaderKeepTheDefault() async throws {
    let requests = LockIsolated<[URLRequest]>([])
    let widget = APIClient.live(baseURL: { base }, credentials: .fixed { "token" }, load: capture(requests), trace: nil)
    let uploader = APIClient.live(
      environment: ["LA_CARTE_API_TOKEN": "token"], baseURL: { base }, load: capture(requests), trace: nil,
      timeout: nil
    )
    _ = try? await widget.stats()
    try await uploader.sendActivity([])

    #expect(requests.value.map(\.timeoutInterval) == [60, 60])
  }

  private func capture(
    _ requests: LockIsolated<[URLRequest]>
  ) -> @Sendable (URLRequest) async throws -> (Data, URLResponse) {
    { request in
      requests.withValue { $0.append(request) }
      return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
  }
}
