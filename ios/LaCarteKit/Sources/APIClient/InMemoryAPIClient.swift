import Dependencies
import Foundation

extension APIClient {
  /// A fake deck held in memory, for previews and deterministic UI tests. Each card becomes a `basic` note.
  public static func inMemory(cards: [Card], now: Date = Date()) -> APIClient {
    .inMemory(notes: cards.map(\.basicNote), now: now)
  }

  /// A fake deck of notes held in memory; cards are derived from them, like on the server.
  /// Scheduling is deliberately naive: any review pushes the card one day out. Burying, holding, the queue's order
  /// (learning first, then by due) and `Note.next` match the API; `held` cards start reported.
  /// Spec 021's ladder: cards last reviewed before `now`'s day are started reviews, `atRisk` of them form the day's
  /// at-risk snapshot (no threshold), and `newToday` new cards count as already introduced today.
  /// The deck lives at `now`, frozen, unless `followsClock` (spec 040's `LA_CARTE_DUE_IN`): then it lives at the
  /// real time.
  public static func inMemory(
    notes: [Note], now: Date = Date(), atRisk: Set<Card.ID> = [], milestone: Int = 15, newToday: Int = 0,
    held: Set<Card.ID> = [], followsClock: Bool = false
  ) -> APIClient {
    @Sendable func clock() -> Date { followsClock ? Date() : now }
    let deck = LockIsolated(notes)
    let started = Set(
      cards(notes).filter { $0.lastReview.map { !DeckStats.calendar.isDate($0, inSameDayAs: now) } ?? false }.map(\.id)
    )
    /// Reported cards: out of study for good, as no agent closes reports here (spec 015).
    let held = LockIsolated(held)
    let tokens = LockIsolated([PersonalToken].fixtures(now: now))
    /// Each reviewed card as it was before its latest review, so `rerate` can replace that review (spec 038).
    let beforeLastReview = LockIsolated<[Card.ID: Note.Card]>([:])
    /// The feedback messages sent, oldest first (spec 046): accepted, never read back, as on the API.
    let feedback = LockIsolated<[String]>([])

    /// When a card can be served: a (re)learning card `learningLead` before its due (spec 048), never buried; any
    /// other once due and until 6 h after a sibling's last review or that sibling's due, whichever comes first
    /// (spec 014). Only reviews from the last 6 h bury; held siblings don't.
    @Sendable func readyAt(_ card: Card, _ notes: [Note], at now: Date) -> Date {
      guard !card.isLearning else { return card.due - learningLead }
      let siblings =
        notes.first { $0.id == card.noteId }?.cards.filter { $0.id != card.id && !held.value.contains($0.id) } ?? []
      return siblings.compactMap { sibling in
        sibling.lastReview.flatMap { $0 > now - siblingBury ? min($0 + siblingBury, sibling.due) : nil }
      }
      .reduce(card.due, max)
    }

    /// Every card not held with its ready time, in queue order: (re)learning first, then by due. `sorted` is
    /// stable, so cards due at the same time keep fixture order.
    @Sendable func candidates(_ notes: [Note], at now: Date) -> [(card: Card, readyAt: Date)] {
      cards(notes)
        .filter { !held.value.contains($0.id) }
        .sorted { ($0.isLearning ? 0 : 1, $0.due) < ($1.isLearning ? 0 : 1, $1.due) }
        .map { ($0, readyAt($0, notes, at: now)) }
    }

    /// The note with `next` filled as the API does: its first card in queue order that is ready, else the one
    /// ready earliest; `nil` when all its cards are held.
    @Sendable func withNext(_ note: Note, _ candidates: [(card: Card, readyAt: Date)], at now: Date) -> Note {
      let own = candidates.filter { $0.card.noteId == note.id }
      let pick = own.first { $0.readyAt <= now } ?? own.min { $0.readyAt < $1.readyAt }
      var note = note
      note.next = pick.map { Note.Next(cardId: $0.card.id, readyAt: $0.readyAt) }
      return note
    }

    /// What Study serves at `now`: ready cards, at most one per note (its first in queue order).
    @Sendable func queue(_ notes: [Note], at now: Date) -> [Card] {
      var servedNotes = Set<Note.ID>()
      return candidates(notes, at: now)
        .filter { $0.readyAt <= now }
        .map(\.card)
        .filter { servedNotes.insert($0.noteId).inserted }
    }

    @Sendable func editCard<T: Sendable>(
      _ id: Card.ID, _ edit: @Sendable (inout Note, Int) throws -> T
    ) throws -> T {
      try deck.withValue { notes in
        guard let noteIndex = notes.firstIndex(where: { $0.cards.contains { $0.id == id } }),
          let cardIndex = notes[noteIndex].cards.firstIndex(where: { $0.id == id })
        else { throw notFound }
        return try edit(&notes[noteIndex], cardIndex)
      }
    }

    return APIClient(
      dueCards: { limit in
        Array(queue(deck.value, at: clock()).prefix(limit))
      },
      upcomingCards: { at, limit in
        Array(queue(deck.value, at: max(at, clock())).prefix(limit))
      },
      updateCard: { id, front, back in
        try editCard(id) { note, index in
          let card = note.cards[index]
          guard card.prompt.count == 1, card.answer.count == 1 else {
            throw APIError(statusCode: 422, message: "use PATCH /notes/{note_id}")
          }
          note.fields[card.prompt[0]] = front
          note.fields[card.answer[0]] = back
          return Card(note: note, card: card)
        }
      },
      review: { id, rating in
        try editCard(id) { note, index in
          let before = note.cards[index]
          beforeLastReview.withValue { $0[id] = before }
          note.cards[index].schedule(rating, now: clock())
          return Reviewed(card: Card(note: note, card: note.cards[index]))
        }
      },
      rerate: { id, rating, _ in
        try editCard(id) { note, index in
          guard let before = beforeLastReview.value[id] else {
            throw APIError(statusCode: 409, message: #"{"detail":"This review can no longer be changed"}"#)
          }
          note.cards[index].state = before.state
          note.cards[index].due = before.due
          note.cards[index].lastReview = before.lastReview
          note.cards[index].schedule(rating, now: clock())
          return Reviewed(card: Card(note: note, card: note.cards[index]))
        }
      },
      reportCard: { id, _, _ in
        try editCard(id) { _, _ in }
        held.withValue { _ = $0.insert(id) }
      },
      sendFeedback: { message in
        feedback.withValue { $0.append(message) }
      },
      stats: {
        let now = clock()
        let notes = deck.value
        let cards = cards(notes)
        let studied = cards.filter { !held.value.contains($0.id) }
        let readyDates = studied.map { readyAt($0, notes, at: now) }
        let isToday = { (card: Card) in card.lastReview.map { DeckStats.calendar.isDate($0, inSameDayAs: now) } ?? false }
        let reviewed = cards.filter(isToday)
        let reviewedToday = reviewed.count
        let dueCards = queue(notes, at: now)
        let today = DeckStats.calendar.startOfDay(for: now)
        /// Done = reviewed today; total = done + those of `waiting` in `ids`. At-risk cards wait until reviewed
        /// (unless held); started reviews wait only while Study serves them, as on the API.
        func step(_ ids: Set<Card.ID>, waiting: [Card]) -> (done: Int, total: Int) {
          let done = reviewed.filter { ids.contains($0.id) }.count
          return (done, done + waiting.filter { ids.contains($0.id) && !isToday($0) }.count)
        }
        let (atRiskDone, atRiskTotal) = step(atRisk, waiting: studied)
        let (reviewsDone, reviewsTotal) = step(started, waiting: dueCards)
        return DeckStats(
          total: cards.count,
          due: dueCards.count,
          new: cards.filter { $0.lastReview == nil }.count,
          reviewedToday: reviewedToday,
          nextDue: readyDates.filter { $0 > now }.min(),
          streak: reviewedToday > 0 ? 1 : 0,
          newToday: newToday + reviewedToday - reviewsDone,
          milestone: milestone,
          dueNew: dueCards.filter { $0.lastReview == nil }.count,
          atRiskTotal: atRiskTotal,
          atRiskDone: atRiskDone,
          reviewsTotal: reviewsTotal,
          reviewsDone: reviewsDone,
          history: reviewedToday > 0 ? "s" : "p",
          historyStart: today,
          streakStart: reviewedToday > 0 ? today : nil
        )
      },
      curves: { since, from in
        cannedCurves(cards(deck.value), since: since, from: from)
      },
      notes: { query, type in
        let now = clock()
        let notes = deck.value
        let queued = candidates(notes, at: now)
        return notes
          .filter { $0.matches(query) && (type == nil || $0.type == type) }
          .map { withNext($0, queued, at: now) }
      },
      addNote: { draft in
        if draft.type == .station { throw stationRefused }
        let now = clock()
        let directions =
          draft.directions.isEmpty && draft.type == .basic
          ? [Direction(prompt: ["front"], answer: ["back"])] : draft.directions
        let note = Note(
          id: UUID(),
          type: draft.type,
          fields: draft.fields.filter { !$0.value.isEmpty },
          cards: directions.map { Note.Card(id: UUID(), prompt: $0.prompt, answer: $0.answer, due: now) },
          createdAt: now,
          updatedAt: now
        )
        return deck.withValue { notes in
          notes.insert(note, at: 0)
          return withNext(note, candidates(notes, at: now), at: now)
        }
      },
      // Ignores `draft.type`: a note's type is fixed at creation, as on the server.
      updateNote: { id, draft in
        let now = clock()
        return try deck.withValue { notes in
          guard let index = notes.firstIndex(where: { $0.id == id }) else { throw notFound }
          if notes[index].type == .station { throw stationRefused }
          let kept = notes[index].cards
          notes[index].fields = notes[index].fields.merging(draft.fields) { $1 }.filter { !$0.value.isEmpty }
          notes[index].cards = draft.directions.map { direction in
            kept.first { $0.direction == direction }
              ?? Note.Card(id: UUID(), prompt: direction.prompt, answer: direction.answer, due: now)
          }
          notes[index].updatedAt = now
          return withNext(notes[index], candidates(notes, at: now), at: now)
        }
      },
      deleteNote: { id in
        deck.withValue { $0.removeAll { $0.id == id } }
      },
      // The one network map the mock knows, for the networks its place and map cards name (specs 051, 052).
      networkMap: { id in
        guard
          cards(deck.value).contains(where: { $0.transit?.place?.networkId == id || $0.transit?.map?.zoom?.networkId == id })
        else { throw notFound }
        return .parisFixture
      },
      // The API's three maps (spec 056).
      areaMap: { id in
        guard let map = AreaMap.fixture(id) else { throw notFound }
        return map
      },
      sendActivity: { _ in },
      listTokens: { tokens.value },
      createToken: { name, expiresInDays in
        try tokens.withValue { tokens in
          guard tokens.count < PersonalToken.maxCount else {
            throw APIError(statusCode: 422, message: "At most 20 access tokens: revoke one first")
          }
          let id = UUID()
          let created = PersonalToken(
            id: id, name: name, createdAt: now,
            expiresAt: expiresInDays.map { now.addingTimeInterval(Double($0) * 86_400) }
          )
          tokens.insert(created, at: 0)
          var reply = created
          reply.token = "lc_pat_mock" + id.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
          return reply
        }
      },
      revokeToken: { id in
        try tokens.withValue { tokens in
          guard tokens.contains(where: { $0.id == id }) else { throw notFound }
          tokens.removeAll { $0.id == id }
        }
      },
      isConfigured: { true },
      baseURL: { InMemoryAuth.baseURL }
    )
  }
}

extension APIClient {
  /// A `LA_CARTE_API=mock*` deck with spec 021's ladder seeded from the launch environment: the first
  /// `LA_CARTE_STARTED` cards are started reviews (served first), the first `LA_CARTE_AT_RISK` of them are at risk,
  /// `LA_CARTE_MILESTONE` (15) is the step size and `LA_CARTE_NEW_TODAY` (0) the new cards already introduced today.
  /// `LA_CARTE_DUE_IN=<s>` (spec 040): every card is a started review due `s` seconds after `now` (negative = already
  /// due), and the deck follows the real clock, so a card comes due while the app runs.
  /// `LA_CARTE_RELEARN_IN=<s>` (spec 048): the same, but every card is `relearning`, last reviewed 10 min before its
  /// due, so it is served `learningLead` early.
  static func inMemory(
    notes: [Note], environment: [String: String], now: Date = Date(), held: Set<Card.ID> = []
  ) -> APIClient {
    func count(_ key: String) -> Int? { environment[key].flatMap { Int($0) } }
    var notes = notes
    var started: [Card.ID] = []
    let startedCount = count("LA_CARTE_STARTED") ?? 0
    for noteIndex in notes.indices {
      for cardIndex in notes[noteIndex].cards.indices where started.count < startedCount {
        notes[noteIndex].cards[cardIndex].state = .review
        notes[noteIndex].cards[cardIndex].lastReview = now.addingTimeInterval(-2 * 86_400)
        started.append(notes[noteIndex].cards[cardIndex].id)
      }
    }
    let dueIn = environment["LA_CARTE_DUE_IN"].flatMap { TimeInterval($0) }
    let relearnIn = environment["LA_CARTE_RELEARN_IN"].flatMap { TimeInterval($0) }
    if let seconds = relearnIn ?? dueIn {
      let due = now.addingTimeInterval(seconds)
      for noteIndex in notes.indices {
        for cardIndex in notes[noteIndex].cards.indices {
          notes[noteIndex].cards[cardIndex].state = relearnIn != nil ? .relearning : .review
          notes[noteIndex].cards[cardIndex].due = due
          notes[noteIndex].cards[cardIndex].lastReview = relearnIn != nil ? due - 600 : now - 2 * 86_400
        }
      }
    }
    return .inMemory(
      notes: notes,
      now: now,
      atRisk: Set(started.prefix(count("LA_CARTE_AT_RISK") ?? 0)),
      milestone: count("LA_CARTE_MILESTONE") ?? 15,
      newToday: count("LA_CARTE_NEW_TODAY") ?? 0,
      held: held,
      followsClock: dueIn != nil || relearnIn != nil
    )
  }
}

/// No FSRS here (spec 035): a rated card's stability is its interval (FSRS sets it so recall is 90 % when due), at
/// least 2.5 days, so older cards keep their longer memories in the all-cards chart; the deck's first card also gets two earlier
/// reviews, so its line shows the sawtooth. Ordered as the API: last review descending, then id.
private func cannedCurves(_ cards: [Card], since: Date?, from: Date) -> Curves {
  let day: TimeInterval = 86_400
  let rated: [(id: Card.ID, last: Date, due: Date)] = cards.compactMap { card in
    guard let last = card.lastReview, last >= since ?? .distantPast else { return nil }
    return (card.id, last, card.due)
  }
  let reviewed = rated.sorted { $0.last != $1.last ? $0.last > $1.last : $0.id.uuidString < $1.id.uuidString }
  return Curves(
    decay: 0.1542,
    cards: reviewed.map { card in
      var reviews = [CurveReview(reviewedAt: card.last, rating: .good)]
      if card.id == cards.first?.id {
        let first = card.last - 9 * day
        let second = card.last - 4 * day
        reviews = [
          CurveReview(reviewedAt: first, rating: .good),
          CurveReview(reviewedAt: second, rating: .good, stabilityBefore: 2.3, lastReviewBefore: first),
          CurveReview(reviewedAt: card.last, rating: .again, stabilityBefore: 6.2, lastReviewBefore: second),
        ]
      }
      return CardCurve(
        id: card.id, stability: max(2.5, card.due.timeIntervalSince(card.last) / day), lastReview: card.last,
        reviews: reviews.filter { $0.reviewedAt >= from }
      )
    }
  )
}

@Sendable private func cards(_ notes: [Note]) -> [Card] {
  notes.flatMap { note in note.cards.map { Card(note: note, card: $0) } }
}

/// How long a review buries the card's siblings (`SIBLING_BURY` in `api/src/la_carte_api/deck.py`).
let siblingBury: TimeInterval = 6 * 3600

/// How early a (re)learning card is served (`LEARNING_LEAD` in `api/src/la_carte_api/deck.py`, spec 048).
let learningLead: TimeInterval = 15

private let notFound = APIError(statusCode: 404, message: "Not found")

/// Station notes come only from a network import (spec 039 decision 7), as on the API.
private let stationRefused = APIError(
  statusCode: 422, message: #"{"detail":"Station notes come from a network: use add_network."}"#
)

extension Note.Card {
  /// The mock's naive scheduling: Forgot comes back in 10 minutes, any other rating in a day.
  mutating func schedule(_ rating: Rating, now: Date) {
    state = rating == .again ? .relearning : .review
    lastReview = now
    due = now.addingTimeInterval(rating == .again ? 600 : 86_400)
  }
}

extension Card {
  /// A `basic` note holding this card, with the card's id (as the API's 014 migration does).
  var basicNote: Note {
    Note(
      id: id,
      type: .basic,
      fields: ["front": front, "back": back],
      cards: [
        Note.Card(id: id, prompt: ["front"], answer: ["back"], state: state, due: due, lastReview: lastReview)
      ],
      createdAt: createdAt,
      updatedAt: updatedAt
    )
  }
}

extension Note {
  /// Same matching as the API: case-insensitive substring of any field but `photo`.
  func matches(_ query: String?) -> Bool {
    guard let query, !query.isEmpty else { return true }
    return fields.contains { $0.key != "photo" && $0.value.localizedCaseInsensitiveContains(query) }
  }
}

extension Card {
  var isLearning: Bool { state == .learning || state == .relearning }

  /// The card as `/cards` returns it: the note's data plus this direction's schedule. A station card's strip and
  /// texts come from `[Card].transitFixtures` / `.stationMapFixtures` / `.placeFixtures`, a location card's `geo` and
  /// texts from `[Card].geoFixtures`: the mock holds no network or map to build them from.
  init(note: Note, card: Note.Card) {
    func side(_ names: [String]) -> String {
      names.compactMap { note.fields[$0] }.joined(separator: "\n")
    }
    self.init(
      id: card.id,
      noteId: note.id,
      type: note.type,
      prompt: card.prompt,
      answer: card.answer,
      fields: note.fields,
      front: side(card.prompt),
      back: side(card.answer),
      state: card.state,
      due: card.due,
      lastReview: card.lastReview,
      createdAt: note.createdAt,
      updatedAt: note.updatedAt
    )
    if note.type == .station,
      let fixture = ([Card].transitFixtures + .stationMapFixtures + .placeFixtures).first(where: { $0.id == card.id })
    {
      front = fixture.front
      back = fixture.back
      transit = fixture.transit
    }
    if note.type == .location, let fixture = [Card].geoFixtures.first(where: { $0.id == card.id }) {
      front = fixture.front
      back = fixture.back
      geo = fixture.geo
    }
  }
}

extension [Card] {
  /// Sample deck used by previews and `LA_CARTE_API=mock`. Keep it stable: UI screenshots depend on it.
  public static let fixtures: [Card] = {
    let date = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01
    return [
      ("serendipity", "finding something good without looking for it"),
      ("la carte", "the menu — and the map"),
      ("ephemeral", "lasting a very short time"),
    ].enumerated().map { index, pair in
      Card(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(index + 1)")!,
        front: pair.0,
        back: pair.1,
        due: date,
        createdAt: date,
        updatedAt: date
      )
    }
  }()
}

extension [Card] {
  /// Sample deck for `LA_CARTE_API=mock-lengths` (spec 017): `fixtures` after a short, a long-question, a
  /// short-question-long-answer and a very long card. Keep it stable: UI screenshots depend on it.
  public static let lengthFixtures: [Card] = {
    let date = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01
    let samples = [
      ("la mer", "the sea"),
      (
        "Which treaty, signed in 1648, ended the Thirty Years' War and is often cited as the origin of the modern "
          + "state system?",
        "The Peace of Westphalia"
      ),
      (
        "mitochondria",
        "The organelle that produces most of the cell's energy (ATP) through cellular respiration, often called the "
          + "powerhouse of the cell."
      ),
      (
        "In 1859, Charles Darwin published On the Origin of Species, arguing that populations change over many "
          + "generations: individuals whose inherited traits suit their environment tend to survive and leave more "
          + "offspring, so those traits become more common over time. Alfred Russel Wallace had reached the same "
          + "idea on his own while working in the Malay Archipelago, and papers by both men were read together at "
          + "the Linnean Society of London the year before. Which mechanism did both of them propose to explain how "
          + "species adapt to their environment?",
        "Natural selection: heritable traits that favor survival and reproduction become more common over "
          + "successive generations."
      ),
    ]
    return samples.enumerated().map { index, pair in
      Card(
        id: UUID(uuidString: "00000000-0000-0000-0000-0000000000\(index + 21)")!,
        front: pair.0,
        back: pair.1,
        due: date,
        createdAt: date,
        updatedAt: date
      )
    } + fixtures
  }()
}

extension [Note] {
  /// Sample deck for `LA_CARTE_API=mock-notes`: `[Card].fixtures` as notes, "la carte" also asked `back → front`,
  /// and a made-up person first. Keep it stable: UI screenshots depend on it.
  public static let fixtures: [Note] = {
    let date = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01
    func id(_ suffix: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")! }
    let person = Note(
      id: id(11),
      type: .person,
      fields: [
        "photo": neutralPhoto,
        "name": "Ada Example",
        "description": "runs the bakery",
      ],
      cards: [
        Note.Card(id: id(12), prompt: ["photo"], answer: ["name", "description"], due: date),
        Note.Card(id: id(13), prompt: ["name"], answer: ["photo", "description"], due: date),
        Note.Card(id: id(15), prompt: ["description"], answer: ["photo", "name"], due: date),
      ],
      createdAt: date,
      updatedAt: date
    )
    var basics = [Card].fixtures.map(\.basicNote)
    basics[1].cards.append(Note.Card(id: id(14), prompt: ["back"], answer: ["front"], due: date))
    return [person] + basics
  }()
}

/// A generated abstract image (a circle on two flat colors, no face): fixtures never hold a real person's photo.
let neutralPhoto =
  "data:image/png;base64,"
  + "iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAIAAABt+uBvAAABn0lEQVR42u3azU1DMRQGUZfNgjqogSqohDVikSISCQmhoOT52ffvs0e"
  + "aCs562uXrk57UIAAIIIAAAggggAAigAACCCCAAAIIIAJIAuj7/bW/jYBOuaRLNRWXLKkmqhNm1ERpwpiauo63UVOn8WZqy+h4GL28fbS"
  + "VdGyNbjr2QOk6VkY/OsZARXTmjX51ADrQsQQqpTNsdKdjBlRQZ8Dovw5ABzo2QGV1+o0e6RgAFdfpMXqiA9CBzu5AhzqzQBI6j4x6dPYF"
  + "6tTZFKhfZwpISOev0Smd7YDO6uwFNKADEEAAAQQQQAABBBBAAAEEkBiQltGYDkAA5QKpGA3rAARQOlB9oxmd9e+OSR2AooBqGs3rrPwo"
  + "mugAFAtUx8hKZ83T3lDHBSjXyFbHCyjLyFzHESiYyYMmAijGyE8nAsiVyZUmFMjDKEAnFMhKKsYlE2hMKtilBNDYVbkXUHGdZKD6OplA"
  + "EjppQCo6OUBCOglAWjrRQHI6oUCKOnFAojpBQLo6EUDSOu5A6jq+QAvoOAKtoeMFtIyOC9BKOvZAi+ncugL873Jpn08t5wAAAABJRU5E"
  + "rkJggg=="

extension [Note] {
  /// Sample deck for `LA_CARTE_API=mock-labels` (spec 028): one one-card note per deck row label, relative to `now`,
  /// in label order. The last one is reported: pass `labelFixturesReported` as `held`.
  public static func labelFixtures(now: Date, calendar: Calendar = .current) -> [Note] {
    let hour: TimeInterval = 3600
    let today = calendar.startOfDay(for: now)
    func noon(in days: Int) -> Date {
      calendar.date(byAdding: .day, value: days, to: today)!.addingTimeInterval(12 * hour)
    }
    let reviewed = now - 3 * 24 * hour
    let samples: [(front: String, state: Card.State, due: Date, lastReview: Date?)] = [
      ("in queue", .review, now - hour, reviewed),
      ("new", .new, now, nil),
      ("later today", .learning, now + hour / 2, now - hour / 6),
      ("tomorrow", .review, noon(in: 1), reviewed),
      ("in 3 days", .review, noon(in: 3), reviewed),
      ("in 2 weeks", .review, noon(in: 20), reviewed),
      ("in 4 months", .review, noon(in: 125), reviewed),
      ("reported", .review, now - hour, reviewed),
    ]
    return samples.enumerated().map { index, sample in
      Card(
        id: UUID(uuidString: "00000000-0000-0000-0000-0000000000\(index + 31)")!,
        front: sample.front,
        back: "a deck row label",
        state: sample.state,
        due: sample.due,
        lastReview: sample.lastReview,
        createdAt: now,
        updatedAt: now
      ).basicNote
    }
  }

  /// The reported card of `labelFixtures`.
  public static let labelFixturesReported = UUID(uuidString: "00000000-0000-0000-0000-000000000038")!
}

extension PersonalToken {
  /// The server's cap on live personal access tokens per user, the widget's included (`MAX_PATS`).
  static let maxCount = 20
}

extension [PersonalToken] {
  /// The mock's tokens (spec 030d decision 5), newest first: the widget's, one never used, one about to expire, one
  /// that never expires.
  static func fixtures(now: Date) -> Self {
    func id(_ suffix: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")! }
    let day: TimeInterval = 86_400
    return [
      PersonalToken(id: id(51), name: "Widget", scope: "stats", createdAt: now - day, lastUsedAt: now - 3600),
      PersonalToken(id: id(52), name: "laptop script", createdAt: now - 2 * day, expiresAt: now + 88 * day),
      PersonalToken(
        id: id(53), name: "CI", createdAt: now - 85 * day, expiresAt: now + 5 * day, lastUsedAt: now - 2 * day
      ),
      PersonalToken(id: id(54), name: "Claude Desktop", createdAt: now - 120 * day, lastUsedAt: now - 3 * 3600),
    ]
  }
}
