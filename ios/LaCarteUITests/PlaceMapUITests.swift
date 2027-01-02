import XCTest

/// Spec 051 (iOS, 051b): place a station on a zoomable map of the whole network. Deck = `LA_CARTE_API=mock-station-map`,
/// which serves two place cards first (La Défense, isolated; then Châtelet, dense), then the 049 map cards. Stations are
/// tapped at 1× from the shared fixture (`api/tests/fixtures/place/paris-network-map.json`, version 1ed318636b85) with
/// decision 6's formula on `study.place`'s frame. The viewport model, hit test, framing, distance text and fetch-once
/// rule are the engineers' unit tests (AC 21, 22); here: the screen, the one-tap reveal, the
/// gestures on real UIKit (AC 11-20, 23). Owner decision 2026-12-19: a station dot needs no confirm, one tap reveals
/// (the pending Inhale is for the free pin on location cards only, `GeoMapUITests`).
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

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - AC 11-17, 19, 20 (revealed), 23 (light + dark)

  /// La Défense: fitted front, empty tap, off-map tap, drag at 1×, one tap on its dot → Right at once (no confirm step,
  /// no Inhale: owner 2026-12-19), frozen map, rating drag. Châtelet: front, pinch, pan, one tap on Les Halles → framed
  /// pick, menus, Forgot, past card.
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
      snapshot("study-place-oneline-single", appearance: appearance)  // spec 064: one roundel, no mark

      // Spec 061 AC 16 (N13): the card starts on the central box (La Défense sits in the left fade); pinch-out reaches
      // 1×, the whole network. The 051 checks below run at 1×, as before.
      pinchOut(app)
      snapshot("study-place-ladefense-1x", appearance: appearance)

      // AC 14: an empty spot and a tap off the map change nothing.
      tap(app, at: point(app, Self.empty))
      el(app, "study.place.station").tap()
      Thread.sleep(forTimeInterval: 0.6)
      XCTAssertFalse(el(app, "study.place.selected").exists, "a tap with no dot within 22 pt selected something")
      assertHidden(app, "after an empty / off-map tap")
      assertPaper(app, palette.background, "nothing selected")

      // AC 12: at 1× a drag doesn't pan (scroll-view clamp) and selects nothing.
      drag(app, from: point(app, CGPoint(x: 0.3, y: 0.3)), by: CGVector(dx: -80, dy: -60))
      Thread.sleep(forTimeInterval: 0.8)
      XCTAssertEqual(el(app, "study.place").value as? String, "Zoom 100%", "a drag zoomed")
      assertHidden(app, "after a drag")

      // Owner decision (2026-12-19): no confirm step on a station dot. One tap on a dot reveals at once: no selected
      // mark, no Inhale (the screen is never drawn in), no tint.
      let frontFrames = stageFrames(app)
      tap(app, at: point(app, "La Défense"))
      assertRevealedAtOnce(app, palette.background, "La Défense")

      // AC 16: Right: the answer at its dot, named; no pick; normal paper; rating row.
      let answer = el(app, "study.place.answer")
      XCTAssertTrue(answer.waitFor(timeout: 5), "no study.place.answer after tapping the right dot")
      waitForLabel(el(app, "study.place.result"), "Right")
      XCTAssertEqual(answer.label, "La Défense", "answer label")
      XCTAssertFalse(el(app, "study.place.pick").exists, "a pick mark on a right answer")
      XCTAssertFalse(el(app, "study.place.selected").exists, "the selected mark kept after the reveal")
      assertRatings(app)
      Thread.sleep(forTimeInterval: 0.8)
      assertNear(answer.frame, point(app, "La Défense"), "Right: answer not at La Défense's dot (1×, no reframe)")
      assertSameFrames(frontFrames, stageFrames(app), "La Défense reveal (061 AC 5)")
      assertMapCardFrame(app, el(app, "study.place").frame, "La Défense revealed")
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
      assertFront(app, "Châtelet", roundels: ["1"], more: true)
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
      assertEdgesPaper(app, palette.background, "Châtelet zoomed")
      snapshot("study-place-zoomed", appearance: appearance)
      // AC 12: a pan when zoomed moves the map (and still selects nothing).
      drag(app, from: point(app, CGPoint(x: 0, y: 0)), by: CGVector(dx: 60, dy: 40))
      Thread.sleep(forTimeInterval: 1.0)
      XCTAssertFalse(el(app, "study.place.selected").exists, "a pan selected a station")
      pinchOut(app)
      Thread.sleep(forTimeInterval: 0.8)

      // A tap on Les Halles (the dot 6 pt from Châtelet) reveals at once: the wrong pick.
      let chateletFront = stageFrames(app)
      tap(app, at: point(app, "Les Halles"))
      assertRevealedAtOnce(app, palette.background, "Les Halles")

      // AC 17: the wrong dot: answer + pick named, both inside the map, the distance.
      XCTAssertTrue(el(app, "study.place.pick").waitFor(timeout: 5), "no study.place.pick after confirming Les Halles")
      waitForLabel(el(app, "study.place.result"), "You picked Les Halles · 0.4 km away")
      XCTAssertEqual(el(app, "study.place.answer").label, "Châtelet", "answer label")
      XCTAssertEqual(el(app, "study.place.pick").label, "Your pick: Les Halles", "pick label")
      assertRatings(app)
      Thread.sleep(forTimeInterval: 1.0)
      assertSameFrames(chateletFront, stageFrames(app), "Châtelet reveal (061 AC 5, 064 AC 7)")
      assertRevealedLines(app, "Châtelet wrong")
      // Spec 061 AC 3: the result row (`study.back`) still 24 under the map once revealed; the text logged.
      assertGap(el(app, "study.place").frame, el(app, "study.back").frame, MapCardStage.answerGap,
                "Châtelet: map → result row (revealed)")
      note("061 map → result text: \(el(app, "study.place.result").frame.minY - el(app, "study.place").frame.maxY)")
      let map = el(app, "study.place").frame
      note("wrong: zoom \(el(app, "study.place").value ?? "nil"), map \(map), answer \(el(app, "study.place.answer").frame),"
           + " pick \(el(app, "study.place.pick").frame)")
      // Spec 057 decision 2: the revealed names lie inside the clear area (frame minus its fades).
      let clear = clearArea(app)
      let roundels = app.descendants(matching: .any).matching(identifier: "study.place.roundel").allElementsBoundByIndex
      note("wrong: clear area \(clear), roundels \(roundels.map { "\($0.label) \($0.frame)" })")
      XCTAssertTrue(clear.contains(el(app, "study.place.answer").frame), "answer outside the clear area (057 decision 2)")
      XCTAssertTrue(clear.contains(el(app, "study.place.pick").frame), "pick outside the clear area (057 decision 2)")
      XCTAssertGreaterThan(distance(el(app, "study.place.answer").frame, el(app, "study.place.pick").frame), 40,
                           "answer and pick not framed apart (decision 7)")
      assertPaper(app, palette.background, "wrong revealed")
      assertEdgesPaper(app, palette.background, "wrong revealed")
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
      assertRevealedLines(app, "Châtelet past card (064 AC 8)")
      note("past card: \(el(app, "study.rated").label), answer \(el(app, "study.place.answer").frame)")
      Thread.sleep(forTimeInterval: 0.6)
      snapshot("study-place-past", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - Spec 061 AC 16 (N13), spec 064 AC 4-7

  /// The start view on the network's central box, the same for two targets: on La Défense's card a tap where the
  /// start view draws Châtelet picks Châtelet; on Châtelet's card a tap where it draws Les Halles picks Les Halles.
  /// Châtelet's hidden face "1 +", revealed 1 4 7 11 14 in place.
  @MainActor
  func testPlace_startView() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockStationMap, arguments: ["-uiTesting"])
      waitForStation(app, "La Défense")
      assertStartZoom(app, "La Défense")
      let laDefenseZoom = el(app, "study.place").value as? String
      snapshot("study-place-start-ladefense", appearance: appearance)
      tap(app, at: startPoint(app, "Châtelet"))
      XCTAssertTrue(el(app, "study.place.pick").waitFor(timeout: 5), "La Défense: no pick after a tap on Châtelet's start-view dot")
      XCTAssertEqual(el(app, "study.place.pick").label, "Your pick: Châtelet", "La Défense's card doesn't start on the central box")
      el(app, "study.rate.good").tap()

      waitForStation(app, "Châtelet")
      XCTAssertEqual(el(app, "study.place").value as? String, laDefenseZoom, "Châtelet starts at another zoom (061 N13)")
      assertFront(app, "Châtelet", roundels: ["1"], more: true)
      Thread.sleep(forTimeInterval: 0.4)
      snapshot("study-place-oneline-front", appearance: appearance)
      let front = stageFrames(app)
      tap(app, at: startPoint(app, "Les Halles"))
      waitForLabel(el(app, "study.place.result"), "You picked Les Halles · 0.4 km away")
      assertRevealedLines(app, "Châtelet revealed")
      Thread.sleep(forTimeInterval: 1.0)
      assertSameFrames(front, stageFrames(app), "Châtelet start-view reveal (064 AC 7)")
      snapshot("study-place-oneline-revealed", appearance: appearance)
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
    Thread.sleep(forTimeInterval: 0.5)
    assertStartZoom(app, "after Try again")
    app.terminate()
  }

  // MARK: - Spec 065: labels stay put while panning

  /// Spec 065 AC 2, 3, 6: Châtelet's hidden place card pinched to ≈ 4× (landmarks shown), then panned 120 pt right,
  /// 240 left, 120 right, 120 down, 240 up (UIScrollView at .slow: no fling). Every landmark must move with the map:
  /// QA compares each shot with the one before by a rigid shift (`qa/tools/rigid-shift.py`, the 40 pt fades left out),
  /// so a label that flips side, appears or vanishes on a pan is a blob. Then at 1× a tap on La Défense reveals the
  /// wrong pick framed with Châtelet at the east margin (`place-pan-edge`: a revealed map is frozen, 051 AC 16, so the
  /// name reaches the edge through the framing, not a pan). Labels are drawn in a Canvas (no elements): judged on shots.
  @MainActor
  func testPlace_panLabelsFixed() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockStationMap, arguments: ["-uiTesting"])
      waitForStation(app, "La Défense")
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "La Défense: no rating row")
      el(app, "study.rate.good").tap()
      waitForStation(app, "Châtelet")
      let map = el(app, "study.place")
      Thread.sleep(forTimeInterval: 0.6)
      let start = zoomPercent(app) ?? 0
      map.pinch(withScale: 400 / max(start, 100), velocity: 1)
      Thread.sleep(forTimeInterval: 1.2)
      let zoomed = zoomPercent(app) ?? 0
      note("065 \(appearance == .dark ? "dark" : "light"): start \(start) %, pinched to \(zoomed) %, frame \(map.frame)")
      XCTAssertGreaterThanOrEqual(zoomed, 336, "not in a landmark bucket (≥ 3.36×)")
      let f = map.frame
      snapshot("place-pan-start", appearance: appearance)
      let moves: [(String, CGVector)] = [("moved", CGVector(dx: 120, dy: 0)), ("left", CGVector(dx: -240, dy: 0)),
                                         ("back", CGVector(dx: 120, dy: 0)), ("down", CGVector(dx: 0, dy: 120)),
                                         ("up", CGVector(dx: 0, dy: -240))]
      for (name, d) in moves {
        drag(app, from: CGPoint(x: f.midX - d.dx / 2, y: f.midY - d.dy / 2), by: d)
        Thread.sleep(forTimeInterval: 1.0)
        note("065 pan \(name) \(d): zoom \(map.value as? String ?? "nil")")
        XCTAssertEqual(zoomPercent(app) ?? 0, zoomed, accuracy: 0.5, "\(name): a pan changed the zoom")
        assertHidden(app, "pan \(name)")
        snapshot("place-pan-\(name)", appearance: appearance)
      }
      pinchOut(app)
      Thread.sleep(forTimeInterval: 0.8)
      tap(app, at: point(app, "La Défense"))
      XCTAssertTrue(el(app, "study.place.pick").waitFor(timeout: 5), "La Défense tap: no pick")
      Thread.sleep(forTimeInterval: 1.2)
      note("065 edge: zoom \(map.value as? String ?? "nil"), answer \(el(app, "study.place.answer").frame), "
           + "pick \(el(app, "study.place.pick").frame), frame \(map.frame)")
      snapshot("place-pan-edge", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - Spec 066: landmark markers

  /// Spec 066 AC 9, 14 and the screens `place-landmarks-central`, `place-landmark-fade` / `-pan-edge` (picked by QA
  /// from the `place-landmark-scan-*` shots), `place-landmarks-6x`: Châtelet's hidden place card pinched into the
  /// ≈ 3.8× bucket (layout 3.36), shot; panned in 50–60 pt steps so landmarks north-east and south enter the fades
  /// and reach the edges, each step shot; then pinched into the ≈ 6× (4.76) and ≈ 6.8× (6.73) buckets, shot (and
  /// panned 120 pt south). Landmarks are drawn in a Canvas (no elements), so AC 9's invariant
  /// (every badge named, 3 pt off dots, nothing in a name–badge gap) and AC 14's shared opacity are measured on the
  /// shots (`qa/tools/landmark-check.py`); which landmarks show is not asserted (AC 9, real card with fades).
  @MainActor
  func testPlace_landmarks() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockStationMap, arguments: ["-uiTesting"])
      waitForStation(app, "La Défense")
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "La Défense: no rating row")
      el(app, "study.rate.good").tap()
      waitForStation(app, "Châtelet")
      let map = el(app, "study.place")
      Thread.sleep(forTimeInterval: 0.6)
      let f = map.frame
      let tag = appearance == .dark ? "dark" : "light"
      note("066 \(tag): frame \(f), start \(zoomPercent(app) ?? -1) %")

      zoomInto(app, 336..<476, aim: 385, "≈ 3.8×")
      snapshot("place-landmarks-central-3p8x", appearance: appearance)
      // AC 14: La Villette Park (north-east) brought in from the top-right corner in 50 pt steps, so a badge and its
      // name cross the top / right fades; every step is shot (`place-landmark-scan-<k>`) and measured by QA. The
      // pans never change the zoom (065).
      let before = zoomPercent(app)
      for k in 1...5 {
        drag(app, from: CGPoint(x: f.midX + 25, y: f.midY - 25), by: CGVector(dx: -50, dy: 50))
        Thread.sleep(forTimeInterval: 1.0)
        XCTAssertEqual(zoomPercent(app) ?? 0, before ?? -1, accuracy: 0.5, "scan \(k): the pan changed the zoom")
        snapshot("place-landmark-scan-\(k)", appearance: appearance)
      }
      assertHidden(app, "scan")
      for _ in 1...5 {
        drag(app, from: CGPoint(x: f.midX - 25, y: f.midY + 25), by: CGVector(dx: 50, dy: -50))
        Thread.sleep(forTimeInterval: 0.6)
      }
      // Montsouris Park (south) brought up to the bottom fade the same way.
      for k in 1...4 {
        drag(app, from: CGPoint(x: f.midX, y: f.midY + 30), by: CGVector(dx: 0, dy: -60))
        Thread.sleep(forTimeInterval: 1.0)
        snapshot("place-landmark-scan-south-\(k)", appearance: appearance)
      }
      for _ in 1...4 {
        drag(app, from: CGPoint(x: f.midX, y: f.midY - 30), by: CGVector(dx: 0, dy: 60))
        Thread.sleep(forTimeInterval: 0.6)
      }

      zoomInto(app, 476..<673, aim: 600, "≈ 6×")
      snapshot("place-landmarks-central-6x", appearance: appearance)
      // Central Paris south of Châtelet (the Panthéon, the Louvre's west): one 120 pt pan up, shot.
      drag(app, from: CGPoint(x: f.midX, y: f.midY + 60), by: CGVector(dx: 0, dy: -120))
      Thread.sleep(forTimeInterval: 1.0)
      snapshot("place-landmarks-6x", appearance: appearance)
      drag(app, from: CGPoint(x: f.midX, y: f.midY - 60), by: CGVector(dx: 0, dy: 120))
      Thread.sleep(forTimeInterval: 1.0)
      zoomInto(app, 673..<951, aim: 780, "≈ 6.8×")
      snapshot("place-landmarks-central-6p8x", appearance: appearance)
      drag(app, from: CGPoint(x: f.midX, y: f.midY + 60), by: CGVector(dx: 0, dy: -120))
      Thread.sleep(forTimeInterval: 1.0)
      snapshot("place-landmarks-central-6p8x-south", appearance: appearance)
      drag(app, from: CGPoint(x: f.midX, y: f.midY - 60), by: CGVector(dx: 0, dy: 120))
      Thread.sleep(forTimeInterval: 1.0)
      // One bucket deeper (≈ 10×, layout 9.51): central landmarks have room (decision 4: a zoom step later).
      zoomInto(app, 951..<1345, aim: 1100, "≈ 10×")
      snapshot("place-landmarks-central-10x", appearance: appearance)
      assertHidden(app, "after the zooms")
      app.terminate()
    }
  }

  /// Pinches `study.place` at its centre until its zoom (percent) is in `bucket`, aiming at `aim`; at most 4 pinches.
  @MainActor
  private func zoomInto(_ app: XCUIApplication, _ bucket: Range<Double>, aim: Double, _ what: String,
                        file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.place")
    var steps: [Double] = []
    for _ in 0..<4 {
      let now = zoomPercent(app) ?? 100
      if bucket.contains(now) { break }
      map.pinch(withScale: aim / now, velocity: aim > now ? 1 : -1)
      Thread.sleep(forTimeInterval: 1.2)
      steps.append(zoomPercent(app) ?? -1)
    }
    note("066 zoom \(what): \(steps) → \(zoomPercent(app) ?? -1) %")
    XCTAssertTrue(bucket.contains(zoomPercent(app) ?? -1), "\(what): zoom \(zoomPercent(app) ?? -1) % not in \(bucket)",
                  file: file, line: line)
  }

  // MARK: - Spec 057 AC 5

  /// Spec 057 AC 5: the place map spans the screen, but the left-edge swipe is still the back swipe (038), not a pan,
  /// even when zoomed in (where any other drag pans).
  @MainActor
  func testPlace_edgeSwipeOverFullWidthMap() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mockStationMap, arguments: ["-uiTesting"])
    waitForStation(app, "La Défense")
    el(app, "study.reveal").tap()
    XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "La Défense: no rating row")
    el(app, "study.rate.good").tap()
    waitForStation(app, "Châtelet")
    let map = el(app, "study.place")
    XCTAssertEqual(map.frame.minX, 0, accuracy: 1, "the map doesn't start at the screen's left edge")
    map.pinch(withScale: 6, velocity: 4)
    Thread.sleep(forTimeInterval: 1.2)
    let zoomed = map.value as? String
    note("zoomed: \(zoomed ?? "nil")")
    XCTAssertNotEqual(zoomed, "Zoom 100%", "pinch didn't zoom")
    snapshot("study-place-edge-zoomed", appearance: .light)

    // 038's screen-edge swipe (UIScreenEdgePanGestureRecognizer: from the screen's edge, as GeoMapUITests and
    // testPlace_study) over the zoomed map: the past card (La Défense), not a pan of the map under it.
    edgeSwipe(app, from: 0, to: 0.7)
    XCTAssertTrue(el(app, "study.rated").waitFor(timeout: 5), "an edge drag over the zoomed place map: no past card")
    XCTAssertEqual(el(app, "study.place.answer").label, "La Défense", "the past card isn't La Défense's")
    Thread.sleep(forTimeInterval: 0.6)
    snapshot("study-place-edge-past", appearance: .light)

    // Spec 061 (as `StationMapUITests.testStationMap_edgeSwipeOverFullWidthZoomMap`): the same swipe from 10 pt in, where
    // a thumb lands, over the zoomed map.
    edgeSwipe(app, from: 1, to: 0.3)
    waitForAbsence(el(app, "study.rated"), "still on the past card")
    waitForStation(app, "Châtelet")
    map.pinch(withScale: 6, velocity: 4)
    Thread.sleep(forTimeInterval: 1.2)
    XCTAssertNotEqual(map.value as? String, "Zoom 100%", "pinch didn't zoom (second pass)")
    let window = app.windows.firstMatch.frame, origin = app.coordinate(withNormalizedOffset: .zero)
    origin.withOffset(CGVector(dx: 10, dy: map.frame.midY))
      .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: window.width * 0.7, dy: map.frame.midY)))
    XCTAssertTrue(el(app, "study.rated").waitFor(timeout: 5), "an edge drag from 10 pt in over the zoomed place map: no past card")
    Thread.sleep(forTimeInterval: 0.6)
    snapshot("study-place-edge-past-10pt", appearance: .light)

    // QA R3 (061 AC 8a, manager decision): the forward pan from 10 pt inside the right edge over the past card's map
    // returns to the live card; then taps 10 pt in from either edge of the live map are no navigation.
    origin.withOffset(CGVector(dx: window.width - 10, dy: map.frame.midY))
      .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: window.width * 0.3, dy: map.frame.midY)))
    waitForAbsence(el(app, "study.rated"), "a forward drag from 10 pt inside the right edge over the past map: still past")
    waitForStation(app, "Châtelet")
    for x in [10, window.width - 10] {
      origin.withOffset(CGVector(dx: x, dy: map.frame.midY)).tap()
      Thread.sleep(forTimeInterval: 0.8)
      XCTAssertFalse(el(app, "study.rated").exists, "a tap at x \(x) on the map went back")
      note("edge tap x \(x): pick \(el(app, "study.place.pick").exists), map \(map.value as? String ?? "nil")")
    }
    XCTAssertTrue(map.exists && el(app, "study.place.station").label == "Châtelet", "edge taps left the live card")
    snapshot("study-place-edge-taps", appearance: .light)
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
    pinchOut(app)
    tap(app, at: point(app, "La Défense"))
    assertRevealedAtOnce(app, Palette.forest.background, "forest La Défense")
    waitForLabel(el(app, "study.place.result"), "Right")
    Thread.sleep(forTimeInterval: 0.8)
    assertPaper(app, Palette.forest.background, "forest revealed")
    snapshot("study-place-right-forest", appearance: .light)

    // Spec 057: Châtelet in forest: front, zoomed on the Seine (flat water, parks), the wrong state (NOTRE-DAME, N10).
    el(app, "study.rate.good").tap()
    waitForStation(app, "Châtelet")
    assertEdgesPaper(app, Palette.forest.background, "forest Châtelet front")
    snapshot("study-place-front-chatelet-forest", appearance: .light)
    el(app, "study.place").pinch(withScale: 6, velocity: 4)
    Thread.sleep(forTimeInterval: 1.2)
    assertEdgesPaper(app, Palette.forest.background, "forest Châtelet zoomed")
    snapshot("study-place-zoomed-forest", appearance: .light)
    pinchOut(app)
    Thread.sleep(forTimeInterval: 0.8)
    tap(app, at: point(app, "Les Halles"))
    assertRevealedAtOnce(app, Palette.forest.background, "forest Les Halles")
    waitForLabel(el(app, "study.place.result"), "You picked Les Halles · 0.4 km away")
    Thread.sleep(forTimeInterval: 1.0)
    assertEdgesPaper(app, Palette.forest.background, "forest wrong revealed")
    snapshot("study-place-wrong-forest", appearance: .light)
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
    pinchOut(app)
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

  /// Spec 064 live: Paris lines 1 4 7 11 14 with `place` in the empty e2e API, every card but Châtelet's rated Good over
  /// REST. Hidden "1 +", revealed 1 4 7 11 14; Again: the API re-serves the (re)learning card at once (spec 048), and
  /// its new hidden face must never show the revealed row (no flash). Sampled as fast as XCUITest can; the recording
  /// (`--record`) is the frame-level evidence. Network removed afterwards (net zero).
  @MainActor
  func testPlace_againRequeueOneLine_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    let (status, data) = liveCall("\(url)/networks", method: "POST",
                                  body: #"{"network":"Paris metro","angles":["place"],"lines":["1","4","7","11","14"]}"#)
    let imported = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
    let id = try XCTUnwrap((imported?["network"] as? [String: Any])?["id"] as? String, "import failed (\(status))")
    addTeardownBlock { _ = liveCall("\(url)/networks/\(id)", method: "DELETE") }
    // Rate every other card Good, so Châtelet's place card is the only one left: Again then re-serves the same card.
    var rated = 0, chatelet = 0
    for _ in 0..<5 {
      let (_, due) = liveCall("\(url)/cards/due?limit=200")
      let cards = (due.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]) ?? []
      let others = cards.filter { (((($0["transit"] as? [String: Any])?["place"] as? [String: Any])?["station"]) as? String) != "Châtelet" }
      chatelet = cards.count - others.count
      let otherIDs = Set(others.compactMap { $0["id"] as? String })
      if let c = cards.first(where: { !otherIDs.contains($0["id"] as? String ?? "") }) {
        note("Châtelet front text: \(c["front"] ?? "nil"), back: \(c["back"] ?? "nil")")
        XCTAssertEqual(c["front"] as? String, "Place on the map: Châtelet (line 1 and other lines)", "064 AC 1 text front")
      }
      if others.isEmpty { break }
      for card in others {
        _ = liveCall("\(url)/cards/\(card["id"] as! String)/review", method: "POST", body: #"{"rating":"good"}"#)
        rated += 1
      }
    }
    XCTAssertEqual(chatelet, 1, "Châtelet's place card isn't the one due card left")
    note("rated \(rated) other cards; Châtelet due: \(chatelet)")

    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url), arguments: ["-uiTesting"])
    waitForStation(app, "Châtelet", timeout: 20)
    let roundels = app.descendants(matching: .any).matching(identifier: "study.lines.roundel")
    continueAfterFailure = true  // the 064 checks are soft: the Again re-queue below still runs
    XCTAssertEqual(roundels.allElementsBoundByIndex.map(\.label), ["1"], "live Châtelet hidden roundels (064 AC 4)")
    assertMoreMark(app, true, "live Châtelet front")
    snapshot("study-place-live-oneline-front", appearance: .light)
    el(app, "study.reveal").tap()
    assertRevealedLines(app, "live Châtelet revealed")
    Thread.sleep(forTimeInterval: 0.8)
    snapshot("study-place-live-oneline-revealed", appearance: .light)

    // Again: the same card comes back hidden. Sample the row until the new front settles.
    note("again tap at \(Date().timeIntervalSince1970)")
    el(app, "study.rate.again").tap()
    var samples: [String] = [], flashes: [[String]] = []
    // The API brings the failed card back after its learning step (≈ 1 min; "All caught up · Next card in …" until
    // then): sample until it is back and has been on screen for 2 s.
    var end = Date().addingTimeInterval(100), back = false
    while Date() < end {
      let labels = roundels.allElementsBoundByIndex.filter { $0.exists && !$0.frame.isEmpty }.map(\.label)
      let station = el(app, "study.place.station")
      let hidden = el(app, "study.reveal").exists
      if back || samples.count % 20 == 0 { samples.append("\(String(format: "%.2f", end.timeIntervalSinceNow)) \(station.exists ? station.label : "-") "
                     + "hidden=\(hidden) \(labels)") }
      if hidden, station.exists, station.label == "Châtelet", labels.count > 1 { flashes.append(labels) }
      if !back, station.exists { back = true; end = Date().addingTimeInterval(2); note("Châtelet back at \(Date().timeIntervalSince1970)") }
      if !back { Thread.sleep(forTimeInterval: 0.25) }
    }
    note("again samples (\(samples.count)): \(samples.joined(separator: " | "))")
    // Accessibility-tree samples only: the tree may list the faded layer (see the hidden-face check); the recording
    // decides whether anything was drawn.
    note("again: hidden samples listing more than one roundel: \(flashes.count)")
    waitForStation(app, "Châtelet", timeout: 10)
    XCTAssertTrue(el(app, "study.reveal").waitFor(timeout: 5), "Again: Châtelet not served hidden again")
    snapshot("study-place-live-oneline-requeued-tree", appearance: .light)
    XCTAssertEqual(roundels.allElementsBoundByIndex.map(\.label), ["1"], "re-queued Châtelet hidden roundels")
    assertMoreMark(app, true, "re-queued Châtelet front")
    snapshot("study-place-live-oneline-requeued", appearance: .light)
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
  private func assertFront(_ app: XCUIApplication, _ name: String, roundels: [String], more: Bool = false,
                           file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.place"), station = el(app, "study.place.station"), window = app.windows.firstMatch.frame
    let lines = app.descendants(matching: .any).matching(identifier: "study.lines.roundel").allElementsBoundByIndex
    note("\(name) front: station \(station.frame), roundels \(lines.map(\.frame)), map \(map.frame), "
         + "reveal \(el(app, "study.reveal").frame), window \(window)")
    assertStudyFront(app, name, file: file, line: line)
    // Spec 064 AC 4 / 5: the hidden face names one line, and a bare "+" says only that there are others. Soft, so the
    // layout checks after it still run when the accessibility tree lists more.
    let stop = continueAfterFailure
    continueAfterFailure = true
    XCTAssertEqual(lines.map(\.label), roundels, "\(name): roundels in the accessibility tree (064 AC 4)", file: file, line: line)
    assertMoreMark(app, more, "\(name) front", file: file, line: line)
    continueAfterFailure = stop
    assertStartZoom(app, "\(name) front", file: file, line: line)
    XCTAssertEqual(map.label, "Map of Paris metro", "\(name): map label", file: file, line: line)
    XCTAssertLessThan(station.frame.maxY, map.frame.minY, "\(name): name not above the map", file: file, line: line)
    if let last = lines.last { XCTAssertLessThan(last.frame.maxY, map.frame.minY, "\(name): roundels not above the map",
                                                 file: file, line: line) }
    // Spec 057 AC 1: the screen's full width (0…width ± 1 pt), no border, every edge fading to the paper.
    XCTAssertEqual(map.frame.minX, window.minX, accuracy: 1, "\(name): the map doesn't reach the left edge (057 AC 1)",
                   file: file, line: line)
    XCTAssertEqual(map.frame.maxX, window.maxX, accuracy: 1, "\(name): the map doesn't reach the right edge (057 AC 1)",
                   file: file, line: line)
    // Spec 061 AC 1-3: the map card's 340 pt band at the stage's centre (no longer filling the height); name → badges
    // 16, badges → map 24, map → result row (`study.back`, reserved on both faces) 24.
    assertMapCardFrame(app, map.frame, "\(name) front", file: file, line: line)
    assertNameRow(app, station.frame, map: map.frame, badges: true, "\(name): name", file: file, line: line)
    if let first = lines.first, let last = lines.last {
      assertGap(station.frame, first.frame, MapCardStage.titleGap, "\(name): name → badges", file: file, line: line)
      assertGap(last.frame, map.frame, MapCardStage.mapGap, "\(name): badges → map", file: file, line: line)
    }
    assertGap(map.frame, el(app, "study.back").frame, MapCardStage.answerGap, "\(name): map → result row",
              file: file, line: line)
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
    assertEdgesPaper(app, Palette.of(XCUIDevice.shared.appearance).background, "\(name) front", file: file, line: line)
  }

  /// Spec 057 AC 1: the slot's outermost rows and columns are the paper (no hairline, no rounded box, a fade on every
  /// side): 9 points along each edge, 0.5 pt inside the frame.
  @MainActor
  private func assertEdgesPaper(_ app: XCUIApplication, _ paperNow: RGB, _ what: String,
                                file: StaticString = #filePath, line: UInt = #line) {
    let f = el(app, "study.place").frame
    var checks: [(String, CGPoint, RGB)] = []
    for k in 0...8 {
      let t = CGFloat(k) / 8
      let x = f.minX + 0.5 + t * (f.width - 1), y = f.minY + 0.5 + t * (f.height - 1)
      checks += [("top \(k)", CGPoint(x: x, y: f.minY + 0.5), paperNow), ("bottom \(k)", CGPoint(x: x, y: f.maxY - 0.5), paperNow),
                 ("left \(k)", CGPoint(x: f.minX + 0.5, y: y), paperNow), ("right \(k)", CGPoint(x: f.maxX - 0.5, y: y), paperNow)]
    }
    note("\(what): edge samples on \(f)")
    waitForColors(app, checks, context: "\(what): slot edges (057 AC 1)", timeout: 2, file: file, line: line)
  }

  /// Spec 061: every map card fades over `mapFeather` 40 pt on all four sides (replaces 057 N4's 80 / 48 and its shrink).
  private static func fades(_ f: CGRect) -> (x: CGFloat, y: CGFloat) { (40, 40) }

  /// Spec 057 decision 2: the clear area of a `study.place` frame, the frame inset by its fades.
  static func clearArea(_ f: CGRect) -> CGRect {
    let d = fades(f)
    return f.insetBy(dx: d.x, dy: d.y)
  }

  /// Decision 6 with spec 057's fit: unit point → screen at 1× on a `study.place` frame,
  /// `s = min(clear width, clear height) / 2` on the clear area's centre (N4 fades; N15: the iPhone starts at 1×).
  /// Shared with `MarketingUITests` (store stills).
  static func screenPoint(_ placeFrame: CGRect, _ unit: CGPoint) -> CGPoint {
    let c = clearArea(placeFrame), s = min(c.width, c.height) / 2
    return CGPoint(x: c.midX + unit.x * s, y: c.midY + unit.y * s)
  }

  /// Spec 061 N13: the Paris network's central box, the 5th–95th percentile of station x and of station y
  /// (`sorted[round((n − 1) · p)]`), computed by QA from the fixture (321 stations, version 1ed318636b85).
  static let centralBox = (left: -0.4859, right: 0.4183, top: -0.5906, bottom: 0.2376)

  /// Spec 061 N13: a place card's start view on a frame: centred on the central box, the largest zoom fitting it in the
  /// clear area less `mapFeather / 2` (20) each side, never under 1×, then clamped like a scroll view (057).
  static func startView(_ f: CGRect) -> (zoom: CGFloat, centre: CGPoint) {
    let c = clearArea(f), s = min(c.width, c.height) / 2, b = centralBox
    let zoom = max(1, min((c.width - 40) / ((b.right - b.left) * s), (c.height - 40) / ((b.bottom - b.top) * s)))
    let slack = 1 - 1 / zoom
    func limit(_ v: CGFloat, _ half: CGFloat) -> CGFloat { min(max(v, -half / s * slack), half / s * slack) }
    let centre = CGPoint(x: limit((b.left + b.right) / 2, f.width / 2), y: limit((b.top + b.bottom) / 2, f.height / 2))
    return (zoom, centre)
  }

  /// A unit point on screen in the start view (N13): `mid + (p − centre) · s · zoom`.
  static func startPoint(_ f: CGRect, _ unit: CGPoint) -> CGPoint {
    let c = clearArea(f), s = min(c.width, c.height) / 2, v = startView(f)
    return CGPoint(x: c.midX + (unit.x - v.centre.x) * s * v.zoom, y: c.midY + (unit.y - v.centre.y) * s * v.zoom)
  }

  /// The zoom `study.place` reads ("Zoom 194%"), in percent.
  @MainActor
  private func zoomPercent(_ app: XCUIApplication) -> Double? {
    guard let v = el(app, "study.place").value as? String, v.hasPrefix("Zoom "), v.hasSuffix("%") else { return nil }
    return Double(v.dropFirst(5).dropLast())
  }

  /// Spec 061 AC 16 (N13): the place card starts at the central-box fit ± 2 %.
  @MainActor
  private func assertStartZoom(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    let want = Self.startView(el(app, "study.place").frame).zoom * 100
    let got = zoomPercent(app)
    note("\(what): start zoom \(got.map { "\($0)" } ?? "nil") %, central-box fit \(want) %")
    XCTAssertEqual(got ?? -1, want, accuracy: want * 0.02, "\(what): not the central-box start (061 AC 16)",
                   file: file, line: line)
  }

  @MainActor
  private func startPoint(_ app: XCUIApplication, _ name: String) -> CGPoint {
    Self.startPoint(el(app, "study.place").frame, Self.stations[name]!)
  }

  @MainActor
  private func clearArea(_ app: XCUIApplication) -> CGRect { Self.clearArea(el(app, "study.place").frame) }

  /// Spec 064 AC 6 / 8: the revealed face lists every line in order, and no mark.
  @MainActor
  private func assertRevealedLines(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    let roundels = app.descendants(matching: .any).matching(identifier: "study.lines.roundel")
    let stop = continueAfterFailure
    continueAfterFailure = true  // soft: the tree may also list the faded hidden layer (reported); the flow goes on
    XCTAssertTrue(poll(timeout: 3) { roundels.allElementsBoundByIndex.map(\.label) == ["1", "4", "7", "11", "14"] },
                  "\(what): revealed roundels \(roundels.allElementsBoundByIndex.map(\.label)) (064 AC 6)", file: file, line: line)
    note("\(what): roundels \(roundels.allElementsBoundByIndex.map { "\($0.label) \($0.frame)" })")
    assertMoreMark(app, false, what, file: file, line: line)
    continueAfterFailure = stop
  }

  /// Spec 064: `study.lines.more`, labelled "and other lines", after the one roundel on a hidden 2+-line card; absent
  /// on single-line cards and once revealed. No text on the card reads another line or a count.
  @MainActor
  private func assertMoreMark(_ app: XCUIApplication, _ shown: Bool, _ what: String,
                              file: StaticString = #filePath, line: UInt = #line) {
    let marks = app.descendants(matching: .any).matching(identifier: "study.lines.more").allElementsBoundByIndex
      .filter { $0.exists && !$0.frame.isEmpty }
    note("\(what): more marks \(marks.map { "\($0.label) \($0.frame)" })")
    XCTAssertEqual(marks.count, shown ? 1 : 0, "\(what): study.lines.more count (064)", file: file, line: line)
    guard shown, let mark = marks.first else { return }
    XCTAssertEqual(mark.label, "and other lines", "\(what): mark label (064 AC 4)", file: file, line: line)
    let roundels = app.descendants(matching: .any).matching(identifier: "study.lines.roundel").allElementsBoundByIndex
    if let r = roundels.filter({ $0.label == "1" && $0.frame.maxX < mark.frame.minX }).max(by: { $0.frame.maxX < $1.frame.maxX }) {
      note("\(what): roundel 1 \(r.frame) → mark \(mark.frame): gap \(mark.frame.minX - r.frame.maxX)")
      XCTAssertEqual(mark.frame.midY, r.frame.midY, accuracy: 1, "\(what): mark not on the roundel's middle",
                     file: file, line: line)
    }
    var texts: [String] = []
    func walk(_ node: XCUIElementSnapshot) {
      if node.elementType == .staticText, !node.label.isEmpty { texts.append(node.label) }
      node.children.forEach(walk)
    }
    if let root = try? el(app, "study.front").snapshot() { walk(root) }
    let leaks = texts.filter { t in ["4", "7", "11", "14"].contains(t) || t.range(of: #"\+\s*\d"#, options: .regularExpression) != nil }
    XCTAssertTrue(leaks.isEmpty, "\(what): the hidden card shows other lines or a count: \(leaks)", file: file, line: line)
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

  /// Owner decision 2026-12-19: one tap on a dot reveals the card at once. No selected mark, no pending state: the
  /// screen is never drawn in (corners keep the paper), no tint, the rating row is there.
  @MainActor
  private func assertRevealedAtOnce(_ app: XCUIApplication, _ paper: RGB, _ what: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(el(app, "study.place.answer").waitFor(timeout: 3), "\(what): a dot tap didn't reveal at once",
                  file: file, line: line)
    XCTAssertTrue(el(app, "study.place.result").exists, "\(what): no result line", file: file, line: line)
    XCTAssertFalse(el(app, "study.place.selected").exists, "\(what): a selected (pending) mark", file: file, line: line)
    assertRatings(app, file: file, line: line)
    assertNotHeld(app, paper: paper, "\(what): dot tap", file: file, line: line)
  }

  /// The paper colour at three points off the map and off every control: left margin, under the map's bottom-left
  /// corner, the top-right corner under the status bar. "The whole screen" takes the tint.
  @MainActor
  private func assertPaper(_ app: XCUIApplication, _ expected: RGB, _ what: String,
                           file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame, map = el(app, "study.place").frame
    let points = [("left edge", CGPoint(x: 0.5, y: map.midY)),
                  ("bottom-left", CGPoint(x: 4, y: window.maxY - 4)),
                  ("top-right", CGPoint(x: window.maxX - 4, y: 4))]
    waitForColors(app, points.map { ($0.0, $0.1, expected) }, context: what, timeout: 2, file: file, line: line)
  }

  @MainActor
  private func point(_ app: XCUIApplication, _ unit: CGPoint) -> CGPoint {
    Self.screenPoint(el(app, "study.place").frame, unit)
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

  /// Spec 061 AC 5: the frames of the stage's elements (name, badges, map, result row), compared before / after a reveal.
  @MainActor
  private func stageFrames(_ app: XCUIApplication) -> [String: CGRect] {
    // The result row: its top only (it is as wide as what it shows; its text fills in on reveal).
    let back = el(app, "study.back").frame
    var result = ["station": el(app, "study.place.station").frame, "map": el(app, "study.place").frame,
                  "back top": CGRect(x: 0, y: back.minY, width: 0, height: 0)]
    // Spec 064 AC 7: the badge row's top and height (its content changes from "1 +" to every line, centred).
    if let r = app.descendants(matching: .any).matching(identifier: "study.lines.roundel").allElementsBoundByIndex.first {
      result["badge row"] = CGRect(x: 0, y: r.frame.minY, width: 0, height: r.frame.height)
    }
    return result
  }

  private func assertSameFrames(_ before: [String: CGRect], _ after: [String: CGRect], _ what: String,
                                file: StaticString = #filePath, line: UInt = #line) {
    note("\(what): before \(before) after \(after)")
    XCTAssertEqual(Set(before.keys), Set(after.keys), "\(what): elements changed", file: file, line: line)
    for (key, a) in before {
      guard let b = after[key] else { continue }
      let same = abs(a.minX - b.minX) <= 0.5 && abs(a.minY - b.minY) <= 0.5 && abs(a.width - b.width) <= 0.5
        && abs(a.height - b.height) <= 0.5
      XCTAssertTrue(same, "\(what): \(key) moved \(a) → \(b)", file: file, line: line)
    }
  }

  private func distance(_ a: CGRect, _ b: CGRect) -> CGFloat { hypot(a.midX - b.midX, a.midY - b.midY) }

  private func note(_ line: String) {
    print(line)
    XCTContext.runActivity(named: line) { _ in }
  }
}
