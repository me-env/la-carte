import XCTest

/// Spec 040: Study shows the right screen on its first frame, from what the app already knows; the network only
/// confirms afterwards. Mock deck (`LA_CARTE_API=mock`: serendipity, la carte, ephemeral) with spec 040's QA hooks:
/// `LA_CARTE_DUE_IN` (every card a review due that many seconds after launch, real clock), `LA_CARTE_LATENCY_MS`
/// (5000: a network-gated path can't pass the 2 s limits) and `LA_CARTE_KEEP_QUEUE=1` (keep the saved queue across a
/// launch). Recordings of these tests (`--record`) are AC 17's evidence.
final class InstantFrameUITests: XCTestCase {
  static let fronts = ["serendipity", "la carte", "ephemeral"]
  static let slow = "5000"

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - AC 15: warm foreground, zero wait

  /// QA's reading of AC 15 (the spec's "rate every card, then wait" can't meet `DUE_IN`, which makes every card a
  /// future review): launch caught up with every card due 30 s after launch, let the app fetch the upcoming queue
  /// (2 × 5 s of latency), press Home, wait past the due time, `activate()`. The card must be there ≤ 2 s after
  /// `activate()` returns, and "All caught up" gone once its cross-fade is over (see `assertResumedAtOnce`).
  /// All waits count from when the test *sees* caught up, which is never earlier than the app reached it: the
  /// upcoming fetch is then done by `caughtUp + 5 s` and the cards due by `caughtUp + 25 s`, however slow the
  /// runner's queries (CI: 10 s per query seen). 30 s (not 15) leaves room for that lag before going Home.
  @MainActor
  func testInstantFrame_warmResume() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock, environment: ["LA_CARTE_DUE_IN": "30", "LA_CARTE_LATENCY_MS": Self.slow])
      waitForLabel(el(app, "study.message"), "All caught up", timeout: 15)
      // The mock's clock starts when the app builds its client; the first load takes 5 s, so caught up shows ~5 s
      // after it: the cards are due ≤ 25 s after this moment (the subtitle says so too).
      let caughtUp = Date()
      let nextDue = el(app, "study.nextDue")
      XCTAssertTrue(nextDue.waitFor(timeout: 5), "study.nextDue missing while caught up")
      let nextDueLabel = nextDue.label  // read once: the line counts down every second
      XCTContext.runActivity(named: "caught up: \(nextDueLabel)") { _ in }
      XCTAssertFalse(nextDueLabel.contains("ago"), "nextDue: \(nextDueLabel)")
      Thread.sleep(forTimeInterval: 1)
      snapshot("study-caughtup-before-resume", appearance: appearance)

      // The upcoming fetch answers ≤ 5 s after caught up; leave some margin, then go Home.
      sleep(until: caughtUp.addingTimeInterval(8))
      XCUIDevice.shared.press(.home)
      _ = poll(timeout: 3) { app.state != .runningForeground }  // as backgroundAndReactivate: state may lag (the recording shows Home)
      sleep(until: caughtUp.addingTimeInterval(29))  // due ≤ 25 s after caught up: ≥ 4 s past it

      app.activate()
      assertResumedAtOnce(app, "AC 15 \(appearance == .dark ? "dark" : "light")")
      XCTAssertEqual(el(app, "study.front").label, Self.fronts[0])
      Thread.sleep(forTimeInterval: 0.5)  // the 0.25 s cross-fade is over
      snapshot("study-resumed", appearance: appearance)

      // Reconciliation (5 s of latency): the same card stays, unrevealed, and nothing flashes in between.
      var sawCaughtUp = false
      _ = poll(timeout: 8) {
        if el(app, "study.message").exists { sawCaughtUp = true }
        return false
      }
      XCTAssertFalse(sawCaughtUp, "study.message appeared during the reconciliation")
      XCTAssertEqual(el(app, "study.front").label, Self.fronts[0], "the card changed after the reconciliation")
      waitForCounter(app, "3 to review")
      snapshot("study-resumed-reconciled", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - AC 17: the cross-fade, seen while the app is open (chart closed and open)

  /// Caught up with the cards due 15 s after launch, app in the foreground: the 018 timer promotes at the due time.
  /// The recording shows caught up → card in one cross-fade; once with the memory chart open (logo tapped), whose
  /// curves must fade with the screen, not vanish first. Screenshots are only for orientation; the recording is
  /// the evidence (`recordings/testInstantFrame_dueWhileOpen.mp4`, activities.tsv marks each step).
  /// The due time counts from when the test sees caught up (the app's clock starts at client build, up to ~15 s
  /// after `launch()` on a busy CI runner): caught up comes 5 s into the mock clock, so the cards are due ≤ 10 s later.
  @MainActor
  func testInstantFrame_dueWhileOpen() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      for chart in [false, true] {
        XCUIDevice.shared.appearance = appearance
        let app = launch(api: .mock, environment: ["LA_CARTE_DUE_IN": "15", "LA_CARTE_LATENCY_MS": Self.slow])
        waitForLabel(el(app, "study.message"), "All caught up", timeout: 15)
        let caughtUp = Date()
        let name = chart ? "study-caughtup-chart" : "study-caughtup-due"
        if chart {
          el(app, "study.logo").tap()
          XCTAssertTrue(el(app, "curves.chart").waitFor(timeout: 5), "curves.chart missing after tapping the logo")
        }
        snapshot(name, appearance: appearance)
        XCTContext.runActivity(named: "AC 17: waiting for the due card (\(chart ? "chart open" : "chart closed"))") { _ in }
        let cardShown = el(app, "study.card").waitFor(timeout: max(8, caughtUp.addingTimeInterval(18).timeIntervalSinceNow))
        XCTContext.runActivity(named: "AC 17: study.card in the tree") { _ in }
        XCTAssertTrue(cardShown, "study.card never showed after the due time")
        XCTAssertEqual(el(app, "study.front").label, Self.fronts[0])
        waitForAbsence(el(app, "study.message"), timeout: 1, "study.message still in the tree after the card showed")
        Thread.sleep(forTimeInterval: 0.5)
        snapshot(chart ? "study-due-from-chart" : "study-due", appearance: appearance)
        Thread.sleep(forTimeInterval: 5)  // reconciliation lands in the recording too
        XCTAssertEqual(el(app, "study.front").label, Self.fronts[0], "the card changed after the reconciliation")
        app.terminate()
      }
    }
  }

  // MARK: - AC 16: cold launch, zero wait (+ AC 17's first-ever load)

  /// First launch (no `KEEP_QUEUE`: starts clean) with every card already due; rate the first, so "la carte" is on
  /// screen. Relaunch slow with `KEEP_QUEUE=1`: "la carte" within 2 s, and still after the server answers (its own
  /// first card is serendipity again, but the visible card is still served, so it stays). Relaunch slow without
  /// `KEEP_QUEUE`: nothing at 2 s (empty as today), then the first-ever load fades the card in.
  @MainActor
  func testInstantFrame_coldLaunchRestored() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      var app = launch(api: .mock, environment: ["LA_CARTE_DUE_IN": "-60"])
      waitForLabel(el(app, "study.front"), Self.fronts[0], timeout: 10)
      waitForCounter(app, "3 to review")
      revealCard(app, back: "finding something good without looking for it")
      el(app, "study.rate.good").tap()
      waitForLabel(el(app, "study.front"), Self.fronts[1])
      waitForCounter(app, "2 to review")
      Thread.sleep(forTimeInterval: 1)  // the snapshot is written
      app.terminate()

      app = launch(api: .mock, environment: ["LA_CARTE_DUE_IN": "-60", "LA_CARTE_LATENCY_MS": Self.slow,
                                             "LA_CARTE_KEEP_QUEUE": "1"])
      let launched = Date()
      let cardShown = el(app, "study.card").waitFor(timeout: 2)
      let shownAfter = Date().timeIntervalSince(launched)
      XCTContext.runActivity(named: "AC 16 \(appearance == .dark ? "dark" : "light"): study.card after "
                             + "\(String(format: "%.2f", shownAfter)) s") { _ in }
      XCTAssertTrue(cardShown, "study.card not shown ≤ 2 s after launch() (\(shownAfter) s)")
      XCTAssertEqual(el(app, "study.front").label, Self.fronts[1], "restored a different card")
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("study-launch-restored", appearance: appearance)
      var sawOther = false
      _ = poll(timeout: 8) {
        if el(app, "study.message").exists || el(app, "study.front").label != Self.fronts[1] { sawOther = true }
        return false
      }
      XCTAssertFalse(sawOther, "the restored card was replaced or a message showed during the reconciliation")
      XCTAssertEqual(el(app, "study.front").label, Self.fronts[1], "the restored card changed after reconciliation")
      waitForCounter(app, "3 to review")  // the fresh mock serves all three again
      snapshot("study-launch-reconciled", appearance: appearance)
      app.terminate()

      // Without KEEP_QUEUE the test launch starts empty (bootstrap drops the saved queue), as before 040.
      app = launch(api: .mock, environment: ["LA_CARTE_DUE_IN": "-60", "LA_CARTE_LATENCY_MS": Self.slow])
      let fresh = Date()
      XCTContext.runActivity(named: "AC 17: first-ever load starts") { _ in }
      XCTAssertFalse(el(app, "study.card").exists, "a card on the first frame without LA_CARTE_KEEP_QUEUE")
      XCTAssertFalse(el(app, "study.message").exists, "a message on the first frame without LA_CARTE_KEEP_QUEUE")
      sleep(until: fresh.addingTimeInterval(2))
      XCTAssertFalse(el(app, "study.card").exists, "a card 2 s into a 5 s load without LA_CARTE_KEEP_QUEUE")
      snapshot("study-launch-fresh-loading", appearance: appearance)
      XCTAssertTrue(el(app, "study.card").waitFor(timeout: 10), "study.card never showed on the fresh launch")
      XCTContext.runActivity(named: "AC 17: first-ever load, card in the tree") { _ in }
      XCTAssertEqual(el(app, "study.front").label, Self.fronts[0])
      Thread.sleep(forTimeInterval: 1)
      snapshot("study-launch-fresh", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - AC 20 (live, scripts/e2e.sh)

  /// On the unseeded API (net zero, like 038 #19): the runner adds one card and rates it Forgot over REST, so it is a
  /// learning card due in about a minute. The app opens caught up, goes Home, comes back after the due time: the card
  /// is there at once and stays after the real API answers. The card is deleted again (the empty-deck check).
  @MainActor
  func testInstantFrame_resume_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    let created = try XCTUnwrap(
      liveJSON(url + "/cards", method: "POST", body: #"{"front":"beacon","back":"a guiding light"}"#)
        as? [String: Any])
    let id = try XCTUnwrap(created["id"] as? String, "POST /cards: \(created)").lowercased()
    addTeardownBlock { _ = self.liveJSON(url + "/cards/\(id)", method: "DELETE") }
    let reviewed = try XCTUnwrap(
      liveJSON(url + "/cards/\(id)/review", method: "POST", body: #"{"rating":"again"}"#) as? [String: Any])
    let dueText = try XCTUnwrap(reviewed["due"] as? String, "review: \(reviewed)")
    let due = try XCTUnwrap(parseDate(dueText), "unparsable due \(dueText)")
    XCTContext.runActivity(named: "AC 20: beacon due \(dueText) (in \(Int(due.timeIntervalSinceNow)) s)") { _ in }
    XCTAssertLessThan(due.timeIntervalSinceNow, 180, "the seeded card is due too late for this test: \(dueText)")

    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    waitForLabel(el(app, "study.message"), "All caught up", timeout: 15)
    snapshot("study-live-caughtup-before-resume", appearance: .light)
    Thread.sleep(forTimeInterval: 3)  // the upcoming queue is fetched
    XCUIDevice.shared.press(.home)
    _ = poll(timeout: 3) { app.state != .runningForeground }  // as backgroundAndReactivate: state may lag (the recording shows Home)
    sleep(until: due.addingTimeInterval(3))

    app.activate()
    assertResumedAtOnce(app, "AC 20")
    XCTAssertEqual(el(app, "study.front").label, "beacon")
    Thread.sleep(forTimeInterval: 0.5)
    snapshot("study-live-resumed", appearance: .light)
    Thread.sleep(forTimeInterval: 4)  // the real API has answered
    XCTAssertFalse(el(app, "study.message").exists, "a message replaced the card after the live reconciliation")
    XCTAssertEqual(el(app, "study.front").label, "beacon", "the card changed after the live reconciliation")
    waitForCounter(app, "1 to review")
    snapshot("study-live-resumed-reconciled", appearance: .light)
  }

  // MARK: - Spec 048: a (re)learning card due within 15 s is shown now (AC 11–13)

  /// AC 11: every card is `relearning`, due 10 s after the mock clock starts (`LA_CARTE_RELEARN_IN=10`), so it is
  /// servable already (15 s lead): Study shows the card at once and "All caught up" never appears, before the card
  /// nor while it stays on screen past its due.
  @MainActor
  func testNearDue_relearningShownAtOnce() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock, environment: ["LA_CARTE_RELEARN_IN": "10"])
      var sawCaughtUp = false
      let shown = poll(timeout: 15) {
        if el(app, "study.message").exists { sawCaughtUp = true }
        return el(app, "study.front").exists
      }
      XCTAssertTrue(shown, "study.front never showed")
      XCTAssertEqual(el(app, "study.front").label, Self.fronts[0])
      // Watch past the cards' due (≤ 10 s after launch on the mock clock): the card stays, no caught-up frame.
      let watchUntil = Date().addingTimeInterval(11)
      while Date() < watchUntil {
        if el(app, "study.message").exists { sawCaughtUp = true }
        Thread.sleep(forTimeInterval: 0.1)
      }
      XCTAssertFalse(sawCaughtUp, "\"All caught up\" (study.message) appeared with a relearning card due in 10 s")
      XCTAssertFalse(el(app, "study.nextDue").exists, "study.nextDue shown with the card")
      XCTAssertEqual(el(app, "study.front").label, Self.fronts[0], "the card changed")
      snapshot("study-neardue-card", appearance: appearance)
      app.terminate()
    }
  }

  /// AC 12: every card `relearning`, due 25 s after the mock clock starts (`LA_CARTE_RELEARN_IN=25`): caught up, the
  /// countdown reads ≤ 10 s (it targets due − 15 s), and the card replaces it at the countdown's end, before its
  /// due. The mock has no request log, so timing is judged against the app's own countdown: read at `read` with `n`
  /// seconds left, the card's due is ≥ `read + n − 1 + 15`; the card must be seen (end of the query that saw it)
  /// before `read + n + 14`, and not before `read + n − 1` (the countdown's end).
  @MainActor
  func testNearDue_relearningCountdownThenCard() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock, environment: ["LA_CARTE_RELEARN_IN": "25"])
      waitForLabel(el(app, "study.message"), "All caught up", timeout: 15)
      let (read, label, left) = readCountdown(app)
      XCTAssertTrue(label.hasPrefix("Next card in"), "study.nextDue: \(label)")
      XCTAssertLessThanOrEqual(left, 10, "countdown \(label): it should target the card's due − 15 s")
      XCTAssertFalse(el(app, "study.front").exists, "card shown while caught up")
      snapshot("study-neardue-countdown", appearance: appearance)

      let seen = firstSeen(el(app, "study.front"), timeout: Double(left) + 14)
      let seenText = seen.map { String(format: "%.1f s", $0.timeIntervalSince(read)) } ?? "never"
      XCTContext.runActivity(named: "AC 12: countdown '\(label)' read, card seen \(seenText) later") { _ in }
      guard let at = seen else { return XCTFail("the card never replaced the countdown") }
      XCTAssertGreaterThanOrEqual(at.timeIntervalSince(read), Double(left) - 1, "card shown before the countdown ended")
      XCTAssertLessThan(at.timeIntervalSince(read), Double(left) + 14, "card shown only at (or after) its due")
      XCTAssertEqual(el(app, "study.front").label, Self.fronts[0])
      waitForAbsence(el(app, "study.message"), timeout: 2, "\"All caught up\" still shown with the card")
      Thread.sleep(forTimeInterval: 0.5)  // the cross-fade is over
      snapshot("study-neardue-switched", appearance: appearance)
      app.terminate()
    }
  }

  /// AC 13: every card a `review` due 10 s after the mock clock starts (`LA_CARTE_DUE_IN=10`): reviews are not
  /// pulled early, so Study is caught up with the countdown and the card shows only once the countdown (its due)
  /// has passed.
  @MainActor
  func testNearDue_reviewKeepsExactDue() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock, environment: ["LA_CARTE_DUE_IN": "10"])
      waitForLabel(el(app, "study.message"), "All caught up", timeout: 15)
      let (read, label, left) = readCountdown(app)
      XCTAssertTrue(label.hasPrefix("Next card in"), "study.nextDue: \(label)")
      XCTAssertGreaterThan(left, 0, "countdown \(label)")
      XCTAssertFalse(el(app, "study.front").exists, "review card shown before its due")
      snapshot("study-neardue-review-countdown", appearance: appearance)

      let seen = firstSeen(el(app, "study.front"), timeout: Double(left) + 12)
      let seenText = seen.map { String(format: "%.1f s", $0.timeIntervalSince(read)) } ?? "never"
      XCTContext.runActivity(named: "AC 13: countdown '\(label)' read, card seen \(seenText) later") { _ in }
      guard let at = seen else { return XCTFail("the review card never showed after its due") }
      XCTAssertGreaterThanOrEqual(at.timeIntervalSince(read), Double(left) - 1,
                                  "review card shown before its due (pulled early)")
      XCTAssertEqual(el(app, "study.front").label, Self.fronts[0])
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("study-neardue-review-due", appearance: appearance)
      app.terminate()
    }
  }

  /// Reads `study.nextDue` once: when the query started, its label, and the whole seconds it says are left.
  @MainActor
  private func readCountdown(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line)
    -> (Date, String, Int) {
    let nextDue = el(app, "study.nextDue")
    XCTAssertTrue(nextDue.waitFor(timeout: 5), "study.nextDue missing while caught up", file: file, line: line)
    let read = Date()
    let label = nextDue.label
    let digits = label.split(whereSeparator: { !$0.isNumber }).first.flatMap { Int($0) }
    XCTAssertNotNil(digits, "no seconds in study.nextDue '\(label)'", file: file, line: line)
    XCTAssertTrue(label.contains("sec"), "study.nextDue '\(label)' is not in seconds", file: file, line: line)
    return (read, label, digits ?? 0)
  }

  /// When the query that first saw `element` ended (the latest moment it can have been on screen first), or nil.
  @MainActor
  private func firstSeen(_ element: XCUIElement, timeout: TimeInterval) -> Date? {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if element.exists { return Date() }
      Thread.sleep(forTimeInterval: 0.1)
    }
    return nil
  }

  // MARK: - Helpers

  /// After `activate()`: samples the tree every ~0.05 s for 2.5 s. `study.card` must exist ≤ 2 s after `activate()`
  /// returned (a network-gated path needs ≥ 5 s here), and `study.message` must be gone ≤ 0.5 s after the card came
  /// (the 0.25 s cross-fade keeps both in the tree meanwhile). AC 15's literal "not in the tree at the first query"
  /// can't be asserted: `activate()` returns before iOS has even started the zoom (recording: first zoom frame
  /// ~0.06 s after it returned), i.e. before the app is told it is coming back, so the first query still reads the
  /// backgrounded tree.
  /// Until the card shows, only `study.card` is queried: `study.message` before the card counts for nothing, and on a
  /// loaded runner each query takes ~1 s, so an interleaved message query doubled the sampling step (CI 47593239036:
  /// card query 0 s → false, message query 1.06 s, next card query at 2.07 s → true, failed at "2.07 s").
  @MainActor
  private func assertResumedAtOnce(_ app: XCUIApplication, _ label: String,
                                   file: StaticString = #filePath, line: UInt = #line) {
    let activated = Date()
    var messageWithCard: Bool?
    var cardAt: TimeInterval?
    var messageLastSeen: TimeInterval?
    var cardQueryTook: TimeInterval = 0
    // Each check is timed from when it starts: the app answered as of that query, and a slow runner's query latency
    // (CI: 1–3 s per query seen) is not app time. The card is checked first, the activity logs the query's duration.
    while Date().timeIntervalSince(activated) < 2.5 {
      let t = Date().timeIntervalSince(activated)
      if cardAt == nil {
        let card = el(app, "study.card").exists
        if card { cardAt = t; cardQueryTook = Date().timeIntervalSince(activated) - t }
      }
      if cardAt != nil {
        let m = Date().timeIntervalSince(activated)
        let message = el(app, "study.message").exists
        if messageWithCard == nil { messageWithCard = message }
        if message { messageLastSeen = m }
      }
      if let cardAt, Date().timeIntervalSince(activated) > cardAt + 0.6 { break }
      Thread.sleep(forTimeInterval: 0.05)
    }
    func fmt(_ t: TimeInterval?) -> String { t.map { String(format: "%.2f s", $0) } ?? "never" }
    XCTContext.runActivity(named: "\(label): study.message at the first query after the card = \(messageWithCard ?? false), "
                           + "study.card after \(fmt(cardAt)) (query took \(fmt(cardQueryTook))), "
                           + "study.message last seen \(fmt(messageLastSeen))") { _ in }
    guard let cardAt else {
      XCTFail("\(label): study.card not shown ≤ 2 s after activate()", file: file, line: line)
      return
    }
    XCTAssertLessThanOrEqual(cardAt, 2, "\(label): study.card only after \(fmt(cardAt))", file: file, line: line)
    if let messageLastSeen {
      XCTAssertLessThanOrEqual(messageLastSeen, cardAt + 0.5,
                               "\(label): \"All caught up\" still in the tree \(fmt(messageLastSeen)) after activate(), "
                               + "card at \(fmt(cardAt))", file: file, line: line)
    }
  }

  /// Waits on the runner's clock (not the app's) until `date`; returns at once if it has passed.
  private func sleep(until date: Date) {
    let left = date.timeIntervalSinceNow
    if left > 0 { Thread.sleep(forTimeInterval: left) }
  }

  private func parseDate(_ text: String) -> Date? {
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let plain = ISO8601DateFormatter()
    // The API sends UTC, sometimes without an offset (naive): read those as UTC too.
    let withZone = text.hasSuffix("Z") || text.contains("+") ? text : text + "Z"
    return fractional.date(from: withZone) ?? plain.date(from: withZone)
  }

  private func liveJSON(_ url: String, method: String = "GET", body: String? = nil) -> Any? {
    var request = URLRequest(url: URL(string: url)!)
    request.httpMethod = method
    if let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    if let body {
      request.httpBody = Data(body.utf8)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    var result: Data?
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: request) { data, _, _ in
      result = data
      done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + liveRequestTimeout)
    return result.flatMap { try? JSONSerialization.jsonObject(with: $0) }
  }
}
