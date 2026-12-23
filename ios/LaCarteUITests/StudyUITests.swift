import XCTest

/// Spec 001: Study session (home). Replaces spec 000's `testHome_*`.
/// Mock deck = `LA_CARTE_API=mock`: serendipity, la carte, ephemeral (all due, fixture order).
final class StudyUITests: XCTestCase {
  static let ratings = ["again", "good"]  // spec 011: hard/easy are drag-only
  static let fixtures: [(front: String, back: String)] = [
    ("serendipity", "finding something good without looking for it"),
    ("la carte", "the menu — and the map"),
    ("ephemeral", "lasting a very short time"),
  ]

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - Studying (criteria 1, 2, 3, 4, 8)

  /// #1 front centered + "3 new" (spec 021: new cards), #3 no ratings before reveal, #2 tap card / reveal button,
  /// #4 rate → next card unrevealed + decrement, #8 corner buttons present and 44pt.
  @MainActor
  func testStudy_frontRevealRateNext() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)

    // Front, unrevealed.
    assertFront(app, Self.fixtures[0].front, remaining: "3 new")
    assertCornerButtons(app)
    snapshot("study-front", appearance: .light)
    let frontBefore = el(app, "study.front").frame

    // Reveal by tapping the card (middle area).
    el(app, "study.card").tap()
    assertRevealed(app, front: Self.fixtures[0].front, back: Self.fixtures[0].back)
    assertFrontDidNotMove(app, from: frontBefore)
    assertCornerButtons(app)
    snapshot("study-revealed", appearance: .light)

    // Rate → next card, unrevealed, remaining decrements.
    el(app, "study.rate.good").tap()
    assertFront(app, Self.fixtures[1].front, remaining: "2 new")

    // Reveal with the "Show answer" button this time.
    let secondBefore = el(app, "study.front").frame
    XCTAssertGreaterThanOrEqual(el(app, "study.reveal").frame.height, 43.99,
                                "study.reveal hit area under 44pt: \(el(app, "study.reveal").frame)")
    el(app, "study.reveal").tap()
    assertRevealed(app, front: Self.fixtures[1].front, back: Self.fixtures[1].back)
    assertFrontDidNotMove(app, from: secondBefore)
    el(app, "study.rate.again").tap()
    assertFront(app, Self.fixtures[2].front, remaining: "1 new")
  }

  /// #4 + #5: rate every due card (each rating button once at least) → "All caught up" + "Next card in…".
  @MainActor
  func testStudy_rateAllToCaughtUp() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    let plan = ["good", "again", "good"]
    for (index, card) in Self.fixtures.enumerated() {
      assertFront(app, card.front, remaining: "\(3 - index) new")
      el(app, index.isMultiple(of: 2) ? "study.card" : "study.reveal").tap()
      assertRevealed(app, front: card.front, back: card.back)
      el(app, "study.rate.\(plan[index])").tap()
    }
    assertCaughtUp(app, nextDuePrefix: "Next card in")
    assertCornerButtons(app)
    snapshot("study-caught-up", appearance: .light)
  }

  /// #8 + spec 002 #1/#7: `study.deck` opens the deck sheet, `study.add` opens the "New card" editor; closing
  /// either without changes leaves the session untouched.
  @MainActor
  func testStudy_cornerButtonsTappable() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    assertFront(app, Self.fixtures[0].front, remaining: "3 new")

    XCTAssertTrue(el(app, "study.deck").isHittable, "study.deck not hittable")
    el(app, "study.deck").tap()
    waitForDeckTitle(app)
    swipeSheetDown(app, from: deckTitle(app))
    waitForAbsence(deckTitle(app), "deck sheet still open after swiping down")
    assertFront(app, Self.fixtures[0].front, remaining: "3 new")

    XCTAssertTrue(el(app, "study.add").isHittable, "study.add not hittable")
    el(app, "study.add").tap()
    waitForSheet(app, "New card")
    el(app, "editor.close").tap()
    waitForAbsence(editorBar(app), "editor still open after editor.close")
    assertFront(app, Self.fixtures[0].front, remaining: "3 new")
  }

  // MARK: - Stub-API states (criteria 4, 5, 6, 7)

  /// #6: `/stats` with `next_due: null` → "No cards yet" / "Ask your agent to add some" (as Deck and the widget, audit 2026-11-22 P0-5).
  @MainActor
  func testStudy_emptyDeck() throws {
    let server = StubAPIServer { request in
      if request.path.hasPrefix("/cards/due") { return .init(body: "[]") }
      if request.path.hasPrefix("/stats") { return .init(body: StubJSON.stats(total: 0, nextDue: nil)) }
      return .init(status: 404, body: "{}")
    }
    try server.start()
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(server.url))
    assertEmptyDeck(app)
    assertCornerButtons(app)
    snapshot("study-empty", appearance: .light)
    server.stop()
  }

  /// #7: API unreachable → "Can't reach your deck" + retry; when the API comes back, retry reloads due cards.
  @MainActor
  func testStudy_offlineThenRetry() throws {
    XCUIDevice.shared.appearance = .light
    let card = StubJSON.card(id: "22222222-2222-2222-2222-222222222222", front: "gratitude", back: "thank you")
    let server = StubAPIServer { request in
      if request.path.hasPrefix("/cards/due") { return .init(body: StubJSON.cards([card])) }
      // Spec 021 AC 17: a queue load fetches due cards and stats together; a failed stats call means offline.
      if request.path.hasPrefix("/stats") { return .init(body: StubJSON.stats(total: 1, nextDue: nil)) }
      return .init(status: 404, body: "{}")
    }
    // Server down: take an OS-picked port, then close it so it refuses connections.
    try server.start()
    server.stop()
    let app = launch(api: .live(server.url))
    assertOffline(app)
    snapshot("study-offline", appearance: .light)

    // Retry while still down → still offline (and still usable).
    el(app, "study.retry").tap()
    assertOffline(app)

    // API back → retry loads the due card.
    try server.start()
    el(app, "study.retry").tap()
    assertFront(app, "gratitude", remaining: "1 to review")
    XCTAssertFalse(el(app, "study.message").exists, "study.message still shown after a successful retry")
    XCTAssertFalse(el(app, "study.retry").exists, "study.retry still shown after a successful retry")
    snapshot("study-retry-recovered", appearance: .light)
    server.stop()
  }

  /// Spec 059 AC 8: the mock API is down at launch → "Can't reach your deck"; Home; the API comes back; on return
  /// `study.message` never reads "Can't reach your deck" (the reload's `/cards/due` is held open ~3 s so a stale
  /// offline screen would be seen), then the card shows. Light + dark.
  @MainActor
  func testStudy_offlineBackgroundForegroundRecovers() throws {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let card = StubJSON.card(id: "22222222-2222-2222-2222-222222222222", front: "gratitude", back: "thank you")
      let hold = DispatchGroup()
      hold.enter()
      var held = true
      defer { if held { hold.leave() } }
      let server = StubAPIServer { request in
        if request.path.hasPrefix("/cards/due") { return .init(body: StubJSON.cards([card]), hold: hold) }
        if request.path.hasPrefix("/stats") { return .init(body: StubJSON.stats(total: 1, nextDue: nil)) }
        return .init(status: 404, body: "{}")
      }
      // Down: take an OS-picked port, then close it so it refuses connections.
      try server.start()
      server.stop()
      let app = launch(api: .live(server.url))
      assertOffline(app)
      snapshot("study-offline", appearance: appearance)

      XCUIDevice.shared.press(.home)
      // As backgroundAndReactivate: `app.state` may lag behind Home (the recording shows the Home Screen).
      _ = poll(timeout: 3) { app.state != .runningForeground }
      try server.start()  // the API is back while the app is away
      Thread.sleep(forTimeInterval: 2)
      app.activate()

      // The reload is held open: sample the screen for ~3 s after the return.
      var staleSeen: TimeInterval?
      let activated = Date()
      while Date().timeIntervalSince(activated) < 3 {
        let message = el(app, "study.message")
        if message.exists, message.label == "Can't reach your deck" {
          staleSeen = Date().timeIntervalSince(activated)
          break
        }
        Thread.sleep(forTimeInterval: 0.1)
      }
      XCTAssertNil(staleSeen, "\"Can't reach your deck\" shown \(staleSeen ?? 0) s after the return (\(appearance))")
      XCTAssertTrue(server.requests.contains { $0.path.hasPrefix("/cards/due") }, "no queue reload on the return")
      XCTAssertFalse(el(app, "study.card").exists, "card shown while /cards/due was still held")
      snapshot("study-foreground-loading", appearance: appearance)

      held = false
      hold.leave()
      assertFront(app, "gratitude", remaining: "1 to review")
      XCTAssertFalse(el(app, "study.message").exists, "study.message still shown after the return")
      XCTAssertFalse(el(app, "study.retry").exists, "study.retry still shown after the return")
      snapshot("study-foreground-recovered", appearance: appearance)
      app.terminate()
      server.stop()
    }
  }

  /// Spec 059 AC 2/3 corner case: an inactive-only trip (Control Center, no `.background`) while offline turns the
  /// screen to loading; the return to `.active` must reload, not stay stuck on loading. The API comes back while
  /// Control Center is open, so the card must show well before the 30 s offline timer. Light + dark.
  @MainActor
  func testStudy_offlineControlCenterPeekReloads() throws {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let card = StubJSON.card(id: "33333333-3333-3333-3333-333333333333", front: "gratitude", back: "thank you")
      let server = StubAPIServer { request in
        if request.path.hasPrefix("/cards/due") { return .init(body: StubJSON.cards([card])) }
        if request.path.hasPrefix("/stats") { return .init(body: StubJSON.stats(total: 1, nextDue: nil)) }
        return .init(status: 404, body: "{}")
      }
      try server.start()
      server.stop()
      let app = launch(api: .live(server.url))
      assertOffline(app)

      // Control Center: drag down from the top-right corner.
      let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.005))
      top.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)))
      Thread.sleep(forTimeInterval: 1.5)
      snapshot("study-control-center", appearance: appearance)
      try server.start()
      // Close it: drag up from the bottom of Control Center.
      let bottom = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97))
      bottom.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))

      // `study.card` also exists on the blank loading screen: wait for the front's text.
      let requestsBefore = server.requests.count
      let shown = poll(timeout: 8) { self.el(app, "study.front").exists && self.el(app, "study.front").label == "gratitude" }
      XCTAssertTrue(shown, "no card 8 s after Control Center closed: stuck in loading? (\(appearance), "
                    + "\(server.requests.count - requestsBefore) requests since)")
      XCTAssertEqual(app.state, .runningForeground, "the app is not in front after closing Control Center")
      assertFront(app, "gratitude", remaining: "1 to review")
      Thread.sleep(forTimeInterval: 0.5)  // let the card's fade-in finish before the screenshot
      snapshot("study-control-center-recovered", appearance: appearance)
      app.terminate()
      server.stop()
    }
  }

  // MARK: - Live API (criterion 10)

  /// #10: scripts/e2e.sh seeds `greeting`/`hello` then `gratitude`/`thank you`. Reveal + rate good twice →
  /// "All caught up" + "Next card in…", and the API recorded both reviews.
  @MainActor
  func testStudy_revealRateToCaughtUp_liveAPI() throws {
    let url = try liveURL("LA_CARTE_API_URL")
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    assertFront(app, "greeting", remaining: "2 new")
    snapshot("study-live-front", appearance: .light)
    el(app, "study.card").tap()
    assertRevealed(app, front: "greeting", back: "hello")
    // Spec 011 #20 / 019: the first card is rated by an upward drag (0.13 card width up → good).
    // Slow, held at the end: on a loaded CI runner a quick synthesized drag reached the app as one coalesced move,
    // the pan began at the final point with ~0 translation and the release landed in the dead zone (no rating).
    let card = el(app, "study.card")
    let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -0.13 * card.frame.width)),
                withVelocity: .slow, thenHoldForDuration: 0.3)
    assertFront(app, "gratitude", remaining: "1 new")
    el(app, "study.reveal").tap()
    assertRevealed(app, front: "gratitude", back: "thank you")
    el(app, "study.rate.good").tap()
    assertCaughtUp(app, nextDuePrefix: "Next card in")
    snapshot("study-live", appearance: .light)

    let stats = try getJSON(url + "/stats")
    XCTAssertEqual(stats["reviewed_today"] as? Int, 2, "API stats after the session: \(stats)")
    XCTAssertEqual(stats["due"] as? Int, 0, "API stats after the session: \(stats)")
    XCTAssertNotNil(stats["next_due"] as? String, "API stats after the session: \(stats)")
  }

  /// #6 against the real API: scripts/e2e.sh starts a second, unseeded API (`next_due: null`).
  @MainActor
  func testStudy_emptyDeck_liveAPI() throws {
    let url = try liveURL("LA_CARTE_EMPTY_API_URL")
    clearLiveDeck(url)  // "No cards yet" needs no note at all: an earlier test's leftovers would read "All caught up"
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    assertEmptyDeck(app)
    snapshot("study-live-empty", appearance: .light)
  }

  // MARK: - Helpers

  @MainActor
  private func assertFront(_ app: XCUIApplication, _ front: String, remaining: String,
                           file: StaticString = #filePath, line: UInt = #line) {
    let frontEl = el(app, "study.front")
    waitForLabel(frontEl, front, file: file, line: line)
    waitForCounter(app, remaining, file: file, line: line)
    let window = app.windows.firstMatch.frame
    XCTAssertEqual(frontEl.frame.midX, window.midX, accuracy: 1, "study.front not centered: \(frontEl.frame)",
                   file: file, line: line)
    XCTAssertEqual(el(app, "study.remaining").frame.midX, window.midX, accuracy: 1,
                   "study.remaining not centered", file: file, line: line)
    XCTAssertFalse(el(app, "study.back").exists, "study.back visible before reveal", file: file, line: line)
    XCTAssertTrue(el(app, "study.reveal").waitFor(timeout: 5), "study.reveal missing", file: file, line: line)
    XCTAssertTrue(el(app, "study.reveal").isHittable, "study.reveal not hittable", file: file, line: line)
    XCTAssertEqual(el(app, "study.reveal").label, "Show answer", file: file, line: line)
    XCTAssertTrue(el(app, "study.card").exists, "study.card missing", file: file, line: line)
    for rating in Self.ratings {
      XCTAssertFalse(el(app, "study.rate.\(rating)").exists, "study.rate.\(rating) exists before reveal",
                     file: file, line: line)
    }
  }

  /// Layout note: "The front never moves on reveal" (the back's and rating row's space is reserved).
  @MainActor
  private func assertFrontDidNotMove(_ app: XCUIApplication, from before: CGRect,
                                     file: StaticString = #filePath, line: UInt = #line) {
    // Let the 0.25s fade settle, then compare.
    _ = el(app, "study.rate.good").waitFor(timeout: 3)
    _ = poll(timeout: 2) { abs(el(app, "study.front").frame.minY - before.minY) < 0.5 }  // 0.25 s fade
    let after = el(app, "study.front").frame
    XCTAssertEqual(after.minY, before.minY, accuracy: 0.5, "study.front moved on reveal: \(before) → \(after)",
                   file: file, line: line)
    XCTAssertEqual(after.midX, before.midX, accuracy: 0.5, "study.front moved on reveal: \(before) → \(after)",
                   file: file, line: line)
    XCTAssertEqual(after.height, before.height, accuracy: 0.5, "study.front resized on reveal: \(before) → \(after)",
                   file: file, line: line)
  }

  @MainActor
  private func assertRevealed(_ app: XCUIApplication, front: String, back: String,
                              file: StaticString = #filePath, line: UInt = #line) {
    let backEl = el(app, "study.back")
    waitForLabel(backEl, back, timeout: 5, file: file, line: line)
    XCTAssertEqual(el(app, "study.front").label, front, file: file, line: line)
    XCTAssertGreaterThanOrEqual(backEl.frame.minY, el(app, "study.front").frame.maxY - 1,
                                "study.back not below study.front", file: file, line: line)
    let window = app.windows.firstMatch.frame
    XCTAssertEqual(backEl.frame.midX, window.midX, accuracy: 1, "study.back not centered: \(backEl.frame)",
                   file: file, line: line)
    waitForAbsence(el(app, "study.reveal"), timeout: 3, "study.reveal still shown after reveal", file: file, line: line)
    let labels = ["again": "Forgot", "good": "Got it"]
    for rating in Self.ratings {
      let button = el(app, "study.rate.\(rating)")
      XCTAssertTrue(button.waitFor(timeout: 3), "study.rate.\(rating) missing", file: file, line: line)
      XCTAssertTrue(button.isEnabled, "study.rate.\(rating) disabled", file: file, line: line)
      XCTAssertEqual(button.label, labels[rating], file: file, line: line)
    }
    for gone in ["hard", "easy"] {
      XCTAssertFalse(el(app, "study.rate.\(gone)").exists, "study.rate.\(gone) exists (spec 011)", file: file, line: line)
    }
  }

  @MainActor
  private func assertEmptyDeck(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    waitForLabel(el(app, "study.message"), "No cards yet", timeout: 10, file: file, line: line)
    let detail = el(app, "study.detail")
    XCTAssertTrue(detail.waitFor(timeout: 5), "study.detail missing", file: file, line: line)
    XCTAssertEqual(detail.label, "Ask your agent to add some", file: file, line: line)
    let window = app.windows.firstMatch.frame
    for id in ["study.message", "study.detail"] {
      XCTAssertEqual(el(app, id).frame.midX, window.midX, accuracy: 1, "\(id) not centered", file: file, line: line)
    }
    XCTAssertGreaterThanOrEqual(detail.frame.minY, el(app, "study.message").frame.maxY - 1,
                                "study.detail not below study.message", file: file, line: line)
    for id in ["study.remaining", "study.card", "study.reveal", "study.retry", "study.nextDue"] {
      XCTAssertFalse(el(app, id).exists, "\(id) exists in the empty state", file: file, line: line)
    }
  }

  @MainActor
  private func assertCaughtUp(_ app: XCUIApplication, nextDuePrefix: String? = nil, nextDueLabel: String? = nil,
                              timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) {
    waitForLabel(el(app, "study.message"), "All caught up", timeout: timeout, file: file, line: line)
    let nextDue = el(app, "study.nextDue")
    XCTAssertTrue(nextDue.waitFor(timeout: 5), "study.nextDue missing", file: file, line: line)
    if let nextDueLabel { waitForLabel(nextDue, nextDueLabel, file: file, line: line) }
    if let nextDuePrefix {
      XCTAssertTrue(nextDue.label.hasPrefix(nextDuePrefix), "study.nextDue = '\(nextDue.label)'", file: file, line: line)
    }
    let window = app.windows.firstMatch.frame
    XCTAssertEqual(el(app, "study.message").frame.midX, window.midX, accuracy: 1, "study.message not centered",
                   file: file, line: line)
    XCTAssertEqual(nextDue.frame.midX, window.midX, accuracy: 1, "study.nextDue not centered", file: file, line: line)
    XCTAssertGreaterThanOrEqual(nextDue.frame.minY, el(app, "study.message").frame.maxY - 1,
                                "study.nextDue not below study.message", file: file, line: line)
    for id in ["study.remaining", "study.card", "study.front", "study.reveal", "study.retry"]
      + Self.ratings.map({ "study.rate.\($0)" }) {
      XCTAssertFalse(el(app, id).exists, "\(id) exists in the caught-up state", file: file, line: line)
    }
  }

  @MainActor
  private func assertOffline(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    waitForLabel(el(app, "study.message"), "Can't reach your deck", timeout: 20, file: file, line: line)
    let retry = el(app, "study.retry")
    XCTAssertTrue(retry.waitFor(timeout: 5), "study.retry missing", file: file, line: line)
    XCTAssertTrue(retry.isHittable, "study.retry not hittable", file: file, line: line)
    // 44pt within half a point: XCUI reports 43.67 (131px @3x) for a 44pt circle at a fractional origin.
    XCTAssertGreaterThanOrEqual(retry.frame.width, 43.5, "study.retry too narrow: \(retry.frame)", file: file, line: line)
    XCTAssertGreaterThanOrEqual(retry.frame.height, 43.5, "study.retry too short: \(retry.frame)", file: file, line: line)
    XCTAssertGreaterThanOrEqual(retry.frame.minY, el(app, "study.message").frame.maxY - 1,
                                "study.retry not below study.message", file: file, line: line)
    let window = app.windows.firstMatch.frame
    XCTAssertEqual(retry.frame.midX, window.midX, accuracy: 1, "study.retry not centered", file: file, line: line)
    for id in ["study.remaining", "study.card", "study.front", "study.reveal", "study.nextDue"]
      + Self.ratings.map({ "study.rate.\($0)" }) {
      XCTAssertFalse(el(app, id).exists, "\(id) exists in the offline state", file: file, line: line)
    }
    assertCornerButtons(app, file: file, line: line)
  }

  /// #8: deck top-left, add top-right, 44pt, same top margin, `study.remaining` (if any) on the same line.
  @MainActor
  private func assertCornerButtons(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let deck = el(app, "study.deck"), add = el(app, "study.add")
    XCTAssertTrue(deck.waitFor(timeout: 5), "study.deck missing", file: file, line: line)
    XCTAssertTrue(add.exists, "study.add missing", file: file, line: line)
    let window = app.windows.firstMatch.frame
    for (id, b) in [("study.deck", deck), ("study.add", add)] {
      XCTAssertTrue(b.isHittable, "\(id) not hittable", file: file, line: line)
      XCTAssertEqual(b.frame.width, 44, accuracy: 1, "\(id) not 44pt wide: \(b.frame)", file: file, line: line)
      XCTAssertEqual(b.frame.height, 44, accuracy: 1, "\(id) not 44pt tall: \(b.frame)", file: file, line: line)
    }
    XCTAssertLessThan(deck.frame.midX, window.width / 4, "study.deck not top-left: \(deck.frame)", file: file, line: line)
    XCTAssertGreaterThan(add.frame.midX, window.width * 3 / 4, "study.add not top-right: \(add.frame)", file: file, line: line)
    XCTAssertLessThan(deck.frame.maxY, window.height / 5, "study.deck not at the top: \(deck.frame)", file: file, line: line)
    XCTAssertEqual(deck.frame.minY, add.frame.minY, accuracy: 0.5, "corner buttons not aligned", file: file, line: line)
    // Symmetric side margins.
    XCTAssertEqual(deck.frame.minX - window.minX, window.maxX - add.frame.maxX, accuracy: 1,
                   "corner buttons have unequal side margins", file: file, line: line)
    let remaining = el(app, "study.remaining")
    if remaining.exists {
      XCTAssertEqual(remaining.frame.midY, deck.frame.midY, accuracy: 2,
                     "study.remaining not on the corner-button line", file: file, line: line)
    }
  }

  @MainActor
  private func assertRatingRowUsable(_ app: XCUIApplication, checkBackAbove: Bool = true,
                                     file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    let frames = Self.ratings.map { el(app, "study.rate.\($0)").frame }
    for (rating, f) in zip(Self.ratings, frames) {
      XCTAssertTrue(el(app, "study.rate.\(rating)").isHittable, "study.rate.\(rating) not hittable", file: file, line: line)
      XCTAssertTrue(window.contains(f), "study.rate.\(rating) outside the window: \(f)", file: file, line: line)
      XCTAssertGreaterThanOrEqual(f.height, 43.99, "study.rate.\(rating) hit area too short: \(f)", file: file, line: line)
      if checkBackAbove {
        XCTAssertGreaterThanOrEqual(f.minY, el(app, "study.back").frame.maxY - 1,
                                    "study.rate.\(rating) overlaps the back text", file: file, line: line)
      }
    }
    for (i, a) in frames.enumerated() {
      for b in frames[(i + 1)...] {
        let overlap = a.intersection(b)
        XCTAssertTrue(overlap.isNull || overlap.width < 1 || overlap.height < 1,
                      "rating buttons overlap: \(a) / \(b)", file: file, line: line)
      }
    }
  }

  private func liveURL(_ name: String) throws -> String {
    guard let url = ProcessInfo.processInfo.environment[name], !url.isEmpty else {
      throw XCTSkip("\(name) not set — run scripts/e2e.sh")
    }
    return url
  }

  private func getJSON(_ url: String) throws -> [String: Any] {
    var request = URLRequest(url: URL(string: url)!)
    if let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    var result: Data?
    let done = expectation(description: "GET \(url)")
    URLSession.shared.dataTask(with: request) { data, _, _ in
      result = data
      done.fulfill()
    }.resume()
    wait(for: [done], timeout: liveRequestTimeout)
    let data = try XCTUnwrap(result, "no response from \(url)")
    return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
  }
}
