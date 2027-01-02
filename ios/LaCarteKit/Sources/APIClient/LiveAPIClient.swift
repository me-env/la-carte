import Dependencies
import Foundation

extension APIClient: DependencyKey {
  /// Info.plist key of the app and the widget carrying the build setting `LA_CARTE_DEFAULT_API_URL` (spec 030c).
  static let defaultURLKey = "LaCarteDefaultAPIURL"

  /// Seconds without data before an app request gives up: a stalled network reaches the offline screen in seconds,
  /// not after URLSession's 60 s default (spec 067 decision 2).
  public static let requestTimeout: TimeInterval = 10

  /// Launch environment (set by UI tests, or in the Xcode scheme):
  /// - `LA_CARTE_API=mock`      → in-memory deck seeded with `[Card].fixtures` (deterministic screenshots)
  /// - `LA_CARTE_API=mock-notes` → in-memory deck seeded with `[Note].fixtures` (several directions, a person)
  /// - `LA_CARTE_API=mock-lengths` → `[Card].lengthFixtures` (short, long and very long cards first, spec 017)
  /// - `LA_CARTE_API=mock-labels` → `[Note].labelFixtures`, one row per deck label relative to launch (spec 028)
  /// - `LA_CARTE_API=mock-transit` → `[Note].transitFixtures`, Paris metro station cards (spec 039)
  /// - `LA_CARTE_API=mock-station-map` → `[Note].placeFixtures` (spec 051) then `[Note].stationMapFixtures`, Paris map
  ///   cards (spec 049)
  /// - `LA_CARTE_API=mock-geo` → `[Note].geoFixtures`, location cards on the France, Paris and World maps (spec 056)
  /// - `LA_CARTE_STARTED`, `LA_CARTE_AT_RISK`, `LA_CARTE_MILESTONE`, `LA_CARTE_NEW_TODAY` → a mock's daily ladder
  ///   (spec 021, see `inMemory(notes:environment:now:)`)
  /// - `LA_CARTE_AUTH=signed-out|not-allowed` → a mock deck behind a mock sign-in (`AuthClient.inMemory`)
  /// - `LA_CARTE_DUE_IN=<s>` → every mock card due `s` seconds after launch, by the real clock (spec 040)
  /// - `LA_CARTE_LATENCY_MS=<ms>` → the mock's queue, stats, review, report, network and area map calls wait that long
  ///   first (specs 040, 051, 056)
  /// - `LA_CARTE_API_URL=…`     → base URL of the API, wins over the build's default
  /// - `LA_CARTE_API_TOKEN=…`   → bearer token, wins over the session
  public static var liveValue: APIClient {
    live(environment: ProcessInfo.processInfo.environment)
  }

  /// The widget extension's client: it has no session, only its own `stats` token (spec 030c decision 6).
  public static var widgetValue: APIClient {
    let environment = ProcessInfo.processInfo.environment
    return .live(
      baseURL: { serverURL(environment: environment) },
      credentials: .fixed { widgetToken(environment: environment, widgetToken: .widgetToken, legacy: .apiToken) },
      trace: nil
    )
  }

  static func live(environment: [String: String]) -> APIClient {
    var client: APIClient
    switch mockMode(environment) {
    case "mock": client = .inMemory(notes: [Card].fixtures.map(\.basicNote), environment: environment)
    case "mock-notes": client = .inMemory(notes: .fixtures, environment: environment)
    case "mock-transit": client = .inMemory(notes: .transitFixtures, environment: environment)
    case "mock-station-map": client = .inMemory(notes: .placeFixtures + .stationMapFixtures, environment: environment)
    case "mock-geo": client = .inMemory(notes: .geoFixtures, environment: environment)
    case "mock-lengths": client = .inMemory(notes: [Card].lengthFixtures.map(\.basicNote), environment: environment)
    case "mock-labels":
      let now = Date()
      client = .inMemory(
        notes: .labelFixtures(now: now), environment: environment, now: now, held: [[Note].labelFixturesReported]
      )
    default:
      return .live(environment: environment, baseURL: { serverURL(environment: environment) })
    }
    client.isConfigured = { InMemoryAuth.isSignedIn.value }
    #if DEBUG
      // `-rerateFails <n>`: the first n re-rates fail as offline, so QA can see the failure (spec 038).
      let rerateFailures = LockIsolated(UserDefaults.standard.integer(forKey: "rerateFails"))
      client.rerate = { [rerate = client.rerate] id, rating, reviewedAt in
        let fails = rerateFailures.withValue { remaining in
          defer { remaining -= 1 }
          return remaining > 0
        }
        if fails { throw URLError(.notConnectedToInternet) }
        return try await rerate(id, rating, reviewedAt)
      }
      // `-mapFails <n>`: the first n network or area maps fail as offline, so QA can see the map's error (specs 051,
      // 056).
      let mapFailures = LockIsolated(UserDefaults.standard.integer(forKey: "mapFails"))
      @Sendable func mapFails() -> Bool {
        mapFailures.withValue { remaining in
          defer { remaining -= 1 }
          return remaining > 0
        }
      }
      client.networkMap = { [networkMap = client.networkMap] id in
        if mapFails() { throw URLError(.notConnectedToInternet) }
        return try await networkMap(id)
      }
      client.areaMap = { [areaMap = client.areaMap] id in
        if mapFails() { throw URLError(.notConnectedToInternet) }
        return try await areaMap(id)
      }
      if let milliseconds = environment["LA_CARTE_LATENCY_MS"].flatMap({ Int($0) }), milliseconds > 0 {
        client = client.delayed(by: .milliseconds(milliseconds))
      }
    #endif
    return client
  }

  /// `LA_CARTE_API`, or `mock` when only `LA_CARTE_AUTH` is set: a mock sign-in leads to the mock deck.
  static func mockMode(_ environment: [String: String]) -> String? {
    environment["LA_CARTE_API"] ?? (environment["LA_CARTE_AUTH"] == nil ? nil : "mock")
  }

  /// The app's client on `baseURL`, signed in as spec 030c decision 5 says: launch env token > session > the legacy
  /// `api-token`. Shares the process's `SessionStore`, so a refresh is never run twice. `trace` nil: requests go out
  /// untraced (the activity uploader's own client, spec 060). `timeout` nil: the session's own (the uploader's).
  public static func live(
    environment: [String: String],
    baseURL: @escaping @Sendable () -> URL?,
    load: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
      try await URLSession.shared.data(for: $0)
    },
    trace: RequestTrace? = .shared,
    timeout: TimeInterval? = requestTimeout
  ) -> APIClient {
    .live(
      baseURL: baseURL, credentials: .app(environment: environment, sessions: .live, legacy: .apiToken), load: load,
      trace: trace, timeout: timeout
    )
  }

  /// The only server the app talks to: launch env > the build's default > none (spec 030c decision 5).
  public static func serverURL(environment: [String: String]) -> URL? {
    resolvedBaseURL(
      environment: environment, buildDefault: Bundle.main.object(forInfoDictionaryKey: defaultURLKey) as? String
    )
  }

  /// Only http(s) URLs with a host count; anything else is treated as unset.
  static func resolvedBaseURL(environment: [String: String], buildDefault: String?) -> URL? {
    environment["LA_CARTE_API_URL"].flatMap(httpURL) ?? buildDefault.flatMap(httpURL)
  }

  /// The trimmed string as a URL if it is http(s) with a host, else nil.
  public static func httpURL(_ string: String) -> URL? {
    guard let url = URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines)),
      url.scheme == "http" || url.scheme == "https",
      url.host() != nil
    else { return nil }
    return url
  }

  /// The widget's token: launch env > `widget-token` > the legacy `api-token` (spec 030c decision 6).
  static func widgetToken(environment: [String: String], widgetToken: KeychainItem, legacy: KeychainItem) -> String? {
    nonEmpty(environment["LA_CARTE_API_TOKEN"])
      ?? widgetToken.load().flatMap { try? JSONDecoder().decode(WidgetToken.self, from: Data($0.utf8)).token }
      ?? nonEmpty(legacy.load())
  }

  /// A client with one fixed token source and no refresh (tests).
  static func live(
    baseURL: @escaping @Sendable () -> URL?,
    token: @escaping @Sendable () -> String?,
    load: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
      try await URLSession.shared.data(for: $0)
    },
    trace: RequestTrace? = .shared
  ) -> APIClient {
    .live(baseURL: baseURL, credentials: .fixed(token), load: load, trace: trace)
  }

  /// `baseURL` and the credentials are read on every request and every `isConfigured` check, so signing in or out
  /// applies without a relaunch. Tests replace `load` to capture requests.
  static func live(
    baseURL: @escaping @Sendable () -> URL?,
    credentials: Credentials,
    load: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
      try await URLSession.shared.data(for: $0)
    },
    trace: RequestTrace? = .shared,
    timeout: TimeInterval? = nil
  ) -> APIClient {
    let http = HTTP(baseURL: baseURL, credentials: credentials, load: load, trace: trace, timeout: timeout)
    return APIClient(
      dueCards: { limit in
        try await (http.send("GET", "cards/due", query: ["limit": "\(limit)"]) as KnownTypes<Card>).elements
      },
      upcomingCards: { at, limit in
        // Rounded up: a `next_due` cut to the second below would ask for a moment just before the card is due.
        let at = Date(timeIntervalSince1970: at.timeIntervalSince1970.rounded(.up))
        return try await http.send("GET", "cards/due", query: ["limit": "\(limit)", "at": at.formatted(.iso8601)])
      },
      updateCard: { id, front, back in
        try await http.send("PATCH", "cards/\(id)", body: ["front": front, "back": back])
      },
      review: { id, rating in
        try Reviewed(try await http.response("POST", "cards/\(id)/review", body: ["rating": rating.rawValue]))
      },
      rerate: { id, rating, reviewedAt in
        let body = [
          "rating": rating.rawValue,
          "reviewed_at": reviewedAt.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)),
        ]
        return try Reviewed(try await http.response("PUT", "cards/\(id)/review", body: body))
      },
      reportCard: { id, reason, comment in
        _ = try await http.data("POST", "cards/\(id)/report", body: ReportBody(reason: reason, comment: comment))
      },
      sendFeedback: { message in
        _ = try await http.data("POST", "feedback", body: ["message": message])
      },
      stats: {
        try await http.send("GET", "stats", query: ["tz": TimeZone.current.identifier])
      },
      curves: { since, from in
        var parameters = ["from": from.formatted(.iso8601)]
        parameters["since"] = since?.formatted(.iso8601)
        return try await http.send("GET", "cards/curves", query: parameters)
      },
      notes: { query, type in
        // 500 is the API max: the deck list must not be silently cut at the default 100.
        var parameters = ["limit": "500"]
        parameters["query"] = query
        parameters["type"] = type?.rawValue
        return try await (http.send("GET", "notes", query: parameters) as KnownTypes<Note>).elements
      },
      addNote: { draft in
        try await http.send("POST", "notes", body: draft)
      },
      updateNote: { id, draft in
        try await http.send("PATCH", "notes/\(id)", body: NoteUpdate(draft))
      },
      deleteNote: { id in
        _ = try await http.data("DELETE", "notes/\(id)")
      },
      networkMap: { id in
        try await http.send("GET", "networks/\(id)/map")
      },
      areaMap: { id in
        try await http.send("GET", "maps/\(id)")
      },
      sendActivity: { events in
        _ = try await http.data("POST", "activity", body: ["events": events])
      },
      listTokens: {
        try await http.send("GET", "me/tokens")
      },
      createToken: { name, expiresInDays in
        try await http.send("POST", "me/tokens", body: TokenBody(name: name, expiresInDays: expiresInDays))
      },
      revokeToken: { id in
        _ = try await http.data("DELETE", "me/tokens/\(id)")
      },
      isConfigured: {
        baseURL().map(credentials.exist) ?? false
      },
      baseURL: baseURL
    )
  }
}

public struct APIError: Error, Equatable {
  public var statusCode: Int
  public var message: String

  /// The server refused the token (or its absence).
  public var isUnauthorized: Bool { statusCode == 401 || statusCode == 403 }

  /// The API's `TooManyTokens` 422 ("At most 20 access tokens: revoke one first"), not a validation 422.
  public var isTooManyTokens: Bool {
    statusCode == 422 && message.contains("access tokens: revoke one first")
  }
}

/// `PATCH /notes/{id}` body: the type is fixed at creation, and fields are merged key by key on the server,
/// so every field of the type is sent for a cleared one to be cleared.
private struct NoteUpdate: Encodable {
  var fields: [String: String]
  var directions: [Direction]

  init(_ draft: NoteDraft) {
    fields = Dictionary(uniqueKeysWithValues: draft.type.fields.map { ($0, draft.fields[$0] ?? "") })
    directions = draft.directions
  }
}

/// `POST /cards/{id}/report` body: a nil comment is left out, not sent as null.
private struct ReportBody: Encodable {
  var reason: ReportReason
  var comment: String?
}

/// `POST /me/tokens` body: always the `deck` scope, and `expires_in_days` sent as `null` for a token that never
/// expires.
private struct TokenBody: Encodable {
  var name: String
  var expiresInDays: Int?

  enum CodingKeys: String, CodingKey {
    case name, scope
    case expiresInDays = "expires_in_days"
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(name, forKey: .name)
    try container.encode("deck", forKey: .scope)
    try container.encode(expiresInDays, forKey: .expiresInDays)
  }
}

struct HTTP: Sendable {
  let baseURL: @Sendable () -> URL?
  let credentials: Credentials
  let load: @Sendable (URLRequest) async throws -> (Data, URLResponse)
  let trace: RequestTrace?
  /// The request's idle timeout; nil keeps the session's.
  let timeout: TimeInterval?

  func send<Response: Decodable>(
    _ method: String,
    _ path: String,
    query: [String: String] = [:],
    body: (any Encodable)? = nil
  ) async throws -> Response {
    let data = try await data(method, path, query: query, body: body)
    return try JSONDecoder.api.decode(Response.self, from: data)
  }

  func data(
    _ method: String,
    _ path: String,
    query: [String: String] = [:],
    body: (any Encodable)? = nil
  ) async throws -> Data {
    try await response(method, path, query: query, body: body).data
  }

  /// The body of a 2xx answer with its HTTP response, for the callers that read a header.
  func response(
    _ method: String,
    _ path: String,
    query: [String: String] = [:],
    body: (any Encodable)? = nil
  ) async throws -> (data: Data, response: HTTPURLResponse?) {
    guard let baseURL = baseURL() else { throw URLError(.unsupportedURL) }
    var url = baseURL.appending(path: path)
    if !query.isEmpty {
      url.append(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
    }
    var request = URLRequest(url: url)
    request.httpMethod = method
    if let timeout { request.timeoutInterval = timeout }
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = try JSONEncoder().encode(body)
    }

    let route = RequestRecord.route(path)
    let search = query["query"] != nil
    let token = try await credentials.token(baseURL)
    var (data, response) = try await send(request, token: token, route: route, search: search)
    // A rejected session token gets one refresh and one retry (spec 030c decision 4).
    if response?.statusCode == 401, let token, let fresh = try await credentials.refreshed(token, baseURL) {
      (data, response) = try await send(request, token: fresh, route: route, search: search)
    }
    let statusCode = response?.statusCode ?? 0
    guard (200..<300).contains(statusCode) else {
      throw APIError(statusCode: statusCode, message: String(decoding: data, as: UTF8.self))
    }
    return (data, response)
  }

  /// One request on the wire. With a trace installed it carries the session and a fresh request id, and is reported
  /// when it ends, however it ends (spec 060 decision 2).
  private func send(
    _ request: URLRequest, token: String?, route: String, search: Bool
  ) async throws -> (Data, HTTPURLResponse?) {
    var request = request
    if let token {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    guard let trace, let session = trace.session, let finished = trace.finished else {
      let (data, response) = try await load(request)
      return (data, response as? HTTPURLResponse)
    }
    let requestID = UUID()
    request.setValue(session.uuidString, forHTTPHeaderField: "X-LaCarte-Session")
    request.setValue(requestID.uuidString, forHTTPHeaderField: "X-Request-ID")
    let start = ContinuousClock.now
    func report(status: Int, error: URLError.Code?) {
      let ms = Int(((ContinuousClock.now - start) / .milliseconds(1)).rounded())
      finished(
        RequestRecord(
          method: request.httpMethod ?? "GET", route: route, status: status, ms: ms, error: error, requestID: requestID,
          search: search
        )
      )
    }
    do {
      let (data, response) = try await load(request)
      let http = response as? HTTPURLResponse
      report(status: http?.statusCode ?? 0, error: nil)
      return (data, http)
    } catch {
      report(status: 0, error: (error as? URLError)?.code ?? (error is CancellationError ? .cancelled : .unknown))
      throw error
    }
  }
}

extension URLError.Code {
  /// The phone has no usable network, as opposed to a server that can't be reached (spec 067 decision 3). `timedOut`
  /// counts: on a phone a stalled network is far more likely than a stalled server.
  public var isNoConnection: Bool {
    switch self {
    case .notConnectedToInternet, .networkConnectionLost, .timedOut, .dataNotAllowed, .internationalRoamingOff,
      .cannotFindHost, .dnsLookupFailed:
      true
    default: false
    }
  }
}

extension JSONDecoder {
  /// Decodes the API's JSON: snake_case keys, ISO 8601 dates with optional fractional seconds.
  static let api: JSONDecoder = {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    decoder.dateDecodingStrategy = .custom { decoder in
      let string = try decoder.singleValueContainer().decode(String.self)
      let formats = [Date.ISO8601FormatStyle(includingFractionalSeconds: true), .iso8601]
      for format in formats {
        if let date = try? format.parse(string) { return date }
      }
      throw DecodingError.dataCorrupted(
        .init(codingPath: decoder.codingPath, debugDescription: "Invalid date: \(string)")
      )
    }
    return decoder
  }()
}

#if DEBUG
  extension APIClient {
    /// The mock as slow as a far server (spec 040's `LA_CARTE_LATENCY_MS`): the calls Study waits on sleep first.
    func delayed(by latency: Duration) -> APIClient {
      var client = self
      client.dueCards = { [dueCards] limit in
        try await Task.sleep(for: latency)
        return try await dueCards(limit)
      }
      client.upcomingCards = { [upcomingCards] at, limit in
        try await Task.sleep(for: latency)
        return try await upcomingCards(at, limit)
      }
      client.stats = { [stats] in
        try await Task.sleep(for: latency)
        return try await stats()
      }
      client.review = { [review] id, rating in
        try await Task.sleep(for: latency)
        return try await review(id, rating)
      }
      client.reportCard = { [reportCard] id, reason, comment in
        try await Task.sleep(for: latency)
        try await reportCard(id, reason, comment)
      }
      client.networkMap = { [networkMap] id in
        try await Task.sleep(for: latency)
        return try await networkMap(id)
      }
      client.areaMap = { [areaMap] id in
        try await Task.sleep(for: latency)
        return try await areaMap(id)
      }
      return client
    }
  }
#endif
