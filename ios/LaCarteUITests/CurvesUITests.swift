import XCTest

/// Spec 035: memory curves behind the caught-up logo. `study.logo` becomes a button once today's curves are loaded;
/// tapping it morphs the mark into `curves.chart`; `curves.showAll` toggles "Show all" / "Show today". The maths
/// (retrievability, sawtooth, window) and the fetch/clear rules are unit-tested in LaCarteKit (`CurvesFeature`);
/// here only what needs the screen: the chart appears, its frame and colours, the toggle, and the states reached
/// through the stub API (all-only, no reviews, failure, leaving caught-up).
final class CurvesUITests: XCTestCase {
  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - Mock deck (light + dark)

  /// AC 10, 12, 13, 15 on the mock deck: rate its 3 cards → caught up (unchanged at rest) → the logo becomes a
  /// "Memory curves" button → tap → `curves.chart` ("Memory curves, 3 cards") replaces the mark, full width at 4:3,
  /// the lead line the only pink on screen → "Show all" ↔ "Show today".
  @MainActor
  func testCurves_mockTodayAndShowAll() {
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
      XCTAssertFalse(el(app, "curves.showAll").exists, "curves.showAll shown before the tap")
      snapshot("study-caughtUp", appearance: appearance)

      assertLogoIsButton(logo, "mock \(appearance)")
      openChart(app, logo: logo, frames: "study-curves-morph", appearance: appearance)
      let chart = el(app, "curves.chart")
      XCTAssertEqual(chart.label, "Memory curves, 3 cards", "chart label")
      assertChartLayout(app, chart)
      assertAccentOnlyInChart(app, chart, appearance: appearance, "today \(appearance)")
      snapshot("study-curves-today", appearance: appearance)

      let toggle = el(app, "curves.showAll")
      XCTAssertTrue(toggle.waitFor(timeout: 3), "curves.showAll missing")
      XCTAssertEqual(toggle.label, "Show all")
      XCTAssertGreaterThanOrEqual(toggle.frame.minY, el(app, "study.nextDue").frame.maxY - 1,
                                  "curves.showAll not below study.nextDue")
      toggle.tap()
      waitForLabel(toggle, "Show today")
      settle(0.6)
      XCTAssertTrue(chart.exists, "curves.chart gone after Show all")
      XCTAssertEqual(chart.label, "Memory curves, 3 cards", "chart label (all)")
      assertAccentOnlyInChart(app, chart, appearance: appearance, "all \(appearance)")
      snapshot("study-curves-all", appearance: appearance)

      toggle.tap()
      waitForLabel(toggle, "Show all")
      settle(0.6)
      XCTAssertTrue(chart.exists, "curves.chart gone after Show today")
      snapshot("study-curves-today-again", appearance: appearance)

      // Spec layout: the toggle is `frame(minHeight: 44)`; its text is ~20 pt tall, so a tap 8 pt above the text
      // (inside the 44 pt row) must still toggle.
      let text = toggle.frame
      XCTContext.runActivity(named: "curves.showAll frame \(text)") { _ in }
      app.coordinate(withNormalizedOffset: .zero)
        .withOffset(CGVector(dx: text.midX, dy: text.minY - 8)).tap()
      XCTAssertTrue(poll(timeout: 2) { toggle.label == "Show today" },
                    "tap 8 pt above the 'Show all' text (inside its 44 pt row) didn't toggle: frame \(text)")
      app.terminate()
    }
  }

  /// AC 12 in forest (`-theme forest`): same chart, forest tokens; the lead line the only pink.
  @MainActor
  func testCurves_mockForest() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock, theme: "forest")
    rateMockDeck(app)
    let logo = el(app, "study.logo")
    XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing")
    settle(1.5)
    snapshot("study-caughtUp-forest", appearance: .light)
    assertLogoIsButton(logo, "forest")
    openChart(app, logo: logo)
    let chart = el(app, "curves.chart")
    assertAccentOnlyInChart(app, chart, accent: RGB(237, 110, 140), "forest")
    snapshot("study-curves-today-forest", appearance: .light)
    el(app, "curves.showAll").tap()
    waitForLabel(el(app, "curves.showAll"), "Show today")
    settle(0.6)
    snapshot("study-curves-all-forest", appearance: .light)
  }

  // MARK: - Stub API

  /// Show all with older cards (stub: 2 cards today, 60 older): the older layer fades in (frames sampled right after
  /// the tap, `study-curves-toggle-t<ms>`), the label flips, the count reads all cards; Show today returns without a
  /// new request (cached).
  @MainActor
  func testCurves_showAllOlderCards() throws {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let curves = StubCurves(today: 2, older: 60)
      let (server, app) = try launchStub(curves)
      defer { server.stop() }
      let logo = el(app, "study.logo")
      XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing")
      assertLogoIsButton(logo, "stub \(appearance)")
      openChart(app, logo: logo)
      let chart = el(app, "curves.chart")
      XCTAssertEqual(chart.label, "Memory curves, 2 cards", "today chart label")
      snapshot("study-curves-stub-today", appearance: appearance)
      let todayShot = XCUIScreen.main.screenshot().image.cgImage!

      let toggle = el(app, "curves.showAll")
      XCTAssertEqual(toggle.label, "Show all")
      let rect = chart.frame
      toggle.tap()
      let frames = sampleFrames(seconds: 1.2)
      settle(0.5)
      let allShot = XCUIScreen.main.screenshot().image.cgImage!
      waitForLabel(toggle, "Show today")
      XCTAssertEqual(chart.label, "Memory curves, 62 cards", "all chart label")
      snapshot("study-curves-stub-all", appearance: appearance)
      let total = changedPoints(todayShot, allShot, in: rect)
      XCTAssertGreaterThan(total, 50, "Show all changed nothing in the chart (\(total) points)")
      let progress = frames.map { (ms: $0.ms, toToday: changedPoints(todayShot, $0.image, in: rect),
                                   toAll: changedPoints($0.image, allShot, in: rect)) }
      XCTContext.runActivity(named: "toggle frames (\(appearance)): "
                             + progress.map { "\($0.ms)ms today+\($0.toToday)/all-\($0.toAll)" }.joined(separator: " ")) { _ in }
      let suffix = appearance == .dark ? "dark" : "light"
      for (frame, p) in zip(frames, progress) where p.toToday > 0 && p.toAll > 0 {
        attach(frame.image, "study-curves-toggle-t\(String(format: "%04d", frame.ms))-\(suffix)")
      }
      let allRequests = server.requests.filter { StubDeck.route($0.path) == "/cards/curves" }.count

      toggle.tap()
      waitForLabel(toggle, "Show all")
      settle(0.6)
      XCTAssertEqual(chart.label, "Memory curves, 2 cards", "label after Show today")
      XCTAssertEqual(server.requests.filter { StubDeck.route($0.path) == "/cards/curves" }.count, allRequests,
                     "Show today refetched")
      toggle.tap()
      waitForLabel(toggle, "Show today")
      settle(0.6)
      XCTAssertEqual(server.requests.filter { StubDeck.route($0.path) == "/cards/curves" }.count, allRequests,
                     "second Show all refetched (not cached)")
      XCTAssertEqual(curves.requests.map(\.since), [true, false], "curves requests (since present?)")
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

  /// AC 13 from the recording (`--record`): three cold launches in light, each opening the chart and toggling
  /// Show all (uncached, fetched on the tap) → Show today → Show all (cached), 1.5 s apart, with no screenshots taken
  /// meanwhile (so the animation runs undisturbed). Each step is a `runActivity` note, so `<test>.activities.tsv`
  /// gives its video time for `image-ops.py track/strip`. Per-frame consistency of lines vs axes is judged there.
  @MainActor
  func testCurves_toggleColdRuns() throws {
    XCUIDevice.shared.appearance = .light
    for run in 1...3 {
      let (server, app) = try launchStub(StubCurves(today: 2, older: 60))
      defer { server.stop() }
      let logo = el(app, "study.logo")
      XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing (run \(run))")
      assertLogoIsButton(logo, "cold run \(run)")
      openChart(app, logo: logo)
      let toggle = el(app, "curves.showAll")
      XCTAssertEqual(toggle.label, "Show all")
      for (step, next) in [("showAll-uncached", "Show today"), ("showToday", "Show all"), ("showAll-cached", "Show today")] {
        XCTContext.runActivity(named: "QA035 run \(run) tap \(step)") { _ in }
        toggle.tap()
        settle(1.5)
        XCTAssertEqual(toggle.label, next, "run \(run) \(step)")
      }
      if run == 1 { snapshot("study-curves-coldRun-all", appearance: .light) }
      app.terminate()
    }
  }

  /// AC 13, start label: today's cards are first seen today (now at ~0 % of the window: no start date), Show all adds
  /// cards last reviewed up to 20 days ago (now ~40 % in: the start date shows). Across that 25 % threshold the start
  /// date must fade with the toggle, not pop: sampled frames attached as `study-curves-threshold-<dir>-t<ms>`, and the
  /// start-label region's ink per frame noted (`QA035 threshold …`). Recording: judged with `image-ops.py track`.
  @MainActor
  func testCurves_startLabelAcrossThreshold() throws {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let (server, app) = try launchStub(StubCurves(today: 2, older: 30, firstSeenToday: true))
      defer { server.stop() }
      let logo = el(app, "study.logo")
      XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing")
      assertLogoIsButton(logo, "threshold \(appearance)")
      openChart(app, logo: logo)
      snapshot("study-curves-threshold-today", appearance: appearance)
      let toggle = el(app, "curves.showAll")
      let suffix = appearance == .dark ? "dark" : "light"
      // Warm the cache first, so the measured fades aren't delayed by the fetch.
      toggle.tap()
      waitForLabel(toggle, "Show today")
      settle(1.2)
      snapshot("study-curves-threshold-all", appearance: appearance)
      toggle.tap()
      waitForLabel(toggle, "Show all")
      settle(1.2)
      for (dir, next) in [("toAll", "Show today"), ("toToday", "Show all")] {
        XCTContext.runActivity(named: "QA035 threshold \(suffix) tap \(dir)") { _ in }
        toggle.tap()
        for frame in sampleFrames(seconds: 0.7) {
          attach(frame.image, "study-curves-threshold-\(dir)-t\(String(format: "%04d", frame.ms))-\(suffix)")
        }
        settle(0.6)
        XCTAssertEqual(toggle.label, next, "threshold \(dir)")
      }
      app.terminate()
    }
  }

  /// AC 13 (Reduce Motion): the Show all / Show today toggle is instant. Frames are sampled right after each tap
  /// (cached, so no fetch delay); none may sit between the before and after screens. Reduce Motion is set in the
  /// Settings app and set back off in teardown.
  @MainActor
  func testCurves_reduceMotionToggleInstant() throws {
    setReduceMotion(true)
    addTeardownBlock { @MainActor in self.setReduceMotion(false) }
    XCUIDevice.shared.appearance = .light
    let (server, app) = try launchStub(StubCurves(today: 2, older: 60))
    defer { server.stop() }
    let logo = el(app, "study.logo")
    XCTAssertTrue(logo.waitFor(timeout: 10), "study.logo missing")
    assertLogoIsButton(logo, "reduce motion")
    openChart(app, logo: logo, frames: "study-curves-reduceMotion-open")
    snapshot("study-curves-reduceMotion-today", appearance: .light)
    let chart = el(app, "curves.chart")
    let rect = chart.frame
    let toggle = el(app, "curves.showAll")
    toggle.tap()
    waitForLabel(toggle, "Show today")
    settle(1.0)
    snapshot("study-curves-reduceMotion-all", appearance: .light)
    toggle.tap()
    waitForLabel(toggle, "Show all")
    settle(1.0)
    for (dir, next) in [("toAll", "Show today"), ("toToday", "Show all")] {
      let before = XCUIScreen.main.screenshot().image.cgImage!
      toggle.tap()
      let frames = sampleFrames(seconds: 0.8)
      settle(0.5)
      XCTAssertEqual(toggle.label, next)
      let after = XCUIScreen.main.screenshot().image.cgImage!
      let total = changedPoints(before, after, in: rect)
      let progress = frames.map { (ms: $0.ms, image: $0.image, toBefore: changedPoints(before, $0.image, in: rect),
                                   toAfter: changedPoints($0.image, after, in: rect)) }
      XCTContext.runActivity(named: "QA035 reduceMotion \(dir) total \(total): "
                             + progress.map { "\($0.ms)ms b+\($0.toBefore)/a-\($0.toAfter)" }.joined(separator: " ")) { _ in }
      // In between = differs from both ends by more than 10 % of the whole change.
      let between = progress.filter { $0.toBefore > total / 10 && $0.toAfter > total / 10 }
      for frame in between { attach(frame.image, "study-curves-reduceMotion-\(dir)-between-t\(String(format: "%04d", frame.ms))") }
      XCTAssertGreaterThan(total, 50, "toggle changed nothing (\(dir))")
      XCTAssertTrue(between.isEmpty, "Reduce Motion \(dir): \(between.count) in-between frames (animated, not instant)")
    }
    app.terminate()
  }

  /// AC 9: nothing reviewed today but older reviews exist → the chart opens in Show all mode, no `curves.showAll`.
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
      settle(0.5)
      XCTAssertFalse(el(app, "curves.showAll").exists, "curves.showAll shown in all-only mode")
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
        XCTAssertFalse(el(app, "curves.showAll").exists, "curves.showAll shown (\(name))")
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
    var ids: [String] = []
    addTeardownBlock { for id in ids { _ = self.liveRequest(url + "/notes/\(id)", method: "DELETE") } }
    for (front, back) in [("curve one", "first"), ("curve two", "second")] {
      let (status, data) = liveRequest(url + "/notes", method: "POST",
                                       body: #"{"type":"basic","fields":{"front":"\#(front)","back":"\#(back)"},"directions":[{"prompt":["front"]}]}"#)
      XCTAssertEqual(status, 201, "POST /notes")
      let note = try XCTUnwrap(try JSONSerialization.jsonObject(with: data ?? Data()) as? [String: Any])
      ids.append(try XCTUnwrap(note["id"] as? String))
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
    snapshot("study-curves-live-caughtUp", appearance: .light)
    assertLogoIsButton(logo, "live")
    openChart(app, logo: logo)
    XCTAssertEqual(el(app, "curves.chart").label, "Memory curves, \(count) cards", "live chart label")
    snapshot("study-curves-live-today", appearance: .light)
    let toggle = el(app, "curves.showAll")
    XCTAssertTrue(toggle.waitFor(timeout: 3), "curves.showAll missing")
    toggle.tap()
    waitForLabel(toggle, "Show today")
    settle(0.6)
    snapshot("study-curves-live-all", appearance: .light)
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

  /// Taps the logo; the chart must appear within 1.5 s. With `frames`, attaches the screens sampled during the morph.
  @MainActor
  private func openChart(_ app: XCUIApplication, logo: XCUIElement, frames name: String? = nil,
                         appearance: XCUIDevice.Appearance = .light,
                         file: StaticString = #filePath, line: UInt = #line) {
    logo.tap()
    if let name {
      let suffix = appearance == .dark ? "dark" : "light"
      for frame in sampleFrames(seconds: 1.1) {
        attach(frame.image, "\(name)-t\(String(format: "%04d", frame.ms))-\(suffix)")
      }
    }
    XCTAssertTrue(el(app, "curves.chart").waitFor(timeout: 1.5), "curves.chart missing after tapping study.logo",
                  file: file, line: line)
    settle(1.2)
  }

  /// Spec layout: chart full width minus 2 × 24, 4:3 (± the axis labels' slack), above "All caught up".
  @MainActor
  private func assertChartLayout(_ app: XCUIApplication, _ chart: XCUIElement,
                                 file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    let rect = chart.frame
    let message = el(app, "study.message").frame
    XCTContext.runActivity(named: "chart frame \(rect), message \(message), window \(window)") { _ in }
    XCTAssertEqual(rect.width, window.width - 48, accuracy: 2, "chart width: \(rect)", file: file, line: line)
    XCTAssertEqual(rect.height, rect.width * 3 / 4, accuracy: 3, "chart not 4:3: \(rect)", file: file, line: line)
    XCTAssertEqual(rect.midX, window.midX, accuracy: 1, "chart not centred: \(rect)", file: file, line: line)
    XCTAssertLessThanOrEqual(rect.maxY, message.minY, "chart overlaps study.message", file: file, line: line)
    // Lifted to the optical centre: the group's middle sits above the screen's middle.
    XCTAssertLessThan(rect.midY, window.midY, "chart not lifted above the centre: \(rect)", file: file, line: line)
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
    let regions = [CGRect(x: 0, y: 110, width: window.width, height: max(0, rect.minY - 110)),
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

  /// Stub API: one card due in an hour (so Study is caught up at launch) and `curves` on `/cards/curves`.
  @MainActor
  private func launchStub(_ curves: StubCurves) throws -> (StubAPIServer, XCUIApplication) {
    let (server, app, _) = try launchStubDeck(curves)
    return (server, app)
  }

  @MainActor
  private func launchStubDeck(_ curves: StubCurves) throws -> (StubAPIServer, XCUIApplication, StubDeck) {
    let deck = StubDeck([.init(id: "aaaaaaaa-0000-0000-0000-000000000001", front: "canine", back: "dog",
                               due: Date().addingTimeInterval(3600), createdAt: Date())])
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
    var request = URLRequest(url: URL(string: url)!)
    request.httpMethod = method
    if let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    if let body {
      request.httpBody = Data(body.utf8)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    nonisolated(unsafe) var result: (Int, Data?) = (0, nil)
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: request) { data, response, _ in
      result = ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
      done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + 10)
    return result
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
