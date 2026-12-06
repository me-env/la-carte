import XCTest

/// Spec 035 (amended 2026-12-06): memory curves behind the caught-up logo. `study.logo` becomes a button once today's
/// curves are loaded; tapping it morphs the mark into `curves.chart` and swaps "All caught up" / the next-due line for
/// `curves.title` / `curves.caption`; tapping the chart plays the morph back to the still logo, with no refetch. The
/// maths (retrievability, sawtooth, window) and the fetch/clear rules are unit-tested in LaCarteKit (`CurvesFeature`);
/// here only what needs the screen: the chart appears and closes, its frame and colours, the texts, and the states
/// reached through the stub API (all-only, no reviews, failure, leaving caught-up).
final class CurvesUITests: XCTestCase {
  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - Mock deck (light + dark)

  /// AC 10, 12, 13 on the mock deck: rate its 3 cards → caught up (unchanged at rest) → the logo becomes a
  /// "Memory curves" button → tap → `curves.chart` ("Memory curves, 3 cards") replaces the mark, full width at 4:3,
  /// centred, the lead line the only pink on screen, "Forgetting curves" + the one-line caption below → tap the chart →
  /// back to the still 64 pt logo, "All caught up" and the next-due line → tap the logo → the chart again.
  @MainActor
  func testCurves_mockOpenAndClose() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      rateMockDeck(app)
      let logo = el(app, "study.logo")
      XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing on All caught up")
      waitForLabel(el(app, "study.message"), "All caught up")
      settle(1.5)  // launch mark draw-in
      XCTAssertEqual(logo.frame.width, 64, accuracy: 1, "study.logo not 64 pt at rest: \(logo.frame)")
      XCTAssertFalse(el(app, "curves.chart").exists, "curves.chart shown before the tap")
      XCTAssertFalse(el(app, "curves.title").exists, "curves.title shown before the tap")
      XCTAssertFalse(el(app, "curves.caption").exists, "curves.caption shown before the tap")
      let rest = restingState(app)
      snapshot("study-caughtUp", appearance: appearance)

      assertLogoIsButton(logo, "mock \(appearance)")
      openChart(app, logo: logo, frames: "study-curves-morph", appearance: appearance)
      let chart = el(app, "curves.chart")
      XCTAssertEqual(chart.label, "Memory curves, 3 cards", "chart label")
      assertChartTexts(app, rest)
      assertChartLayout(app, chart)
      assertAccentOnlyInChart(app, chart, appearance: appearance, "today \(appearance)")
      snapshot("study-curves-today", appearance: appearance)

      closeChart(app, rest, frames: "study-curves-close", appearance: appearance, "mock \(appearance)")
      snapshot("study-curves-closed", appearance: appearance)

      assertLogoIsButton(logo, "mock reopen \(appearance)")
      openChart(app, logo: logo)
      XCTAssertEqual(chart.label, "Memory curves, 3 cards", "chart label after reopening")
      assertChartTexts(app, rest)
      snapshot("study-curves-reopened", appearance: appearance)
      app.terminate()
    }
  }

  /// AC 12 in forest (`-theme forest`): same chart, forest tokens; the lead line the only pink; closes back.
  @MainActor
  func testCurves_mockForest() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock, theme: "forest")
    rateMockDeck(app)
    let logo = el(app, "study.logo")
    XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing")
    settle(1.5)
    let rest = restingState(app)
    snapshot("study-caughtUp-forest", appearance: .light)
    assertLogoIsButton(logo, "forest")
    openChart(app, logo: logo)
    let chart = el(app, "curves.chart")
    assertAccentOnlyInChart(app, chart, accent: RGB(237, 110, 140), "forest")
    assertChartTexts(app, rest)
    snapshot("study-curves-today-forest", appearance: .light)
    closeChart(app, rest, "forest")
    snapshot("study-curves-closed-forest", appearance: .light)
  }

  // MARK: - Stub API

  /// AC 13, no refetch: today's chart (stub: 2 cards today, 60 older) closes and reopens on the same 2 cards with no
  /// new `/cards/curves` request (only the prefetch of today's, `since` present).
  @MainActor
  func testCurves_closeReopenNoRefetch() throws {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let curves = StubCurves(today: 2, older: 60)
      let (server, app) = try launchStub(curves)
      defer { server.stop() }
      let logo = el(app, "study.logo")
      XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing")
      settle(1.5)
      let rest = restingState(app)
      assertLogoIsButton(logo, "stub \(appearance)")
      openChart(app, logo: logo)
      let chart = el(app, "curves.chart")
      XCTAssertEqual(chart.label, "Memory curves, 2 cards", "today chart label")
      assertChartTexts(app, rest)
      snapshot("study-curves-stub-today", appearance: appearance)
      let fetched = server.requests.filter { StubDeck.route($0.path) == "/cards/curves" }.count

      closeChart(app, rest, "stub \(appearance)")
      snapshot("study-curves-stub-closed", appearance: appearance)
      assertLogoIsButton(logo, "stub reopen \(appearance)")
      openChart(app, logo: logo)
      XCTAssertEqual(chart.label, "Memory curves, 2 cards", "chart label after reopening")
      XCTAssertEqual(server.requests.filter { StubDeck.route($0.path) == "/cards/curves" }.count, fetched,
                     "close + reopen refetched the curves")
      XCTAssertEqual(curves.requests.map(\.since), [true], "curves requests (since present?)")
      snapshot("study-curves-stub-reopened", appearance: appearance)
      app.terminate()
    }
  }

  /// Decision 4: a new user's first day (every card first seen minutes ago): "now" sits at the window's left edge.
  /// The chart and its "Now" label must be whole (spec: the past is a sliver at the left, like the logo).
  @MainActor
  func testCurves_firstDayNowAtLeftEdge() throws {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let (server, app) = try launchStub(StubCurves(today: 3, firstSeenToday: true))
      defer { server.stop() }
      let logo = el(app, "study.logo")
      XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing")
      assertLogoIsButton(logo, "first day \(appearance)")
      openChart(app, logo: logo)
      XCTAssertEqual(el(app, "curves.chart").label, "Memory curves, 3 cards")
      snapshot("study-curves-firstDay", appearance: appearance)
      app.terminate()
    }
  }

  /// AC 11 + 13 with Reduce Motion (set in the Settings app, set back off in teardown): the logo fades out and the
  /// chart fades in, and back on the tap; no morph, no slide. The frames sampled after each tap are attached
  /// (`study-curves-reduceMotion-open-…`, `…-close-…`) and judged by eye; the end states are checked as usual.
  @MainActor
  func testCurves_reduceMotionOpenClose() throws {
    setReduceMotion(true)
    addTeardownBlock { @MainActor in self.setReduceMotion(false) }
    XCUIDevice.shared.appearance = .light
    let (server, app) = try launchStub(StubCurves(today: 2, older: 60))
    defer { server.stop() }
    let logo = el(app, "study.logo")
    XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing")
    settle(1.5)
    let rest = restingState(app)
    assertLogoIsButton(logo, "reduce motion")
    openChart(app, logo: logo, frames: "study-curves-reduceMotion-open")
    XCTAssertEqual(el(app, "curves.chart").label, "Memory curves, 2 cards")
    assertChartTexts(app, rest)
    snapshot("study-curves-reduceMotion-today", appearance: .light)
    let frames = closeChart(app, rest, frames: "study-curves-reduceMotion-close", "reduce motion")
    snapshot("study-curves-reduceMotion-closed", appearance: .light)
    // No slide or jump: the logo fades in where it rests. Its card ink (sampled at rest) must never show in the 58 pt
    // just above that place (where a logo laid out in the lifted chart layout would sit) in any frame of the close.
    let card = ColorProbe(at3x: rest.shot)
      .colors(in: CGRect(x: rest.logo.midX + 16, y: rest.logo.maxY - 6, width: 1, height: 1), step: 1)[0]
    let above = CGRect(x: rest.logo.minX, y: rest.logo.minY - 64, width: rest.logo.width, height: 58)
    let inkAbove = frames.map { (ms: $0.ms, n: ColorProbe(at3x: $0.image).colors(in: above, step: 1)
      .filter { $0.isClose(to: card, tolerance: 40) }.count) }
    XCTContext.runActivity(named: "QA035 reduceMotion close: card ink \(card) above the rest place "
                           + inkAbove.map { "\($0.ms)ms \($0.n)" }.joined(separator: " ")) { _ in }
    XCTAssertTrue(inkAbove.allSatisfy { $0.n < 5 },
                  "Reduce Motion close: the logo shows above its rest place, then jumps down: \(inkAbove.filter { $0.n >= 5 })")
    // A second open and close, so a recording (`--record`) shows whether the open's fade differs between the first
    // and a later open (the frames above start too late to see a 0.25 s fade; judge the fade in the recording).
    settle(1.0)
    openChart(app, logo: logo)
    _ = closeChart(app, rest, "reduce motion, second time")
    app.terminate()
  }

  /// AC 9: nothing reviewed today but older reviews exist → the chart opens on every reviewed card.
  @MainActor
  func testCurves_allOnly() throws {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let curves = StubCurves(today: 0, older: 12)
      let (server, app) = try launchStub(curves)
      defer { server.stop() }
      let logo = el(app, "study.logo")
      XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing")
      assertLogoIsButton(logo, "all-only \(appearance)")
      openChart(app, logo: logo)
      let chart = el(app, "curves.chart")
      XCTAssertEqual(chart.label, "Memory curves, 12 cards", "all-only chart label")
      assertAccentOnlyInChart(app, chart, appearance: appearance, "all-only \(appearance)")
      snapshot("study-curves-allOnly", appearance: appearance)
      app.terminate()
    }
  }

  /// AC 9: a deck with no reviews at all (both fetches empty), and a failing curves endpoint: `study.logo` stays the
  /// plain mark (not a button, no message) and a tap opens nothing.
  @MainActor
  func testCurves_noReviewsOrFailureKeepsLogo() throws {
    for (name, curves) in [("noReviews", StubCurves(today: 0, older: 0)), ("failure", StubCurves(failing: true))] {
      for appearance in [XCUIDevice.Appearance.light, .dark] {
        XCUIDevice.shared.appearance = appearance
        let (server, app) = try launchStub(curves)
        defer { server.stop() }
        let logo = el(app, "study.logo")
        XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing (\(name))")
        waitForLabel(el(app, "study.message"), "All caught up")
        XCTAssertTrue(poll(timeout: 5) { curves.requests.count >= (name == "failure" ? 1 : 2) },
                      "curves not fetched (\(name)): \(curves.requests)")
        settle(1.5)
        XCTContext.runActivity(named: "QA035 study.logo with no curves (\(name)): type \(logo.elementType.rawValue), "
                               + "label '\(logo.label)'") { _ in }
        XCTAssertNotEqual(logo.elementType, .button, "study.logo is a button with no curves (\(name)) (AC 9)")
        XCTAssertNotEqual(logo.label, "Memory curves", "study.logo labelled Memory curves (\(name))")
        let before = XCUIScreen.main.screenshot().image.cgImage!
        logo.tap()
        settle(1.2)
        XCTAssertFalse(el(app, "curves.chart").exists, "chart opened with no curves (\(name))")
        XCTAssertFalse(el(app, "curves.title").exists, "curves.title shown (\(name))")
        let after = XCUIScreen.main.screenshot().image.cgImage!
        let window = app.windows.firstMatch.frame
        let body = CGRect(x: 0, y: 120, width: window.width, height: window.height - 240)
        XCTAssertEqual(changedPoints(before, after, in: body), 0, "screen changed after tapping the logo (\(name))")
        XCTAssertEqual(logo.frame.width, 64, accuracy: 1, "study.logo resized (\(name))")
        snapshot("study-curves-\(name)", appearance: appearance)
        app.terminate()
      }
    }
  }

  /// AC 8: the chart survives a caught-up → caught-up refresh (foreground reload); leaving caught-up (a card comes
  /// due, rated) and coming back starts again from the logo.
  @MainActor
  func testCurves_leavingCaughtUpResetsToLogo() throws {
    XCUIDevice.shared.appearance = .light
    let curves = StubCurves(today: 3, older: 0)
    let (server, app, deck) = try launchStubDeck(curves)
    defer { server.stop() }
    let logo = el(app, "study.logo")
    XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing")
    assertLogoIsButton(logo, "reset")
    openChart(app, logo: logo)
    snapshot("study-curves-before-refresh", appearance: .light)

    let before = server.requests.count
    backgroundAndReactivate(app)
    XCTAssertTrue(poll(timeout: 5) { server.requests.count > before }, "no reload after foreground")
    settle(1.5)
    XCTAssertTrue(el(app, "curves.chart").exists, "chart dropped by a caught-up → caught-up refresh")
    XCTAssertFalse(logo.exists && logo.frame.width < 70, "logo back after a caught-up refresh")
    snapshot("study-curves-after-refresh", appearance: .light)

    deck.add(.init(id: "bbbbbbbb-0000-0000-0000-000000000002", front: "feline", back: "cat",
                   due: Date().addingTimeInterval(-60), createdAt: Date()))
    backgroundAndReactivate(app)
    waitForLabel(el(app, "study.front"), "feline", timeout: 15)
    XCTAssertFalse(el(app, "curves.chart").exists, "chart still there while studying")
    snapshot("study-curves-left-caughtUp", appearance: .light)
    el(app, "study.reveal").tap()
    let good = el(app, "study.rate.good")
    XCTAssertTrue(good.waitFor(timeout: 5), "study.rate.good missing")
    good.tap()
    waitForLabel(el(app, "study.message"), "All caught up")
    XCTAssertTrue(logo.waitFor(timeout: 5), "study.logo missing after coming back")
    settle(1.5)
    XCTAssertEqual(logo.frame.width, 64, accuracy: 1, "not back to the 64 pt logo: \(logo.frame)")
    XCTAssertFalse(el(app, "curves.chart").exists, "chart kept across leaving caught-up")
    snapshot("study-curves-back-to-logo", appearance: .light)
    assertLogoIsButton(logo, "reset again")
    openChart(app, logo: logo)
  }

  // MARK: - Live API (scripts/e2e.sh)

  /// AC 10/13 against the real API, on the EMPTY API (net zero: notes deleted again): two cards rated over REST →
  /// caught up → logo → chart reads as many cards as `GET /cards/curves?since=<today>` returns.
  @MainActor
  func testCurves_todayChart_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    clearLiveDeck(url)  // an earlier test's leftovers would change "All caught up" and the count
    addTeardownBlock { clearLiveDeck(url) }  // also a note whose POST answered after the wait gave up
    for (front, back) in [("curve one", "first"), ("curve two", "second")] {
      let (status, data) = liveRequest(url + "/notes", method: "POST",
                                       body: #"{"type":"basic","fields":{"front":"\#(front)","back":"\#(back)"},"directions":[{"prompt":["front"]}]}"#)
      XCTAssertEqual(status, 201, "POST /notes")
      let note = try XCTUnwrap(try JSONSerialization.jsonObject(with: data ?? Data()) as? [String: Any])
      let card = try XCTUnwrap((note["cards"] as? [[String: Any]])?.first?["id"] as? String)
      XCTAssertEqual(liveRequest(url + "/cards/\(card)/review", method: "POST", body: #"{"rating":"easy"}"#).0, 200,
                     "POST review")
    }
    let startOfDay = Calendar.current.startOfDay(for: Date())
    let since = ISO8601DateFormatter().string(from: startOfDay).addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
    let (status, data) = liveRequest(url + "/cards/curves?since=\(since)")
    XCTAssertEqual(status, 200, "GET /cards/curves")
    let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: data ?? Data()) as? [String: Any])
    let count = (body["cards"] as? [Any])?.count ?? -1
    XCTAssertGreaterThanOrEqual(count, 2, "curves today: \(body)")

    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    waitForLabel(el(app, "study.message"), "All caught up", timeout: 15)
    let logo = el(app, "study.logo")
    XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing")
    settle(1.5)
    let rest = restingState(app)
    snapshot("study-curves-live-caughtUp", appearance: .light)
    assertLogoIsButton(logo, "live")
    // This test checks the live data; "at once" is the mock tests' (locally ≈ 0.4 s). The CI E2E runner, overloaded
    // (load average ≈ 600 on 3 CPUs), drew the morph ≈ 2.5 s after the tap (run 47665596673's recording).
    openChart(app, logo: logo, timeout: 6)
    XCTAssertEqual(el(app, "curves.chart").label, "Memory curves, \(count) cards", "live chart label")
    assertChartTexts(app, rest)
    snapshot("study-curves-live-today", appearance: .light)
    closeChart(app, rest, "live")
    snapshot("study-curves-live-closed", appearance: .light)
  }

  // MARK: - Helpers

  /// Rates the mock deck's 3 cards Good (reveal button, then the rating button).
  @MainActor
  private func rateMockDeck(_ app: XCUIApplication) {
    for index in 0..<3 {
      waitForLabel(el(app, "study.front"), StudyUITests.fixtures[index].front)
      el(app, "study.reveal").tap()
      let rate = el(app, "study.rate.good")
      XCTAssertTrue(rate.waitFor(timeout: 5), "study.rate.good missing")
      rate.tap()
    }
  }

  /// AC 10: once curves load, the logo is a button labelled "Memory curves".
  @MainActor
  private func assertLogoIsButton(_ logo: XCUIElement, _ context: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
    let ready = poll(timeout: 8) { logo.exists && logo.elementType == .button && logo.label == "Memory curves" }
    XCTAssertTrue(ready, "study.logo not a 'Memory curves' button (\(context)): type \(logo.elementType.rawValue), "
                  + "label '\(logo.label)'", file: file, line: line)
  }

  /// Taps the logo; the chart must appear within `timeout` (1.5 s, the mock tests' "at once"). With `frames`, attaches
  /// the screens sampled during the morph.
  @MainActor
  private func openChart(_ app: XCUIApplication, logo: XCUIElement, frames name: String? = nil,
                         appearance: XCUIDevice.Appearance = .light, timeout: TimeInterval = 1.5,
                         file: StaticString = #filePath, line: UInt = #line) {
    logo.tap()
    if let name {
      let suffix = appearance == .dark ? "dark" : "light"
      for frame in sampleFrames(seconds: 1.1) {
        attach(frame.image, "\(name)-t\(String(format: "%04d", frame.ms))-\(suffix)")
      }
    }
    XCTAssertTrue(el(app, "curves.chart").waitFor(timeout: timeout), "curves.chart missing after tapping study.logo",
                  file: file, line: line)
    settle(1.2)
  }

  /// Spec layout: chart full width minus 2 × 24, 4:3 (± the axis labels' slack), above "Forgetting curves".
  @MainActor
  private func assertChartLayout(_ app: XCUIApplication, _ chart: XCUIElement,
                                 file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    let rect = chart.frame
    let title = el(app, "curves.title").frame
    XCTContext.runActivity(named: "chart frame \(rect), title \(title), window \(window)") { _ in }
    XCTAssertEqual(rect.width, window.width - 48, accuracy: 2, "chart width: \(rect)", file: file, line: line)
    XCTAssertEqual(rect.height, rect.width * 3 / 4, accuracy: 3, "chart not 4:3: \(rect)", file: file, line: line)
    XCTAssertEqual(rect.midX, window.midX, accuracy: 1, "chart not centred: \(rect)", file: file, line: line)
    XCTAssertLessThanOrEqual(rect.maxY, title.minY, "chart overlaps curves.title", file: file, line: line)
    // Lifted to the optical centre: the group's middle sits above the screen's middle.
    XCTAssertLessThan(rect.midY, window.midY, "chart not lifted above the centre: \(rect)", file: file, line: line)
  }

  /// The caught-up screen at rest, before the chart opens: the screen, the logo's frame and one `.meta` line's height
  /// (`study.nextDue`), which the caption must not exceed.
  struct Rest { var shot: CGImage; var logo: CGRect; var lineHeight: CGFloat }

  @MainActor
  private func restingState(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> Rest {
    let nextDue = el(app, "study.nextDue")
    XCTAssertTrue(nextDue.waitFor(timeout: 5), "study.nextDue missing at rest", file: file, line: line)
    return Rest(shot: XCUIScreen.main.screenshot().image.cgImage!, logo: el(app, "study.logo").frame,
                lineHeight: nextDue.frame.height)
  }

  /// AC 13 (amended): while the chart shows, "Forgetting curves" and the caption replace "All caught up" and the
  /// next-due line; the caption is one line (no taller than the next-due line was) within the screen's margins.
  @MainActor
  private func assertChartTexts(_ app: XCUIApplication, _ rest: Rest,
                                file: StaticString = #filePath, line: UInt = #line) {
    let title = el(app, "curves.title"), caption = el(app, "curves.caption")
    waitForLabel(title, "Forgetting curves", file: file, line: line)
    waitForLabel(caption, "The chance you recall each card, fading over time.", file: file, line: line)
    XCTAssertFalse(el(app, "study.message").exists, "study.message still there with the chart", file: file, line: line)
    XCTAssertFalse(el(app, "study.nextDue").exists, "study.nextDue still there with the chart", file: file, line: line)
    let window = app.windows.firstMatch.frame
    XCTContext.runActivity(named: "QA035 caption \(caption.frame), one line \(rest.lineHeight), window \(window)") { _ in }
    XCTAssertLessThan(caption.frame.height, rest.lineHeight * 1.5, "caption wraps: \(caption.frame)", file: file, line: line)
    XCTAssertGreaterThanOrEqual(caption.frame.minX, 16, "caption past the margin: \(caption.frame)", file: file, line: line)
    XCTAssertLessThanOrEqual(caption.frame.maxX, window.width - 16, "caption past the margin: \(caption.frame)",
                             file: file, line: line)
    XCTAssertGreaterThan(caption.frame.minY, title.frame.maxY - 1, "caption not below the title", file: file, line: line)
  }

  /// AC 13 (amended): tap the chart → back to the 64 pt "Memory curves" button, "All caught up" and the next-due line,
  /// the chart texts gone. No draw-in replay: from 1.4 s after the tap (morph 1.0 s) the logo region doesn't change any
  /// more and equals the resting screen's. With `frames`, attaches the screens sampled during the first 1.4 s.
  @MainActor @discardableResult
  private func closeChart(_ app: XCUIApplication, _ rest: Rest, frames name: String? = nil,
                          appearance: XCUIDevice.Appearance = .light, _ context: String,
                          file: StaticString = #filePath, line: UInt = #line) -> [(ms: Int, image: CGImage)] {
    el(app, "curves.chart").tap()
    let shots = sampleFrames(seconds: 3.2)
    let final = XCUIScreen.main.screenshot().image.cgImage!
    let region = rest.logo.insetBy(dx: -6, dy: -6)
    let diffs = shots.map { (ms: $0.ms, toFinal: changedPoints($0.image, final, in: region)) }
    XCTContext.runActivity(named: "QA035 close \(context): logo region vs final "
                           + diffs.map { "\($0.ms)ms \($0.toFinal)" }.joined(separator: " ")) { _ in }
    if let name {
      let suffix = appearance == .dark ? "dark" : "light"
      for frame in shots where frame.ms < 1400 {
        attach(frame.image, "\(name)-t\(String(format: "%04d", frame.ms))-\(suffix)")
      }
    }
    let late = diffs.filter { $0.ms >= 1400 && $0.toFinal > 2 }
    XCTAssertTrue(late.isEmpty, "logo still changing after the close (\(context)): \(late)", file: file, line: line)
    let toRest = changedPoints(rest.shot, final, in: region)
    XCTAssertLessThanOrEqual(toRest, 2, "closed logo differs from the resting one (\(context)): \(toRest) points",
                             file: file, line: line)
    let logo = el(app, "study.logo")
    XCTAssertEqual(logo.frame.width, 64, accuracy: 1, "not back to the 64 pt logo: \(logo.frame)", file: file, line: line)
    XCTAssertEqual(logo.frame.midY, rest.logo.midY, accuracy: 1, "logo not back in place: \(logo.frame)", file: file, line: line)
    XCTAssertFalse(el(app, "curves.chart").exists, "curves.chart still there after closing", file: file, line: line)
    waitForLabel(el(app, "study.message"), "All caught up", file: file, line: line)
    XCTAssertTrue(el(app, "study.nextDue").exists, "study.nextDue not back", file: file, line: line)
    XCTAssertFalse(el(app, "curves.title").exists, "curves.title still there after closing", file: file, line: line)
    XCTAssertFalse(el(app, "curves.caption").exists, "curves.caption still there after closing", file: file, line: line)
    return shots
  }

  /// AC 12 / accent rule 6: the lead line draws pink inside the chart and nothing else on screen is pink.
  @MainActor
  private func assertAccentOnlyInChart(_ app: XCUIApplication, _ chart: XCUIElement,
                                       appearance: XCUIDevice.Appearance = .light, accent: RGB? = nil,
                                       _ context: String, file: StaticString = #filePath, line: UInt = #line) {
    let pink = accent ?? (appearance == .dark ? LogoUITests.accentDark : LogoUITests.accentLight)
    let probe = ColorProbe(screenOf: app)
    let rect = chart.frame
    let inside = probe.colors(in: rect, step: 1).filter { $0.isClose(to: pink, tolerance: 40) }.count
    XCTAssertGreaterThan(inside, 20, "no pink lead line in the chart (\(context)): \(inside)", file: file, line: line)
    let window = app.windows.firstMatch.frame
    // Below the status bar and the top bar, outside the chart.
    // 2 pt clear of the frame on both sides: the lead line's round cap at 100 % reaches ~1 pt above it (iPhone SE).
    let regions = [CGRect(x: 0, y: 110, width: window.width, height: max(0, rect.minY - 2 - 110)),
                   CGRect(x: 0, y: rect.maxY + 2, width: window.width, height: window.height - rect.maxY - 2)]
    let outside = regions.map { probe.colors(in: $0, step: 1).filter { $0.isClose(to: pink, tolerance: 40) }.count }
      .reduce(0, +)
    XCTAssertLessThan(outside, 5, "pink outside the chart (\(context)): \(outside)", file: file, line: line)
  }

  /// Full screenshots taken back to back for `seconds`.
  @MainActor
  private func sampleFrames(seconds: TimeInterval) -> [(ms: Int, image: CGImage)] {
    let start = Date()
    var frames: [(ms: Int, image: CGImage)] = []
    while Date().timeIntervalSince(start) < seconds {
      let shot = XCUIScreen.main.screenshot()
      frames.append((Int(Date().timeIntervalSince(start) * 1000), shot.image.cgImage!))
    }
    return frames
  }

  /// Stub API: one card due in three days (so Study is caught up at launch) and `curves` on `/cards/curves`. Not one
  /// hour: "Next card in 1 hour" turns into "59 minutes" ~30 s after the stub is built, which on a slow runner lands
  /// between the before/after screenshots of a "nothing changed" check (CI 47570263474).
  @MainActor
  private func launchStub(_ curves: StubCurves) throws -> (StubAPIServer, XCUIApplication) {
    let (server, app, _) = try launchStubDeck(curves)
    return (server, app)
  }

  @MainActor
  private func launchStubDeck(_ curves: StubCurves) throws -> (StubAPIServer, XCUIApplication, StubDeck) {
    let deck = StubDeck([.init(id: "aaaaaaaa-0000-0000-0000-000000000001", front: "canine", back: "dog",
                               due: Date().addingTimeInterval(3 * 86_400 + 3_600), createdAt: Date())])
    let server = StubAPIServer { request in
      StubDeck.route(request.path) == "/cards/curves" ? curves.handle(request) : deck.handle(request)
    }
    try server.start()
    let app = launch(api: .live(server.url))
    waitForLabel(el(app, "study.message"), "All caught up")
    return (server, app, deck)
  }

  private func settle(_ seconds: TimeInterval) {
    _ = XCTWaiter().wait(for: [XCTestExpectation(description: "settle")], timeout: seconds)
  }

  private func attach(_ image: CGImage, _ name: String) {
    let attachment = XCTAttachment(image: UIImage(cgImage: image))
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  private func liveRequest(_ url: String, method: String = "GET", body: String? = nil) -> (Int, Data?) {
    liveCall(url, method: method, body: body)
  }

}

/// `GET /cards/curves` for the stub API (shape of `api/`'s response, spec 035): `today` cards reviewed in the last
/// hour (with `since`), plus `older` cards last reviewed 1–20 days ago (without `since`). `failing` answers 500.
final class StubCurves: @unchecked Sendable {
  struct Seen { var since: Bool; var from: Bool }
  private let lock = NSLock()
  private var _requests: [Seen] = []
  private let today: Int, older: Int, failing: Bool, firstSeenToday: Bool
  private let now = Date()

  /// `firstSeenToday`: today's cards are new ones, rated once a few minutes ago (no review before today).
  init(today: Int = 0, older: Int = 0, failing: Bool = false, firstSeenToday: Bool = false) {
    self.today = today
    self.older = older
    self.failing = failing
    self.firstSeenToday = firstSeenToday
  }

  var requests: [Seen] { lock.withLock { _requests } }

  func handle(_ request: StubAPIServer.Request) -> StubAPIServer.Response {
    let items = StubDeck.queryItems(request.path)
    let since = items["since"] != nil
    lock.withLock { _requests.append(Seen(since: since, from: items["from"] != nil)) }
    if failing { return .init(status: 500, body: #"{"detail":"boom"}"#) }
    let day: TimeInterval = 86_400
    var cards: [[String: Any]] = (0..<today).map { i in
      let last = now.addingTimeInterval(-600 - Double(i) * 120)
      if firstSeenToday {
        return card(i, stability: 2.5 + Double(i) * 2, last: last, reviews: [review(last, "good", nil, nil)])
      }
      let first = last.addingTimeInterval(-Double(3 + i) * day)
      return card(i, stability: 2.5 + Double(i), last: last, reviews: [
        review(first, "good", nil, nil),
        review(last, i == 0 ? "again" : "good", 3.1 + Double(i), first),
      ])
    }
    if !since {
      cards += (0..<older).map { i in
        let last = now.addingTimeInterval(-day * (1 + Double(i % 20)) - Double(i) * 60)
        return card(1000 + i, stability: 0.8 + Double(i % 9) * 3.5, last: last,
                    reviews: [review(last, "good", nil, nil)])
      }
    }
    let object: [String: Any] = ["decay": 0.1542, "cards": cards]
    let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    return .init(body: String(decoding: data, as: UTF8.self))
  }

  private func card(_ n: Int, stability: Double, last: Date, reviews: [[String: Any]]) -> [String: Any] {
    ["id": String(format: "cccccccc-0000-0000-0000-%012d", n), "stability": stability,
     "last_review": StubJSON.iso(last), "reviews": reviews]
  }

  private func review(_ at: Date, _ rating: String, _ stability: Double?, _ lastBefore: Date?) -> [String: Any] {
    ["reviewed_at": StubJSON.iso(at), "rating": rating, "stability_before": stability ?? NSNull(),
     "last_review_before": lastBefore.map(StubJSON.iso) ?? NSNull()]
  }
}
