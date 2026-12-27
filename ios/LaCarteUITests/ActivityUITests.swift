import XCTest

/// Spec 029: activity log. Nothing is visible: the study flow must look and time the same with logging off, with the
/// activity server unreachable and with it hung (#30, #31), and buffered events must reach the server after a
/// relaunch, each once (#32). Light only (spec: "the point is identity, not theme").
/// Mock deck = `LA_CARTE_API=mock`: serendipity, la carte, ephemeral (all due, fixture order).
final class ActivityUITests: XCTestCase {
  private static let cards: [(front: String, back: String)] = [
    ("serendipity", "finding something good without looking for it"),
    ("la carte", "the menu — and the map"),
    ("ephemeral", "lasting a very short time"),
  ]

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - #30 + #31: same screens, same timing

  /// 4 rounds = 12 study cycles per mode (spec: 10): 12 reveal and 8 rate → next samples per mode, 12 launches. Every
  /// launch is a chance for a slow or hung simulator launch, and xcodebuild doesn't retry a test that runs past the
  /// 10 min allowance: 6 rounds took 5-7 min on CI (runs 45895507868, 45902387218) and a launch that hung cost the
  /// run (45909706465). More rounds didn't buy a reliable fixed 50 ms check either (10 rounds still saw 50-120 ms of
  /// median noise, run 45811826958): the noise-aware tolerance of `assertNotSlower` does that.
  /// Order: every mode leads a round and `off` (the baseline) leads only once, so the cold first launch and drift
  /// don't flatter a logging mode.
  private static let rounds: [[Mode]] = [[.off, .down, .hung], [.down, .hung, .off], [.hung, .off, .down],
                                         [.hung, .down, .off]]

  private enum Mode: String, CaseIterable {
    case off, down, hung
  }

  /// Each round launches the mock deck once per mode and studies its 3 cards: 3 reveal and 2 rate → next samples
  /// per mode and round. Screenshots and element signatures come from round 0.
  @MainActor
  func testActivity_studyLooksAndTimesTheSame() throws {
    XCUIDevice.shared.appearance = .light
    // Hung activity server: accepts, reads the request, never answers within the test.
    let hung = StubAPIServer { _ in StubAPIServer.Response(status: 200, body: "{}", delay: 3600) }
    try hung.start()
    let environment: [Mode: [String: String]] = [
      .off: ["LA_CARTE_ACTIVITY": "off"],
      .down: ["LA_CARTE_ACTIVITY_URL": unreachableAPIURL],
      .hung: ["LA_CARTE_ACTIVITY_URL": hung.url],
    ]
    // Timings per mode and round ([round][sample]): #31 compares each mode with `off` of the same round.
    let noRounds = Array(repeating: [Double](), count: Self.rounds.count)
    var reveal: [Mode: [[Double]]] = [:]
    var rateNext: [Mode: [[Double]]] = [:]
    var rateCaughtUp: [Mode: [[Double]]] = [:]
    var signatures: [Mode: [String: [String]]] = [:]

    let modes = Mode.allCases
    for (round, order) in Self.rounds.enumerated() {
      for mode in order {
        let app = launch(api: .mock, environment: environment[mode]!)
        let first = round == 0
        for (index, card) in Self.cards.enumerated() {
          waitForLabel(el(app, "study.front"), card.front, timeout: 15)
          XCTAssertTrue(el(app, "study.reveal").waitFor(timeout: 5), "\(mode): study.reveal missing")
          if first && index == 0 {
            settle()
            signatures[mode, default: [:]]["front"] = signature(app)
            snapshot("study-front-activity-\(mode)", appearance: .light)
          }
          let revealPoint = point(app, "study.reveal")  // resolved before the clock starts
          let reveal0 = Date()
          revealPoint.tap()
          let back = el(app, "study.back")
          reveal[mode, default: noRounds][round].append(ms(since: reveal0, "\(mode) reveal \(index)") {
            back.exists && back.label == card.back
          })
          XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "\(mode): study.rate.good missing")
          if first && index == 0 {
            settle()
            signatures[mode, default: [:]]["revealed"] = signature(app)
            snapshot("study-revealed-activity-\(mode)", appearance: .light)
          }
          let ratePoint = point(app, "study.rate.good")
          let rate0 = Date()
          ratePoint.tap()
          if index + 1 < Self.cards.count {
            let next = Self.cards[index + 1].front
            let front = el(app, "study.front")
            rateNext[mode, default: noRounds][round].append(ms(since: rate0, "\(mode) rate \(index)") {
              front.exists && front.label == next
            })
          } else {
            let message = el(app, "study.message")
            rateCaughtUp[mode, default: noRounds][round].append(ms(since: rate0, "\(mode) rate \(index)") {
              message.exists && message.label == "All caught up"
            })
          }
        }
        if first {
          XCTAssertTrue(el(app, "study.nextDue").waitFor(timeout: 5), "\(mode): study.nextDue missing")
          settle()
          signatures[mode, default: [:]]["caughtUp"] = signature(app)
          snapshot("study-caught-up-activity-\(mode)", appearance: .light)
        }
        XCTAssertEqual(app.alerts.count, 0, "\(mode): an alert is shown")
        app.terminate()
      }
    }

    // #30: same elements (identifiers) on every screen, no alert or notice.
    for mode in [Mode.down, .hung] {
      for state in ["front", "revealed", "caughtUp"] {
        XCTAssertEqual(signatures[mode]?[state], signatures[.off]?[state], "#30 \(mode) \(state): elements differ")
      }
    }
    // The hung run really was logging (and stuck): the activity server got requests it never answered.
    let posts = hung.requests.filter { $0.method == "POST" && $0.path.hasSuffix("/activity") }
    XCTAssertFalse(posts.isEmpty, "#30: the hung server never received POST /activity")

    // #31: medians within 50 ms of `off`.
    var lines = ["requests to the hung server: \(posts.count) POST /activity"]
    for mode in modes {
      let r = reveal[mode]!, n = rateNext[mode]!, c = rateCaughtUp[mode]!
      lines.append("\(mode): reveal median \(median(r.flatMap { $0 })) ms \(r), "
        + "rate→next median \(median(n.flatMap { $0 })) ms \(n), "
        + "rate→caught-up median \(median(c.flatMap { $0 })) ms \(c)")
    }
    report("029 #31 timings (ms)", lines)
    typealias Check = (what: String, samples: [[Double]], off: [[Double]])
    let checks: [Check] = [Mode.down, .hung].flatMap { mode -> [Check] in
      [(what: "#31 \(mode): reveal", samples: reveal[mode]!, off: reveal[.off]!),
       (what: "#31 \(mode): rate→next", samples: rateNext[mode]!, off: rateNext[.off]!)]
    }
    let paired = checks.map { pairedDeltas($0.samples, than: $0.off) }
    let noise = pairedNoise(paired)
    for (check, deltas) in zip(checks, paired) {
      lines.append(assertNotSlower(deltas, off: check.off, noise: noise, check.what))
    }
    report("029 #31 verdict", Array(lines.suffix(4)))
    hung.stop()
  }

  // MARK: - Delivery on the mock deck: buffer survives a kill, a failed batch is retried with the same ids

  /// Launch 1 studies 3 cards with the activity server unreachable, then the app is terminated. Launch 2 points at a
  /// stub that answers the first POST /activity with 500 and the rest with 200: the failed batch comes back with the
  /// same ids (after a foreground resets the backoff), no id is acknowledged twice, and launch 1's events all arrive.
  @MainActor
  func testActivity_bufferSurvivesRelaunchAndRetries() throws {
    XCUIDevice.shared.appearance = .light
    let start = Date().addingTimeInterval(-1)
    let app = launch(api: .mock, environment: ["LA_CARTE_ACTIVITY_URL": unreachableAPIURL])
    studyAll(app)
    app.terminate()

    let relaunchAt = Date()
    let answered = Counter()
    let stub = StubAPIServer { request in
      guard request.method == "POST", request.path.hasSuffix("/activity") else {
        return StubAPIServer.Response(status: 404, body: #"{"detail":"Not Found"}"#)
      }
      return answered.next() == 0
        ? StubAPIServer.Response(status: 500, body: #"{"detail":"boom"}"#)
        : StubAPIServer.Response(status: 200, body: #"{"stored":0,"duplicates":0,"rejected":0}"#)
    }
    try stub.start()
    let relaunched = launch(api: .mock, environment: ["LA_CARTE_ACTIVITY_URL": stub.url])
    waitForLabel(el(relaunched, "study.front"), Self.cards[0].front, timeout: 15)
    XCTAssertTrue(poll(timeout: 15) { !self.activityPosts(stub).isEmpty }, "no POST /activity after relaunch")
    XCTAssertEqual(relaunched.alerts.count, 0, "an alert is shown after a failed upload")
    backgroundAndReactivate(relaunched)  // app_foreground resets the 30 s backoff and flushes
    waitForLabel(el(relaunched, "study.front"), Self.cards[0].front, timeout: 10)

    // Launch 1's study events (after `start`): 3 shown, 3 revealed, 3 rated, all acknowledged.
    func acknowledged() -> [[String: Any]] { activityPosts(stub).dropFirst().flatMap { $0 } }
    func launch1(_ events: [[String: Any]], _ kind: String) -> [[String: Any]] {
      events.filter { $0["kind"] as? String == kind && (isoDate($0["at"]) ?? .distantPast) >= start }
    }
    XCTAssertTrue(poll(timeout: 20) { launch1(acknowledged(), "rated").count >= 3 },
                  "launch 1's rated events not acknowledged: \(activityPosts(stub).map(\.count))")
    let posts = activityPosts(stub)
    let failedIDs = Set(posts[0].compactMap { $0["id"] as? String })
    let okEvents = posts.dropFirst().flatMap { $0 }
    let okIDs = okEvents.compactMap { $0["id"] as? String }
    let samples = posts.flatMap { $0 }.filter { (isoDate($0["at"]) ?? .distantPast) >= start }
    let json = (try? JSONSerialization.data(withJSONObject: samples, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    let attachment = XCTAttachment(data: json, uniformTypeIdentifier: "public.json")
    attachment.name = "activity-events-mock"
    attachment.lifetime = .keepAlways
    add(attachment)
    report("029 delivery (mock)", ["POST /activity sizes: \(posts.map(\.count))", "failed batch: \(failedIDs.count) ids",
                                   "acknowledged: \(okIDs.count) ids, unique \(Set(okIDs).count)"])
    print("ACTIVITY-EVENTS-JSON " + String(decoding: json, as: UTF8.self).replacingOccurrences(of: "\n", with: " "))
    XCTAssertTrue(failedIDs.isSubset(of: Set(okIDs)), "the failed batch was not resent with the same ids")
    XCTAssertEqual(okIDs.count, Set(okIDs).count, "an event was acknowledged twice")

    let rated = launch1(okEvents, "rated")
    let shown = launch1(okEvents, "card_shown")
    let revealed = launch1(okEvents, "answer_revealed")
    XCTAssertEqual(rated.count, 3, "rated")
    XCTAssertEqual(revealed.count, 3, "answer_revealed")
    let ratedSessions = Set(rated.compactMap { $0["session"] as? String })
    XCTAssertEqual(ratedSessions.count, 1, "launch 1's ratings span several sessions")
    // The first card is shown before scene `.active` starts the foreground session (decision 10: a session at launch
    // and one per app_foreground), so launch 1's card_shown events span the launch and the foreground session.
    let shownLaunch1 = shown.filter { (isoDate($0["at"]) ?? .distantFuture) < relaunchAt }
    XCTAssertEqual(Set(shownLaunch1.compactMap { $0["card_id"] as? String }).count, 3, "card_shown in launch 1")
    XCTAssertEqual(Set(rated.compactMap { $0["card_id"] as? String }).count, 3, "rated card ids")
    for event in rated + revealed + shownLaunch1 {
      XCTAssertEqual(event["tz"] as? String, TimeZone.current.identifier, "tz")
      XCTAssertFalse((event["app_version"] as? String ?? "").isEmpty, "app_version")
      XCTAssertFalse((event["build"] as? String ?? "").isEmpty, "build")
    }
    for event in rated {
      let data = event["data"] as? [String: Any] ?? [:]
      XCTAssertEqual(data["rating"] as? String, "good")
      XCTAssertEqual(data["input"] as? String, "button")
    }
    // Launch 2 has its own session.
    let launch2Sessions = Set(posts.flatMap { $0 }
      .filter { ($0["kind"] as? String) == "app_foreground" && (isoDate($0["at"]) ?? .distantPast) >= start }
      .compactMap { $0["session"] as? String })
    XCTAssertTrue(launch2Sessions.count >= 2, "expected launch 1 and launch 2 foreground sessions: \(launch2Sessions)")

    stub.stop()
  }

  // MARK: - #32 live: events arrive once the server is back

  /// Dedicated API seeded with 4 cards (scripts/e2e.sh `LA_CARTE_ACTIVITY_API_URL`). Launch 1 studies 3 with the
  /// activity URL on a closed port; terminate; launch 2 pointed at the live API: within 15 s `GET /activity` lists
  /// launch 1's card_shown / answer_revealed / rated (each once, the launch and foreground sessions of decision 10),
  /// with version/build and the device zone.
  @MainActor
  func testActivity_eventsArriveAfterRelaunch_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_ACTIVITY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_ACTIVITY_API_URL not set — run scripts/e2e.sh")
    }
    XCUIDevice.shared.appearance = .light
    let cards = try XCTUnwrap(liveJSON("\(url)/cards") as? [[String: Any]], "GET /cards")
    var idByFront: [String: String] = [:]
    for card in cards { idByFront[card["front"] as? String ?? ""] = card["id"] as? String }
    XCTAssertEqual(idByFront.count, 4, "seeded cards")

    let app = launch(api: .live(url), environment: ["LA_CARTE_ACTIVITY_URL": unreachableAPIURL])
    var studied: [String] = []
    for _ in 0..<3 {
      let front = el(app, "study.front")
      XCTAssertTrue(poll(timeout: 15) { front.exists && !studied.contains(idByFront[front.label] ?? "") },
                    "next card not shown")
      let id = try XCTUnwrap(idByFront[front.label], "unknown card \(front.label)")
      studied.append(id)
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "study.rate.good missing")
      el(app, "study.rate.good").tap()
    }
    let front = el(app, "study.front")
    XCTAssertTrue(poll(timeout: 15) { front.exists && !studied.contains(idByFront[front.label] ?? "") },
                  "4th card not shown")
    snapshot("study-front-activity-live-launch1", appearance: .light)
    let fourth = try XCTUnwrap(idByFront[front.label])
    XCTAssertEqual(try events(url).count, 0, "events reached the live API while the activity URL was closed")
    app.terminate()

    let relaunched = launch(api: .live(url))
    let relaunchedAt = Date()
    let front2 = el(relaunched, "study.front")
    XCTAssertTrue(poll(timeout: 15) { front2.exists && idByFront[front2.label] == fourth }, "4th card after relaunch")
    snapshot("study-front-activity-live-launch2", appearance: .light)

    var found: [[String: Any]] = []
    let arrived = poll(timeout: 15) {
      // A GET the runner's overloaded API answers late is retried (poll moves its deadline by a stalled check),
      // never a failure: XCTUnwrap records its issue even under `try?` (CI run 47035038763: GET /activity took
      // 9.9 s in the API's own log, past the old 10 s client timeout, and the issue ended the test).
      if let events = self.fetchEvents(url) { found = events }
      let launch1 = studied.allSatisfy { id in
        ["card_shown", "answer_revealed", "rated"].allSatisfy { kind in
          found.contains { $0["kind"] as? String == kind && $0["card_id"] as? String == id }
        }
      }
      // The 4th card was shown in launch 1 before terminating. Launch 2's own card_shown isn't required: it waits
      // for the lazy flush (25 events or 60 s, decision 6); launch 2 only has to deliver launch 1's buffer.
      let shownFourth = found.contains { $0["kind"] as? String == "card_shown" && $0["card_id"] as? String == fourth }
      return launch1 && shownFourth
    }
    let elapsed = Date().timeIntervalSince(relaunchedAt)
    let json = (try? JSONSerialization.data(withJSONObject: found, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    let attachment = XCTAttachment(data: json, uniformTypeIdentifier: "public.json")
    attachment.name = "activity-events-live"
    attachment.lifetime = .keepAlways
    add(attachment)
    print("ACTIVITY-EVENTS-LIVE " + String(decoding: json, as: UTF8.self).replacingOccurrences(of: "\n", with: " "))
    XCTAssertTrue(arrived, "#32: events missing after 15 s: \(found.map { "\($0["kind"] ?? "")" })")

    let ids = found.compactMap { $0["id"] as? String }
    XCTAssertEqual(ids.count, Set(ids).count, "#32: duplicate event ids")
    for id in studied {
      for kind in ["card_shown", "answer_revealed", "rated"] {
        let matches = found.filter { $0["kind"] as? String == kind && $0["card_id"] as? String == id }
        XCTAssertEqual(matches.count, 1, "#32: \(kind) for a studied card listed \(matches.count) times")
      }
    }
    // Launch 1's study events: one session for reveal/rate; the first card_shown may sit in the launch session
    // (logged before scene `.active`, decision 10), so at most 2.
    let study = found.filter { studied.contains($0["card_id"] as? String ?? "") }
    let launch1Sessions = Set(study.compactMap { $0["session"] as? String })
    let ratingSessions = Set(study.filter { ($0["kind"] as? String) != "card_shown" }.compactMap { $0["session"] as? String })
    XCTAssertEqual(ratingSessions.count, 1, "#32: launch 1's reveal/rate events span several sessions")
    XCTAssertLessThanOrEqual(launch1Sessions.count, 2, "#32: launch 1's study events: \(launch1Sessions.count) sessions")
    // Launch 2 shows the 4th card again; its card_shown may ride the same launch flush (decision 6 loops until the
    // buffer is empty), so count only launch 1's.
    let shownFourth = found.filter {
      $0["kind"] as? String == "card_shown" && $0["card_id"] as? String == fourth
        && launch1Sessions.contains($0["session"] as? String ?? "")
    }
    XCTAssertEqual(shownFourth.count, 1, "#32: launch 1's card_shown of the 4th card")
    let versions = Set(found.compactMap { $0["app_version"] as? String })
    let builds = Set(found.compactMap { $0["build"] as? String })
    XCTAssertEqual(versions.count, 1, "#32: app_version \(versions)")
    XCTAssertEqual(builds.count, 1, "#32: build \(builds)")
    XCTAssertFalse(versions.first?.isEmpty ?? true, "#32: empty app_version")
    for event in found {
      XCTAssertEqual(event["tz"] as? String, TimeZone.current.identifier, "#32: tz")
      XCTAssertNotNil(event["received_at"], "#32: received_at")
      XCTAssertNotNil(event["local_at"], "#32: local_at")
    }
    report("029 #32 live", ["arrived \(String(format: "%.1f", elapsed)) s after relaunch",
                            "\(found.count) events, \(Set(ids).count) unique ids, versions \(versions), builds \(builds)",
                            "kinds: \(found.compactMap { $0["kind"] as? String }.reversed())"])
  }

  // MARK: - Spec 060 #23 live: request / screen_state / queue_fetched reach the API

  /// Same dedicated API (its last card after #32, or all 4 when run alone). Launch, open Cards, close it, background
  /// and foreground, then background again (the foreground's `queue_fetched` rides that flush): `GET /activity` lists `request` events for /cards/due, /stats and /notes (each with a
  /// request_id), `screen_state` for study and cards, and `queue_fetched` with trigger appear and foreground. The
  /// server log side (` r=<request_id>`) is checked from the API's log after the run (qa/reports/060).
  @MainActor
  func testActivity_healthTelemetry_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_ACTIVITY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_ACTIVITY_API_URL not set — run scripts/e2e.sh")
    }
    XCUIDevice.shared.appearance = .light
    let startedAt = Date().addingTimeInterval(-1)
    let app = launch(api: .live(url))
    XCTAssertTrue(el(app, "study.front").waitFor(timeout: 15), "study.front missing at launch")
    snapshot("study-health-live-launch", appearance: .light)
    let deck = el(app, "study.deck")
    XCTAssertTrue(deck.waitFor(timeout: 10), "study.deck missing")
    deck.tap()
    waitForDeckTitle(app)
    Thread.sleep(forTimeInterval: 1.5)  // the notes arrive
    snapshot("deck-health-live-open", appearance: .light)
    swipeSheetDown(app, from: deckTitle(app))
    waitForAbsence(deckTitle(app), "deck still open")
    backgroundAndReactivate(app)
    let foregroundedAt = Date()
    XCTAssertTrue(el(app, "study.front").waitFor(timeout: 15), "study.front missing after foreground")
    snapshot("study-health-live-foreground", appearance: .light)

    func data(_ event: [String: Any]) -> [String: Any] { event["data"] as? [String: Any] ?? [:] }
    func kind(_ event: [String: Any], _ name: String) -> Bool { event["kind"] as? String == name }
    // The uploader flushes on launch, `app_foreground`, `app_background`, 25 waiting events or a 60 s old event
    // (029 decision 6). The foreground's `queue_fetched` is logged after its loads answer, usually after the
    // foreground flush has emptied the buffer, so it waits for the next trigger: background the app to send it.
    // Each round gives the loads 2 s to answer; a round that still misses it foregrounds and backgrounds again.
    var found: [[String: Any]] = []
    var arrived = false
    for round in 1...3 where !arrived {
      if round > 1 { app.activate() }
      Thread.sleep(forTimeInterval: 2)
      XCUIDevice.shared.press(.home)
      arrived = poll(timeout: 10) { self.healthEventsArrived(url, since: startedAt, &found) }
      print("060 #23 live: flush round \(round), arrived \(arrived)")
    }
    app.activate()
    let elapsed = Date().timeIntervalSince(foregroundedAt)
    let json = (try? JSONSerialization.data(withJSONObject: found, options: [.sortedKeys])) ?? Data()
    let attachment = XCTAttachment(data: json, uniformTypeIdentifier: "public.json")
    attachment.name = "health-events-live"
    attachment.lifetime = .keepAlways
    add(attachment)
    print("HEALTH-EVENTS-LIVE " + String(decoding: json, as: UTF8.self))
    var counts: [String: Int] = [:]
    for event in found { counts[event["kind"] as? String ?? "?", default: 0] += 1 }
    report("060 #23 live", ["\(String(format: "%.1f", elapsed)) s after foreground", "kinds \(counts.sorted { $0.key < $1.key })"])
    XCTAssertTrue(arrived, "060 #23: events missing after foreground + background flushes: \(counts)")
    for event in found where kind(event, "request") {
      XCTAssertNotNil(UUID(uuidString: data(event)["request_id"] as? String ?? ""), "060 #23: request_id not a UUID")
      XCTAssertFalse((data(event)["route"] as? String ?? "").contains("?"), "060 #23: query in route")
    }
    for event in found where kind(event, "queue_fetched") {
      for key in ["ms", "trigger", "attempts", "changed"] {
        XCTAssertNotNil(data(event)[key], "060 #23: queue_fetched without \(key)")
      }
    }
  }

  /// 060 #23: `GET /activity` since `startedAt` lists `request` for /cards/due, /stats and /notes (with a request_id),
  /// `screen_state` for study and cards, and `queue_fetched` with trigger appear and foreground.
  private func healthEventsArrived(_ url: String, since startedAt: Date, _ found: inout [[String: Any]]) -> Bool {
    func data(_ event: [String: Any]) -> [String: Any] { event["data"] as? [String: Any] ?? [:] }
    func kind(_ event: [String: Any], _ name: String) -> Bool { event["kind"] as? String == name }
    if let events = fetchEvents(url) {
      found = events.filter { (isoDate($0["at"]) ?? .distantPast) >= startedAt }
    }
    let requests = found.filter { kind($0, "request") }
    let routes = ["/cards/due", "/stats", "/notes"].allSatisfy { route in
      requests.contains { data($0)["route"] as? String == route && !(data($0)["request_id"] as? String ?? "").isEmpty }
    }
    let screens = ["study", "cards"].allSatisfy { screen in
      found.contains { kind($0, "screen_state") && data($0)["screen"] as? String == screen }
    }
    let triggers = ["appear", "foreground"].allSatisfy { trigger in
      found.contains { kind($0, "queue_fetched") && data($0)["trigger"] as? String == trigger }
    }
    return routes && screens && triggers
  }

  // MARK: - Backlog 167 live: one load per launch / foreground, nothing sent or left in flight on background

  /// Same dedicated API (runs after #32 and #23; a card is added when nothing is due). Cold launch, background,
  /// foreground, background; foreground, rate, background at once; wait, foreground, background (flush). The
  /// `request` / `queue_fetched` events of `GET /activity` are split into windows by the `app_foreground` /
  /// `app_background` events (a foreground window is its session; a background window holds the requests that
  /// started, `at - ms`, inside it):
  /// - launch → 1st background: one `GET /cards/due`, one `GET /stats`, one `queue_fetched` (trigger `appear`);
  /// - every background window: no request starts;
  /// - 1st foreground → 2nd background: one of each, one `queue_fetched` (trigger `foreground`);
  /// - no request event of the run ends `timedOut`, and the rating window's requests all ended (response or
  ///   `cancelled`) before the final flush.
  @MainActor
  func testActivity_noDuplicateRequests_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_ACTIVITY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_ACTIVITY_API_URL not set — run scripts/e2e.sh")
    }
    XCUIDevice.shared.appearance = .light
    let due = (try? JSONSerialization.jsonObject(with: liveCall("\(url)/cards/due").1 ?? Data()) as? [Any]) ?? []
    if due.isEmpty {
      let (status, _) = liveCall("\(url)/cards", method: "POST", body: #"{"front":"meadow","back":"open grassland"}"#)
      XCTAssertTrue((200..<300).contains(status), "POST /cards: \(status)")
    }
    // A previous test's app logs its app_background when terminated: end it before the run's window starts.
    XCUIApplication().terminate()
    let startedAt = Date().addingTimeInterval(-1)

    // 1. Cold launch.
    let app = launch(api: .live(url))
    XCTAssertTrue(el(app, "study.front").waitFor(timeout: 15), "study.front missing at launch")
    Thread.sleep(forTimeInterval: 3)  // every launch load answers
    snapshot("study-167-launch", appearance: .light)
    // 2-3. Background (stays 4 s), foreground.
    XCUIDevice.shared.press(.home)
    _ = poll(timeout: 3) { app.state != .runningForeground }
    Thread.sleep(forTimeInterval: 4)
    app.activate()
    XCTAssertTrue(el(app, "study.front").waitFor(timeout: 15), "study.front missing after foreground")
    Thread.sleep(forTimeInterval: 3)
    snapshot("study-167-foreground", appearance: .light)
    XCUIDevice.shared.press(.home)
    _ = poll(timeout: 3) { app.state != .runningForeground }
    Thread.sleep(forTimeInterval: 4)
    // 4. Foreground, rate, background at once; stay in the background 8 s.
    app.activate()
    XCTAssertTrue(el(app, "study.reveal").waitFor(timeout: 15), "study.reveal missing after 2nd foreground")
    Thread.sleep(forTimeInterval: 2)
    el(app, "study.reveal").tap()
    XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "study.rate.good missing")
    el(app, "study.rate.good").tap()
    XCUIDevice.shared.press(.home)
    _ = poll(timeout: 3) { app.state != .runningForeground }
    Thread.sleep(forTimeInterval: 8)
    app.activate()
    Thread.sleep(forTimeInterval: 4)
    snapshot("study-167-after-rating", appearance: .light)

    func data(_ event: [String: Any]) -> [String: Any] { event["data"] as? [String: Any] ?? [:] }
    func kind(_ event: [String: Any], _ name: String) -> Bool { event["kind"] as? String == name }
    func at(_ event: [String: Any]) -> Date { isoDate(event["at"]) ?? .distantPast }
    // Final flush: background; a round whose events miss the last foreground's queue_fetched backgrounds again.
    var found: [[String: Any]] = []
    var arrived = false
    for round in 1...3 where !arrived {
      if round > 1 { app.activate(); Thread.sleep(forTimeInterval: 3) }
      XCUIDevice.shared.press(.home)
      arrived = poll(timeout: 10) {
        if let events = self.fetchEvents(url) { found = events.filter { at($0) >= startedAt } }
        let backgrounds = found.filter { kind($0, "app_background") }.count
        let foregrounds = found.filter { kind($0, "queue_fetched") && data($0)["trigger"] as? String == "foreground" }
        return backgrounds >= 4 && foregrounds.count >= 3
      }
    }
    app.activate()
    let json = (try? JSONSerialization.data(withJSONObject: found, options: [.sortedKeys])) ?? Data()
    let attachment = XCTAttachment(data: json, uniformTypeIdentifier: "public.json")
    attachment.name = "167-events-live"
    attachment.lifetime = .keepAlways
    add(attachment)
    print("167-EVENTS-LIVE " + String(decoding: json, as: UTF8.self))
    XCTAssertTrue(arrived, "167: events missing after the final flushes")

    // Window bounds, in time order: [start, bg1, fg1, bg2, fg2, bg3, fg3, bg4, …].
    let lifecycle = found.filter { kind($0, "app_foreground") || kind($0, "app_background") }
      .map { ($0["kind"] as? String ?? "", at($0)) }
      .sorted { $0.1 < $1.1 }
    var bounds: [Date] = [startedAt]
    var expected = "app_background"
    for (name, date) in lifecycle where name == expected {
      bounds.append(date)
      expected = expected == "app_background" ? "app_foreground" : "app_background"
    }
    guard bounds.count >= 8 else { return XCTFail("167: lifecycle events \(lifecycle.map(\.0))") }
    let requests = found.filter { kind($0, "request") }
    let fetched = found.filter { kind($0, "queue_fetched") }
    func start(_ event: [String: Any]) -> Date { at(event).addingTimeInterval(-Double(data(event)["ms"] as? Int ?? 0) / 1000) }
    // Foreground windows (even i) by session: each foreground opens one, and its load may start a millisecond before
    // `app_foreground` is stamped. Background windows (odd i) by request start, with that 100 ms of slack at the end.
    func session(_ i: Int) -> String? {
      found.first { kind($0, "app_foreground") && at($0) >= bounds[i] && at($0) < bounds[i + 1] }?["session"] as? String
    }
    func requestsIn(_ i: Int) -> [[String: Any]] {
      if i.isMultiple(of: 2) { return requests.filter { $0["session"] as? String == session(i) } }
      return requests.filter { start($0) >= bounds[i] && start($0) < bounds[i + 1].addingTimeInterval(-0.1) }
    }
    func triggersIn(_ i: Int) -> [String] {
      fetched.filter { $0["session"] as? String == session(i) }.map { data($0)["trigger"] as? String ?? "?" }
    }
    func describe(_ events: [[String: Any]]) -> [String] {
      events.map { e in
        let d = data(e)
        return "\(d["method"] ?? "") \(d["route"] ?? "") \(d["status"] ?? "") \(d["error"] ?? "") \(d["ms"] ?? "")ms"
      }
    }
    func gets(_ events: [[String: Any]], _ route: String) -> Int {
      events.filter { data($0)["method"] as? String == "GET" && data($0)["route"] as? String == route }.count
    }
    let names = ["launch", "background 1", "foreground 1", "background 2", "foreground 2 (rating)",
                 "background 3 (after rating)", "foreground 3"]
    report("167 live", names.indices.map { "\(names[$0]): requests \(describe(requestsIn($0))) queue_fetched \(triggersIn($0))" })

    let launchRequests = requestsIn(0)
    XCTAssertEqual(gets(launchRequests, "/cards/due"), 1, "167 #1 cold launch /cards/due: \(describe(launchRequests))")
    XCTAssertEqual(gets(launchRequests, "/stats"), 1, "167 #1 cold launch /stats: \(describe(launchRequests))")
    XCTAssertEqual(triggersIn(0), ["appear"], "167 #1 cold launch queue_fetched")
    let foregroundRequests = requestsIn(2)
    XCTAssertEqual(gets(foregroundRequests, "/cards/due"), 1, "167 #2 foreground /cards/due: \(describe(foregroundRequests))")
    XCTAssertEqual(gets(foregroundRequests, "/stats"), 1, "167 #2 foreground /stats: \(describe(foregroundRequests))")
    XCTAssertEqual(triggersIn(2), ["foreground"], "167 #2 foreground queue_fetched")
    for i in [1, 3, 5] {
      XCTAssertEqual(requestsIn(i).count, 0, "167 #3 requests started in \(names[i]): \(describe(requestsIn(i)))")
    }
    let timedOut = requests.filter { data($0)["error"] as? String == "timedOut" }
    XCTAssertEqual(timedOut.count, 0, "167 #3/#4 timedOut requests: \(describe(timedOut))")
    let rating = requestsIn(4)
    XCTAssertTrue(rating.contains { data($0)["method"] as? String == "POST" }, "167 #4 the rating's POST: \(describe(rating))")
    for event in rating {
      let status = data(event)["status"] as? Int ?? 0
      XCTAssertTrue(status != 0 || data(event)["error"] as? String == "cancelled", "167 #4 failed: \(describe([event]))")
    }
  }

  // MARK: - Helpers

  private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.withLock { defer { value += 1 }; return value } }
  }

  @MainActor
  private func studyAll(_ app: XCUIApplication) {
    for card in Self.cards {
      waitForLabel(el(app, "study.front"), card.front, timeout: 15)
      el(app, "study.reveal").tap()
      waitForLabel(el(app, "study.back"), card.back, timeout: 5)
      el(app, "study.rate.good").tap()
    }
    waitForLabel(el(app, "study.message"), "All caught up", timeout: 10)
  }

  /// Event arrays of each POST /activity the stub received, in arrival order.
  private func activityPosts(_ stub: StubAPIServer) -> [[[String: Any]]] {
    stub.requests.filter { $0.method == "POST" && $0.path.hasSuffix("/activity") }.map { request in
      let object = try? JSONSerialization.jsonObject(with: Data(request.body.utf8)) as? [String: Any]
      return object?["events"] as? [[String: Any]] ?? []
    }
  }

  private func isoDate(_ value: Any?) -> Date? {
    guard let string = value as? String else { return nil }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: string)
  }

  /// Milliseconds from `start` until `condition` holds (checked continuously, ~5 ms apart).
  @MainActor
  private func ms(since start: Date, _ what: String, _ condition: () -> Bool) -> Double {
    while !condition() {
      if Date().timeIntervalSince(start) > 10 {
        XCTFail("\(what): not reached in 10 s")
        return 10_000
      }
      Thread.sleep(forTimeInterval: 0.005)
    }
    return (Date().timeIntervalSince(start) * 1000).rounded()
  }

  /// Per round: the mode's launch median minus `off`'s launch median of the same round.
  private func pairedDeltas(_ samples: [[Double]], than off: [[Double]]) -> [Double] {
    zip(samples, off).map { median($0) - median($1) }
  }

  /// 3 SE of a median paired difference, from the spread of every paired series of the run around its own median
  /// (σ ≈ 1.4826·MAD over all 4 series × rounds; SE ≈ 1.2533·σ/√rounds). Pooled: 4 points alone gave a MAD that
  /// shrank to nothing whenever 3 rounds happened to agree.
  private func pairedNoise(_ series: [[Double]]) -> Double {
    let residuals = series.flatMap { deltas in deltas.map { $0 - median(deltas) } }
    let sigma = 1.4826 * median(residuals.map(abs))
    return 3 * 1.2533 * sigma / Double(series.first?.count ?? 1).squareRoot()
  }

  /// #31 ("medians differ by under 50 ms from off") as a check that holds on a loaded runner. Three changes from a
  /// literal `abs(Δmedian) < 50` over pooled samples:
  /// - One-sided: logging can only cost time, so only "slower than off" fails. A mode *faster* than off is runner
  ///   noise (CI once measured hung 118 ms faster than off); #30's identical screens guard against a mode skipping work.
  /// - Paired by round: the unit is a launch (its samples share one simulator state and one stretch of runner load),
  ///   so each round compares the mode's launch median with `off`'s launch median of the same round (launched next to
  ///   it), and the check takes the median of those differences. Pooled samples treated launches as independent: a
  ///   slow stretch of the CI VM during one launch looked like a slowdown of that mode, with a too-small SE (CI run
  ///   46380869391: hung reveal +234 ms pooled, one round alone +555 ms).
  /// - The budget follows the instrument: a sample is tap → element seen through XCUITest queries (~400 ms of `off`
  ///   on a quiet Mac, 029 QA report; 500-600 ms on CI, where every query is slower). The spec's 50 ms is applied
  ///   at that local speed: 50 ms × off median / 400 ms (never under 50), and widened to the noise the run itself
  ///   measured: 3 standard errors of a median paired difference (`pairedNoise`). A real regression (blocking on
  ///   the network: seconds) fails in every round and still fails.
  @discardableResult
  private func assertNotSlower(_ deltas: [Double], off: [[Double]], noise: Double, _ what: String,
                               file: StaticString = #filePath, line: UInt = #line) -> String {
    let delta = median(deltas)
    let budget = max(50, 50 * median(off.flatMap { $0 }) / 400)
    let tolerance = max(budget, noise)
    let summary = String(format: "%@ median paired Δ %+.1f ms vs off (per round %@), tolerance %.1f ms = "
                           + "max(50 ms at local speed %.1f, 3 SE %.1f)",
                         what, delta, deltas.map { String(format: "%+.0f", $0) }.joined(separator: " "),
                         tolerance, budget, noise)
    XCTAssertLessThan(delta, tolerance, summary, file: file, line: line)
    return summary
  }

  private func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    let mid = sorted.count / 2
    return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
  }

  /// Screen point at the element's centre, so the timed tap doesn't include resolving the element.
  @MainActor
  private func point(_ app: XCUIApplication, _ id: String) -> XCUICoordinate {
    let frame = el(app, id).frame
    return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY))
  }

  /// Lets the reveal fade / card transition finish so screenshots compare like for like.
  @MainActor
  private func settle() { Thread.sleep(forTimeInterval: 0.8) }

  /// Sorted identifiers of every element on screen (the "same elements" of #30), plus alert / sheet counts.
  @MainActor
  private func signature(_ app: XCUIApplication) -> [String] {
    let ids = app.descendants(matching: .any).allElementsBoundByIndex.map(\.identifier).filter { !$0.isEmpty }
    return ids.sorted() + ["alerts=\(app.alerts.count)", "sheets=\(app.sheets.count)"]
  }

  private func report(_ title: String, _ lines: [String]) {
    XCTContext.runActivity(named: title + ": " + lines.joined(separator: " | ")) { _ in }
    lines.forEach { print("\(title): \($0)") }
  }

  private func events(_ url: String) throws -> [[String: Any]] {
    try XCTUnwrap(fetchEvents(url), "GET /activity: no JSON list from \(url)")
  }

  /// `GET /activity`, or nil (nothing recorded) when the API doesn't answer a JSON list in time.
  private func fetchEvents(_ url: String) -> [[String: Any]]? {
    fetch("\(url)/activity?limit=1000").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] }
  }

  private func liveJSON(_ url: String) throws -> Any {
    let data = try XCTUnwrap(fetch(url), "no response from \(url)")
    return try JSONSerialization.jsonObject(with: data)
  }

  /// The body of `GET url`, or nil after 30 s: CI's overloaded runners stall the local API ~10 s at times.
  private func fetch(_ url: String) -> Data? {
    var request = URLRequest(url: URL(string: url)!)
    request.timeoutInterval = 30
    if let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    nonisolated(unsafe) var result: Data?
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: request) { data, _, _ in
      result = data
      done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + liveRequestTimeout)
    return result
  }
}
