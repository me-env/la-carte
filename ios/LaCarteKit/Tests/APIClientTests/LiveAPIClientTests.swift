import Dependencies
import Foundation
import Testing

@testable import APIClient

/// Request shapes the live client sends, checked against spec 014a's contract without a server.
struct LiveAPIClientTests {
  let noteID = UUID(uuidString: "0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21")!

  @Test func notesRequestsUpTo500MatchingTheQuery() async throws {
    let (client, requests) = capturing(response: "[]")
    _ = try await client.notes("ada", nil)

    let request = try #require(requests.value.first)
    let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
    #expect(request.httpMethod == "GET")
    #expect(components.path == "/notes")
    #expect(Set(components.queryItems ?? []) == [.init(name: "limit", value: "500"), .init(name: "query", value: "ada")])
  }

  /// Spec 045 AC 3, 5: the type rides on the same request as the search, either may be absent.
  @Test func notesSendsTheTypeFilter() async throws {
    let (client, requests) = capturing(response: "[]")
    _ = try await client.notes(nil, .person)
    _ = try await client.notes("bak", .station)

    let items = try requests.value.map { request in
      try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems)
    }
    #expect(Set(items[0]) == [.init(name: "limit", value: "500"), .init(name: "type", value: "person")])
    #expect(
      Set(items[1]) == [
        .init(name: "limit", value: "500"), .init(name: "query", value: "bak"), .init(name: "type", value: "station"),
      ]
    )
  }

  /// Spec 039 AC 27, through the live client: both lists skip an unknown type.
  @Test func dueCardsAndNotesSkipAnUnknownType() async throws {
    let future = #"{"id":"9d1f0c2e-1a2b-4c3d-8e4f-0000000000ff","type":"future"}"#
    let (cards, _) = capturing(response: "[\(future),\(DecodingTests.stationCard)]")
    #expect(try await cards.dueCards(20).map(\.back) == ["Châtelet"])
    let (notes, _) = capturing(response: "[\(future),\(DecodingTests.stationNote)]")
    #expect(try await notes.notes(nil, nil).map(\.type) == [.station])
  }

  @Test func curvesSendsSinceAndFromInUTC() async throws {
    let (client, requests) = capturing(response: #"{"decay":0.1542,"cards":[]}"#)
    let since = Date(timeIntervalSince1970: 1_796_000_400)  // 2026-11-30T01:00:00Z
    _ = try await client.curves(since, since - 30 * 86_400)

    let request = try #require(requests.value.first)
    let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
    #expect(request.httpMethod == "GET")
    #expect(components.path == "/cards/curves")
    #expect(
      Set(components.queryItems ?? []) == [
        .init(name: "since", value: "2026-11-30T01:00:00Z"), .init(name: "from", value: "2026-10-31T01:00:00Z"),
      ]
    )
  }

  @Test func curvesWithoutSinceSendsOnlyFrom() async throws {
    let (client, requests) = capturing(response: #"{"decay":0.1542,"cards":[]}"#)
    _ = try await client.curves(nil, Date(timeIntervalSince1970: 1_796_000_400))

    let request = try #require(requests.value.first)
    let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
    #expect(components.queryItems == [.init(name: "from", value: "2026-11-30T01:00:00Z")])
  }

  /// Spec 040 AC 3: `at` is rounded up to the whole second, so it never asks for a moment before `next_due`.
  @Test(arguments: [
    (1_796_033_700.4, "2026-11-30T10:15:01Z"),
    (1_796_033_700, "2026-11-30T10:15:00Z"),
  ])
  func upcomingCardsAsksForTheQueueAtTheNextWholeSecond(at: TimeInterval, sent: String) async throws {
    let (client, requests) = capturing(response: "[\(cardJSON)]")
    let cards = try await client.upcomingCards(Date(timeIntervalSince1970: at), 100)

    let request = try #require(requests.value.first)
    let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
    #expect(request.httpMethod == "GET")
    #expect(components.path == "/cards/due")
    #expect(Set(components.queryItems ?? []) == [.init(name: "limit", value: "100"), .init(name: "at", value: sent)])
    #expect(cards.map(\.front) == ["bonjour"])
  }

  @Test func addNoteSendsTypeFieldsAndDirections() async throws {
    let (client, requests) = capturing(response: noteJSON)
    _ = try await client.addNote(
      NoteDraft(
        type: .person,
        fields: ["name": "Ada Example", "description": "runs the bakery"],
        directions: [Direction(prompt: ["description"], answer: ["name"])]
      )
    )

    let request = try #require(requests.value.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.path() == "/notes")
    #expect(
      try body(request) == [
        "type": "person",
        "fields": ["name": "Ada Example", "description": "runs the bakery"],
        "directions": [["prompt": ["description"], "answer": ["name"]]],
      ]
    )
  }

  @Test func updateNoteSendsEveryFieldOfTheTypeAndNoType() async throws {
    let (client, requests) = capturing(response: noteJSON)
    _ = try await client.updateNote(
      noteID,
      NoteDraft(
        type: .person,
        fields: ["name": "Ada Example"],
        directions: [Direction(prompt: ["photo"], answer: ["name"])]
      )
    )

    let request = try #require(requests.value.first)
    #expect(request.httpMethod == "PATCH")
    #expect(request.url?.path() == "/notes/\(noteID)")
    #expect(
      try body(request) == [
        "fields": ["photo": "", "name": "Ada Example", "description": ""],
        "directions": [["prompt": ["photo"], "answer": ["name"]]],
      ]
    )
  }

  @Test func deleteNoteDeletesTheNote() async throws {
    let (client, requests) = capturing(response: "")
    try await client.deleteNote(noteID)

    let request = try #require(requests.value.first)
    #expect(request.httpMethod == "DELETE")
    #expect(request.url?.path() == "/notes/\(noteID)")
  }

  /// Spec 051: `GET /networks/{id}/map`.
  @Test func networkMapGetsTheNetworksMap() async throws {
    let (client, requests) = capturing(response: networkMapJSON)
    let map = try await client.networkMap(noteID)

    let request = try #require(requests.value.first)
    #expect(request.httpMethod == "GET")
    #expect(request.url?.path() == "/networks/\(noteID)/map")
    #expect(map.stations == [NetworkMapStation(name: "Abbesses", x: -0.0954, y: -0.4164)])
    #expect(map.kmPerUnit == 12.7283)
  }

  @Test func reportCardSendsTheReasonWithoutACommentKey() async throws {
    let (client, requests) = capturing(response: reportJSON, statusCode: 201)
    try await client.reportCard(noteID, .wrong, nil)

    let request = try #require(requests.value.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.path() == "/cards/\(noteID)/report")
    #expect(try body(request) == ["reason": "wrong"])
  }

  @Test func reportCardSendsTheCommentWhenThereIsOne() async throws {
    let (client, requests) = capturing(response: reportJSON, statusCode: 201)
    try await client.reportCard(noteID, .other, "typo in the answer")
    try await client.reportCard(noteID, .brokenPhoto, "https://example.org/p/42.jpg")

    #expect(try body(requests.value[0]) == ["reason": "other", "comment": "typo in the answer"])
    #expect(try body(requests.value[1]) == ["reason": "broken_photo", "comment": "https://example.org/p/42.jpg"])
  }

  /// Spec 046: `POST /feedback` answers 204 with no body.
  @Test func sendFeedbackPostsOnlyTheMessage() async throws {
    let (client, requests) = capturing(response: "", statusCode: 204)
    try await client.sendFeedback("Widget is late")

    let request = try #require(requests.value.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.path() == "/feedback")
    #expect(try body(request) == ["message": "Widget is late"])
  }

  @Test func sendActivityPostsTheEventsAndThrowsOnANon2xxAnswer() async throws {
    let event = ActivityEvent(
      id: noteID, kind: "app_foreground", at: Date(timeIntervalSince1970: 0), timeZone: .gmt, session: noteID,
      appVersion: "1.0", build: "1", os: "iOS 26.1", cardID: nil, data: [:]
    )
    let (client, requests) = capturing(response: #"{"stored":1,"duplicates":0,"rejected":0}"#)
    try await client.sendActivity([event])

    let request = try #require(requests.value.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.path() == "/activity")
    #expect((try body(request)["events"] as? [NSDictionary])?.first?["kind"] as? String == "app_foreground")

    let (failing, _) = capturing(response: #"{"detail":"At most 500 events per request."}"#, statusCode: 413)
    await #expect(throws: APIError.self) { try await failing.sendActivity([event]) }
  }

  /// Spec 030d AC 2.
  @Test func createTokenPostsTheNameTheDeckScopeAndTheExpiry() async throws {
    let (client, requests) = capturing(response: createdTokenJSON, statusCode: 201)
    let token = try await client.createToken("laptop script", 30)
    _ = try await client.createToken("CI", nil)

    #expect(token.token == "lc_pat_c2VjcmV0")
    let posts = requests.value
    #expect(posts.map(\.httpMethod) == ["POST", "POST"])
    #expect(posts.map { $0.url?.path() } == ["/me/tokens", "/me/tokens"])
    #expect(try body(posts[0]) == ["name": "laptop script", "scope": "deck", "expires_in_days": 30])
    // Never expires: `expires_in_days` is sent as null, not left out.
    #expect(try body(posts[1]) == ["name": "CI", "scope": "deck", "expires_in_days": NSNull()])
  }

  /// Spec 030d AC 1, 5.
  @Test func listAndRevokeTokens() async throws {
    let (client, requests) = capturing(response: "[]")
    _ = try await client.listTokens()
    try await client.revokeToken(noteID)

    #expect(requests.value.map(\.httpMethod) == ["GET", "DELETE"])
    #expect(requests.value.map { $0.url?.path() } == ["/me/tokens", "/me/tokens/\(noteID)"])
  }

  /// Spec 037 AC 6: the review's server time is the `app` metric of `Server-Timing`, rounded.
  @Test(arguments: [
    ("app;dur=12.4", 12), ("db;dur=3, app;dur=7.6", 8), ("app;dur=abc", nil), ("db;dur=3", nil), (nil, nil),
    ("app;dur=nan", nil), ("app;dur=inf", nil), ("app;dur=1e20", nil),
  ] as [(String?, Int?)])
  func reviewReadsTheServerTime(header: String?, serverMs: Int?) async throws {
    let (client, requests) = capturing(response: cardJSON, headers: header.map { ["Server-Timing": $0] })
    let reviewed = try await client.review(noteID, .good)

    #expect(reviewed.serverMs == serverMs)
    #expect(reviewed.card.front == "bonjour")
    #expect(requests.value.first?.url?.path() == "/cards/\(noteID)/review")
  }

  /// Spec 038 AC 12: a re-rate is a `PUT` on the review with the rating and the replaced review's time.
  @Test func rerateSendsThePutWithTheReviewTimeAndReadsTheServerTime() async throws {
    let (client, requests) = capturing(response: cardJSON, headers: ["Server-Timing": "app;dur=9.2"])
    let reviewed = try await client.rerate(noteID, .again, Date(timeIntervalSince1970: 1_796_202_843.125))

    let request = try #require(requests.value.first)
    #expect(request.httpMethod == "PUT")
    #expect(request.url?.path() == "/cards/\(noteID)/review")
    #expect(try body(request) == ["rating": "again", "reviewed_at": "2026-12-02T09:14:03.125Z"])
    #expect(reviewed.serverMs == 9)
    #expect(reviewed.card.front == "bonjour")
  }

  private func capturing(
    response json: String, statusCode: Int = 200, headers: [String: String]? = nil
  ) -> (APIClient, LockIsolated<[URLRequest]>) {
    let requests = LockIsolated<[URLRequest]>([])
    let client = APIClient.live(
      baseURL: { URL(string: "https://deck.example") },
      token: { "token" },
      load: { request in
        requests.withValue { $0.append(request) }
        let response = HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: headers)!
        return (Data(json.utf8), response)
      }
    )
    return (client, requests)
  }

  private func body(_ request: URLRequest) throws -> NSDictionary {
    let data = try #require(request.httpBody)
    return try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
  }

  /// `POST /cards/{id}/review` → 200 (a card).
  private let cardJSON = """
    {"id":"0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21","front":"bonjour","back":"hello",
     "state":"review","due":"2026-11-21T22:14:52Z","last_review":"2026-11-20T22:14:52Z",
     "created_at":"2026-11-20T22:14:52Z","updated_at":"2026-11-20T22:14:52Z"}
    """

  /// `POST /cards/{id}/report` → 201, as the API returns it (spec 015a); the client ignores the body.
  private let reportJSON = """
    {"id":"9a1f0c3e-2b7d-4e55-8f10-6c2d3e4f5a61","card_id":"0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21",
     "note_id":"0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21","reason":"wrong","comment":null,"status":"open",
     "resolution":null,"created_at":"2026-11-21T09:00:00Z","updated_at":"2026-11-21T09:00:00Z",
     "resolved_at":null,"card":null}
    """

  /// `POST /me/tokens` → 201 (spec 030b).
  private let createdTokenJSON = """
    {"id":"3f2a1b0c-9d8e-4f7a-8b6c-5d4e3f2a1b0c","name":"laptop script","scope":"deck","token":"lc_pat_c2VjcmV0",
     "created_at":"2026-11-28T10:00:00Z","expires_at":"2026-12-28T10:00:00Z","last_used_at":null}
    """

  /// `GET /networks/{id}/map` → 200, cut to one station.
  private let networkMapJSON = """
    {"version":"1ed318636b85","network":"Paris metro","km_per_unit":12.7283,
     "stations":[{"name":"Abbesses","x":-0.0954,"y":-0.4164}],"edges":[],
     "lines":[{"line":"12","color":"#007852","text_color":"#FFFFFF"}],
     "base":{"water":[],"parks":[],"roads":[],"places":[]},"attribution":"Map data © OpenStreetMap contributors (ODbL)"}
    """

  private let noteJSON = """
    {"id":"0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21","type":"person","fields":{"name":"Ada Example"},"cards":[],
     "created_at":"2026-11-20T22:14:52Z","updated_at":"2026-11-20T22:14:52Z"}
    """
}
