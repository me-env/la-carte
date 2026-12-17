import Foundation
import Testing

@testable import APIClient

/// Contract tests: payloads copied from the real API (`api/`). Update both sides together.
struct DecodingTests {
  @Test func decodesCard() throws {
    let json = """
      {"id":"65f15766-7ab3-4c84-bb05-ae180e083bef","front":"bonjour","back":"hello",
       "state":"new","due":"2026-11-20T22:14:52.426509Z","last_review":null,
       "created_at":"2026-11-20T22:14:52.426509Z","updated_at":"2026-11-20T22:14:52Z"}
      """
    let card = try JSONDecoder.api.decode(Card.self, from: Data(json.utf8))
    #expect(card.front == "bonjour")
    #expect(card.state == .new)
    #expect(card.lastReview == nil)
    #expect(card.updatedAt == Date(timeIntervalSince1970: 1_795_212_892))
    #expect(card.noteId == card.id)
    #expect(card.type == .basic)
    #expect(card.prompt == ["front"])
    #expect(card.answer == ["back"])
    #expect(card.fields == ["front": "bonjour", "back": "hello"])
  }

  @Test func decodesNoteCard() throws {
    let json = """
      {"id":"65f15766-7ab3-4c84-bb05-ae180e083bef","note_id":"0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21",
       "type":"person","prompt":["photo"],"answer":["name","description"],
       "fields":{"photo":"https://example.org/p/42.jpg","name":"Ada Example","description":"runs the bakery"},
       "front":"https://example.org/p/42.jpg","back":"Ada Example\\nruns the bakery",
       "state":"new","due":"2026-11-20T22:14:52.426509Z","last_review":null,
       "created_at":"2026-11-20T22:14:52.426509Z","updated_at":"2026-11-20T22:14:52Z"}
      """
    let card = try JSONDecoder.api.decode(Card.self, from: Data(json.utf8))
    #expect(card.noteId == UUID(uuidString: "0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21"))
    #expect(card.type == .person)
    #expect(card.prompt == ["photo"])
    #expect(card.answer == ["name", "description"])
    #expect(card.fields["description"] == "runs the bakery")
    #expect(card.back == "Ada Example\nruns the bakery")
  }

  @Test func decodesNote() throws {
    let json = """
      {"id":"0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21","type":"person",
       "fields":{"photo":"https://example.org/p/42.jpg","name":"Ada Example","description":"runs the bakery"},
       "cards":[{"id":"65f15766-7ab3-4c84-bb05-ae180e083bef","prompt":["photo"],"answer":["name"],
                 "state":"new","due":"2026-11-20T22:14:52.426509Z","last_review":null}],
       "created_at":"2026-11-20T22:14:52.426509Z","updated_at":"2026-11-20T22:14:52Z"}
      """
    let note = try JSONDecoder.api.decode(Note.self, from: Data(json.utf8))
    #expect(note.type == .person)
    #expect(note.fields["name"] == "Ada Example")
    #expect(note.cards.count == 1)
    #expect(note.cards[0].direction == Direction(prompt: ["photo"], answer: ["name"]))
    #expect(note.cards[0].state == .new)
    #expect(note.cards[0].lastReview == nil)
    #expect(note.updatedAt == Date(timeIntervalSince1970: 1_795_212_892))
  }

  @Test func decodesNoteNext() throws {
    func note(next: String?) throws -> Note {
      let json = """
        {"id":"0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21","type":"basic","fields":{"front":"bonjour","back":"hello"},
         "cards":[{"id":"65f15766-7ab3-4c84-bb05-ae180e083bef","prompt":["front"],"answer":["back"],
                   "state":"review","due":"2026-11-27T10:00:00Z","last_review":"2026-11-20T22:14:52Z"},
                  {"id":"7a1d2c3e-0000-4000-8000-000000000002","prompt":["back"],"answer":["front"],
                   "state":"review","due":"2026-11-26T10:00:00Z","last_review":"2026-11-20T22:14:52Z"}],
        \(next.map { "\"next\":\($0)," } ?? "")
         "created_at":"2026-11-20T22:14:52.426509Z","updated_at":"2026-11-20T22:14:52Z"}
        """
      return try JSONDecoder.api.decode(Note.self, from: Data(json.utf8))
    }

    let next = try note(next: #"{"card_id":"65f15766-7ab3-4c84-bb05-ae180e083bef","ready_at":"2026-11-25T14:02:11Z"}"#)
    #expect(
      next.next
        == Note.Next(
          cardId: UUID(uuidString: "65f15766-7ab3-4c84-bb05-ae180e083bef")!,
          readyAt: Date(timeIntervalSince1970: 1_795_615_331)
        )
    )
    #expect(try note(next: "null").next == nil)
    // An older server: the earliest-due card stands in, so the row doesn't read as reported.
    #expect(
      try note(next: nil).next
        == Note.Next(
          cardId: UUID(uuidString: "7a1d2c3e-0000-4000-8000-000000000002")!,
          readyAt: Date(timeIntervalSince1970: 1_795_687_200)
        )
    )
  }

  /// A real `/stats?tz=Europe/Paris` reply (spec 024 step 1) with spec 021's ladder counts.
  static let statsPayload = """
    {"total":120,"due":64,"new":45,"reviewed_today":30,"next_due":"2026-11-20T23:24:08.477041Z",
     "new_today":19,"milestone":15,"streak":25,"streak_start":"2026-10-29",
     "history_start":"2026-10-26","history":"smmsssssssssfssssssssssfssss","due_new":45,
     "at_risk_total":14,"at_risk_done":6,"reviews_total":52,"reviews_done":11}
    """

  @Test func decodesStats() throws {
    let stats = try JSONDecoder.api.decode(DeckStats.self, from: Data(Self.statsPayload.utf8))
    #expect(stats.total == 120)
    #expect(stats.reviewedToday == 30)
    #expect(stats.newToday == 19)
    #expect(stats.milestone == 15)
    #expect(stats.streak == 25)
    #expect(stats.dueNew == 45)
    #expect(stats.atRiskTotal == 14)
    #expect(stats.atRiskDone == 6)
    #expect(stats.reviewsTotal == 52)
    #expect(stats.reviewsDone == 11)
    #expect(stats.history.count == 28)
    let nextDue = try #require(stats.nextDue)
    #expect(abs(nextDue.timeIntervalSince1970 - 1_795_217_048.477) < 0.001)
    let calendar = DeckStats.calendar
    #expect(stats.historyStart == calendar.date(from: DateComponents(year: 2026, month: 10, day: 26)))
    #expect(stats.streakStart == calendar.date(from: DateComponents(year: 2026, month: 10, day: 29)))
  }

  /// No reviews yet: no streak start. A server without spec 021's seven ladder fields reads 0 (`milestone` 15).
  @Test func decodesStatsWithoutStreakOrLadder() throws {
    let json = """
      {"total":0,"due":0,"new":0,"reviewed_today":0,"next_due":null,"streak":0,"streak_start":null,
       "history_start":"2026-11-22","history":"p"}
      """
    let stats = try JSONDecoder.api.decode(DeckStats.self, from: Data(json.utf8))
    let today = try #require(DeckStats.calendar.date(from: DateComponents(year: 2026, month: 11, day: 22)))
    #expect(stats == DeckStats(total: 0, due: 0, new: 0, reviewedToday: 0, nextDue: nil, history: "p", historyStart: today))
  }

  @Test func rejectsAMalformedDay() {
    let json = Self.statsPayload.replacingOccurrences(of: "2026-10-26", with: "26/10/2026")
    #expect(throws: DecodingError.self) { try JSONDecoder.api.decode(DeckStats.self, from: Data(json.utf8)) }
  }

  /// The widget caches the last stats with a plain encoder (spec 007): it must read back the same days.
  @Test func statsRoundTripThroughTheWidgetCache() throws {
    let stats = try JSONDecoder.api.decode(DeckStats.self, from: Data(Self.statsPayload.utf8))
    let cached = try JSONDecoder().decode(DeckStats.self, from: JSONEncoder().encode(stats))
    #expect(cached == stats)
  }

  /// Spec 037: `Server-Timing` as the API sends it (`app;dur=12.4`), and as proxies may extend it.
  @Test func readsTheServerTimingAppDuration() {
    #expect(Reviewed.serverMs(serverTiming: "app;dur=12.4") == 12)
    #expect(Reviewed.serverMs(serverTiming: "app;dur=0.0") == 0)
    #expect(Reviewed.serverMs(serverTiming: "cdn;dur=1, app ; desc=\"api\" ; dur=99.5") == 100)
    #expect(Reviewed.serverMs(serverTiming: "app") == nil)
    #expect(Reviewed.serverMs(serverTiming: "") == nil)
    #expect(Reviewed.serverMs(serverTiming: "app;dur=nan") == nil)
    #expect(Reviewed.serverMs(serverTiming: "app;dur=inf") == nil)
    #expect(Reviewed.serverMs(serverTiming: "app;dur=1e20") == nil)
  }

  @Test func reportReasonsEncodeAsTheAPISpellsThem() throws {
    let data = try JSONEncoder().encode(ReportReason.allCases)
    #expect(String(decoding: data, as: UTF8.self) == #"["wrong","drop","doubt","rephrase","other","broken_photo"]"#)
  }

  /// Spec 029 AC 19: the `POST /activity` request example, key for key.
  @Test func activityEventEncodesTheEnvelope() throws {
    let event = ActivityEvent(
      id: UUID(uuidString: "6f1c0000-0000-4000-8000-000000000001")!,
      kind: "rated",
      at: Date(timeIntervalSince1970: 1_795_598_043.1204),
      timeZone: TimeZone(identifier: "Europe/Paris")!,
      session: UUID(uuidString: "a2d40000-0000-4000-8000-000000000002")!,
      appVersion: "1.0",
      build: "42",
      os: "iOS 26.1",
      cardID: UUID(uuidString: "9b3e0000-0000-4000-8000-000000000003")!,
      data: ["rating": .string("good"), "input": .string("drag"), "ms_to_reveal": .int(1830), "ms_to_rate": .int(2410)]
    )
    let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? NSDictionary)
    let expected = """
      {"id": "6F1C0000-0000-4000-8000-000000000001", "kind": "rated", "at": "2026-11-25T10:14:03.120+01:00",
       "tz": "Europe/Paris", "session": "A2D40000-0000-4000-8000-000000000002", "app_version": "1.0", "build": "42",
       "os": "iOS 26.1", "card_id": "9B3E0000-0000-4000-8000-000000000003",
       "data": {"rating": "good", "input": "drag", "ms_to_reveal": 1830, "ms_to_rate": 2410}}
      """
    #expect(json == (try JSONSerialization.jsonObject(with: Data(expected.utf8)) as? NSDictionary))
  }

  @Test func activityEventSendsANullCardIDAndRoundTrips() throws {
    let event = ActivityEvent(
      id: UUID(), kind: "app_foreground", at: Date(timeIntervalSince1970: 0), timeZone: .gmt, session: UUID(),
      appVersion: "1.0", build: "1", os: "iOS 26.1", cardID: nil,
      data: ["next_due": .null, "query": .bool(true), "prompt": .array([.string("photo")])]
    )
    let data = try JSONEncoder().encode(event)
    let json = try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    #expect(json["card_id"] is NSNull)
    #expect(json["at"] as? String == "1970-01-01T00:00:00.000Z")
    #expect(try JSONDecoder().decode(ActivityEvent.self, from: data) == event)
  }

  // MARK: Accounts (spec 030c AC 15; shapes from specs 030a/030b)

  @Test func decodesTokenResponse() throws {
    let json = """
      {"access_token":"lc_at_Zm9v","token_type":"Bearer","expires_in":3600,"refresh_token":"lc_rt_YmFy","scope":"deck"}
      """
    let tokens = try JSONDecoder.api.decode(TokenResponse.self, from: Data(json.utf8))
    #expect(
      tokens == TokenResponse(
        accessToken: "lc_at_Zm9v", tokenType: "Bearer", expiresIn: 3600, refreshToken: "lc_rt_YmFy", scope: "deck"
      )
    )
  }

  @Test func decodesOAuthError() throws {
    let json = #"{"error":"invalid_grant","error_description":"refresh token is not valid"}"#
    let error = try JSONDecoder.api.decode(OAuthError.self, from: Data(json.utf8))
    #expect(error == OAuthError(error: "invalid_grant", errorDescription: "refresh token is not valid"))
    let bare = try JSONDecoder.api.decode(OAuthError.self, from: Data(#"{"error":"invalid_request"}"#.utf8))
    #expect(bare.errorDescription == nil)
  }

  /// Spec 030e: `POST /oauth/apple` refuses an email that already has a Google-backed account.
  @Test func decodesAppleSignInRefusal() throws {
    let json = #"{"error":"access_denied","error_description":"use_google"}"#
    #expect(
      try JSONDecoder.api.decode(OAuthError.self, from: Data(json.utf8))
        == OAuthError(error: "access_denied", errorDescription: "use_google")
    )
  }

  @Test func decodesMe() throws {
    let json = """
      {"id":"8d1f4c3e-2b6a-4f0e-9c7d-5a3b2e1f0d4c","email":"you@example.com","provider":"google",
       "created_at":"2026-11-28T10:00:00.123456Z"}
      """
    let me = try JSONDecoder.api.decode(Me.self, from: Data(json.utf8))
    #expect(me.id == UUID(uuidString: "8d1f4c3e-2b6a-4f0e-9c7d-5a3b2e1f0d4c"))
    #expect(me.email == "you@example.com")
    #expect(me.provider == .google)
    // The migrated owner before their first sign-in has no identity yet.
    let owner = #"{"id":"8d1f4c3e-2b6a-4f0e-9c7d-5a3b2e1f0d4c","email":"o@example.com","provider":null,"created_at":"2026-11-28T10:00:00Z"}"#
    #expect(try JSONDecoder.api.decode(Me.self, from: Data(owner.utf8)).provider == nil)
    let apple = #"{"id":"8d1f4c3e-2b6a-4f0e-9c7d-5a3b2e1f0d4c","email":"x7@privaterelay.appleid.com","provider":"apple","created_at":"2026-11-28T10:00:00Z"}"#
    #expect(try JSONDecoder.api.decode(Me.self, from: Data(apple.utf8)).provider == .apple)
  }

  @Test func decodesPersonalToken() throws {
    let created = """
      {"id":"3f2a1b0c-9d8e-4f7a-8b6c-5d4e3f2a1b0c","name":"Widget","scope":"stats","token":"lc_pat_c2VjcmV0",
       "created_at":"2026-11-28T10:00:00.5Z","expires_at":null,"last_used_at":null}
      """
    let token = try JSONDecoder.api.decode(PersonalToken.self, from: Data(created.utf8))
    #expect(token.id == UUID(uuidString: "3f2a1b0c-9d8e-4f7a-8b6c-5d4e3f2a1b0c"))
    #expect(token.name == "Widget")
    #expect(token.scope == "stats")
    #expect(token.token == "lc_pat_c2VjcmV0")
    #expect(token.expiresAt == nil)
    // `GET /me/tokens` lists them without the token.
    let listed = """
      {"id":"3f2a1b0c-9d8e-4f7a-8b6c-5d4e3f2a1b0c","name":"CI","scope":"deck","created_at":"2026-11-28T10:00:00Z",
       "expires_at":"2027-11-28T10:00:00Z","last_used_at":"2026-11-29T08:00:00Z"}
      """
    let row = try JSONDecoder.api.decode(PersonalToken.self, from: Data(listed.utf8))
    #expect(row.token == nil)
    #expect(row.expiresAt != nil)
  }

  /// Spec 030d AC 7: `GET /me/tokens` as the API returns it (`PersonalToken` in `api/…/models.py`), newest first.
  @Test func decodesPersonalTokenList() throws {
    let json = """
      [{"id":"3f2a1b0c-9d8e-4f7a-8b6c-5d4e3f2a1b0c","name":"laptop script","scope":"deck",
        "created_at":"2026-11-28T10:00:00.123456Z","expires_at":"2027-02-26T10:00:00.123456Z","last_used_at":null},
       {"id":"4a3b2c1d-0e9f-4a8b-9c7d-6e5f4a3b2c1d","name":null,"scope":"stats",
        "created_at":"2026-11-27T10:00:00Z","expires_at":null,"last_used_at":"2026-11-29T08:00:00Z"}]
      """
    let tokens = try JSONDecoder.api.decode([PersonalToken].self, from: Data(json.utf8))
    #expect(tokens.map(\.name) == ["laptop script", nil])
    #expect(tokens.map(\.scope) == ["deck", "stats"])
    #expect(tokens.allSatisfy { $0.token == nil })
    #expect(tokens[0].lastUsedAt == nil)
    #expect(tokens[1].expiresAt == nil)
  }

  /// `GET /cards/curves` (spec 035), the API's shape: a new card's first review has null "before" fields.
  @Test func decodesCurves() throws {
    let json = """
      {"decay":0.1542,"cards":[{"id":"65f15766-7ab3-4c84-bb05-ae180e083bef","stability":4.93,
       "last_review":"2026-11-30T08:12:04Z","reviews":[
        {"reviewed_at":"2026-11-27T19:02:11.123456Z","rating":"good","stability_before":null,"last_review_before":null},
        {"reviewed_at":"2026-11-30T08:12:04Z","rating":"again","stability_before":2.31,
         "last_review_before":"2026-11-27T19:02:11.123456Z"}]}]}
      """
    let curves = try JSONDecoder.api.decode(Curves.self, from: Data(json.utf8))
    #expect(curves.decay == 0.1542)
    let card = try #require(curves.cards.first)
    #expect(card.id == UUID(uuidString: "65f15766-7ab3-4c84-bb05-ae180e083bef"))
    #expect(card.stability == 4.93)
    #expect(card.lastReview == Date(timeIntervalSince1970: 1_796_026_324))
    #expect(card.reviews.count == 2)
    #expect(card.reviews[0].stabilityBefore == nil)
    #expect(card.reviews[0].lastReviewBefore == nil)
    #expect(card.reviews[1].rating == .again)
    #expect(card.reviews[1].stabilityBefore == 2.31)
    #expect(card.reviews[1].lastReviewBefore == card.reviews[0].reviewedAt)
    #expect(card.reviews[1].reviewedAt == card.lastReview)
  }

  // MARK: Spec 039: station notes and cards

  static let stationCard = """
    {"id":"9d1f0c2e-1a2b-4c3d-8e4f-000000000001","note_id":"9d1f0c2e-1a2b-4c3d-8e4f-000000000010",
     "type":"station","prompt":["neighbours","1"],"answer":[],
     "fields":{"name":"Châtelet","network":"Paris metro"},
     "front":"Line 1: Louvre–Rivoli · ? · Hôtel de Ville","back":"Châtelet",
     "state":"new","due":"2026-12-02T10:00:00Z","last_review":null,
     "created_at":"2026-12-02T10:00:00.001Z","updated_at":"2026-12-02T10:00:00.001Z",
     "transit":{"angle":"neighbours","network":"Paris metro",
       "line":{"line":"1","color":"#FFBE00","text_color":"#000000"},
       "stops":["Palais Royal–Musée du Louvre","Louvre–Rivoli","Châtelet","Hôtel de Ville","Saint-Paul"],
       "hidden":2,"from":"La Défense","to":"Château de Vincennes","lines":[]}}
    """

  @Test func decodesANeighboursCard() throws {
    let card = try JSONDecoder.api.decode(Card.self, from: Data(Self.stationCard.utf8))
    #expect(card.type == .station)
    #expect(card.prompt == ["neighbours", "1"])
    #expect(card.answer == [])
    #expect(card.back == "Châtelet")
    #expect(
      card.transit
        == Transit(
          angle: .neighbours, network: "Paris metro",
          line: TransitLine(line: "1", color: "#FFBE00", textColor: "#000000"),
          stops: ["Palais Royal–Musée du Louvre", "Louvre–Rivoli", "Châtelet", "Hôtel de Ville", "Saint-Paul"],
          hidden: 2, from: "La Défense", to: "Château de Vincennes"
        )
    )
  }

  @Test func decodesALinesCard() throws {
    let json = """
      {"id":"9d1f0c2e-1a2b-4c3d-8e4f-000000000002","note_id":"9d1f0c2e-1a2b-4c3d-8e4f-000000000010",
       "type":"station","prompt":["lines"],"answer":[],
       "fields":{"name":"Châtelet","network":"Paris metro"},
       "front":"Châtelet: which lines?","back":"1 · 4 · 7 · 11 · 14",
       "state":"new","due":"2026-12-02T10:00:00Z","last_review":null,
       "created_at":"2026-12-02T10:00:00.002Z","updated_at":"2026-12-02T10:00:00.002Z",
       "transit":{"angle":"lines","network":"Paris metro","line":null,"stops":[],"hidden":null,"from":null,"to":null,
         "lines":[{"line":"1","color":"#FFBE00","text_color":"#000000"},
                  {"line":"4","color":"#A0006E","text_color":"#FFFFFF"}]}}
      """
    let card = try JSONDecoder.api.decode(Card.self, from: Data(json.utf8))
    let transit = try #require(card.transit)
    #expect(transit.angle == .lines)
    #expect(transit.line == nil)
    #expect(transit.hidden == nil)
    #expect(transit.lines.map(\.line) == ["1", "4"])
    #expect(transit.lines[1].textColor == "#FFFFFF")
  }

  @Test func aBasicCardHasNoTransit() throws {
    let json = """
      {"id":"65f15766-7ab3-4c84-bb05-ae180e083bef","front":"bonjour","back":"hello","transit":null,
       "state":"new","due":"2026-11-20T22:14:52Z","last_review":null,
       "created_at":"2026-11-20T22:14:52Z","updated_at":"2026-11-20T22:14:52Z"}
      """
    #expect(try JSONDecoder.api.decode(Card.self, from: Data(json.utf8)).transit == nil)
  }

  static let stationNote = """
    {"id":"9d1f0c2e-1a2b-4c3d-8e4f-000000000010","type":"station",
     "fields":{"name":"Châtelet","network":"Paris metro"},
     "cards":[{"id":"9d1f0c2e-1a2b-4c3d-8e4f-000000000001","prompt":["neighbours","1"],"answer":[],
               "state":"new","due":"2026-12-02T10:00:00Z","last_review":null},
              {"id":"9d1f0c2e-1a2b-4c3d-8e4f-000000000002","prompt":["lines"],"answer":[],
               "state":"new","due":"2026-12-02T10:00:00Z","last_review":null}],
     "next":{"card_id":"9d1f0c2e-1a2b-4c3d-8e4f-000000000001","ready_at":"2026-12-02T10:00:00Z"},
     "station":{"network":"Paris metro",
       "lines":[{"line":"1","color":"#FFBE00","text_color":"#000000"},
                {"line":"4","color":"#A0006E","text_color":"#FFFFFF"}],
       "position":{"lat":48.8586,"lon":2.347},
       "attribution":"Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)",
       "neighbours":[{"line":"1","toward":"La Défense","station":"Louvre–Rivoli"},
                     {"line":"1","toward":"Château de Vincennes","station":"Hôtel de Ville"}]},
     "created_at":"2026-12-02T10:00:00.001Z","updated_at":"2026-12-02T10:00:00.001Z"}
    """

  @Test func decodesAStationNote() throws {
    let note = try JSONDecoder.api.decode(Note.self, from: Data(Self.stationNote.utf8))
    #expect(note.type == .station)
    #expect(note.fields == ["name": "Châtelet", "network": "Paris metro"])
    #expect(note.cards.map(\.prompt) == [["neighbours", "1"], ["lines"]])
    #expect(note.station?.network == "Paris metro")
    #expect(note.station?.lines.map(\.line) == ["1", "4"])
    #expect(note.station?.attribution == "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)")
  }

  @Test func aPersonNoteHasNoStation() throws {
    let json = """
      {"id":"0b3c8a52-4f43-4a57-9d55-3b0f4c1d9e21","type":"person","fields":{"name":"Ada Example"},"cards":[],
       "next":null,"station":null,"created_at":"2026-11-20T22:14:52Z","updated_at":"2026-11-20T22:14:52Z"}
      """
    #expect(try JSONDecoder.api.decode(Note.self, from: Data(json.utf8)).station == nil)
  }

  /// AC 27: a type this build doesn't know is skipped, the rest of the list kept.
  @Test func listsSkipElementsOfAnUnknownType() throws {
    let future = """
      {"id":"9d1f0c2e-1a2b-4c3d-8e4f-0000000000ff","type":"future","fields":{},"cards":[],"front":"?","back":"?"}
      """
    let cards = try JSONDecoder.api.decode(
      KnownTypes<Card>.self, from: Data("[\(future),\(Self.stationCard)]".utf8)
    )
    #expect(cards.elements.map(\.back) == ["Châtelet"])
    let notes = try JSONDecoder.api.decode(
      KnownTypes<Note>.self, from: Data("[\(Self.stationNote),\(future)]".utf8)
    )
    #expect(notes.elements.map(\.type) == [.station])
  }

  @Test func listsSkipStationCardsOfAnUnknownAngle() throws {
    let future = Self.stationCard.replacingOccurrences(of: #""angle":"neighbours""#, with: #""angle":"future""#)
    let cards = try JSONDecoder.api.decode(KnownTypes<Card>.self, from: Data("[\(future),\(Self.stationCard)]".utf8))
    #expect(cards.elements.map(\.transit?.angle) == [.neighbours])
  }

  /// Spec 049 AC 28: real map cards of each ask (the API's snapshots, `[Card].stationMapFixtures`).
  @Test func decodesAStationMapCard() throws {
    let card = [Card].stationMapFixtures[0]
    let map = try #require(card.transit?.map)
    #expect(card.prompt == ["map"])
    #expect(card.transit?.angle == .map)
    #expect(card.transit?.lines == [])
    #expect(map.ask == .station)
    #expect(map.stations[0] == TransitMap.Station(name: "Châtelet", x: 0, y: 0, inside: true))
    #expect(map.stations[1] == TransitMap.Station(name: "Hôtel de Ville", x: 0.259, y: 0.109, inside: true))
    #expect(map.edges[0] == TransitMap.Edge(a: 27, b: 10, lines: ["1"], points: [-0.679, -0.36]))
    #expect(map.lines.map(\.line) == ["1", "3", "4", "5", "7", "8", "9", "10", "11", "14"])
    #expect(map.lines[0] == TransitLine(line: "1", color: "#FFBE00", textColor: "#000000"))
    #expect(map.base.water.count == 1)
    #expect(map.base.parks.count == 3)
    #expect(map.base.roads.count == 24)
    #expect(map.base.places.map(\.name) == ["Louvre", "Notre-Dame", "Pompidou Centre", "Sainte-Chapelle"])
    #expect(map.credit == "© OpenStreetMap · IDFM")
    #expect(
      map.attribution
        == "Map data © OpenStreetMap contributors (ODbL). Stations and lines: Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)"
    )
    #expect(map.stationLines.map(\.line) == ["1", "4", "7", "11", "14"])
    #expect(
      map.zoom
        == TransitMapZoom(
          networkId: UUID(uuidString: "00000000-0000-4051-8000-000000000000")!, version: "1ed318636b85",
          halfWidth: 0.0943, hiddenPlaces: []
        )
    )
  }

  /// Spec 052 AC 13: the API's refreshed map cards, read from the repository, equal the mock's copies (their `zoom`
  /// included); the lines card's `zoom` is null.
  @Test func theMockMapCardsMatchTheAPIFixtures() throws {
    let folder = Self.apiFixtures.appending(path: "../station-map").standardized
    let files = ["chatelet-map", "chatelet-lines", "la-defense-map", "grands-boulevards-map", "republique-map", "sentier-map"]
    for (file, mock) in zip(files, [Card].stationMapFixtures) {
      let card = try JSONDecoder.api.decode(Card.self, from: Data(contentsOf: folder.appending(path: "\(file).json")))
      #expect(card.transit?.map == mock.transit?.map, "\(file)")
    }
    #expect([Card].stationMapFixtures.map { $0.transit?.map?.zoom?.halfWidth } == [0.0943, nil, 0.1964, 0.0943, 0.0943, 0.0943])
  }

  /// A map card from a server before spec 052 has no `zoom`.
  @Test func aMapCardWithoutZoomDecodesWithNone() throws {
    let data = try JSONEncoder().encode([Card].stationMapFixtures[0].transit?.map)
    var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(json.removeValue(forKey: "zoom") != nil)
    let old = try JSONDecoder.api.decode(TransitMap.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(old.zoom == nil)
    #expect(old.stations == [Card].stationMapFixtures[0].transit?.map?.stations)
  }

  @Test func decodesALinesCardOnTheMap() throws {
    let card = [Card].stationMapFixtures[1]
    let map = try #require(card.transit?.map)
    #expect(card.prompt == ["lines"])
    #expect(card.transit?.angle == .map)
    #expect(card.transit?.lines.map(\.line) == ["1", "4", "7", "11", "14"])
    #expect(map.ask == .lines)
    #expect(map.lines.map(\.line) == ["1", "4", "7", "11", "14"])
    #expect(map.edges.allSatisfy { Set($0.lines).isSubset(of: ["1", "4", "7", "11", "14"]) })
  }

  /// `map` is null on a strip or text lines card, and absent from a server before spec 049.
  @Test func aCardWithoutAMapDecodesWithNone() throws {
    let null = Self.stationCard.replacingOccurrences(of: #""lines":[]}"#, with: #""lines":[],"map":null}"#)
    #expect(null != Self.stationCard)
    #expect(try JSONDecoder.api.decode(Card.self, from: Data(null.utf8)).transit?.map == nil)
    #expect(try JSONDecoder.api.decode(Card.self, from: Data(Self.stationCard.utf8)).transit?.map == nil)
  }

  @Test func theMockStationMapDeckDecodes() {
    #expect([Card].stationMapFixtures.map(\.back) == ["Châtelet", "1 · 4 · 7 · 11 · 14", "La Défense", "Grands Boulevards", "République", "Sentier"])
    #expect([Note].stationMapFixtures.map { $0.cards.map(\.prompt) } == [[["map"]], [["lines"]], [["map"]], [["map"]], [["map"]], [["map"]]])
    #expect([Note].stationMapFixtures[0].station?.lines.map(\.line) == ["1", "4", "7", "11", "14"])
    #expect([Note].stationMapFixtures[3].station?.lines.map(\.line) == ["8", "9"])
  }

  /// Spec 051 AC 25: a real place card (the API's fixture, as `[Card].placeFixtures` copies it).
  @Test func decodesAPlaceCard() throws {
    let url = Self.apiFixtures.appending(path: "chatelet-place.json")
    let card = try JSONDecoder.api.decode(Card.self, from: Data(contentsOf: url))
    #expect(card.prompt == ["place"])
    #expect(card.transit?.angle == .place)
    #expect(card.transit?.map == nil)
    #expect(card.transit?.lines.map(\.line) == ["1", "4", "7", "11", "14"])
    #expect(
      card.transit?.place
        == TransitPlace(
          networkId: UUID(uuidString: "00000000-0000-4051-8000-000000000000")!, version: "1ed318636b85",
          station: "Châtelet", hiddenPlaces: []
        )
    )
    var mock = [Card].placeFixtures[1]
    (mock.due, mock.createdAt, mock.updatedAt) = (card.due, card.createdAt, card.updatedAt)
    #expect(mock == card)
  }

  /// Spec 051 AC 25: the real `GET /networks/{id}/map` answer, bundled for the mock as an exact copy.
  @Test func decodesANetworkMap() throws {
    let data = try Data(contentsOf: Self.apiFixtures.appending(path: "paris-network-map.json"))
    let map = try JSONDecoder.api.decode(NetworkMap.self, from: data)
    #expect(map == NetworkMap.parisFixture)
    #expect(map.version == "1ed318636b85")
    #expect(map.network == "Paris metro")
    #expect(map.kmPerUnit == 12.7283)
    #expect(map.stations.count == 321)
    #expect(map.stations[0] == NetworkMapStation(name: "Abbesses", x: -0.0954, y: -0.4164))
    #expect(map.edges[0] == TransitMap.Edge(a: 133, b: 91, lines: ["1"], points: [-0.6723, -0.4788, -0.6567, -0.4714, -0.6411, -0.4658]))
    #expect(map.lines.count == 16)
    #expect(map.lines[0] == TransitLine(line: "1", color: "#FFBE00", textColor: "#000000"))
    #expect(map.base.water.count == 117)
    #expect(map.base.places.first?.name == "Eiffel Tower")
    #expect(map.attribution.hasPrefix("Map data © OpenStreetMap contributors (ODbL)"))
  }

  /// A station card from a server before spec 051 has no `place`.
  @Test func aCardWithoutAPlaceDecodesWithNone() throws {
    #expect(try JSONDecoder.api.decode(Card.self, from: Data(Self.stationCard.utf8)).transit?.place == nil)
    #expect([Card].stationMapFixtures.allSatisfy { $0.transit?.place == nil })
  }

  /// `api/tests/fixtures/place/`, read from the repository.
  static let apiFixtures = URL(filePath: #filePath)
    .deletingLastPathComponent().appending(path: "../../../../api/tests/fixtures/place").standardized

  @Test func aKnownTypeThatFailsToDecodeStillFailsTheList() {
    let broken = #"[{"id":"9d1f0c2e-1a2b-4c3d-8e4f-0000000000ff","type":"basic"}]"#
    #expect(throws: DecodingError.self) {
      try JSONDecoder.api.decode(KnownTypes<Card>.self, from: Data(broken.utf8))
    }
  }

  @Test func theMockTransitDeckDecodes() {
    #expect([Card].transitFixtures.count == 6)
    #expect([Card].transitFixtures.allSatisfy { $0.type == .station && $0.transit != nil })
    #expect([Note].transitFixtures.map { $0.fields["name"] } == [
      "Châtelet", "La Défense", "Les Agnettes", "Pelleport", "République",
    ])
    #expect([Note].transitFixtures[0].station?.lines.map(\.line) == ["1", "4", "7", "11", "14"])
  }

  /// `api/tests/fixtures/geo/`, read from the repository (spec 056).
  static let geoFixtures = URL(filePath: #filePath)
    .deletingLastPathComponent().appending(path: "../../../../api/tests/fixtures/geo").standardized

  /// Spec 056 AC 28: the API's location cards, both angles, decode and equal the mock's copies.
  @Test func decodesLocationCards() throws {
    let data = try Data(contentsOf: Self.geoFixtures.appending(path: "cards.json"))
    let cards = try JSONDecoder.api.decode(KnownTypes<Card>.self, from: data).elements
    #expect(cards == [Card].geoFixtures)
    #expect(cards.map(\.type) == Array(repeating: .location, count: 5))
    #expect(cards.map { $0.fields["name"] } == ["Lyon", "Brest", "Eiffel Tower", "Arc de Triomphe", "Tokyo"])
    #expect(cards.map(\.geo?.angle) == [.place, .name, .place, .name, .place])
    let lyon = try #require(cards[0].geo)
    #expect((lyon.angle, lyon.map, lyon.version) == (.place, "france", "1c7a728281cb"))
    #expect(abs(lyon.lat - 45.764) < 1e-9 && abs(lyon.lon - 4.8357) < 1e-9)
    #expect(abs(lyon.start.x - 0.442906) < 1e-9 && abs(lyon.start.y + 0.053967) < 1e-9)
    #expect(abs(lyon.start.halfWidth - 0.334444) < 1e-9)
    #expect(cards[0].prompt == ["name"] && cards[0].answer == ["position", "map"])
    #expect(cards[1].prompt == ["position"] && cards[1].back == "Brest")
    #expect(cards.allSatisfy { $0.transit == nil })
  }

  @Test func decodesALocationNote() throws {
    let json = """
      {"id":"00000000-0000-4056-8000-000000000100","type":"location",
       "fields":{"name":"Lyon","position":"45.7640, 4.8357","map":"france"},
       "cards":[{"id":"00000000-0000-4056-8000-000000000000","prompt":["name"],"answer":["position","map"],
                 "state":"new","due":"2026-12-16T09:00:00Z","last_review":null},
                {"id":"00000000-0000-4056-8000-000000000001","prompt":["position"],"answer":["name","map"],
                 "state":"new","due":"2026-12-16T09:00:00Z","last_review":null}],
       "next":null,"station":null,"created_at":"2026-12-16T09:00:00Z","updated_at":"2026-12-16T09:00:00Z"}
      """
    let note = try JSONDecoder.api.decode(Note.self, from: Data(json.utf8))
    #expect(note.type == .location)
    #expect(note.fields == ["name": "Lyon", "position": "45.7640, 4.8357", "map": "france"])
    #expect(note.cards.map(\.prompt) == [["name"], ["position"]])
    #expect(NoteType.location.fields == ["name", "position", "map"])
  }

  /// AC 28: the API's area maps equal the mock's (France and the world as copied, Paris as built from the network).
  @Test func decodesTheAreaMaps() throws {
    for (file, mock) in [("france", AreaMap.franceFixture), ("paris", .parisFixture), ("world", .worldFixture)] {
      let data = try Data(contentsOf: Self.geoFixtures.appending(path: "\(file).json"))
      let map = try JSONDecoder.api.decode(AreaMap.self, from: data)
      #expect(map == mock, "\(file)")
    }
    let france = AreaMap.franceFixture
    #expect(france.version == "1c7a728281cb")
    #expect((france.lat0, france.lon0, france.degPerUnit) == (46.2, 2.2, 5.378))
    #expect((france.maxZoom, france.startKm, france.rightKm, france.closeKm) == (24, 200, 20, 60))
    #expect(!france.land.isEmpty && !france.rivers.isEmpty && !france.borders.isEmpty)
    #expect(france.tracks.isEmpty && france.lines.isEmpty)
    let paris = AreaMap.parisFixture
    #expect(paris.land.isEmpty && paris.tracks.count == 380 && paris.lines.count == 16)
    #expect(france.land.count == 97)
    #expect(AreaMap.worldFixture.version == "f174d6dcf434")
    #expect(AreaMap.worldFixture.maxZoom == 128 && AreaMap.worldFixture.land.count == 316)
  }

  /// A card from a server before spec 056 has no `geo`; one with an angle this build doesn't know is skipped.
  @Test func aCardWithoutGeoDecodesWithNoneAndAnUnknownAngleIsSkipped() throws {
    #expect(try JSONDecoder.api.decode(Card.self, from: Data(Self.stationCard.utf8)).geo == nil)
    let data = try Data(contentsOf: Self.geoFixtures.appending(path: "cards.json"))
    let json = String(decoding: data, as: UTF8.self)
      .replacingOccurrences(of: "\"angle\": \"name\"", with: "\"angle\": \"future\"")
    #expect(json != String(decoding: data, as: UTF8.self))
    let cards = try JSONDecoder.api.decode(KnownTypes<Card>.self, from: Data(json.utf8)).elements
    #expect(cards.map { $0.fields["name"] } == ["Lyon", "Eiffel Tower", "Tokyo"])
  }

  @Test func theMockServesTheAreaMaps() async throws {
    let client = APIClient.inMemory(notes: .geoFixtures)
    #expect(try await client.areaMap("france") == .franceFixture)
    await #expect(throws: APIError.self) { try await client.areaMap("mars") }
    let cards = try await client.dueCards(10)
    #expect(cards == [Card].geoFixtures)
  }
}
