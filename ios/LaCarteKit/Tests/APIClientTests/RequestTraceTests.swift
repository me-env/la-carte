import Dependencies
import Foundation
import Testing

@testable import APIClient

/// Spec 060 AC 11-12: what every HTTP send stamps and reports to an installed trace.
struct RequestTraceTests {
  let session = UUID(uuidString: "6F1C0000-0000-4000-8000-000000000001")!
  let cardID = UUID(uuidString: "0B3C8A52-4F43-4A57-9D55-3B0F4C1D9E21")!

  @Test func aTracedSendCarriesTheSessionAndAFreshRequestID() async throws {
    let (trace, records) = installed()
    let (client, requests) = Self.client(trace: trace)

    _ = try await client.stats()
    _ = try await client.stats()

    let sent = requests.value
    #expect(sent.map { $0.value(forHTTPHeaderField: "X-LaCarte-Session") } == [session.uuidString, session.uuidString])
    let ids = sent.compactMap { $0.value(forHTTPHeaderField: "X-Request-ID").flatMap(UUID.init(uuidString:)) }
    #expect(ids.count == 2 && ids[0] != ids[1])
    #expect(records.value.map(\.requestID) == ids)
  }

  @Test(arguments: [nil, RequestTrace()])
  func withoutAnInstalledTraceNoHeaderIsSentAndNothingIsReported(trace: RequestTrace?) async throws {
    let (client, requests) = Self.client(trace: trace)

    _ = try await client.stats()

    let request = try #require(requests.value.first)
    #expect(request.value(forHTTPHeaderField: "X-LaCarte-Session") == nil)
    #expect(request.value(forHTTPHeaderField: "X-Request-ID") == nil)
  }

  @Test func aRecordHasTheRouteTemplateStatusAndNoQuery() async throws {
    let (trace, records) = installed()
    let (client, requests) = Self.client(trace: trace, response: "[]")

    _ = try await client.dueCards(100)
    _ = try await client.notes("x", nil)

    let record = try #require(records.value.first)
    #expect(record.method == "GET")
    #expect(record.route == "/cards/due")
    #expect(record.status == 200)
    #expect(record.ms >= 0)
    #expect(record.error == nil)
    #expect(!record.search)
    #expect(record.requestID.uuidString == requests.value[0].value(forHTTPHeaderField: "X-Request-ID"))
    #expect(records.value[1].route == "/notes")
    #expect(records.value[1].search)
  }

  @Test(arguments: [
    ("cards/due", "/cards/due"),
    ("cards/0B3C8A52-4F43-4A57-9D55-3B0F4C1D9E21/review", "/cards/{id}/review"),
    ("networks/paris-metro/map", "/networks/{id}/map"),
    ("maps/france", "/maps/{id}"),
    ("me/tokens/42", "/me/tokens/{id}"),
    ("notes/Paris", "/notes/{id}"),
  ])
  func routesKeepOnlyTheAPILiterals(path: String, route: String) {
    #expect(RequestRecord.route(path) == route)
  }

  @Test func aReviewIsReportedAsItsPOSTTemplate() async throws {
    let (trace, records) = installed()
    let (client, _) = Self.client(trace: trace, response: Self.cardJSON)

    _ = try await client.review(cardID, .good)

    #expect(records.value.map(\.method) == ["POST"])
    #expect(records.value.map(\.route) == ["/cards/{id}/review"])
  }

  @Test func aServerErrorIsReportedWithItsStatus() async throws {
    let (trace, records) = installed()
    let (client, _) = Self.client(trace: trace, statusCode: 500)

    await #expect(throws: APIError.self) { try await client.stats() }

    #expect(records.value.map(\.status) == [500])
    #expect(records.value.map(\.error) == [nil])
  }

  @Test(arguments: [URLError.Code.notConnectedToInternet, .timedOut, .cancelled])
  func aTransportErrorIsReportedAsStatus0WithItsCode(code: URLError.Code) async throws {
    let (trace, records) = installed()
    let client = APIClient.live(
      baseURL: { URL(string: "https://deck.example") }, token: { "token" },
      load: { _ in throw URLError(code) }, trace: trace
    )

    await #expect(throws: URLError.self) { try await client.stats() }

    #expect(records.value.map(\.status) == [0])
    #expect(records.value.map(\.error) == [code])
  }

  @Test func aCancelledTaskIsReportedAsCancelled() async throws {
    let (trace, records) = installed()
    let client = APIClient.live(
      baseURL: { URL(string: "https://deck.example") }, token: { "token" },
      load: { _ in try await Task.never() }, trace: trace
    )

    let task = Task { try await client.stats() }
    task.cancel()
    _ = await task.result

    #expect(records.value.map(\.status) == [0])
    #expect(records.value.map(\.error) == [.cancelled])
  }

  @Test func a401ThenTheRefreshedRetryIsTwoRecords() async throws {
    let (trace, records) = installed()
    let sessions = SessionStore(item: SessionRefreshTests.sessionItem(expiresIn: 3600), now: { SessionRefreshTests.now }) {
      _ in TokenResponse(accessToken: "lc_at_2", tokenType: "Bearer", expiresIn: 3600, refreshToken: "lc_rt_2", scope: "deck")
    }
    let statuses = LockIsolated([401, 200])
    let requests = LockIsolated<[URLRequest]>([])
    let client = APIClient.live(
      baseURL: { SessionRefreshTests.base },
      credentials: .app(environment: [:], sessions: sessions, legacy: .inMemory()),
      load: { request in
        requests.withValue { $0.append(request) }
        let status = statuses.withValue { $0.removeFirst() }
        return (
          Data((status == 200 ? DeckStats.json : #"{"detail":"Unauthorized"}"#).utf8),
          HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        )
      },
      trace: trace
    )

    _ = try await client.stats()

    #expect(records.value.map(\.status) == [401, 200])
    #expect(records.value.map(\.route) == ["/stats", "/stats"])
    #expect(
      records.value.map(\.requestID.uuidString) == requests.value.map { $0.value(forHTTPHeaderField: "X-Request-ID") }
    )
  }

  // MARK: Helpers

  private func installed() -> (RequestTrace, LockIsolated<[RequestRecord]>) {
    let trace = RequestTrace()
    let records = LockIsolated<[RequestRecord]>([])
    trace.session = session
    trace.finished = { record in records.withValue { $0.append(record) } }
    return (trace, records)
  }

  private static func client(
    trace: RequestTrace?, response json: String = DeckStats.json, statusCode: Int = 200
  ) -> (APIClient, LockIsolated<[URLRequest]>) {
    let requests = LockIsolated<[URLRequest]>([])
    let client = APIClient.live(
      baseURL: { URL(string: "https://deck.example") },
      token: { "token" },
      load: { request in
        requests.withValue { $0.append(request) }
        let response = HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
        return (Data(json.utf8), response)
      },
      trace: trace
    )
    return (client, requests)
  }

  private static let cardJSON = """
    {"id":"0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21","front":"bonjour","back":"hello",
     "state":"review","due":"2026-11-21T22:14:52Z","last_review":"2026-11-20T22:14:52Z",
     "created_at":"2026-11-20T22:14:52Z","updated_at":"2026-11-20T22:14:52Z"}
    """
}
