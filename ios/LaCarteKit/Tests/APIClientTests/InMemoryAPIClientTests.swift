import Foundation
import Testing

@testable import APIClient

/// The in-memory deck backs previews and `LA_CARTE_API=mock` UI tests, so its scheduling must stay predictable.
struct InMemoryAPIClientTests {
  let now = Date(timeIntervalSince1970: 1_795_000_000)

  /// A relearning card is ready `learningLead` before its due (spec 048).
  @Test func nextDueIsTheEarliestCardNotYetReady() async throws {
    let client = APIClient.inMemory(cards: .fixtures, now: now)
    #expect(try await client.stats().nextDue == nil)

    let cards = [Card].fixtures
    _ = try await client.review(cards[0].id, .good)
    _ = try await client.review(cards[1].id, .again)
    #expect(try await client.stats().nextDue == now.addingTimeInterval(600 - learningLead))
  }

  /// Spec 051: the station-map mock serves its two place cards first (La Défense, then Châtelet) and the network map
  /// they name; another network is unknown.
  @Test func theStationMapMockServesPlaceCardsFirstAndTheirNetworkMap() async throws {
    let client = APIClient.live(environment: ["LA_CARTE_API": "mock-station-map"])
    let due = try await client.dueCards(20)
    #expect(due.prefix(3).map(\.prompt) == [["place"], ["place"], ["map"]])
    #expect(due.prefix(2).map(\.transit?.place?.station) == ["La Défense", "Châtelet"])
    #expect(due[1].front == "Place on the map: Châtelet (lines 1 · 4 · 7 · 11 · 14)")
    let place = try #require(due[0].transit?.place)
    #expect(try await client.networkMap(place.networkId) == .parisFixture)
    await #expect(throws: APIError.self) { try await client.networkMap(UUID()) }
  }

  /// Spec 039: the mock serves one station card per note, with its strip, and finds a station by name.
  @Test func theTransitMockServesStationCardsWithTheirStrips() async throws {
    let client = APIClient.inMemory(notes: .transitFixtures, now: now)
    let due = try await client.dueCards(20)
    #expect(due.map(\.id) == [71, 73, 74, 75, 76].map(Self.id))
    #expect(due.map(\.transit) == [71, 73, 74, 75, 76].map { id in
      [Card].transitFixtures.first { $0.id == Self.id(id) }?.transit
    })
    #expect(due[0].front == "Line 1: Louvre–Rivoli · ? · Hôtel de Ville")
    #expect(try await client.notes("châtelet", nil).map { $0.fields["name"] } == ["Châtelet"])
  }

  /// Spec 049: `mock-station-map` serves every map card in fixture order, each with its map.
  @Test func theStationMapMockServesMapCards() async throws {
    let client = APIClient.inMemory(notes: .stationMapFixtures, now: now)
    let due = try await client.dueCards(20)
    #expect(due.map(\.id) == [Card].stationMapFixtures.map(\.id))
    #expect(due.map(\.transit) == [Card].stationMapFixtures.map(\.transit))
    #expect(due.map { $0.transit?.map?.ask } == [.station, .lines, .station, .station, .station, .station])
  }

  /// Spec 052: the map cards alone (no place card) still get the network map their `zoom` names.
  @Test func theStationMapMockServesTheNetworkMapOfItsMapCards() async throws {
    let client = APIClient.inMemory(notes: .stationMapFixtures, now: now)
    let zoom = try #require([Card].stationMapFixtures[0].transit?.map?.zoom)
    #expect(try await client.networkMap(zoom.networkId) == .parisFixture)
    #expect(zoom.version == NetworkMap.parisFixture.version)
  }

  /// Spec 039 decision 7, as on the API: a station is never added or edited as a note.
  @Test func theMockRefusesToAddOrEditAStation() async {
    let client = APIClient.inMemory(notes: .transitFixtures, now: now)
    let draft = NoteDraft(type: .station, fields: ["name": "Châtelet"], directions: [])
    await #expect(throws: APIError.self) { try await client.addNote(draft) }
    await #expect(throws: APIError.self) { try await client.updateNote([Note].transitFixtures[0].id, draft) }
  }

  private static func id(_ suffix: Int) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
  }

  /// Spec 024 #19: a one-day history that starts today, studied once a card was reviewed.
  @Test func historyIsTodayPendingUntilACardIsReviewed() async throws {
    let client = APIClient.inMemory(cards: .fixtures, now: .now)
    let today = DeckStats.calendar.startOfDay(for: .now)
    let before = try await client.stats()
    #expect(before.streak == 0)
    #expect(before.history == "p")
    #expect(before.historyStart == today)
    #expect(before.streakStart == nil)
    #expect(before.dueNew == 3)

    _ = try await client.review([Card].fixtures[0].id, .good)
    let after = try await client.stats()
    #expect(after.streak == 1)
    #expect(after.history == "s")
    #expect(after.historyStart == today)
    #expect(after.streakStart == today)
    #expect(after.dueNew == 2)
  }

  /// Spec 035: rated cards only, with canned stability; the deck's first card has a sawtooth history.
  @Test func curvesReturnRatedCardsWithCannedHistory() async throws {
    let client = APIClient.inMemory(cards: .fixtures, now: now)
    let cards = [Card].fixtures
    #expect(try await client.curves(nil, now - 30 * 86_400).cards.isEmpty)

    _ = try await client.review(cards[1].id, .good)
    _ = try await client.review(cards[0].id, .good)
    let curves = try await client.curves(now - 3600, now - 30 * 86_400)
    #expect(curves.decay == 0.1542)
    #expect(curves.cards.map(\.id) == [cards[0].id, cards[1].id])
    #expect(curves.cards.allSatisfy { $0.stability == 2.5 && $0.lastReview == now })
    #expect(curves.cards[0].reviews.map(\.reviewedAt) == [now - 9 * 86_400, now - 4 * 86_400, now])
    #expect(curves.cards[0].reviews[2].lastReviewBefore == now - 4 * 86_400)
    #expect(curves.cards[1].reviews == [CurveReview(reviewedAt: now, rating: .good)])

    #expect(try await client.curves(now + 1, now - 30 * 86_400).cards.isEmpty)
    #expect(try await client.curves(nil, now - 5 * 86_400).cards[0].reviews.count == 2)
  }

  /// Spec 035: a rated card's stability is its interval (at least 2.5 days), so long-known cards stay high in the all-cards chart.
  @Test func curvesGiveRatedCardsTheirIntervalAsStability() async throws {
    let cards = [Note].labelFixtures(now: now).map { $0.cards[0] }
    let curves = try await APIClient.inMemory(notes: .labelFixtures(now: now), now: now).curves(nil, now - 30 * 86_400)
    let stability = Dictionary(uniqueKeysWithValues: curves.cards.map { ($0.id, $0.stability) })
    let fourMonths = cards[6]
    let lastReview = try #require(fourMonths.lastReview)
    #expect(stability[fourMonths.id] == fourMonths.due.timeIntervalSince(lastReview) / 86_400)
    #expect(stability[cards[2].id] == 2.5)  // "later today": a 40-minute interval
  }

  @Test func dueCardsKeepFixtureOrderAfterAReview() async throws {
    let client = APIClient.inMemory(cards: .fixtures, now: now)
    let cards = [Card].fixtures

    _ = try await client.review(cards[1].id, .good)
    #expect(try await client.dueCards(100).map(\.front) == [cards[0].front, cards[2].front])
  }

  @Test func aReportedCardIsHeldOutOfStudyButStillCounted() async throws {
    let client = APIClient.inMemory(cards: .fixtures, now: now)
    let cards = [Card].fixtures

    try await client.reportCard(cards[0].id, .drop, nil)
    #expect(try await client.dueCards(100).map(\.id) == [cards[1].id, cards[2].id])
    let stats = try await client.stats()
    #expect(stats.total == 3)
    #expect(stats.due == 2)
    #expect(stats.nextDue == nil)
    await #expect(throws: APIError.self) { try await client.reportCard(UUID(), .wrong, nil) }
  }

  @Test func noteNextIsTheCardStudyServesFirstOrReadyEarliest() async throws {
    let client = APIClient.inMemory(notes: .fixtures, now: now)
    let laCarte = [Note].fixtures[2]
    func next(_ note: Note) async throws -> Note.Next? {
      try await client.notes(nil, nil).first { $0.id == note.id }?.next
    }

    #expect(try await next(laCarte) == Note.Next(cardId: laCarte.cards[0].id, readyAt: laCarte.cards[0].due))

    // Good pushes the card a day out and buries its sibling 6 h, which is ready first.
    _ = try await client.review(laCarte.cards[0].id, .good)
    #expect(try await next(laCarte) == Note.Next(cardId: laCarte.cards[1].id, readyAt: now + siblingBury))

    // Again: relearning in 10 min, which shortens the sibling's bury to that due; the learning card is ready
    // `learningLead` before it (spec 048), so it goes first.
    _ = try await client.review(laCarte.cards[0].id, .again)
    #expect(try await next(laCarte) == Note.Next(cardId: laCarte.cards[0].id, readyAt: now + 600 - learningLead))
    #expect(try await client.dueCards(100).allSatisfy { $0.noteId != laCarte.id })

    // A held card is skipped; with every card held, there's no next.
    try await client.reportCard(laCarte.cards[0].id, .drop, nil)
    #expect(try await next(laCarte) == Note.Next(cardId: laCarte.cards[1].id, readyAt: laCarte.cards[1].due))
    try await client.reportCard(laCarte.cards[1].id, .drop, nil)
    #expect(try await next(laCarte) == nil)
  }

  @Test func mockDeckServesTheSameCardsAsBeforeNotes() async throws {
    let client = APIClient.inMemory(cards: .fixtures, now: now)
    #expect(try await client.notes(nil, nil).map(\.id) == [Card].fixtures.map(\.id))
    #expect(try await client.dueCards(100) == .fixtures)
  }

  @Test func dueCardsServeOneCardPerNoteAndBurySiblingsAfterAReview() async throws {
    let client = APIClient.inMemory(notes: .fixtures, now: now)
    let laCarte = [Note].fixtures[2]
    #expect(laCarte.cards.count == 2)

    let due = try await client.dueCards(100)
    #expect(due.count == 4)
    #expect(Set(due.map(\.noteId)).count == 4)
    #expect(try await client.stats().due == 4)

    _ = try await client.review(laCarte.cards[0].id, .again)
    let afterReview = try await client.dueCards(100)
    #expect(!afterReview.contains { $0.noteId == laCarte.id })
    #expect(try await client.stats().due == 3)
  }

  @Test func mockNotesDeckHasFourNotesAndSevenCards() async throws {
    let client = APIClient.inMemory(notes: .fixtures, now: now)
    let notes = try await client.notes(nil, nil)
    let ids = (11...15).map { UUID(uuidString: "00000000-0000-0000-0000-0000000000\($0)")! }

    #expect(notes.count == 4)
    #expect(notes.flatMap(\.cards).count == 7)
    #expect(notes[0].id == ids[0])
    #expect(notes[0].cards.map(\.id) == [ids[1], ids[2], ids[4]])
    #expect(notes[2].cards.map(\.id) == [[Card].fixtures[1].id, ids[3]])
    #expect(notes[2].cards[1].direction == Direction(prompt: ["back"], answer: ["front"]))
    #expect(notes[0].fields["photo"]?.hasPrefix("data:image/png;base64,") == true)
    #expect(try await client.dueCards(100).first?.id == ids[1])
  }

  /// Like the API, the ladder's waiting reviews are the started cards Study serves now, not every started card.
  @Test func reviewsToDoCountOnlyWhatStudyServes() async throws {
    let lastWeek = now - 7 * 86_400
    func started(_ front: String, due: Date) -> Card {
      Card(
        id: UUID(), front: front, back: "b", state: .review, due: due, lastReview: lastWeek,
        createdAt: lastWeek, updatedAt: lastWeek
      )
    }
    let client = APIClient.inMemory(cards: [started("due", due: now - 60), started("later", due: now + 3 * 86_400)], now: now)
    let stats = try await client.stats()
    let served = try await client.dueCards(100).map(\.front)
    #expect(served == ["due"])
    #expect(stats.due == 1)
    #expect(stats.reviewsDone == 0)
    #expect(stats.reviewsTotal == 1)
  }

  @Test func updateNoteKeepsTheScheduleOfKeptDirections() async throws {
    let client = APIClient.inMemory(notes: .fixtures, now: now)
    let person = [Note].fixtures[0]
    _ = try await client.review(person.cards[0].id, .good)

    let updated = try await client.updateNote(
      person.id,
      NoteDraft(type: .person, fields: ["description": ""], directions: [person.cards[0].direction])
    )
    #expect(updated.fields["description"] == nil)
    #expect(updated.cards.map(\.id) == [person.cards[0].id])
    #expect(updated.cards[0].lastReview == now)
  }

  @Test func searchMatchesEveryTextFieldButThePhoto() async throws {
    let client = APIClient.inMemory(notes: .fixtures, now: now)
    #expect(try await client.notes("bakery", nil).map(\.id) == [[Note].fixtures[0].id])
    #expect(try await client.notes("base64", nil).isEmpty)
  }

  /// Spec 045: the type filter ANDs with the search, as on the API.
  @Test func notesFilterByTypeAndSearch() async throws {
    let client = APIClient.inMemory(notes: .fixtures, now: now)
    let people = [Note].fixtures.filter { $0.type == .person }.map(\.id)
    #expect(try await client.notes(nil, .person).map(\.id) == people)
    #expect(try await client.notes("bakery", .person).map(\.id) == [[Note].fixtures[0].id])
    #expect(try await client.notes("bakery", .basic).isEmpty)
    #expect(try await client.notes(nil, .station).isEmpty)
  }

  @Test func deletingANoteDeletesItsCards() async throws {
    let client = APIClient.inMemory(notes: .fixtures, now: now)
    try await client.deleteNote([Note].fixtures[2].id)
    #expect(try await client.notes(nil, nil).count == 3)
    #expect(try await client.dueCards(100).count == 3)
  }
}

/// Spec 021's mock ladder (AC 20-22 run on it): roles from the launch environment, counts moved by each rating.
struct MockLadderTests {
  func ladder(_ stats: DeckStats) -> [Int] {
    [stats.atRiskDone, stats.atRiskTotal, stats.reviewsDone, stats.reviewsTotal, stats.newToday, stats.milestone, stats.dueNew]
  }

  @Test func ratingsMoveAtRiskThenReviewsThenNew() async throws {
    let environment = ["LA_CARTE_API": "mock", "LA_CARTE_STARTED": "2", "LA_CARTE_AT_RISK": "1", "LA_CARTE_MILESTONE": "1"]
    let client = APIClient.live(environment: environment)
    let served = try await client.dueCards(100)
    #expect(served.map(\.front) == [Card].fixtures.map(\.front))
    #expect(served.map(\.state) == [.review, .review, .new])
    #expect(ladder(try await client.stats()) == [0, 1, 0, 2, 0, 1, 1])

    _ = try await client.review(served[0].id, .good)
    #expect(ladder(try await client.stats()) == [1, 1, 1, 2, 0, 1, 1])
    _ = try await client.review(served[1].id, .again)
    #expect(ladder(try await client.stats()) == [1, 1, 2, 2, 0, 1, 1])
    _ = try await client.review(served[2].id, .good)
    let stats = try await client.stats()
    #expect(ladder(stats) == [1, 1, 2, 2, 1, 1, 0])
    #expect(stats.reviewedToday == 3)
  }

  @Test func milestoneAndNewTodaySeedTheNewSteps() async throws {
    let environment = ["LA_CARTE_API": "mock", "LA_CARTE_MILESTONE": "2", "LA_CARTE_NEW_TODAY": "4"]
    let stats = try await APIClient.live(environment: environment).stats()
    #expect(ladder(stats) == [0, 0, 0, 0, 4, 2, 3])
  }

  @Test func withoutTheEnvironmentTheMockHasNoLadder() async throws {
    let stats = try await APIClient.live(environment: ["LA_CARTE_API": "mock"]).stats()
    #expect(ladder(stats) == [0, 0, 0, 0, 0, 15, 3])
  }
}

/// `LA_CARTE_API=mock-lengths` (spec 017): QA expects these four cards first, in this order.
struct LengthFixturesTests {
  @Test func mockLengthsServesTheFourLengthCardsBeforeTheUsualDeck() async throws {
    let client = APIClient.live(environment: ["LA_CARTE_API": "mock-lengths"])
    let cards = try await client.dueCards(100)
    #expect(cards.prefix(3).map(\.front) == ["la mer", [Card].lengthFixtures[1].front, "mitochondria"])
    #expect(cards[3].front.count > 500)
    #expect(cards[3].back.count == 120)
    #expect(cards.dropFirst(4).map(\.front) == [Card].fixtures.map(\.front))
  }

  /// Spec 030d decision 5: the mock lists its tokens, mints `lc_pat_mock…`, revokes, and stops at 20 like the API.
  @Test func mockTokensCreateListRevokeAndCapAt20() async throws {
    let client = APIClient.inMemory(cards: [])
    #expect(try await client.listTokens().count == 4)

    let created = try await client.createToken("laptop", 30)
    #expect(created.token?.hasPrefix("lc_pat_mock") == true)
    let listed = try await client.listTokens()
    #expect(listed.first?.id == created.id)
    #expect(listed.first?.token == nil)

    try await client.revokeToken(created.id)
    #expect(try await client.listTokens().count == 4)

    for index in 0..<16 { _ = try await client.createToken("t\(index)", nil) }
    await #expect(throws: APIError(statusCode: 422, message: "At most 20 access tokens: revoke one first")) {
      try await client.createToken("one more", nil)
    }
  }

  /// Spec 038: the mock replaces a card's last review from its state before it; without one it is a 409.
  @Test func rerateReschedulesFromTheStateBeforeTheLastReview() async throws {
    let now = Date(timeIntervalSince1970: 1_796_000_000)
    let card = [Card].fixtures[0]
    let client = APIClient.inMemory(cards: [card], now: now)

    await #expect(throws: APIError(statusCode: 409, message: #"{"detail":"This review can no longer be changed"}"#)) {
      try await client.rerate(card.id, .again, now)
    }
    _ = try await client.review(card.id, .good)
    let reviewed = try await client.rerate(card.id, .again, now)

    #expect(reviewed.card.state == .relearning)
    #expect(reviewed.card.due == now + 600)
    #expect(reviewed.card.lastReview == now)
    #expect(try await client.rerate(card.id, .good, now).card.due == now + 86_400)
  }
}

/// Spec 040: the mock answers `upcomingCards` with its queue at `max(at, now)`, as `GET /cards/due?at=` does.
struct InMemoryUpcomingCardsTests {
  let now = Date(timeIntervalSince1970: 1_795_000_000)

  @Test func upcomingCardsServesTheQueueAtThatMoment() async throws {
    var cards = [Card].fixtures
    cards[0].due = now + 3600
    cards[1].due = now + 3 * 3600
    cards[2].due = now - 60
    let client = APIClient.inMemory(cards: cards, now: now)

    #expect(try await client.dueCards(100).map(\.id) == [cards[2].id])
    #expect(try await client.upcomingCards(now + 2 * 3600, 100).map(\.id) == [cards[2].id, cards[0].id])
    #expect(try await client.upcomingCards(now - 3600, 100).map(\.id) == [cards[2].id])
    #expect(try await client.upcomingCards(now + 2 * 3600, 1).map(\.id) == [cards[2].id])
  }

  @Test func dueInMakesEveryCardAStartedReviewDueThenByTheRealClock() async throws {
    let launch = Date()
    let client = APIClient.inMemory(
      notes: [Card].fixtures.map(\.basicNote), environment: ["LA_CARTE_DUE_IN": "-60"], now: launch
    )
    let due = try await client.dueCards(100)
    #expect(due.map(\.id) == [Card].fixtures.map(\.id))
    #expect(due.allSatisfy { $0.state == .review && $0.due == launch - 60 })

    let later = APIClient.inMemory(
      notes: [Card].fixtures.map(\.basicNote), environment: ["LA_CARTE_DUE_IN": "15"], now: launch
    )
    #expect(try await later.dueCards(100).isEmpty)
    #expect(try await later.stats().nextDue == launch + 15)
    #expect(try await later.upcomingCards(launch + 15, 100).count == 3)
  }
}

/// Spec 048: the mock serves a (re)learning card `learningLead` (15 s) before its due, as the API does; reviews stay
/// exact.
struct InMemoryLearningLeadTests {
  let now = Date(timeIntervalSince1970: 1_795_000_000)

  @Test func aRelearningCardDueWithinTheLeadIsServedAReviewIsNot() async throws {
    var cards = Array([Card].fixtures.prefix(2))
    cards[0].state = .relearning
    cards[0].due = now + 10
    cards[0].lastReview = now - 590
    cards[1].state = .review
    cards[1].due = now + 10
    cards[1].lastReview = now - 86_400
    let client = APIClient.inMemory(cards: cards, now: now)

    #expect(learningLead == 15)
    #expect(try await client.dueCards(100).map(\.id) == [cards[0].id])
    #expect(try await client.stats().nextDue == now + 10)
  }

  @Test func aRelearningCardDueLaterIsReadyFifteenSecondsEarly() async throws {
    var card = [Card].fixtures[0]
    card.state = .relearning
    card.due = now + 20
    card.lastReview = now - 580
    let client = APIClient.inMemory(cards: [card], now: now)

    #expect(try await client.dueCards(100).isEmpty)
    let nextDue = try #require(try await client.stats().nextDue)
    #expect(nextDue == now + 5)
    #expect(try await client.upcomingCards(nextDue, 100).map(\.id) == [card.id])
  }

  @Test func relearnInMakesEveryCardRelearningThenByTheRealClock() async throws {
    let launch = Date()
    let soon = APIClient.inMemory(
      notes: [Card].fixtures.map(\.basicNote), environment: ["LA_CARTE_RELEARN_IN": "10"], now: launch
    )
    let due = try await soon.dueCards(100)
    #expect(due.map(\.id) == [Card].fixtures.map(\.id))
    #expect(due.allSatisfy { $0.state == .relearning && $0.due == launch + 10 && $0.lastReview == launch + 10 - 600 })

    let later = APIClient.inMemory(
      notes: [Card].fixtures.map(\.basicNote), environment: ["LA_CARTE_RELEARN_IN": "25"], now: launch
    )
    #expect(try await later.dueCards(100).isEmpty)
    #expect(try await later.stats().nextDue == launch + 10)
    #expect(try await later.upcomingCards(launch + 10, 100).count == 3)
  }
}
