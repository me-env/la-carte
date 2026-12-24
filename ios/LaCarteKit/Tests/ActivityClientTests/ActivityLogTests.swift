@testable import APIClient
import Dependencies
import Foundation
import Testing

@testable import ActivityClient

/// Spec 029 AC 12-18: the buffer file and its uploader, driven directly.
struct ActivityLogTests {
  @Test func logReturnsAtOnceWhileSendingIsStuck() async {
    let file = Self.newFile()
    var api = APIClient()
    api.sendActivity = { _ in try await Task.never() }
    let (client, finish) = ActivityClient.live(api: api, isConfigured: { true }, fileURL: file)

    let start = ContinuousClock.now
    for count in 0..<1_000 {
      client.log(.deckLoaded(count: count, query: false, ms: 0))
    }
    // A log that waited on the stuck send would never return; the bound only has to survive a loaded CI runner.
    #expect(ContinuousClock.now - start < .seconds(1))

    await finish()
    #expect(Self.lines(file).map(\.data["count"]) == (0..<1_000).map { .int($0) })
  }

  @Test func eventsSurviveARestart() async {
    let file = Self.newFile()
    let events = (0..<3).map { _ in Self.event() }
    let first = ActivityLog(fileURL: file, isConfigured: { false }, send: { _ in Issue.record("sent while not configured") })
    for event in events { await first.append(event) }

    let server = Server()
    let second = ActivityLog(fileURL: file, send: server.send)
    await second.flush()
    await second.sending?.value

    #expect(server.batches.value == [events])
    #expect(Self.lines(file).isEmpty)
  }

  /// Spec 030c: deleting the account drops the unsent buffer, so nothing reaches the next account.
  @Test func deleteAllEmptiesTheBufferAndTheFile() async {
    let file = Self.newFile()
    let log = ActivityLog(fileURL: file, isConfigured: { false }, send: { _ in Issue.record("sent while not configured") })
    for _ in 0..<3 { await log.append(Self.event()) }
    #expect(Self.lines(file).count == 3)

    await log.deleteAll()

    #expect(Self.lines(file).isEmpty)
    let next = ActivityLog(fileURL: file, send: { _ in Issue.record("deleted events sent") })
    await next.flush()
    await next.sending?.value
  }

  @Test func aFailedBatchStaysAndIsSentAgainWithTheSameIDs() async {
    for error: any Error in [URLError(.notConnectedToInternet), APIError(statusCode: 500, message: ""),
      APIError(statusCode: 401, message: "")]
    {
      let file = Self.newFile()
      let server = Server(failures: [error])
      let log = ActivityLog(fileURL: file, clock: TestClock(), send: server.send)
      let events = (0..<3).map { _ in Self.event() }
      for event in events { await log.append(event) }
      await log.flush()
      await log.sending?.value

      #expect(Self.lines(file) == events)
      let foreground = Self.event("app_foreground")
      await log.append(foreground)
      await log.sending?.value

      #expect(server.batches.value == [events, events + [foreground]])
      #expect(Self.lines(file).isEmpty)
    }
  }

  @Test func aBatchTheServerCanNeverTakeIsDropped() async {
    for status in [400, 413, 422] {
      let file = Self.newFile()
      let isConfigured = LockIsolated(false)
      let server = Server(failures: [APIError(statusCode: status, message: "")])
      let log = ActivityLog(fileURL: file, isConfigured: { isConfigured.value }, send: server.send)
      let events = (0..<250).map { _ in Self.event() }
      for event in events { await log.append(event) }
      isConfigured.setValue(true)
      await log.flush()
      await log.sending?.value

      #expect(server.batches.value == [Array(events[..<200]), Array(events[200...])])
      #expect(Self.lines(file).isEmpty)
      #expect(await log.backoff == nil)
    }
  }

  @Test func twentyFiveWaitingEventsAreSentAtOnce() async {
    let server = Server()
    let log = ActivityLog(fileURL: Self.newFile(), clock: TestClock(), send: server.send)
    let events = (0..<25).map { _ in Self.event() }
    for event in events.dropLast() { await log.append(event) }
    #expect(await log.sending == nil)

    await log.append(events[24])
    await log.sending?.value
    #expect(server.batches.value == [events])
  }

  @Test func fewerEventsAreSent60SecondsAfterTheOldest() async {
    let clock = TestClock()
    let server = Server()
    let log = ActivityLog(fileURL: Self.newFile(), clock: clock, send: server.send)
    let events = (0..<3).map { _ in Self.event() }
    for event in events { await log.append(event) }
    await Task.megaYield()

    await clock.advance(by: .seconds(59))
    #expect(server.batches.value.isEmpty)
    await clock.advance(by: .seconds(1))
    await server.nextCall()
    #expect(server.batches.value == [events])
  }

  @Test func foregroundAndBackgroundFlush() async {
    for kind in ["app_foreground", "app_background"] {
      let server = Server()
      let log = ActivityLog(fileURL: Self.newFile(), clock: TestClock(), send: server.send)
      let events = [Self.event(), Self.event(kind)]
      for event in events { await log.append(event) }
      await log.sending?.value
      #expect(server.batches.value == [events])
    }
  }

  @Test func atMostOneRequestIsInFlight() async {
    let server = Server(isHeld: true)
    let log = ActivityLog(fileURL: Self.newFile(), clock: TestClock(), send: server.send)
    let events = (0..<50).map { _ in Self.event() }
    for event in events[..<25] { await log.append(event) }
    await server.nextCall()
    for event in events[25...] { await log.append(event) }
    await log.flush()
    #expect(server.batches.value.count == 1)

    server.release()
    await server.nextCall()
    server.release()
    await log.sending?.value
    #expect(server.batches.value == [Array(events[..<25]), Array(events[25...])])
    #expect(server.maxInFlight.value == 1)
  }

  @Test func batchesHoldAtMost200EventsOldestFirst() async {
    let isConfigured = LockIsolated(false)
    let server = Server()
    let log = ActivityLog(fileURL: Self.newFile(), isConfigured: { isConfigured.value }, send: server.send)
    let events = (0..<450).map { _ in Self.event() }
    for event in events { await log.append(event) }
    isConfigured.setValue(true)
    await log.flush()
    await log.sending?.value

    #expect(server.batches.value.map(\.count) == [200, 200, 50])
    #expect(server.batches.value.flatMap { $0 } == events)
  }

  @Test func backoffDoublesUpTo15MinutesAndResetsOnSuccessAndForeground() async {
    let clock = TestClock()
    let server = Server(failures: Array(repeating: URLError(.timedOut), count: 7))
    let log = ActivityLog(fileURL: Self.newFile(), clock: clock, send: server.send)
    await log.append(Self.event())
    await log.flush()
    await server.nextCall()
    await log.sending?.value
    #expect(await log.backoff == .seconds(30))

    for expected in [60, 120, 240, 480, 900, 900] {
      await Task.megaYield()
      await clock.advance(by: await log.backoff!)
      await server.nextCall()
      await log.sending?.value
      #expect(await log.backoff == .seconds(expected))
    }

    await Task.megaYield()
    await clock.advance(by: .seconds(900))
    await server.nextCall()
    await log.sending?.value
    #expect(await log.backoff == nil)

    server.failures.setValue([URLError(.timedOut), URLError(.timedOut), URLError(.timedOut)])
    await log.append(Self.event("app_background"))
    await server.nextCall()
    await log.sending?.value
    await Task.megaYield()
    await clock.advance(by: .seconds(30))
    await server.nextCall()
    await log.sending?.value
    #expect(await log.backoff == .seconds(60))

    await log.append(Self.event("app_foreground"))
    await log.sending?.value
    #expect(await log.backoff == .seconds(30))
    #expect(server.batches.value.count == 11)
  }

  @Test func overTheCapTheOldestAreDropped() async {
    let file = Self.newFile()
    let full = ActivityLog(fileURL: file, isConfigured: { false }, send: { _ in })
    let events = (0..<6_000).map { _ in Self.event() }
    for event in events { await full.append(event) }
    #expect(Self.lines(file).count <= 5_500)

    let server = Server()
    let reopened = ActivityLog(fileURL: file, send: server.send)
    await reopened.flush()
    await reopened.sending?.value
    #expect(server.batches.value.flatMap { $0 } == Array(events.suffix(5_000)))
  }

  @Test func offOrAMockAPIWithoutAnActivityURLDisablesLogging() {
    #expect(ActivityClient.isEnabled(environment: [:]))
    #expect(!ActivityClient.isEnabled(environment: ["LA_CARTE_ACTIVITY": "off"]))
    #expect(!ActivityClient.isEnabled(environment: ["LA_CARTE_ACTIVITY": "off", "LA_CARTE_API_URL": "http://a.b"]))
    for mode in ["mock", "mock-notes", "mock-lengths"] {
      #expect(!ActivityClient.isEnabled(environment: ["LA_CARTE_API": mode]))
      #expect(
        ActivityClient.isEnabled(environment: ["LA_CARTE_API": mode, "LA_CARTE_ACTIVITY_URL": "http://127.0.0.1:9"])
      )
      #expect(
        !ActivityClient.isEnabled(
          environment: ["LA_CARTE_API": mode, "LA_CARTE_ACTIVITY_URL": "http://127.0.0.1:9", "LA_CARTE_ACTIVITY": "off"]
        )
      )
    }
  }

  @Test func apiErrorsKeepTheServerDetailButNeverTheRawBody() {
    let detail = APIError(statusCode: 404, message: #"{"detail": "Card not found"}"#)
    #expect(Activity.failed(.review, detail) == .apiError(request: .review, cardID: nil, status: 404, error: "Card not found"))
    let validation = APIError(
      statusCode: 422,
      message: #"{"detail": [{"type": "missing", "loc": ["body", "front"], "input": {"back": "secret words"}}]}"#
    )
    #expect(Activity.failed(.addNote, validation) == .apiError(request: .addNote, cardID: nil, status: 422, error: ""))
    let html = APIError(statusCode: 502, message: "<html>Bad Gateway</html>")
    #expect(Activity.failed(.queue, html) == .apiError(request: .queue, cardID: nil, status: 502, error: ""))
  }

  /// Spec 037 AC 11: the contract's `data`, key for key, nulls present.
  @Test func studyLatencyEncodesTheContractKeys() throws {
    let latency = Activity.studyLatency(
      outcome: .nextCard, totalMs: 412, requestMs: 380, reviewMs: 380, refillMs: nil, serverMs: 18, renderMs: 32
    )
    let event = ActivityEvent(
      id: UUID(), kind: latency.kind, at: Date(), timeZone: .gmt, session: UUID(), appVersion: "1.0", build: "1",
      os: "iOS 26.1", cardID: latency.cardID, data: latency.data
    )
    let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? NSDictionary)
    let expected = """
      {"outcome": "next_card", "total_ms": 412, "request_ms": 380, "review_ms": 380, "refill_ms": null,
       "server_ms": 18, "render_ms": 32}
      """
    #expect(json["kind"] as? String == "study_latency")
    #expect(json["card_id"] is NSNull)
    #expect(json["data"] as? NSDictionary == (try JSONSerialization.jsonObject(with: Data(expected.utf8)) as? NSDictionary))
    #expect(Activity.LatencyOutcome.caughtUp.rawValue == "caught_up")
  }

  /// Spec 058 AC 12: `deck_loaded` carries the count, whether a search was active and the request time.
  @Test func deckLoadedEncodesTheContractKeys() {
    #expect(Activity.deckLoaded(count: 73, query: true, ms: 412).data == ["count": .int(73), "query": .bool(true), "ms": .int(412)])
    #expect(Activity.deckLoaded(count: 0, query: false, ms: 0).kind == "deck_loaded")
  }

  /// Spec 038 AC 12: `rerated` carries the card and exactly its three keys.
  @Test func reratedEncodesTheContractKeys() throws {
    let cardID = UUID()
    let rerated = Activity.rerated(cardID: cardID, rating: .again, previousRating: .good, input: .drag)
    let event = ActivityEvent(
      id: UUID(), kind: rerated.kind, at: Date(), timeZone: .gmt, session: UUID(), appVersion: "1.0", build: "1",
      os: "iOS 26.1", cardID: rerated.cardID, data: rerated.data
    )
    let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? NSDictionary)
    #expect(json["kind"] as? String == "rerated")
    #expect(json["card_id"] as? String == cardID.uuidString)
    #expect(json["data"] as? NSDictionary == ["rating": "again", "previous_rating": "good", "input": "drag"])
    #expect(Activity.Request.rerate.rawValue == "rerate")
  }

  @Test func oneLaunchIsOneSessionAndEachLaterForegroundStartsANewOne() {
    let shown = Activity.cardShown(cardID: UUID(), noteID: UUID(), type: .basic, prompt: ["front"])
    var session = Session()
    let launch = session.id(for: shown)
    #expect(session.id(for: .appForeground) == launch)
    #expect(session.id(for: shown) == launch)
    #expect(session.id(for: .appBackground) == launch)
    let next = session.id(for: .appForeground)
    #expect(next != launch)
    #expect(session.id(for: shown) == next)
  }

  /// Spec 060 AC 13: the live client logs what the trace reports and keeps the trace on the current session.
  @Test func liveInstallsIntoTheTraceAndKeepsItOnTheCurrentSession() async throws {
    let file = Self.newFile()
    let trace = RequestTrace()
    let (client, finish) = ActivityClient.live(api: APIClient(), isConfigured: { false }, fileURL: file, trace: trace)
    let launch = try #require(trace.session)
    let record = RequestRecord(
      method: "GET", route: "/stats", status: 200, ms: 12, error: nil, requestID: UUID(), search: false
    )

    trace.finished?(record)
    client.log(.appForeground)
    #expect(trace.session == launch)
    client.log(.appBackground)
    client.log(.appForeground)
    let renewed = try #require(trace.session)
    #expect(renewed != launch)
    await finish()

    let lines = Self.lines(file)
    #expect(lines.map(\.kind) == ["request", "app_foreground", "app_background", "app_foreground"])
    #expect(lines.map(\.session) == [launch, launch, launch, renewed])
    #expect(lines.first?.data == Activity.request(record).data)
  }

  /// Spec 060 AC 14: the three events' `data`, key for key, as the spec's JSON.
  @Test func requestScreenStateAndQueueFetchedEncodeTheContractKeys() throws {
    let request = Activity.request(
      RequestRecord(
        method: "GET", route: "/cards/due", status: 200, ms: 412, error: nil,
        requestID: UUID(uuidString: "0F9E5C8A-1B2C-4D3E-8F70-6A5B4C3D2E1F")!, search: false
      )
    )
    try Self.expect(
      request, kind: "request",
      data: """
        {"method": "GET", "route": "/cards/due", "status": 200, "ms": 412, "error": "",
         "request_id": "0F9E5C8A-1B2C-4D3E-8F70-6A5B4C3D2E1F", "search": false}
        """
    )
    let screen = Activity.screenState(
      screen: .study, state: .studying, previous: .loading, previousMs: 1530, provisional: false
    )
    try Self.expect(
      screen, kind: "screen_state",
      data: """
        {"screen": "study", "state": "studying", "previous": "loading", "previous_ms": 1530, "provisional": false}
        """
    )
    let fetched = Activity.queueFetched(
      count: 12, due: 9, new: 3, total: 412, nextDue: nil, ms: 1530, trigger: .foreground, attempts: 1, changed: true
    )
    try Self.expect(
      fetched, kind: "queue_fetched",
      data: """
        {"count": 12, "due": 9, "new": 3, "total": 412, "next_due": null, "ms": 1530,
         "trigger": "foreground", "attempts": 1, "changed": true}
        """
    )
    let appeared = Activity.screenState(screen: .cards, state: .loading, previous: nil, previousMs: nil, provisional: false)
    try Self.expect(
      appeared, kind: "screen_state",
      data: #"{"screen": "cards", "state": "loading", "previous": null, "previous_ms": null, "provisional": false}"#
    )
    let failed = Activity.request(
      RequestRecord(method: "GET", route: "/stats", status: 0, ms: 3, error: .cancelled, requestID: UUID(), search: true)
    )
    #expect(failed.data["error"] == .string("cancelled"))
    #expect(Activity.VisibleState.caughtUp.rawValue == "caught_up")
    #expect(Activity.VisibleState.signedOut.rawValue == "signed_out")
    #expect(Activity.LoadTrigger.deckChanged.rawValue == "deck_changed")
    #expect(Activity.LoadTrigger.autoRefresh.rawValue == "auto_refresh")
  }

  // MARK: Helpers

  /// `activity` in an event's envelope: its kind, a null `card_id` and exactly `data`.
  private static func expect(_ activity: Activity, kind: String, data: String) throws {
    let event = ActivityEvent(
      id: UUID(), kind: activity.kind, at: Date(), timeZone: .gmt, session: UUID(), appVersion: "1.0", build: "1",
      os: "iOS 26.1", cardID: activity.cardID, data: activity.data
    )
    let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? NSDictionary)
    #expect(json["kind"] as? String == kind)
    #expect(json["card_id"] is NSNull)
    #expect(json["data"] as? NSDictionary == (try JSONSerialization.jsonObject(with: Data(data.utf8)) as? NSDictionary))
  }

  private static func event(_ kind: String = "card_shown") -> ActivityEvent {
    ActivityEvent(
      id: UUID(), kind: kind, at: Date(), timeZone: .gmt, session: UUID(), appVersion: "1.0", build: "1",
      os: "iOS 26.1", cardID: nil, data: [:]
    )
  }

  private static func newFile() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "activity-\(UUID())").appending(path: "activity.jsonl")
  }

  private static func lines(_ file: URL) -> [ActivityEvent] {
    let data = (try? Data(contentsOf: file)) ?? Data()
    return data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(ActivityEvent.self, from: $0) }
  }
}

/// A fake `POST /activity`: records each batch, throws the queued failures in order, and can hold each request
/// until the test releases it.
private struct Server: Sendable {
  let batches = LockIsolated<[[ActivityEvent]]>([])
  let failures: LockIsolated<[any Error]>
  let maxInFlight = LockIsolated(0)
  private let inFlight = LockIsolated(0)
  private let isHeld: Bool
  private let calls = AsyncStream.makeStream(of: Void.self)
  private let releases = AsyncStream.makeStream(of: Void.self)

  init(failures: [any Error] = [], isHeld: Bool = false) {
    self.failures = LockIsolated(failures)
    self.isHeld = isHeld
  }

  func send(_ batch: [ActivityEvent]) async throws {
    inFlight.withValue { $0 += 1 }
    maxInFlight.setValue(max(maxInFlight.value, inFlight.value))
    defer { inFlight.withValue { $0 -= 1 } }
    batches.withValue { $0.append(batch) }
    calls.continuation.yield()
    if isHeld {
      for await _ in releases.stream { break }
    }
    let failure = failures.withValue { $0.isEmpty ? nil : $0.removeFirst() }
    if let failure { throw failure }
  }

  /// Waits for the next request to reach the server.
  func nextCall() async {
    for await _ in calls.stream { break }
  }

  func release() {
    releases.continuation.yield()
  }
}
