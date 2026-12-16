import Foundation

/// One direction (`prompt` → `answer` fields) of a note, as `/cards` returns it; scheduling (FSRS) is server-side.
public struct Card: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var noteId: UUID
  public var type: NoteType
  public var prompt: [String]
  public var answer: [String]
  /// The whole note's fields, not only the ones this card shows.
  public var fields: [String: String]
  public var front: String
  public var back: String
  public var state: State
  public var due: Date
  public var lastReview: Date?
  public var createdAt: Date
  public var updatedAt: Date
  /// What a `station` card's strip shows, built by the server (spec 039); nil for other types.
  public var transit: Transit?
  /// What a `location` card asks on its map (spec 056); nil for other types.
  public var geo: Geo?

  public enum State: String, Codable, Sendable {
    case new, learning, review, relearning
  }

  /// Defaults describe a `basic` note's `front → back` card whose note shares the card's id (014 migration).
  public init(
    id: UUID,
    noteId: UUID? = nil,
    type: NoteType = .basic,
    prompt: [String] = ["front"],
    answer: [String] = ["back"],
    fields: [String: String]? = nil,
    front: String,
    back: String,
    state: State = .new,
    due: Date,
    lastReview: Date? = nil,
    createdAt: Date,
    updatedAt: Date,
    transit: Transit? = nil,
    geo: Geo? = nil
  ) {
    self.id = id
    self.noteId = noteId ?? id
    self.type = type
    self.prompt = prompt
    self.answer = answer
    self.fields = fields ?? ["front": front, "back": back]
    self.front = front
    self.back = back
    self.state = state
    self.due = due
    self.lastReview = lastReview
    self.createdAt = createdAt
    self.updatedAt = updatedAt
    self.transit = transit
    self.geo = geo
  }

  /// Tolerates a server older than notes (spec 014a): the missing keys get the `init` defaults.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    try self.init(
      id: container.decode(UUID.self, forKey: .id),
      noteId: container.decodeIfPresent(UUID.self, forKey: .noteId),
      type: container.decodeIfPresent(NoteType.self, forKey: .type) ?? .basic,
      prompt: container.decodeIfPresent([String].self, forKey: .prompt) ?? ["front"],
      answer: container.decodeIfPresent([String].self, forKey: .answer) ?? ["back"],
      fields: container.decodeIfPresent([String: String].self, forKey: .fields),
      front: container.decode(String.self, forKey: .front),
      back: container.decode(String.self, forKey: .back),
      state: container.decode(State.self, forKey: .state),
      due: container.decode(Date.self, forKey: .due),
      lastReview: container.decodeIfPresent(Date.self, forKey: .lastReview),
      createdAt: container.decode(Date.self, forKey: .createdAt),
      updatedAt: container.decode(Date.self, forKey: .updatedAt),
      transit: container.decodeIfPresent(Transit.self, forKey: .transit),
      geo: container.decodeIfPresent(Geo.self, forKey: .geo)
    )
  }
}

/// The API's fixed set of note types (spec 014); `fields` lists each type's fields in display order.
public enum NoteType: String, Codable, CaseIterable, Sendable {
  case basic, person
  /// One station of a transit network (spec 039): made by the server from the network, never edited in the app.
  case station
  /// A place on one of the server's maps (spec 056): added by agents, shown read-only in the app.
  case location

  public var fields: [String] {
    switch self {
    case .basic: ["front", "back"]
    case .person: ["photo", "name", "description"]
    case .station: ["name", "network"]
    case .location: ["name", "position", "map"]
    }
  }
}

/// What a `location` card asks (spec 056 "API changes"): place `lat`/`lon` on `map` (angle `place`) or name the place
/// marked there (angle `name`), starting from `start`. The map itself comes once per `version` from
/// `APIClient.areaMap(map)`.
public struct Geo: Codable, Equatable, Sendable {
  public var angle: Angle
  public var map: String
  public var version: String
  public var lat: Double
  public var lon: Double
  public var start: GeoStart

  public enum Angle: String, Codable, Sendable {
    case place, name
  }

  public init(angle: Angle, map: String, version: String, lat: Double, lon: Double, start: GeoStart) {
    self.angle = angle
    self.map = map
    self.version = version
    self.lat = lat
    self.lon = lon
    self.start = start
  }

  /// A map id as the app shows it: "France" (spec 056 decision 14).
  public static func mapName(_ id: String) -> String {
    switch id {
    case "paris": "Paris"
    case "france": "France"
    case "world": "World"
    default: id.capitalized
    }
  }
}

/// A location card's first view, in its map's units: centred on (`x`, `y`), `halfWidth` units to the frame's nearer
/// edges (spec 056 decision 7).
public struct GeoStart: Codable, Equatable, Sendable {
  public var x: Double
  public var y: Double
  public var halfWidth: Double

  public init(x: Double, y: Double, halfWidth: Double) {
    self.x = x
    self.y = y
    self.halfWidth = halfWidth
  }
}

/// One of the server's fixed maps as `GET /maps/{id}` draws it (spec 056 decision 4): equirectangular around
/// (`lat0`, `lon0`), `degPerUnit` degrees per unit, `x` east, `y` down. Polygons are rings of flat x, y (first outer,
/// even-odd); polylines are flat x, y.
public struct AreaMap: Codable, Equatable, Sendable {
  public var id: String
  public var version: String
  public var name: String
  public var lat0: Double
  public var lon0: Double
  public var degPerUnit: Double
  public var maxZoom: Double
  public var startKm: Double
  /// A pin this close to the answer is "Right"; up to `closeKm`, "Close".
  public var rightKm: Double
  public var closeKm: Double
  public var land: [[[Double]]]
  public var water: [[[Double]]]
  public var rivers: [[Double]]
  public var borders: [[Double]]
  public var parks: [[[Double]]]
  public var roads: [[Double]]
  public var tracks: [AreaTrack]
  /// Every line in `tracks`, network order (Paris); else empty.
  public var lines: [TransitLine]
  public var attribution: String
}

/// A piece of track on an area map, its `lines` side by side (049's rule).
public struct AreaTrack: Codable, Equatable, Sendable {
  public var lines: [String]
  public var points: [Double]

  public init(lines: [String], points: [Double]) {
    self.lines = lines
    self.points = points
  }
}

/// A `station` card's strip (spec 039 decision 9): a `neighbours` card shows `stops` along `line` with `stops[hidden]`
/// as "?" and the path's termini `from` (top) / `to` (bottom), nil when that terminus is itself a stop; a `lines`
/// card asks for the station's `lines`. On a network with map data both are asked on a `map` (spec 049), and a `place`
/// card asks to find the station on the whole network's map (spec 051).
public struct Transit: Codable, Equatable, Sendable {
  public var angle: Angle
  public var network: String
  public var line: TransitLine?
  public var stops: [String]
  public var hidden: Int?
  public var from: String?
  public var to: String?
  public var lines: [TransitLine]
  /// Angle `map` only; absent from servers before spec 049.
  public var map: TransitMap?
  /// Angle `place` only; absent from servers before spec 051.
  public var place: TransitPlace?

  public enum Angle: String, Codable, Sendable {
    case neighbours, lines, map, place
  }

  public init(
    angle: Angle, network: String, line: TransitLine? = nil, stops: [String] = [], hidden: Int? = nil,
    from: String? = nil, to: String? = nil, lines: [TransitLine] = [], map: TransitMap? = nil,
    place: TransitPlace? = nil
  ) {
    self.angle = angle
    self.network = network
    self.line = line
    self.stops = stops
    self.hidden = hidden
    self.from = from
    self.to = to
    self.lines = lines
    self.map = map
    self.place = place
  }
}

/// What a `place` card asks (spec 051): find `station` on the network's map, fetched once per `version` with
/// `APIClient.networkMap(networkId)`. The card never carries the map, so it can't be framed around its answer.
public struct TransitPlace: Codable, Equatable, Sendable {
  public var networkId: UUID
  /// The map's content hash: equal versions are the same map.
  public var version: String
  public var station: String
  /// Landmarks not drawn on this card: their name would give the station away ("Louvre" on Louvre–Rivoli).
  public var hiddenPlaces: [String]

  public init(networkId: UUID, version: String, station: String, hiddenPlaces: [String] = []) {
    self.networkId = networkId
    self.version = version
    self.station = station
    self.hiddenPlaces = hiddenPlaces
  }
}

/// The whole network as `GET /networks/{id}/map` draws it (spec 051 decision 5): every station within −1…1, `x` east,
/// `y` down, with the 049 map's edges, base layers and places in the same frame.
public struct NetworkMap: Codable, Equatable, Sendable {
  public var version: String
  public var network: String
  /// Kilometres per unit, to say how far a wrong pick is.
  public var kmPerUnit: Double
  public var stations: [NetworkMapStation]
  public var edges: [TransitMap.Edge]
  /// Every line, network order.
  public var lines: [TransitLine]
  public var base: TransitMap.Base
  public var attribution: String
}

public struct NetworkMapStation: Codable, Equatable, Sendable {
  public var name: String
  public var x: Double
  public var y: Double

  public init(name: String, x: Double, y: Double) {
    self.name = name
    self.x = x
    self.y = y
  }
}

/// The small north-up map around a station that the server cuts for a map card (spec 049 "API changes"). Coordinates
/// are normalised to the window: `x` east, `y` down, the square is −1…1; outside endpoints and base shapes go beyond.
public struct TransitMap: Codable, Equatable, Sendable {
  public var ask: Ask
  /// `[0]` is the asked station, at (0, 0).
  public var stations: [Station]
  public var edges: [Edge]
  /// Every line in `edges`, network order.
  public var lines: [TransitLine]
  public var base: Base
  /// The short credit; the app shows `attribution` instead (Study menu, station view).
  public var credit: String
  /// The full notice (Study menu, station view).
  public var attribution: String
  /// `ask` station on a mapped network only; absent from servers before spec 052.
  public var zoom: TransitMapZoom?

  public enum Ask: String, Codable, Sendable {
    /// Name the ringed station.
    case station
    /// Which lines serve it: the map without lines until revealed.
    case lines
  }

  /// A dot (`inside`), or an edge's endpoint beyond the window. `name` only for the asked station and its neighbours.
  public struct Station: Codable, Equatable, Sendable {
    public var name: String?
    public var x: Double
    public var y: Double
    public var inside: Bool

    public init(name: String?, x: Double, y: Double, inside: Bool) {
      self.name = name
      self.x = x
      self.y = y
      self.inside = inside
    }
  }

  /// Two consecutive stations (`stations` indices) and the lines running between them; `points` is the track as
  /// flat x, y pairs from `a` to `b`, empty for a straight chord.
  public struct Edge: Codable, Equatable, Sendable {
    public var a: Int
    public var b: Int
    public var lines: [String]
    public var points: [Double]

    public init(a: Int, b: Int, lines: [String], points: [Double] = []) {
      self.a = a
      self.b = b
      self.lines = lines
      self.points = points
    }
  }

  /// OpenStreetMap layers, unnamed: polygons are lists of flat x, y rings (first outer, even-odd), roads flat lines.
  public struct Base: Codable, Equatable, Sendable {
    public var water: [[[Double]]]
    public var parks: [[[Double]]]
    public var roads: [[Double]]
    public var places: [Place]
  }

  /// A landmark label.
  public struct Place: Codable, Equatable, Sendable {
    public var name: String
    public var x: Double
    public var y: Double
  }

  /// The asked station's lines on this map (edges leaving it), in `lines` order.
  public var stationLines: [TransitLine] {
    let own = Set(edges.filter { $0.a == 0 || $0.b == 0 }.flatMap(\.lines))
    return lines.filter { own.contains($0.line) }
  }
}

/// Where a station map card sits on its network's map (spec 052), so the card can be drawn zoomable on the
/// `NetworkMap` of `version`, started on its own window.
public struct TransitMapZoom: Codable, Equatable, Sendable {
  public var networkId: UUID
  public var version: String
  /// The window's half-width, in network map units.
  public var halfWidth: Double
  /// Landmarks not drawn on this card (as `TransitPlace.hiddenPlaces`).
  public var hiddenPlaces: [String]

  public init(networkId: UUID, version: String, halfWidth: Double, hiddenPlaces: [String] = []) {
    self.networkId = networkId
    self.version = version
    self.halfWidth = halfWidth
    self.hiddenPlaces = hiddenPlaces
  }
}

/// A metro line as the data names and colours it (`#RRGGBB`): content, drawn unaltered in every theme.
public struct TransitLine: Codable, Hashable, Sendable {
  public var line: String
  public var color: String
  public var textColor: String

  public init(line: String, color: String, textColor: String) {
    self.line = line
    self.color = color
    self.textColor = textColor
  }
}

/// A review's answer: the rescheduled card and how long the server took (its `Server-Timing` `app` metric, spec 037).
public struct Reviewed: Equatable, Sendable {
  public var card: Card
  public var serverMs: Int?

  public init(card: Card, serverMs: Int? = nil) {
    self.card = card
    self.serverMs = serverMs
  }

  /// A `POST` or `PUT /cards/{id}/review` answer: the card in the body, the server's time in `Server-Timing`.
  init(_ answer: (data: Data, response: HTTPURLResponse?)) throws {
    self.init(
      card: try JSONDecoder.api.decode(Card.self, from: answer.data),
      serverMs: Self.serverMs(serverTiming: answer.response?.value(forHTTPHeaderField: "Server-Timing"))
    )
  }

  /// The `app` metric's `dur` of a `Server-Timing` header, rounded to whole ms; nil when absent or unparsable.
  static func serverMs(serverTiming header: String?) -> Int? {
    guard let header else { return nil }
    for metric in header.split(separator: ",") {
      let parts = metric.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
      guard parts.first == "app" else { continue }
      let duration = parts.dropFirst().first { $0.hasPrefix("dur=") }?.dropFirst(4)
      return duration.flatMap { Double($0) }.flatMap { Int(exactly: $0.rounded()) }
    }
    return nil
  }
}

/// Which fields a card shows as the question (`prompt`) and which ones it asks to recall (`answer`).
public struct Direction: Codable, Hashable, Sendable {
  public var prompt: [String]
  public var answer: [String]

  public init(prompt: [String], answer: [String]) {
    self.prompt = prompt
    self.answer = answer
  }
}

/// One thing the user knows (spec 014): named fields shared by its cards, one card per direction.
public struct Note: Codable, Equatable, Identifiable, Sendable {
  public typealias Card = NoteCard

  public var id: UUID
  public var type: NoteType
  public var fields: [String: String]
  public var cards: [Card]
  /// The card Study serves first and when (spec 028); `nil` when every card is held by a report.
  public var next: Next?
  /// The station's network and lines, for a `station` note (spec 039); nil for other types.
  public var station: Station?
  public var createdAt: Date
  public var updatedAt: Date

  /// What the app reads of `NoteRead.station`; its position and neighbours aren't drawn in v1.
  public struct Station: Codable, Equatable, Sendable {
    public var network: String
    public var lines: [TransitLine]
    /// The data's credit line ("Contains data from …"), shown with the station.
    public var attribution: String

    public init(network: String, lines: [TransitLine], attribution: String) {
      self.network = network
      self.lines = lines
      self.attribution = attribution
    }
  }

  /// The server's pick of the note's next card in the study queue.
  public struct Next: Codable, Equatable, Sendable {
    public var cardId: UUID
    public var readyAt: Date

    public init(cardId: UUID, readyAt: Date) {
      self.cardId = cardId
      self.readyAt = readyAt
    }
  }

  public init(
    id: UUID,
    type: NoteType,
    fields: [String: String],
    cards: [Card],
    next: Next? = nil,
    station: Station? = nil,
    createdAt: Date,
    updatedAt: Date
  ) {
    self.id = id
    self.type = type
    self.fields = fields
    self.cards = cards
    self.next = next
    self.station = station
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }

  /// `next: null` means reported. A server older than spec 028 sends no `next` key: the earliest-due card stands in,
  /// since a decoded `nil` would read as reported.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let cards = try container.decode([Card].self, forKey: .cards)
    let next =
      container.contains(.next)
      ? try container.decodeIfPresent(Next.self, forKey: .next)
      : cards.min { $0.due < $1.due }.map { Next(cardId: $0.id, readyAt: $0.due) }
    try self.init(
      id: container.decode(UUID.self, forKey: .id),
      type: container.decode(NoteType.self, forKey: .type),
      fields: container.decode([String: String].self, forKey: .fields),
      cards: cards,
      next: next,
      station: container.decodeIfPresent(Station.self, forKey: .station),
      createdAt: container.decode(Date.self, forKey: .createdAt),
      updatedAt: container.decode(Date.self, forKey: .updatedAt)
    )
  }
}

/// A card as nested in a `Note`: its direction and its own schedule. Spelled `Note.Card`.
public struct NoteCard: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var prompt: [String]
  public var answer: [String]
  public var state: Card.State
  public var due: Date
  public var lastReview: Date?

  public var direction: Direction { Direction(prompt: prompt, answer: answer) }

  public init(
    id: UUID,
    prompt: [String],
    answer: [String],
    state: Card.State = .new,
    due: Date,
    lastReview: Date? = nil
  ) {
    self.id = id
    self.prompt = prompt
    self.answer = answer
    self.state = state
    self.due = due
    self.lastReview = lastReview
  }
}

/// What the note editor saves: `POST /notes` sends it whole, `PATCH /notes/{id}` sends its fields and directions.
public struct NoteDraft: Encodable, Equatable, Sendable {
  public var type: NoteType
  public var fields: [String: String]
  public var directions: [Direction]

  public init(type: NoteType, fields: [String: String], directions: [Direction]) {
    self.type = type
    self.fields = fields
    self.directions = directions
  }
}

public enum Rating: String, Codable, CaseIterable, Sendable {
  case again, hard, good, easy
}

/// Why a card was reported (spec 015). `brokenPhoto` is filed by the app only, never offered in the menu.
public enum ReportReason: String, Codable, CaseIterable, Sendable {
  case wrong, drop, doubt, rephrase, other
  case brokenPhoto = "broken_photo"
}

/// The deck's counts and study history, as `/stats` returns them for the device's time zone (specs 007, 024).
public struct DeckStats: Equatable, Sendable {
  public var total: Int
  public var due: Int
  public var new: Int
  public var reviewedToday: Int
  /// When the next card that isn't due yet becomes due; `nil` if there is none.
  public var nextDue: Date?
  /// Days in the current run, frozen days included, ending today or yesterday (spec 024 decision 4).
  public var streak: Int
  /// New cards introduced today and the size of a batch of new cards (spec 021).
  public var newToday: Int
  public var milestone: Int
  /// The never-reviewed cards among `due`.
  public var dueNew: Int
  /// The day's ladder steps "At risk" and "Reviews" (spec 021 decision 5); a total of 0 = no such step today.
  public var atRiskTotal: Int
  public var atRiskDone: Int
  public var reviewsTotal: Int
  public var reviewsDone: Int
  /// One letter per local day from `historyStart` to today: `s` studied, `f` frozen, `m` missed, `p` today not yet
  /// studied.
  public var history: String
  /// Local midnights in the device's time zone (`yyyy-MM-dd` on the wire).
  public var historyStart: Date
  public var streakStart: Date?

  /// The history defaults describe a deck with no reviews whose today is unknown; only the widget's grid reads them.
  public init(
    total: Int,
    due: Int,
    new: Int,
    reviewedToday: Int,
    nextDue: Date?,
    streak: Int = 0,
    newToday: Int = 0,
    milestone: Int = 15,
    dueNew: Int = 0,
    atRiskTotal: Int = 0,
    atRiskDone: Int = 0,
    reviewsTotal: Int = 0,
    reviewsDone: Int = 0,
    history: String = "p",
    historyStart: Date = .distantPast,
    streakStart: Date? = nil
  ) {
    self.total = total
    self.due = due
    self.new = new
    self.reviewedToday = reviewedToday
    self.nextDue = nextDue
    self.streak = streak
    self.newToday = newToday
    self.milestone = milestone
    self.dueNew = dueNew
    self.atRiskTotal = atRiskTotal
    self.atRiskDone = atRiskDone
    self.reviewsTotal = reviewsTotal
    self.reviewsDone = reviewsDone
    self.history = history
    self.historyStart = historyStart
    self.streakStart = streakStart
  }

  /// Calendar days in the device's time zone, in the Gregorian calendar whatever the user's calendar setting.
  public static var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    return calendar
  }
}

extension DeckStats: Codable {
  enum CodingKeys: String, CodingKey {
    case total, due, new, reviewedToday, nextDue, streak, newToday, milestone, dueNew, history, historyStart
    case streakStart, atRiskTotal, atRiskDone, reviewsTotal, reviewsDone
  }

  /// The dates are `yyyy-MM-dd` days. A missing ladder count reads as 0 (`milestone` as 15), spec 021's defaults,
  /// so an older server still decodes.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    try self.init(
      total: container.decode(Int.self, forKey: .total),
      due: container.decode(Int.self, forKey: .due),
      new: container.decode(Int.self, forKey: .new),
      reviewedToday: container.decode(Int.self, forKey: .reviewedToday),
      nextDue: container.decodeIfPresent(Date.self, forKey: .nextDue),
      streak: container.decode(Int.self, forKey: .streak),
      newToday: container.decodeIfPresent(Int.self, forKey: .newToday) ?? 0,
      milestone: container.decodeIfPresent(Int.self, forKey: .milestone) ?? 15,
      dueNew: container.decodeIfPresent(Int.self, forKey: .dueNew) ?? 0,
      atRiskTotal: container.decodeIfPresent(Int.self, forKey: .atRiskTotal) ?? 0,
      atRiskDone: container.decodeIfPresent(Int.self, forKey: .atRiskDone) ?? 0,
      reviewsTotal: container.decodeIfPresent(Int.self, forKey: .reviewsTotal) ?? 0,
      reviewsDone: container.decodeIfPresent(Int.self, forKey: .reviewsDone) ?? 0,
      history: container.decode(String.self, forKey: .history),
      historyStart: Self.day(container.decode(String.self, forKey: .historyStart), forKey: .historyStart, in: container),
      streakStart: container.decodeIfPresent(String.self, forKey: .streakStart).map {
        try Self.day($0, forKey: .streakStart, in: container)
      }
    )
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(total, forKey: .total)
    try container.encode(due, forKey: .due)
    try container.encode(new, forKey: .new)
    try container.encode(reviewedToday, forKey: .reviewedToday)
    try container.encodeIfPresent(nextDue, forKey: .nextDue)
    try container.encode(streak, forKey: .streak)
    try container.encode(newToday, forKey: .newToday)
    try container.encode(milestone, forKey: .milestone)
    try container.encode(dueNew, forKey: .dueNew)
    try container.encode(atRiskTotal, forKey: .atRiskTotal)
    try container.encode(atRiskDone, forKey: .atRiskDone)
    try container.encode(reviewsTotal, forKey: .reviewsTotal)
    try container.encode(reviewsDone, forKey: .reviewsDone)
    try container.encode(history, forKey: .history)
    try container.encode(Self.dayString(historyStart), forKey: .historyStart)
    try container.encodeIfPresent(streakStart.map(Self.dayString), forKey: .streakStart)
  }

  private static func day(
    _ string: String, forKey key: CodingKeys, in container: KeyedDecodingContainer<CodingKeys>
  ) throws -> Date {
    let parts = string.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    else {
      throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "Invalid day: \(string)")
    }
    return date
  }

  private static func dayString(_ date: Date) -> String {
    let day = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
  }
}

/// `GET /cards/curves` (spec 035): the memory state of reviewed cards, most recently reviewed first, so the app can
/// draw each card's retrievability over time. `decay` is the scheduler's FSRS `w[20]`.
public struct Curves: Codable, Equatable, Sendable {
  public var decay: Double
  public var cards: [CardCurve]

  public init(decay: Double, cards: [CardCurve]) {
    self.decay = decay
    self.cards = cards
  }
}

/// One reviewed card's current stability and its reviews (ascending) in the requested window. No card text.
public struct CardCurve: Codable, Equatable, Identifiable, Sendable {
  public var id: Card.ID
  public var stability: Double
  public var lastReview: Date
  public var reviews: [CurveReview]

  public init(id: Card.ID, stability: Double, lastReview: Date, reviews: [CurveReview]) {
    self.id = id
    self.stability = stability
    self.lastReview = lastReview
    self.reviews = reviews
  }
}

/// A review and the memory state just before it: nil when the card was new or the row predates spec 021.
public struct CurveReview: Codable, Equatable, Sendable {
  public var reviewedAt: Date
  public var rating: Rating
  public var stabilityBefore: Double?
  public var lastReviewBefore: Date?

  public init(reviewedAt: Date, rating: Rating, stabilityBefore: Double? = nil, lastReviewBefore: Date? = nil) {
    self.reviewedAt = reviewedAt
    self.rating = rating
    self.stabilityBefore = stabilityBefore
    self.lastReviewBefore = lastReviewBefore
  }
}
