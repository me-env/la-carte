import XCTest

/// Spec 051 (iOS, 051b): place a station on a zoomable map of the whole network. Deck = `LA_CARTE_API=mock-station-map`,
/// which serves two place cards first (La Défense, isolated; then Châtelet, dense), then the 049 map cards. Stations are
/// tapped at 1× from the shared fixture (`api/tests/fixtures/place/paris-network-map.json`, version 1ed318636b85) with
/// decision 6's formula on `study.place`'s frame. The viewport model, hit test, framing, distance text and fetch-once
/// rule are the engineers' unit tests (AC 21, 22); here: the screen, the pending inhale (tint under Reduce Motion), the
/// gestures on real UIKit (AC 11-20, 23). Launched with `-uiTesting`: the held screen is still (breath paused).
/// Dynamic Type and VoiceOver are deferred (docs/testing.md). `_liveAPI` imports Paris line 1 with `place` into the
/// empty e2e API and removes it again (net zero).
final class PlaceMapUITests: XCTestCase {
  /// Unit coordinates from the fixture (x east, y down, −1…1).
  static let stations: [String: CGPoint] = [
    "La Défense": CGPoint(x: -0.6764, y: -0.4829),
    "Esplanade de La Défense": CGPoint(x: -0.6029, y: -0.4475),
    "Pont de Neuilly": CGPoint(x: -0.5411, y: -0.4175),
    "Châtelet": CGPoint(x: -0.043, y: -0.1894),
    "Les Halles": CGPoint(x: -0.0503, y: -0.2234),
  ]
  /// No station within 130 pt of it at 1×.
  static let empty = CGPoint(x: -0.85, y: 0.85)
  static let chateletNote = "00000000-0000-4051-8000-000000000100".uppercased()
  /// `placeTint` (design notes): light #E8EBE1, dark #252525, forest #16241B.
  static let tint: [String: RGB] = ["light": RGB(232, 235, 225), "dark": RGB(37, 37, 37), "forest": RGB(22, 36, 27)]

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - AC 11-17, 19, 20 (revealed), 23 (light + dark)

  /// La Défense: fitted front, empty tap, off-map tap, select, move, double tap, pan at 1×, confirm → Right, frozen map,
  /// rating drag. Châtelet: front, pinch, select, confirm the wrong dot → framed pick, menus, Forgot, past card.
  @MainActor
  func testPlace_study() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let palette = Palette.of(appearance)
      let app = launch(api: .mockStationMap, arguments: ["-uiTesting"])

      // AC 11: name, one filled roundel, the map fitted, Show answer; no selection, no rating, no name on the map.
      waitForStation(app, "La Défense")
      assertFront(app, "La Défense", roundels: ["1"])
      snapshot("study-place-front-ladefense", appearance: appearance)

      // AC 14: an empty spot and a tap off the map change nothing.
      tap(app, at: point(app, Self.empty))
      el(app, "study.place.station").tap()
      Thread.sleep(forTimeInterval: 0.6)
      XCTAssertFalse(el(app, "study.place.selected").exists, "a tap with no dot within 22 pt selected something")
      assertHidden(app, "after an empty / off-map tap")
      assertPaper(app, palette.background, "nothing selected")

      // AC 13: tapping a dot selects it, the whole screen draws in on black ("Pending: Inhale"), nothing is revealed.
      tap(app, at: point(app, "Pont de Neuilly"))
      assertSelected(app, at: "Pont de Neuilly")
      assertHidden(app, "after selecting")
      assertHeld(app, "selected")
      Thread.sleep(forTimeInterval: 0.4)
      snapshot("study-place-selected-ladefense", appearance: appearance)

      // AC 12 / 14: at 1× a drag doesn't pan (scroll-view clamp) and never changes the selection.
      let before = el(app, "study.place.selected").frame
      drag(app, from: point(app, CGPoint(x: 0.3, y: 0.3)), by: CGVector(dx: -80, dy: -60))
      Thread.sleep(forTimeInterval: 0.8)
      XCTAssertEqual(el(app, "study.place").value as? String, "Zoom 100%", "a drag zoomed")
      assertSame(before, el(app, "study.place.selected").frame, "the selection moved on a drag at 1×")
      assertHidden(app, "after a drag")

      // AC 15: a double tap on another dot = select, then nothing (< 0.3 s): selected there, still hidden.
      tapPoint(app, point(app, "Esplanade de La Défense")).doubleTap()
      assertSelected(app, at: "Esplanade de La Défense")
      Thread.sleep(forTimeInterval: 0.8)
      assertHidden(app, "after a double tap")

      // AC 14: tapping another dot moves the selection; AC 15: the same dot ≥ 0.3 s later confirms.
      tap(app, at: point(app, "La Défense"))
      assertSelected(app, at: "La Défense")
      Thread.sleep(forTimeInterval: 0.6)
      tap(app, at: point(app, "La Défense"))

      // AC 16: Right: the answer at its dot, named; no pick; normal paper; rating row.
      let answer = el(app, "study.place.answer")
      XCTAssertTrue(answer.waitFor(timeout: 5), "no study.place.answer after confirming the right dot")
      waitForLabel(el(app, "study.place.result"), "Right")
      XCTAssertEqual(answer.label, "La Défense", "answer label")
      XCTAssertFalse(el(app, "study.place.pick").exists, "a pick mark on a right answer")
      XCTAssertFalse(el(app, "study.place.selected").exists, "the selected mark kept after the reveal")
      assertRatings(app)
      Thread.sleep(forTimeInterval: 0.8)
      assertNear(answer.frame, point(app, "La Défense"), "Right: answer not at La Défense's dot (1×, no reframe)")
      assertPaper(app, palette.background, "revealed")
      snapshot("study-place-right-ladefense", appearance: appearance)

      // AC 16: frozen: pinch and taps on the map change nothing.
      let zoom = el(app, "study.place").value as? String, frozen = answer.frame
      el(app, "study.place").pinch(withScale: 3, velocity: 2)
      tap(app, at: point(app, "Pont de Neuilly"))
      Thread.sleep(forTimeInterval: 0.8)
      XCTAssertEqual(el(app, "study.place").value as? String, zoom, "pinch zoomed the revealed map")
      assertSame(frozen, answer.frame, "the revealed map moved")
      XCTAssertFalse(el(app, "study.place.pick").exists, "a tap on the revealed map made a pick")
      XCTAssertFalse(el(app, "study.place.selected").exists, "a tap on the revealed map selected")
      XCTAssertEqual(el(app, "study.place.result").label, "Right", "result changed after taps")

      // AC 19 / 20: the rating drag (019) works on the revealed place card, over the map; the next card starts fresh.
      let card = el(app, "study.card"), w = card.frame.width
      let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0.45 * w, dy: 0)))

      // Châtelet: the next card, unselected, fitted.
      waitForStation(app, "Châtelet")
      assertFront(app, "Châtelet", roundels: ["1", "4", "7", "11", "14"])
      assertPaper(app, palette.background, "Châtelet front")
      snapshot("study-place-front", appearance: appearance)

      // AC 12: pinch zooms (value), pinch back to 1×.
      el(app, "study.place").pinch(withScale: 6, velocity: 4)
      Thread.sleep(forTimeInterval: 1.2)
      let zoomed = el(app, "study.place").value as? String ?? ""
      note("zoom after pinch: \(zoomed)")
      XCTAssertNotEqual(zoomed, "Zoom 100%", "pinch didn't zoom")
      XCTAssertTrue(zoomed.hasPrefix("Zoom "), "study.place value: \(zoomed)")
      assertHidden(app, "after a pinch")
      XCTAssertFalse(el(app, "study.place.selected").exists, "a pinch selected a station")
      snapshot("study-place-zoomed", appearance: appearance)
      // AC 12: a pan when zoomed moves the map (and still selects nothing).
      drag(app, from: point(app, CGPoint(x: 0, y: 0)), by: CGVector(dx: 60, dy: 40))
      Thread.sleep(forTimeInterval: 1.0)
      XCTAssertFalse(el(app, "study.place.selected").exists, "a pan selected a station")
      pinchOut(app)
      Thread.sleep(forTimeInterval: 0.8)

      // AC 13 / 14: select Les Halles at 1× (the dot 6 pt from Châtelet); a pinch keeps the selection.
      tap(app, at: point(app, "Les Halles"))
      assertSelected(app, at: "Les Halles")
      assertHeld(app, "Châtelet selected")
      el(app, "study.place").pinch(withScale: 2, velocity: 2)
      Thread.sleep(forTimeInterval: 1.0)
      XCTAssertTrue(el(app, "study.place.selected").exists, "a pinch dropped the selection")
      pinchOut(app)
      Thread.sleep(forTimeInterval: 0.8)
      assertSelected(app, at: "Les Halles")
      snapshot("study-place-selected", appearance: appearance)

      // AC 17: confirm the wrong dot: answer + pick named, both inside the map, the distance.
      tap(app, at: point(app, "Les Halles"))
      XCTAssertTrue(el(app, "study.place.pick").waitFor(timeout: 5), "no study.place.pick after confirming Les Halles")
      waitForLabel(el(app, "study.place.result"), "You picked Les Halles · 0.4 km away")
      XCTAssertEqual(el(app, "study.place.answer").label, "Châtelet", "answer label")
      XCTAssertEqual(el(app, "study.place.pick").label, "Your pick: Les Halles", "pick label")
      assertRatings(app)
      Thread.sleep(forTimeInterval: 1.0)
      let map = el(app, "study.place").frame
      note("wrong: zoom \(el(app, "study.place").value ?? "nil"), map \(map), answer \(el(app, "study.place.answer").frame),"
           + " pick \(el(app, "study.place.pick").frame)")
      XCTAssertTrue(map.contains(el(app, "study.place.answer").frame), "answer outside the map frame")
      XCTAssertTrue(map.contains(el(app, "study.place.pick").frame), "pick outside the map frame")
      XCTAssertGreaterThan(distance(el(app, "study.place.answer").frame, el(app, "study.place.pick").frame), 40,
                           "answer and pick not framed apart (decision 7)")
      assertPaper(app, palette.background, "wrong revealed")
      snapshot("study-place-wrong", appearance: appearance)

      // AC 20: on the revealed card, a long press opens the full Study menu; a double tap the quick report.
      tapPoint(app, CGPoint(x: map.midX, y: map.minY + 30)).press(forDuration: 1.0)
      XCTAssertTrue(el(app, "study.menu.settings").waitFor(timeout: 5), "long press on the revealed map: no Study menu")
      XCTAssertTrue(el(app, "study.report.reasons").exists, "long press on the revealed card: not the full menu")
      Thread.sleep(forTimeInterval: 0.6)
      snapshot("study-place-revealed-menu", appearance: appearance)
      dismissOverlay(app, el(app, "study.menu.settings"))
      tapPoint(app, CGPoint(x: map.midX, y: map.minY + 30)).doubleTap()
      XCTAssertTrue(el(app, "study.report.wrong").waitFor(timeout: 5), "double tap on the revealed card: no quick report")
      Thread.sleep(forTimeInterval: 0.6)
      snapshot("study-place-quickreport", appearance: appearance)
      dismissOverlay(app, el(app, "study.report.wrong"))
      XCTAssertTrue(el(app, "study.place.pick").exists, "the menus changed the revealed card")

      // AC 19: Forgot sends the rating; the next card is 049's map card.
      el(app, "study.rate.again").tap()
      XCTAssertTrue(el(app, "study.map").waitFor(timeout: 10), "the 049 map card didn't follow the place cards")

      // AC 20: the left-edge swipe shows the past card (038): the place card, revealed, framed on the answer.
      edgeSwipe(app, from: 0, to: 0.7)
      XCTAssertTrue(el(app, "study.rated").waitFor(timeout: 5), "left-edge swipe: no past card")
      XCTAssertTrue(el(app, "study.place.answer").waitFor(timeout: 5), "past card: no answer on the place map")
      XCTAssertFalse(el(app, "study.place.pick").exists, "past card shows the pick (history keeps none)")
      note("past card: \(el(app, "study.rated").label), answer \(el(app, "study.place.answer").frame)")
      Thread.sleep(forTimeInterval: 0.6)
      snapshot("study-place-past", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - AC 18, 20 (hidden), 23

  /// La Défense: a long press on the hidden map opens the app section of the Study menu and selects nothing; Show
  /// answer without a selection reveals the answer with no pick and no result text.
  @MainActor
  func testPlace_gaveUpAndHiddenLongPress() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockStationMap, arguments: ["-uiTesting"])
      waitForStation(app, "La Défense")
      Thread.sleep(forTimeInterval: 0.6)

      tapPoint(app, point(app, "La Défense")).press(forDuration: 1.0)
      XCTAssertTrue(el(app, "study.menu.settings").waitFor(timeout: 5), "long press on the hidden map: no Study menu")
      XCTAssertFalse(el(app, "study.report.reasons").exists, "hidden card's menu has the card's report rows")
      Thread.sleep(forTimeInterval: 0.6)
      snapshot("study-place-hidden-menu", appearance: appearance)
      dismissOverlay(app, el(app, "study.menu.settings"))
      XCTAssertFalse(el(app, "study.place.selected").exists, "a long press on a dot selected it")
      assertHidden(app, "after the long press")

      // AC 18: Show answer with no selection: answer framed and named, no pick, no result.
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.place.answer").waitFor(timeout: 5), "gave up: no answer")
      XCTAssertEqual(el(app, "study.place.answer").label, "La Défense")
      XCTAssertFalse(el(app, "study.place.pick").exists, "gave up: a pick mark")
      XCTAssertFalse(el(app, "study.place.result").exists, "gave up: a result line")
      assertRatings(app)
      Thread.sleep(forTimeInterval: 0.8)
      XCTAssertTrue(el(app, "study.place").frame.contains(el(app, "study.place.answer").frame), "answer outside the map")
      snapshot("study-place-gaveup", appearance: appearance)

      // AC 18: Show answer with a selection confirms it (Châtelet: select Les Halles, then Show answer).
      el(app, "study.rate.good").tap()
      waitForStation(app, "Châtelet")
      tap(app, at: point(app, "Les Halles"))
      assertSelected(app, at: "Les Halles")
      el(app, "study.reveal").tap()
      waitForLabel(el(app, "study.place.result"), "You picked Les Halles · 0.4 km away")
      XCTAssertTrue(el(app, "study.place.pick").exists, "Show answer with a selection: no pick")
      app.terminate()
    }
  }

  // MARK: - AC 11 loading / error (light)

  @MainActor
  func testPlace_loadingAndError() {
    XCUIDevice.shared.appearance = .light
    var app = launch(api: .mockStationMap, arguments: ["-uiTesting"], environment: ["LA_CARTE_LATENCY_MS": "4000"])
    XCTAssertTrue(el(app, "study.place.loading").waitFor(timeout: 20), "no study.place.loading while the map loads")
    XCTAssertTrue(el(app, "study.place.station").exists, "the name isn't shown while the map loads")
    Thread.sleep(forTimeInterval: 0.3)
    snapshot("study-place-loading", appearance: .light)
    XCTAssertTrue(el(app, "study.place").waitFor(timeout: 20), "the map never replaced the spinner")
    XCTAssertFalse(el(app, "study.place.loading").exists, "spinner still shown with the map")
    app.terminate()

    app = launch(api: .mockStationMap, arguments: ["-uiTesting", "-mapFails", "1"])
    let retry = el(app, "study.place.retry")
    XCTAssertTrue(retry.waitFor(timeout: 15), "no study.place.retry after a failed map fetch")
    XCTAssertFalse(el(app, "study.place").exists, "a map shown on failure")
    Thread.sleep(forTimeInterval: 0.5)
    snapshot("study-place-error", appearance: .light)
    retry.tap()
    XCTAssertTrue(el(app, "study.place").waitFor(timeout: 15), "Try again didn't load the map")
    XCTAssertEqual(el(app, "study.place").value as? String, "Zoom 100%")
    app.terminate()
  }

  // MARK: - AC 23 forest

  @MainActor
  func testPlace_forest() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mockStationMap, arguments: ["-uiTesting"], theme: "forest")
    waitForStation(app, "La Défense")
    Thread.sleep(forTimeInterval: 0.6)
    assertPaper(app, Palette.forest.background, "forest front")
    snapshot("study-place-front-forest", appearance: .light)
    tap(app, at: point(app, "La Défense"))
    assertSelected(app, at: "La Défense")
    assertHeld(app, "forest selected")
    Thread.sleep(forTimeInterval: 0.4)
    snapshot("study-place-selected-forest", appearance: .light)
    Thread.sleep(forTimeInterval: 0.4)
    tap(app, at: point(app, "La Défense"))
    waitForLabel(el(app, "study.place.result"), "Right")
    Thread.sleep(forTimeInterval: 0.8)
    assertPaper(app, Palette.forest.background, "forest revealed")
    snapshot("study-place-right-forest", appearance: .light)
    app.terminate()
  }

  // MARK: - AC 13 under Reduce Motion

  /// Reduce Motion: no inhale; the selected station's card takes `placeTint`, the ring stays (static); back on reveal.
  @MainActor
  func testPlace_reduceMotion() {
    XCUIDevice.shared.appearance = .light
    setReduceMotion(true)
    addTeardownBlock { @MainActor in self.setReduceMotion(false) }
    let app = launch(api: .mockStationMap, arguments: ["-uiTesting"])
    waitForStation(app, "La Défense")
    tap(app, at: point(app, "La Défense"))
    assertSelected(app, at: "La Défense")
    assertPaper(app, Self.tint["light"]!, "reduce motion selected")
    let ring = ringHits(app, around: point(app, "La Défense"), paper: Self.tint["light"]!)
    note("reduce motion: ring hits \(ring)/8")
    XCTAssertGreaterThanOrEqual(ring, 6, "reduce motion: no ring around the selected dot")
    Thread.sleep(forTimeInterval: 0.4)
    snapshot("study-place-selected-reduced", appearance: .light)
    tap(app, at: point(app, "La Défense"))
    waitForLabel(el(app, "study.place.result"), "Right")
    Thread.sleep(forTimeInterval: 0.8)
    assertPaper(app, Palette.light.background, "reduce motion revealed")
    app.terminate()
  }

  // MARK: - AC 24

  @MainActor
  func testPlace_editor() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockStationMap, arguments: ["-uiTesting"])
      let deck = el(app, "study.deck")
      XCTAssertTrue(deck.waitFor(timeout: 10), "study.deck missing")
      deck.tap()
      waitForDeckTitle(app)
      let row = el(app, "deck.row.\(Self.chateletNote)")
      XCTAssertTrue(row.waitFor(timeout: 10), "Châtelet place note row missing")
      row.tap()
      XCTAssertTrue(el(app, "editor.station").waitFor(timeout: 5), "editor.station missing")
      let cards = app.descendants(matching: .any).matching(identifier: "editor.station.cards").allElementsBoundByIndex
        .map(\.label)
      note("editor cards: \(cards)")
      XCTAssertEqual(cards, ["Place"], "editor cards (the mock's place note holds only the place card)")
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("editor-station-place", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - live

  /// Live: Paris line 1 imported with `place` only into the empty e2e API: the first card is La Défense's place card;
  /// the map comes from GET /networks/{id}/map; tap La Défense twice → Right; Got it posts the review; network removed.
  @MainActor
  func testPlace_importedPlace_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    let (status, data) = liveCall("\(url)/networks", method: "POST",
                                  body: #"{"network":"Paris metro","angles":["place"],"lines":["1"]}"#)
    let imported = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
    let network = imported?["network"] as? [String: Any]
    let id = try XCTUnwrap(network?["id"] as? String, "import failed (\(status)): \(String(describing: imported))")
    addTeardownBlock { _ = liveCall("\(url)/networks/\(id)", method: "DELETE") }
    note("imported: cards_added=\(String(describing: imported?["cards_added"]))")
    XCTAssertEqual(imported?["cards_added"] as? Int, 25, "line 1 has 25 stations: one place card each")

    // The live map's coordinates, not the fixture's.
    let (mapStatus, mapData) = liveCall("\(url)/networks/\(id)/map")
    let map = try XCTUnwrap(mapData.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any],
                            "GET /networks/{id}/map → \(mapStatus)")
    let stations = try XCTUnwrap(map["stations"] as? [[String: Any]])
    func unit(_ name: String) throws -> CGPoint {
      let s = try XCTUnwrap(stations.first { $0["name"] as? String == name }, "\(name) not in the live map")
      return CGPoint(x: s["x"] as! Double, y: s["y"] as! Double)
    }
    note("live map version \(map["version"] ?? "nil"), \(stations.count) stations")

    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url), arguments: ["-uiTesting"])
    waitForStation(app, "La Défense", timeout: 20)
    assertFront(app, "La Défense", roundels: ["1"])
    snapshot("study-place-live-front", appearance: .light)
    tap(app, at: point(app, try unit("La Défense")))
    XCTAssertTrue(el(app, "study.place.selected").waitFor(timeout: 5), "live: no selection")
    assertNear(el(app, "study.place.selected").frame, point(app, try unit("La Défense")), "live selection")
    Thread.sleep(forTimeInterval: 0.6)
    tap(app, at: point(app, try unit("La Défense")))
    waitForLabel(el(app, "study.place.result"), "Right", timeout: 10)
    XCTAssertEqual(el(app, "study.place.answer").label, "La Défense")
    assertRatings(app)
    Thread.sleep(forTimeInterval: 0.8)
    snapshot("study-place-live-right", appearance: .light)
    el(app, "study.rate.good").tap()
    XCTAssertTrue(poll(timeout: 10) {
      let s = self.el(app, "study.place.station"); return s.exists && s.label != "La Défense"
    }, "live: no next place card after Got it")
    note("live next card: \(el(app, "study.place.station").label)")
    let (_, cardsData) = liveCall("\(url)/cards")
    let cards = (cardsData.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]) ?? []
    let reviewed = cards.filter { ($0["fields"] as? [String: Any])?["name"] as? String == "La Défense" }
      .compactMap { $0["last_review"] as? String }
    note("La Défense last_review: \(reviewed)")
    XCTAssertEqual(reviewed.count, 1, "live: Got it didn't post La Défense's review")
    app.terminate()
  }

  // MARK: - helpers

  @MainActor
  private func waitForStation(_ app: XCUIApplication, _ name: String, timeout: TimeInterval = 10,
                              file: StaticString = #filePath, line: UInt = #line) {
    waitForLabel(el(app, "study.place.station"), name, timeout: timeout, file: file, line: line)
    XCTAssertTrue(el(app, "study.place").waitFor(timeout: timeout), "\(name): study.place missing", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.5)  // the card's fade-in
  }

  /// AC 11: name, filled roundels, the map at 1× under them filling the width between margins, Show answer under it,
  /// no selection, no rating, no station name as text on the map.
  @MainActor
  private func assertFront(_ app: XCUIApplication, _ name: String, roundels: [String],
                           file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.place"), station = el(app, "study.place.station"), window = app.windows.firstMatch.frame
    let lines = app.descendants(matching: .any).matching(identifier: "study.lines.roundel").allElementsBoundByIndex
    note("\(name) front: station \(station.frame), roundels \(lines.map(\.frame)), map \(map.frame), "
         + "reveal \(el(app, "study.reveal").frame), window \(window)")
    XCTAssertEqual(lines.map(\.label), roundels, "\(name): roundels", file: file, line: line)
    XCTAssertEqual(map.value as? String, "Zoom 100%", "\(name): not the fitted view", file: file, line: line)
    XCTAssertEqual(map.label, "Map of Paris metro", "\(name): map label", file: file, line: line)
    XCTAssertLessThan(station.frame.maxY, map.frame.minY, "\(name): name not above the map", file: file, line: line)
    if let last = lines.last { XCTAssertLessThan(last.frame.maxY, map.frame.minY, "\(name): roundels not above the map",
                                                 file: file, line: line) }
    XCTAssertGreaterThan(map.frame.minX, 8, "\(name): the map reaches the left edge (edge swipes)", file: file, line: line)
    XCTAssertLessThan(map.frame.maxX, window.maxX - 8, "\(name): the map reaches the right edge", file: file, line: line)
    XCTAssertEqual(map.frame.midX, window.midX, accuracy: 1, "\(name): map not centred", file: file, line: line)
    XCTAssertGreaterThan(map.frame.height, 300, "\(name): map doesn't fill the height", file: file, line: line)
    XCTAssertTrue(el(app, "study.reveal").exists, "\(name): study.reveal missing", file: file, line: line)
    XCTAssertGreaterThan(el(app, "study.reveal").frame.minY, map.frame.maxY, "\(name): Show answer not under the map",
                         file: file, line: line)
    XCTAssertFalse(el(app, "study.place.selected").exists, "\(name): a selection on a new card", file: file, line: line)
    assertHidden(app, "\(name) front", file: file, line: line)
    var inside: [String] = []
    func walk(_ node: XCUIElementSnapshot) {
      if node.elementType == .staticText, !node.frame.isEmpty, map.frame.intersects(node.frame) { inside.append(node.label) }
      node.children.forEach(walk)
    }
    if let root = try? app.snapshot() { walk(root) }
    XCTAssertTrue(inside.isEmpty, "\(name): texts on the hidden map: \(inside)", file: file, line: line)
  }

  @MainActor
  private func assertHidden(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(el(app, "study.place.answer").exists, "\(what): revealed (answer)", file: file, line: line)
    XCTAssertFalse(el(app, "study.place.result").exists, "\(what): revealed (result)", file: file, line: line)
    XCTAssertFalse(el(app, "study.rate.good").exists, "\(what): rating row before the reveal", file: file, line: line)
    XCTAssertTrue(el(app, "study.reveal").exists, "\(what): Show answer gone", file: file, line: line)
  }

  @MainActor
  private func assertRatings(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    for r in ["again", "good"] {
      XCTAssertTrue(el(app, "study.rate.\(r)").waitFor(timeout: 3), "study.rate.\(r) missing", file: file, line: line)
    }
  }

  /// AC 13: `study.place.selected` centred on the station's dot (2 pt).
  @MainActor
  private func assertSelected(_ app: XCUIApplication, at name: String, file: StaticString = #filePath, line: UInt = #line) {
    let selected = el(app, "study.place.selected"), target = point(app, name)
    XCTAssertTrue(poll(timeout: 3) { selected.exists && self.isNear(selected.frame, target) },
                  "\(name): study.place.selected \(selected.exists ? "\(selected.frame)" : "missing"), dot at \(target)",
                  file: file, line: line)
  }

  /// The paper colour at three points off the map and off every control: left margin, under the map's bottom-left
  /// corner, the top-right corner under the status bar. "The whole screen" takes the tint.
  @MainActor
  private func assertPaper(_ app: XCUIApplication, _ expected: RGB, _ what: String,
                           file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame, map = el(app, "study.place").frame
    let points = [("left margin", CGPoint(x: 4, y: map.midY)),
                  ("bottom-left", CGPoint(x: 4, y: window.maxY - 4)),
                  ("top-right", CGPoint(x: window.maxX - 4, y: 4))]
    waitForColors(app, points.map { ($0.0, $0.1, expected) }, context: what, timeout: 2, file: file, line: line)
  }

  /// Decision 6: unit point → screen at 1×.
  @MainActor
  private func point(_ app: XCUIApplication, _ unit: CGPoint) -> CGPoint {
    let f = el(app, "study.place").frame, s = min(f.width, f.height) / 2
    return CGPoint(x: f.midX + unit.x * s, y: f.midY + unit.y * s)
  }

  @MainActor
  private func point(_ app: XCUIApplication, _ name: String) -> CGPoint { point(app, Self.stations[name]!) }

  @MainActor
  private func tapPoint(_ app: XCUIApplication, _ p: CGPoint) -> XCUICoordinate {
    app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y))
  }

  @MainActor
  private func tap(_ app: XCUIApplication, at p: CGPoint) { tapPoint(app, p).tap() }

  @MainActor
  private func drag(_ app: XCUIApplication, from p: CGPoint, by d: CGVector) {
    let start = tapPoint(app, p)
    start.press(forDuration: 0.05, thenDragTo: start.withOffset(d), withVelocity: .slow, thenHoldForDuration: 0.1)
  }

  /// Pinches out until the map is back at 1× (each pinch logged), at most 5 pinches.
  @MainActor
  private func pinchOut(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.place")
    var steps: [String] = []
    for _ in 0..<5 where (map.value as? String) != "Zoom 100%" {
      map.pinch(withScale: 0.25, velocity: -1)
      Thread.sleep(forTimeInterval: 0.8)
      steps.append(map.value as? String ?? "nil")
    }
    note("pinch out: \(steps)")
    XCTAssertEqual(map.value as? String, "Zoom 100%", "pinch out didn't settle at 1×: \(steps)", file: file, line: line)
  }

  @MainActor
  private func edgeSwipe(_ app: XCUIApplication, from: Double, to: Double) {
    let window = app.windows.firstMatch.frame
    let origin = app.coordinate(withNormalizedOffset: .zero)
    let start = origin.withOffset(CGVector(dx: from == 0 ? 0 : window.width * from - 1, dy: window.midY))
    start.press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: window.width * to, dy: window.midY)))
  }

  /// Closes a menu or the quick report with a tap above it (the card's top).
  @MainActor
  private func dismissOverlay(_ app: XCUIApplication, _ element: XCUIElement) {
    app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
    waitForAbsence(element, "overlay still shown after a tap above it")
    Thread.sleep(forTimeInterval: 0.6)
  }

  private func isNear(_ frame: CGRect, _ p: CGPoint, tolerance: CGFloat = 2) -> Bool {
    abs(frame.midX - p.x) <= tolerance && abs(frame.midY - p.y) <= tolerance
  }

  private func assertNear(_ frame: CGRect, _ p: CGPoint, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(isNear(frame, p), "\(what): \(frame) centre (\(frame.midX), \(frame.midY)) vs \(p)", file: file, line: line)
  }

  private func assertSame(_ a: CGRect, _ b: CGRect, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(abs(a.midX - b.midX) <= 0.5 && abs(a.midY - b.midY) <= 0.5, "\(what): \(a) → \(b)", file: file, line: line)
  }

  private func distance(_ a: CGRect, _ b: CGRect) -> CGFloat { hypot(a.midX - b.midX, a.midY - b.midY) }

  private func note(_ line: String) {
    print(line)
    XCTContext.runActivity(named: line) { _ in }
  }
}
