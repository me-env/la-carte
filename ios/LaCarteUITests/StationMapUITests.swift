import XCTest

/// Spec 049 (iOS, 049b): Paris station cards drawn on a small map. Deck = `LA_CARTE_API=mock-station-map`
/// (`[Card].stationMapFixtures`), served after spec 051's two place cards (skipped here, `PlaceMapUITests`) in this
/// order: Châtelet map, Châtelet lines map (a separate note in the mock),
/// La Défense, Grands Boulevards, République, Sentier. The map square is one accessibility element (`study.map`), so
/// which names are drawn is judged on the screenshots (and asserted per label on the web, `web/e2e/station-map.spec.ts`);
/// here: structure, the reveal (nothing moves, the map's pixels don't change), no credit on the card (decision 17: it
/// lives only in the menu row and the station view footer), the menu row, the station view. Pure layout (label placement, shared layout on both faces) is in the engineer's unit tests; Dynamic Type and
/// VoiceOver are deferred (docs/testing.md). `_liveAPI` imports Paris line 1 into the empty e2e API (net zero).
/// Spec 052: the `["map"]` cards of the mock carry `zoom`, so once the network map is here (fetched with the place
/// cards) they are the zoomable 051 map (`study.map` value "Zoom <n>%", `study.map.target`): `testStationMap_zoom`
/// and `testStationMap_fallback`; the lines map card keeps 049's static map.
final class StationMapUITests: XCTestCase {
  static let ratings = ["again", "good"]
  static let chateletNote = "00000000-0000-4049-8000-000000000100".uppercased()
  /// The short credit the card used to draw in its corner (removed by decision 17): asserted absent.
  static let credit = "© OpenStreetMap · IDFM"
  static let attribution =
    "Map data © OpenStreetMap contributors (ODbL). Stations and lines: Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)"
  /// Offered names: the map's label speaks every labelled neighbour, drawn or dropped (Louvre–Rivoli is dropped on the
  /// map since the end-letter fix; which names are drawn is judged on the screenshots and asserted on the web).
  static let chateletNames = ["Hôtel de Ville", "Pont Neuf", "Cité", "Les Halles", "Louvre–Rivoli", "Pont Marie", "Pyramides"]

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - AC 19, 20, 21, 22, 23, 25 (light + dark)

  /// Walks the whole mock deck: every map state the spec lists, front and revealed.
  @MainActor
  func testStationMap_study() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockStationMap)
      skipPlaceCards(app)

      // AC 19: Châtelet's map, "?" under it, no credit on the card; no strip, no rating row, the name nowhere.
      waitForAnswer(app, "?")
      assertMapBlock(app, "Châtelet front")
      XCTAssertFalse(el(app, "study.strip").exists, "a strip on a map card")
      XCTAssertFalse(el(app, "study.strip.hidden").exists, "a strip slot on a map card")
      XCTAssertFalse(el(app, "study.back").exists, "study.back before reveal")
      for r in Self.ratings { XCTAssertFalse(el(app, "study.rate.\(r)").exists, "rating shown before reveal") }
      assertNameAbsent(app, "Châtelet")
      let label = el(app, "study.map").label
      note("châtelet map label: \(label)")
      XCTAssertTrue(label.hasPrefix("Map around the hidden station. Lines 1, 4, 7, 11, 14. Next to: "), "map label: \(label)")
      for name in Self.chateletNames { XCTAssertTrue(label.contains(name), "'\(name)' not in the map label") }
      noteTree(app, "châtelet front")
      assertMapOneElement(app)
      snapshot("study-map-front", appearance: appearance)

      // AC 20: tap → the name replaces "?", the map doesn't move or change, the rating row appears.
      let before = frames(app)
      let shotBefore = XCUIScreen.main.screenshot().image.cgImage
      el(app, "study.card").tap()
      waitForLabel(el(app, "study.back"), "Châtelet")
      assertRatingsShown(app)
      Thread.sleep(forTimeInterval: 0.6)  // cross-fade settled
      assertSameFrames(before, frames(app), "Châtelet reveal")
      let changed = changedPoints(shotBefore, XCUIScreen.main.screenshot().image.cgImage, in: el(app, "study.map").frame)
      note("châtelet map changed points on reveal: \(changed)")
      XCTAssertEqual(changed, 0, "AC 20: the map's pixels changed on reveal")
      XCTAssertTrue(el(app, "study.map").label.hasPrefix("Map around Châtelet. Lines 1, 4, 7, 11, 14."), "revealed label")
      assertReadableOutsideMap(app)
      snapshot("study-map-revealed", appearance: appearance)

      // AC 21: Châtelet's lines card on the map: name + five "?" roundels under it; the label names no line.
      el(app, "study.rate.good").tap()
      waitForLabel(el(app, "study.lines.station"), "Châtelet")
      XCTAssertTrue(el(app, "study.map").waitFor(timeout: 5), "no map on the lines card")
      Thread.sleep(forTimeInterval: 0.6)
      assertMapBlock(app, "Châtelet lines front", answer: "study.lines")
      XCTAssertEqual(lineRoundels(app).map(\.label), Array(repeating: "?", count: 5), "lines front roundels")
      let linesLabel = el(app, "study.map").label
      note("châtelet lines map label: \(linesLabel)")
      XCTAssertTrue(linesLabel.hasPrefix("Map around Châtelet. Next to: "), "lines front label names lines: \(linesLabel)")
      for r in Self.ratings { XCTAssertFalse(el(app, "study.rate.\(r)").exists, "rating shown before reveal") }
      assertMapOneElement(app)
      let linesBefore = frames(app, answer: "study.lines")
      snapshot("study-linesmap-front", appearance: appearance)

      // AC 22: tap → strokes and map roundels fade in, row roundels fill; nothing moves.
      el(app, "study.card").tap()
      XCTAssertTrue(poll(timeout: 5) { self.lineRoundels(app).map(\.label) == ["1", "4", "7", "11", "14"] },
                    "lines revealed: \(lineRoundels(app).map(\.label))")
      assertRatingsShown(app)
      Thread.sleep(forTimeInterval: 0.8)
      assertSameFrames(linesBefore, frames(app, answer: "study.lines"), "Châtelet lines reveal")
      XCTAssertTrue(el(app, "study.map").label.contains("Lines 1, 4, 7, 11, 14"), "revealed lines label")
      snapshot("study-linesmap-revealed", appearance: appearance)

      // La Défense: the terminus, r = 2.5 km, line 1 leaving the edge.
      // Esplanade de La Défense shares a word with the asked station: not offered (no answer leak).
      nextMap(app, revealed: "La Défense", names: ["Pont de Neuilly"], absent: ["Esplanade", "Défense"],
              shot: "study-map-terminus", appearance: appearance)
      // AC 23: Grands Boulevards, 8 + 9 side by side.
      nextMap(app, revealed: "Grands Boulevards", names: ["Bonne Nouvelle", "Opéra"],
              shot: "study-map-shared", appearance: appearance)
      // République: eight neighbours, the busiest labels.
      nextMap(app, revealed: "République", names: [], shot: "study-map-republique", appearance: appearance)
      // Sentier: one line, long names on a thin window.
      nextMap(app, revealed: "Sentier", names: ["Bourse", "Arts et Métiers"], shot: "study-map-sentier",
              appearance: appearance)
      app.terminate()
    }
  }

  /// AC 25: Châtelet's map and lines map in forest (line colours measured on the PNGs in the report).
  @MainActor
  func testStationMap_forest() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mockStationMap, theme: "forest")
    skipPlaceCards(app)
    waitForAnswer(app, "?")
    snapshot("study-map-forest", appearance: .light)
    el(app, "study.card").tap()
    waitForLabel(el(app, "study.back"), "Châtelet")
    Thread.sleep(forTimeInterval: 0.6)
    el(app, "study.rate.good").tap()
    waitForLabel(el(app, "study.lines.station"), "Châtelet")
    Thread.sleep(forTimeInterval: 0.6)
    snapshot("study-linesmap-forest", appearance: .light)
    el(app, "study.card").tap()
    XCTAssertTrue(poll(timeout: 5) { self.lineRoundels(app).first?.label == "1" }, "forest lines not revealed")
    Thread.sleep(forTimeInterval: 0.8)
    snapshot("study-linesmap-forest-revealed", appearance: .light)
  }

  // MARK: - AC 26

  /// AC 26: no inline edit on a map card (double-tap on the name: no field, no keyboard; 050: the quick report opens);
  /// a long press opens the Study
  /// menu with the map-data row (`map.attribution`); choosing it opens openstreetmap.org/copyright in Safari.
  @MainActor
  func testStationMap_menuNoEdit() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockStationMap)
      skipPlaceCards(app)
      waitForAnswer(app, "?")
      el(app, "study.card").tap()
      waitForLabel(el(app, "study.back"), "Châtelet")
      Thread.sleep(forTimeInterval: 0.6)
      el(app, "study.back").doubleTap()
      Thread.sleep(forTimeInterval: 1)
      XCTAssertFalse(el(app, "study.frontField").exists, "front editor opened on a map card")
      XCTAssertFalse(el(app, "study.backField").exists, "back editor opened on a map card")
      XCTAssertFalse(app.keyboards.firstMatch.exists, "keyboard up on a map card")
      // 050 #3 (map card text is not editable text): the double tap opens the quick report, without the map credit.
      XCTAssertTrue(el(app, "study.report.wrong").waitFor(timeout: 5), "double-tap on the map card opened no quick report")
      XCTAssertFalse(el(app, "study.menu.mapCredit").exists, "the quick report shows the map credit row")
      XCTAssertFalse(el(app, "study.report.reasons").exists, "the quick report shows Report a problem…")
      Thread.sleep(forTimeInterval: 0.6)
      if appearance == .light { snapshot("study-map-quickreport", appearance: appearance) }
      app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
      waitForAbsence(el(app, "study.report.wrong"), "quick report still shown after a tap above it")
      Thread.sleep(forTimeInterval: 0.6)

      emptyCardPoint(app).press(forDuration: 1.0)
      let row = el(app, "study.menu.mapCredit")
      XCTAssertTrue(row.waitFor(timeout: 5), "study.menu.mapCredit missing in the Study menu on a map card")
      let texts = row.staticTexts.allElementsBoundByIndex.map(\.label) + [row.label]
      note("map credit row: \(texts)")
      XCTAssertTrue(texts.contains(Self.attribution), "map-data row text: \(texts)")
      XCTAssertTrue(el(app, "study.menu.settings").exists, "Study menu rows missing")
      Thread.sleep(forTimeInterval: 0.6)
      snapshot("study-map-menu", appearance: appearance)

      if appearance == .light {
        row.tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 15), "the map-data row didn't open Safari")
        Thread.sleep(forTimeInterval: 2)
        let address = safari.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS 'openstreetmap.org'"))
          .firstMatch
        note("safari shows openstreetmap.org: \(address.exists)")
        snapshot("study-map-menu-safari", appearance: appearance)
        safari.terminate()
        app.activate()
        XCTAssertTrue(el(app, "study.map").waitFor(timeout: 10), "app not back on the map card")
        XCTAssertFalse(row.exists, "menu still open after choosing the map-data row")
      }
      app.terminate()
    }
  }

  // MARK: - AC 27

  /// AC 27: Châtelet's station view lists its map card as "Map" and its footer adds the OSM credit.
  @MainActor
  func testStationMap_editor() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockStationMap)
      let deck = el(app, "study.deck")
      XCTAssertTrue(deck.waitFor(timeout: 10), "study.deck missing")
      deck.tap()
      waitForDeckTitle(app)
      let row = el(app, "deck.row.\(Self.chateletNote)")
      XCTAssertTrue(row.waitFor(timeout: 10), "Châtelet map note row missing")
      row.tap()
      XCTAssertTrue(el(app, "editor.station").waitFor(timeout: 5), "editor.station missing")
      let cards = app.descendants(matching: .any).matching(identifier: "editor.station.cards").allElementsBoundByIndex
        .map(\.label)
      XCTAssertEqual(cards, ["Map"], "editor cards (the mock's map note holds only the map card)")
      waitForLabel(el(app, "editor.station.attribution"),
                   "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)")
      let credit = el(app, "editor.station.mapCredit")
      XCTAssertTrue(credit.waitFor(timeout: 5), "editor.station.mapCredit missing")
      note("editor map credit: \(credit.label)")
      XCTAssertTrue(credit.label.contains("OpenStreetMap"), "map credit: \(credit.label)")
      XCTAssertGreaterThanOrEqual(credit.frame.minY, el(app, "editor.station.attribution").frame.maxY - 0.5,
                                  "the OSM credit not under the network's attribution")
      // The station view's roundels keep their "?" face at opacity 0 (TransitLinesRow); XCUITest lists it as a text on
      // top of the line number (seen since spec 051's place notes). Not drawn: skipped here (VoiceOver is deferred).
      assertReadableOutsideMap(app, ignoring: ["?"])
      snapshot("editor-station-map", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - gallery

  /// The 8 maps of `LA_CARTE_SCREEN=station-map`, light + dark, for the visual checks (labels, no credit, off-line dots).
  @MainActor
  func testStationMap_gallery() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock, screen: "station-map")
      let maps = app.descendants(matching: .any).matching(identifier: "study.map")
      XCTAssertTrue(maps.firstMatch.waitFor(timeout: 10), "no map in the gallery")
      XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "study.map.credit").count, 0,
                     "a corner credit in the gallery (decision 17)")
      Thread.sleep(forTimeInterval: 0.5)
      for page in 1...6 {
        snapshot("gallery-station-map-\(page)", appearance: appearance)
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 0.8)
      }
      app.terminate()
    }
  }

  // MARK: - live

  /// Live: Paris line 1 imported into the empty e2e API (Paris is a mapped network): the first card is La Défense's map
  /// card (teaching order), with the map payload from the real API; revealed in place; the network is removed again.
  @MainActor
  func testStationMap_importedMap_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    let (status, data) = liveCall("\(url)/networks", method: "POST",
                                  body: #"{"network":"Paris metro","angles":["neighbours","lines"],"lines":["1"]}"#)
    let imported = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
    let network = imported?["network"] as? [String: Any]
    let id = try XCTUnwrap(network?["id"] as? String, "import failed (\(status)): \(String(describing: imported))")
    addTeardownBlock { _ = liveCall("\(url)/networks/\(id)", method: "DELETE") }
    note("imported: map=\(String(describing: network?["map"])), cards_added=\(String(describing: imported?["cards_added"]))")
    XCTAssertEqual(network?["map"] as? Bool, true, "Paris metro not map: true")

    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    waitForAnswer(app, "?", timeout: 15)
    assertMapBlock(app, "live La Défense")
    XCTAssertFalse(el(app, "study.strip").exists, "a strip for Paris (mapped)")
    let label = el(app, "study.map").label
    note("live map label: \(label)")
    XCTAssertTrue(label.contains("Pont de Neuilly") && !label.contains("Esplanade"), "live label: \(label)")
    let before = frames(app)
    snapshot("study-map-live-front", appearance: .light)
    el(app, "study.card").tap()
    waitForLabel(el(app, "study.back"), "La Défense")
    assertRatingsShown(app)
    Thread.sleep(forTimeInterval: 0.6)
    assertSameFrames(before, frames(app), "live reveal")
    snapshot("study-map-live-revealed", appearance: .light)
    app.terminate()
  }

  // MARK: - Spec 066: landmark markers (live, light + dark)

  /// Spec 066 AC 1 (the owner's complaint, feedback 6d284863): Paris lines 2 and 12 imported into the empty e2e API
  /// (`neighbours` only), the due queue reviewed over REST until Anvers's map card is first, then Abbesses's. Each
  /// front is shot in light and dark: "Sacré-Cœur" must be an ochre sentence-case name beside an ochre columns badge
  /// on its point (Anvers), and on Abbesses it is dropped or drawn away from the ring. Landmarks are drawn in a Canvas
  /// (no elements): QA measures the shots (`qa/tools/landmark-check.py`). The network is removed again (net zero).
  @MainActor
  func testStationMap_landmarks_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    let (status, data) = liveCall("\(url)/networks", method: "POST",
                                  body: #"{"network":"Paris metro","angles":["neighbours"],"lines":["2","12"]}"#)
    let imported = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
    let network = imported?["network"] as? [String: Any]
    let id = try XCTUnwrap(network?["id"] as? String, "import failed (\(status)): \(String(describing: imported))")
    addTeardownBlock { _ = liveCall("\(url)/networks/\(id)", method: "DELETE") }
    note("066 imported: cards_added=\(String(describing: imported?["cards_added"]))")

    for (station, shot) in [("Anvers", "stationmap-landmark"), ("Abbesses", "stationmap-landmark-abbesses")] {
      try serveFirst(url, station)
      for appearance in [XCUIDevice.Appearance.light, .dark] {
        XCUIDevice.shared.appearance = appearance
        let app = launch(api: .live(url))
        waitForAnswer(app, "?", timeout: 15)
        XCTAssertTrue(poll(timeout: 15) { self.zoom(app) != nil }, "\(station): not the zoomable 052 map")
        Thread.sleep(forTimeInterval: 1.0)
        let label = el(app, "study.map").label
        note("066 \(station) \(appearance == .dark ? "dark" : "light"): zoom \(zoom(app) ?? -1) %, frame "
             + "\(el(app, "study.map").frame), label: \(label)")
        XCTAssertTrue(label.hasPrefix("Map around the hidden station."), "\(station): map label \(label)")
        if station == "Anvers" { XCTAssertTrue(label.contains("Sacré-Cœur"), "Anvers: Sacré-Cœur not in the map label") }
        assertNameAbsent(app, station)
        assertMapOneElement(app)
        snapshot(shot, appearance: appearance)
        app.terminate()
      }
    }
  }

  /// Reviews the live deck's first due card as Good over REST until `name`'s `["map"]` card is first (as the web E2E's
  /// `serveFirst`).
  private func serveFirst(_ url: String, _ name: String, file: StaticString = #filePath, line: UInt = #line) throws {
    for _ in 0..<400 {
      let (_, data) = liveCall("\(url)/cards/due?limit=1")
      let cards = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]
      let card = try XCTUnwrap(cards?.first, "ran out of due cards before \(name)", file: file, line: line)
      let fields = card["fields"] as? [String: Any]
      let map = (card["transit"] as? [String: Any])?["map"] as? [String: Any]
      if (card["back"] as? String == name || fields?["name"] as? String == name), map?["ask"] as? String == "station" {
        return
      }
      let cardID = try XCTUnwrap(card["id"] as? String)
      _ = liveCall("\(url)/cards/\(cardID)/review", method: "POST", body: #"{"rating":"good"}"#)
    }
    XCTFail("\(name) never came first", file: file, line: line)
  }

  // MARK: - Spec 052: the zoomable map card (light + dark)

  /// 052 AC 5-10, 14: Châtelet starts on its 049 window (target centred, z0 ≈ 936 %), pinch in to 1600 % and out to
  /// 100 % and no further, a one-finger drag pans, nothing reveals until a tap on the map; the map stays where it was
  /// on reveal and is frozen; double tap = quick report, long press = full menu; a drag from the map to Got it rates;
  /// the past card (038) is back at its start framing. La Défense (terminus) and Grands Boulevards: start framing
  /// after the previous card was left zoomed out (AC 10), zoomed, revealed.
  @MainActor
  func testStationMap_zoom() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockStationMap)
      skipPlaceCards(app)
      waitForAnswer(app, "?")
      let map = el(app, "study.map")
      XCTAssertTrue(poll(timeout: 10) { self.zoom(app) != nil }, "study.map has no zoom value: not the zoomable map")
      Thread.sleep(forTimeInterval: 0.6)

      // AC 5: target centred, z0 from the window on the frame's shorter side (spec 061 N14 keeps 052's framing on the
      // bigger band: Châtelet on 402 wide, s = 201, (201 - 20) / (0.0943 · 201) = 955 %; was 936 % on the 340 band).
      assertMapBlock(app, "Châtelet zoomable front")
      let start = view(app)
      let side = min(map.frame.width, map.frame.height) / 2
      note("Châtelet start: \(start), want \((side - 20) / (0.0943 * side) * 100) %")
      XCTAssertEqual(Double(start.zoom), Double((side - 20) / (0.0943 * side) * 100), accuracy: 2, "Châtelet start zoom")
      assertCentred(app, "Châtelet start")
      XCTAssertTrue(map.label.hasPrefix("Map around the hidden station. Lines 1, 4, 7, 11, 14."), "label: \(map.label)")
      assertNameAbsent(app, "Châtelet")
      snapshot("study-map-zoom-front", appearance: appearance)

      // AC 6: pinch in up to 1600 % and no further; pinch out to 100 % and no further. Never reveals.
      var steps: [Int] = []
      for _ in 0..<3 {
        map.pinch(withScale: 4, velocity: 4)
        Thread.sleep(forTimeInterval: 0.8)
        steps.append(zoom(app) ?? -1)
      }
      note("pinch in: \(steps)")
      XCTAssertEqual(steps.last, 1600, "pinch in didn't settle at 1600 %: \(steps)")
      XCTAssertLessThanOrEqual(steps.max() ?? 0, 1600, "zoomed past 1600 %: \(steps)")
      assertStillHidden(app, "after pinching in")
      pinchOut(app)
      map.pinch(withScale: 0.3, velocity: -2)
      Thread.sleep(forTimeInterval: 0.8)
      XCTAssertEqual(zoom(app), 100, "pinched out below 100 %")
      XCTAssertTrue(map.frame.contains(el(app, "study.map.target").frame), "target outside the frame at 100 %")
      assertStillHidden(app, "zoomed out")
      snapshot("study-map-zoomedout", appearance: appearance)

      // AC 7: ≈ 3×, then a one-finger drag moves the target with the finger (UIScrollView: no fling at .slow).
      map.pinch(withScale: 3, velocity: 1)
      Thread.sleep(forTimeInterval: 0.8)
      let beforePan = view(app)
      drag(app, from: CGPoint(x: map.frame.midX, y: map.frame.midY), by: CGVector(dx: 60, dy: 40))
      Thread.sleep(forTimeInterval: 0.8)
      let panned = view(app)
      note("pan: \(beforePan) → \(panned)")
      XCTAssertEqual(panned.zoom, beforePan.zoom, "a drag zoomed")
      let dx = panned.target.x - beforePan.target.x, dy = panned.target.y - beforePan.target.y
      XCTAssertTrue(dx > 30 && dy > 20, "the target didn't follow the drag: moved (\(dx), \(dy)) for (60, 40)")
      assertStillHidden(app, "after a drag")
      snapshot("study-map-panned", appearance: appearance)

      // AC 8: a tap on the hidden map reveals; the map doesn't move.
      tapPoint(app, CGPoint(x: map.frame.minX + 80, y: map.frame.maxY - 60)).tap()
      waitForLabel(el(app, "study.back"), "Châtelet")
      assertRatingsShown(app)
      Thread.sleep(forTimeInterval: 0.6)
      assertSameView(panned, view(app), "Châtelet reveal")
      XCTAssertTrue(map.label.hasPrefix("Map around Châtelet."), "revealed label: \(map.label)")
      snapshot("study-map-zoom-revealed", appearance: appearance)

      // AC 9: frozen: a pinch and a drag on the map leave it where it is (a drag is the rating drag); double tap =
      // quick report; long press = full menu.
      map.pinch(withScale: 3, velocity: 2)
      Thread.sleep(forTimeInterval: 0.8)
      assertSameView(panned, view(app), "pinch on the revealed map")
      // A short drag (below 019's rating bands, so it rates nothing): the map doesn't pan.
      drag(app, from: CGPoint(x: map.frame.midX, y: map.frame.midY), by: CGVector(dx: 14, dy: 10))
      Thread.sleep(forTimeInterval: 0.8)
      assertSameView(panned, view(app), "short drag on the revealed map")
      waitForLabel(el(app, "study.back"), "Châtelet")
      tapPoint(app, CGPoint(x: map.frame.midX, y: map.frame.minY + 30)).doubleTap()
      XCTAssertTrue(el(app, "study.report.wrong").waitFor(timeout: 5), "double tap on the revealed map: no quick report")
      dismissOverlay(app, el(app, "study.report.wrong"))
      tapPoint(app, CGPoint(x: map.frame.midX, y: map.frame.minY + 30)).press(forDuration: 1.0)
      XCTAssertTrue(el(app, "study.menu.settings").waitFor(timeout: 5), "long press on the revealed map: no Study menu")
      XCTAssertTrue(el(app, "study.report.reasons").exists, "long press on the revealed map: not the full menu")
      dismissOverlay(app, el(app, "study.menu.settings"))
      assertSameView(panned, view(app), "after the menus")

      // AC 9: a drag that starts on the map rates (019's dial: up-right = Got it side, `dx − dy`): the lines card
      // follows, and the past card says which rating it got.
      let from = tapPoint(app, CGPoint(x: map.frame.midX - 60, y: map.frame.midY))
      from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 150, dy: -40)), withVelocity: .slow,
                 thenHoldForDuration: 0.3)
      waitForLabel(el(app, "study.lines.station"), "Châtelet")

      // AC 10: the past card (left-edge swipe): Châtelet revealed, at its start framing.
      edgeSwipe(app, from: 0, to: 0.7)
      XCTAssertTrue(el(app, "study.rated").waitFor(timeout: 5), "left-edge swipe: no past card")
      let rated = el(app, "study.rated").label
      note("past card rating: \(rated)")
      XCTAssertTrue(rated.contains("Got it") || rated.contains("Easy"), "the map drag up-right rated: \(rated)")
      waitForLabel(el(app, "study.back"), "Châtelet")
      XCTAssertTrue(poll(timeout: 5) { self.zoom(app) != nil }, "past card: not the zoomable map")
      Thread.sleep(forTimeInterval: 0.6)
      let past = view(app)
      note("past card: \(past)")
      XCTAssertEqual(Double(past.zoom), Double(start.zoom), accuracy: 1, "past card not at its start zoom")
      assertCentred(app, "past card")
      snapshot("study-map-past", appearance: appearance)
      edgeSwipe(app, from: 1, to: 0.3)
      waitForAbsence(el(app, "study.rated"), "still on the past card")

      // The lines map card (049, unchanged: no zoom value), then La Défense, the terminus.
      XCTAssertTrue(poll(timeout: 5) { self.el(app, "study.lines.station").exists }, "lines card not back")
      // The past card's zoomable map can still be in the tree for a moment after the swipe back.
      XCTAssertTrue(poll(timeout: 5) { self.zoom(app) == nil }, "the lines map card became zoomable (backlog 144)")
      el(app, "study.card").tap()
      assertRatingsShown(app)
      el(app, "study.rate.good").tap()
      zoomStates(app, "La Défense", shot: "study-map-terminus", halfWidth: 0.19638, centred: false, appearance: appearance)
      // AC 10: the next card starts on its own window (La Défense was left zoomed out).
      el(app, "study.rate.good").tap()
      zoomStates(app, "Grands Boulevards", shot: "study-map-shared", halfWidth: 0.0943, centred: true, appearance: appearance)
      app.terminate()
    }
  }

  /// Spec 065 AC 3, 4: Châtelet's 052 card at its start view (roundels, names), then the target dragged to each edge
  /// (right, left, back, down, up: 30 pt off the frame's edge) and back, then zoomed in one step and dragged so the
  /// names near the target cross the right edge. The target's measured delta is each pan: QA shifts the shot before by it
  /// and compares (`qa/tools/rigid-shift.py`, fades left out), so a name that hops side, appears or vanishes on a pan
  /// shows as a blob; start → first move may differ only by the roundels (they go on the first move, 057 N11).
  @MainActor
  func testStationMap_panLabelsFixed() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockStationMap)
      skipPlaceCards(app)
      waitForAnswer(app, "?")
      let map = el(app, "study.map")
      XCTAssertTrue(poll(timeout: 10) { self.zoom(app) != nil }, "study.map has no zoom value: not the zoomable map")
      Thread.sleep(forTimeInterval: 0.8)
      let f = map.frame
      var last = view(app)
      note("065 \(appearance == .dark ? "dark" : "light") frame \(f), start \(last)")
      snapshot("stationmap-pan-start", appearance: appearance)
      let w = f.width / 2 - 30, h = f.height / 2 - 30
      func pan(_ name: String, _ d: CGVector) {
        drag(app, from: CGPoint(x: f.midX - d.dx / 2, y: f.midY - d.dy / 2), by: d)
        Thread.sleep(forTimeInterval: 1.0)
        let now = view(app)
        note("065 pan \(name) \(d): target \(last.target) → \(now.target), delta (\(now.target.x - last.target.x), "
             + "\(now.target.y - last.target.y)), zoom \(now.zoom)")
        XCTAssertEqual(now.zoom, last.zoom, "\(name): a pan changed the zoom")
        assertStillHidden(app, "pan \(name)")
        last = now
        snapshot("stationmap-pan-\(name)", appearance: appearance)
      }
      pan("right", CGVector(dx: w, dy: 0))
      pan("left", CGVector(dx: -2 * w, dy: 0))
      pan("centre", CGVector(dx: w, dy: 0))
      pan("down", CGVector(dx: 0, dy: h))
      pan("up", CGVector(dx: 0, dy: -2 * h))
      pan("back", CGVector(dx: 0, dy: h))
      // One zoom step in, then the target toward the right edge: names around it cross the edge.
      map.pinch(withScale: 1.6, velocity: 1)
      Thread.sleep(forTimeInterval: 1.0)
      last = view(app)
      note("065 zoomed: \(last)")
      snapshot("stationmap-pan-zoomed", appearance: appearance)
      pan("edge", CGVector(dx: f.maxX - 60 - last.target.x, dy: 0))
      app.terminate()
    }
  }

  /// Spec 061 + 038 (as `PlaceMapUITests.testPlace_edgeSwipeOverFullWidthMap`): the 052 zoomable map now spans the
  /// screen, but a left-edge swipe over it, zoomed in (where any other drag pans), is still the back swipe: the past
  /// card (Châtelet's place card), not a pan of the map under the finger.
  @MainActor
  func testStationMap_edgeSwipeOverFullWidthZoomMap() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mockStationMap)
    skipPlaceCards(app)
    waitForAnswer(app, "?")
    XCTAssertTrue(poll(timeout: 10) { self.zoom(app) != nil }, "study.map has no zoom value: not the zoomable map")
    Thread.sleep(forTimeInterval: 0.6)
    let map = el(app, "study.map")
    XCTAssertEqual(map.frame.minX, 0, accuracy: 1, "the zoomable map doesn't start at the screen's left edge")
    map.pinch(withScale: 2, velocity: 2)
    Thread.sleep(forTimeInterval: 0.8)
    let zoomed = view(app)
    note("zoomed: \(zoomed)")
    snapshot("study-map-edge-zoomed", appearance: .light)
    edgeSwipe(app, from: 0, to: 0.7)
    XCTAssertTrue(el(app, "study.rated").waitFor(timeout: 5), "an edge drag over the zoomed 052 map: no past card")
    XCTAssertTrue(el(app, "study.place.answer").waitFor(timeout: 5), "the past card isn't Châtelet's place card")
    Thread.sleep(forTimeInterval: 0.6)
    snapshot("study-map-edge-past", appearance: .light)
    // Back on the map card: still hidden, at the zoom it was left at (the swipe didn't pan or rate it).
    edgeSwipe(app, from: 1, to: 0.3)
    waitForAbsence(el(app, "study.rated"), "still on the past card")
    XCTAssertTrue(poll(timeout: 5) { self.answerText(app) == "?" }, "the map card isn't back hidden")
    note("after the round trip: \(view(app))")
    // A thumb lands a few points in, not on the screen's last pixel: the same swipe from 10 pt in (inside the 16 pt
    // where the full-width map is drawn past the card's margin).
    map.pinch(withScale: 2, velocity: 2)
    Thread.sleep(forTimeInterval: 0.8)
    let window = app.windows.firstMatch.frame, origin = app.coordinate(withNormalizedOffset: .zero)
    origin.withOffset(CGVector(dx: 10, dy: map.frame.midY))
      .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: window.width * 0.7, dy: map.frame.midY)))
    XCTAssertTrue(el(app, "study.rated").waitFor(timeout: 5), "an edge drag from 10 pt in over the zoomed 052 map: no past card")
    Thread.sleep(forTimeInterval: 0.6)
    snapshot("study-map-edge-past-10pt", appearance: .light)
    app.terminate()
  }

  /// 052 AC 12: the network map failed to load: the map card shows 049's static map (no zoom value) and reveals as
  /// before. (Loading: the mock's map arrives with the place cards before the first map card; web checks loading.)
  @MainActor
  func testStationMap_fallback() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mockStationMap, arguments: ["-mapFails", "1"])
    for name in ["La Défense", "Châtelet"] {
      waitForLabel(el(app, "study.place.station"), name)
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "\(name): no rating row")
      el(app, "study.rate.good").tap()
    }
    XCTAssertTrue(el(app, "study.map").waitFor(timeout: 10), "no map card after the place cards")
    waitForAnswer(app, "?")
    Thread.sleep(forTimeInterval: 1.5)
    note("fallback value: \(String(describing: el(app, "study.map").value))")
    XCTAssertNil(zoom(app), "a zoomable map after the network map failed")
    XCTAssertFalse(el(app, "study.place.retry").exists, "a retry button on the map card")
    assertMapBlock(app, "fallback front")
    snapshot("study-map-fallback", appearance: .light)
    el(app, "study.card").tap()
    waitForLabel(el(app, "study.back"), "Châtelet")
    assertRatingsShown(app)
    Thread.sleep(forTimeInterval: 0.6)
    snapshot("study-map-fallback-revealed", appearance: .light)
    app.terminate()
  }

  // MARK: - 052 helpers

  /// The map's zoom value in percent ("Zoom 936%"), nil when the card shows 049's static map.
  @MainActor
  private func zoom(_ app: XCUIApplication) -> Int? {
    guard let value = el(app, "study.map").value as? String, value.hasPrefix("Zoom "), value.hasSuffix("%") else {
      return nil
    }
    return Int(value.dropFirst(5).dropLast())
  }

  @MainActor
  private func view(_ app: XCUIApplication) -> (zoom: Int, target: CGPoint) {
    let t = el(app, "study.map.target").frame
    return (zoom(app) ?? -1, CGPoint(x: t.midX, y: t.midY))
  }

  private func assertSameView(_ a: (zoom: Int, target: CGPoint), _ b: (zoom: Int, target: CGPoint), _ what: String,
                              file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.zoom, b.zoom, "\(what): zoom changed", file: file, line: line)
    XCTAssertEqual(a.target.x, b.target.x, accuracy: 0.5, "\(what): target moved", file: file, line: line)
    XCTAssertEqual(a.target.y, b.target.y, accuracy: 0.5, "\(what): target moved", file: file, line: line)
  }

  @MainActor
  private func assertCentred(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    let m = el(app, "study.map").frame, t = el(app, "study.map.target").frame
    note("\(what): map \(m), target \(t)")
    XCTAssertEqual(t.midX, m.midX, accuracy: 2, "\(what): target not centred (x)", file: file, line: line)
    XCTAssertEqual(t.midY, m.midY, accuracy: 2, "\(what): target not centred (y)", file: file, line: line)
  }

  @MainActor
  private func assertStillHidden(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(el(app, "study.back").exists, "\(what): revealed", file: file, line: line)
    for r in Self.ratings {
      XCTAssertFalse(el(app, "study.rate.\(r)").exists, "\(what): rating row shown", file: file, line: line)
    }
    XCTAssertEqual(answerText(app), "?", "\(what): answer slot", file: file, line: line)
  }

  /// A map card's three states: start framing (value, target inside or centred), pinched out, revealed by a tap.
  @MainActor
  /// `halfWidth`: the card's window (052 decision 4); the start zoom is `(s − 20) / (halfWidth · s)` on the frame's
  /// shorter side (s = 201 on the 061 R3 band; was 170: La Défense 449 → 459 %, Grands Boulevards 936 → 955 %).
  private func zoomStates(_ app: XCUIApplication, _ name: String, shot: String, halfWidth: Double, centred: Bool,
                          appearance: XCUIDevice.Appearance, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(poll(timeout: 10) { !self.el(app, "study.back").exists && self.answerText(app) == "?" && self.zoom(app) != nil },
                  "\(name): no zoomable hidden map card", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.6)
    let map = el(app, "study.map")
    assertMapBlock(app, name, file: file, line: line)
    assertNameAbsent(app, name, file: file, line: line)
    let start = view(app)
    let s = Double(min(map.frame.width, map.frame.height) / 2), expected = (s - 20) / (halfWidth * s) * 100
    note("\(name) start: \(start), want \(expected) %")
    XCTAssertEqual(Double(start.zoom), expected, accuracy: 2, "\(name): start zoom", file: file, line: line)
    XCTAssertTrue(map.frame.contains(el(app, "study.map.target").frame), "\(name): target outside the frame",
                  file: file, line: line)
    if centred { assertCentred(app, name, file: file, line: line) }
    snapshot("\(shot)-zoom-front", appearance: appearance)
    map.pinch(withScale: 0.4, velocity: -1)
    Thread.sleep(forTimeInterval: 0.8)
    let zoomed = view(app)
    note("\(name) zoomed: \(zoomed)")
    XCTAssertLessThan(zoomed.zoom, start.zoom, "\(name): pinch out didn't zoom out", file: file, line: line)
    assertStillHidden(app, "\(name) zoomed", file: file, line: line)
    snapshot("\(shot)-zoomed", appearance: appearance)
    tapPoint(app, CGPoint(x: map.frame.minX + 60, y: map.frame.maxY - 50)).tap()
    waitForLabel(el(app, "study.back"), name, file: file, line: line)
    assertRatingsShown(app, file: file, line: line)
    Thread.sleep(forTimeInterval: 0.6)
    assertSameView(zoomed, view(app), "\(name) reveal", file: file, line: line)
    snapshot("\(shot)-zoom-revealed", appearance: appearance)
  }

  @MainActor
  private func tapPoint(_ app: XCUIApplication, _ p: CGPoint) -> XCUICoordinate {
    app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y))
  }

  @MainActor
  private func drag(_ app: XCUIApplication, from p: CGPoint, by d: CGVector) {
    let start = tapPoint(app, p)
    start.press(forDuration: 0.05, thenDragTo: start.withOffset(d), withVelocity: .slow, thenHoldForDuration: 0.1)
  }

  /// Pinches out until the map is at 100 % (each pinch logged), at most 6 pinches.
  @MainActor
  private func pinchOut(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.map")
    var steps: [Int] = []
    for _ in 0..<6 where zoom(app) != 100 {
      map.pinch(withScale: 0.25, velocity: -1)
      Thread.sleep(forTimeInterval: 0.8)
      steps.append(zoom(app) ?? -1)
    }
    note("pinch out: \(steps)")
    XCTAssertEqual(zoom(app), 100, "pinch out didn't settle at 100 %: \(steps)", file: file, line: line)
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

  // MARK: - helpers

  /// Spec 051: the mock serves La Défense's and Châtelet's place cards first; give up on each and rate Got it.
  @MainActor
  private func skipPlaceCards(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    for name in ["La Défense", "Châtelet"] {
      waitForLabel(el(app, "study.place.station"), name, file: file, line: line)
      XCTAssertTrue(el(app, "study.place").waitFor(timeout: 10), "\(name): no place map", file: file, line: line)
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "\(name): no rating row", file: file, line: line)
      el(app, "study.rate.good").tap()
    }
    XCTAssertTrue(el(app, "study.map").waitFor(timeout: 10), "no 049 map card after the place cards", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.6)
  }

  /// Reveals the current map card, checks its names in the label, snapshots front + revealed, rates Good first.
  @MainActor
  private func nextMap(_ app: XCUIApplication, revealed name: String, names: [String], absent: [String] = [], shot: String,
                       appearance: XCUIDevice.Appearance, file: StaticString = #filePath, line: UInt = #line) {
    el(app, "study.rate.good").tap()
    XCTAssertTrue(poll(timeout: 10) { !self.el(app, "study.back").exists && self.answerText(app) == "?" },
                  "next map card not shown before \(name)", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.6)
    assertMapBlock(app, name, file: file, line: line)
    assertNameAbsent(app, name, file: file, line: line)
    let label = el(app, "study.map").label
    note("\(name) map label: \(label)")
    for n in names { XCTAssertTrue(label.contains(n), "'\(n)' not in \(name)'s map label", file: file, line: line) }
    for n in absent { XCTAssertFalse(label.contains(n), "'\(n)' in \(name)'s map label: \(label)", file: file, line: line) }
    assertMapOneElement(app, file: file, line: line)
    snapshot(shot, appearance: appearance)
    let before = frames(app)
    el(app, "study.card").tap()
    waitForLabel(el(app, "study.back"), name, file: file, line: line)
    assertRatingsShown(app, file: file, line: line)
    Thread.sleep(forTimeInterval: 0.6)
    assertSameFrames(before, frames(app), "\(name) reveal", file: file, line: line)
    snapshot("\(shot)-revealed", appearance: appearance)
  }

  /// The map on spec 061's stage, no credit drawn on it (AC 19/21, decision 17): 049's static map a min(width, H)
  /// square (R3 N14), 052's zoomable map the screen's width; both in the 468 pt band (R3 N12). A hidden station's
  /// answer slot 24 under the map; a lines ask's name and roundels (`study.lines`) above it: name → roundels 16,
  /// roundels → map 24 (061 AC 2-4).
  @MainActor
  private func assertMapBlock(_ app: XCUIApplication, _ what: String, answer: String = "study.map.answer",
                              file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.map")
    XCTAssertTrue(map.waitFor(timeout: 5), "\(what): study.map missing", file: file, line: line)
    if !el(app, "study.front").exists {
      var ids: [String] = []
      func walk(_ node: XCUIElementSnapshot, _ depth: Int) {
        if node.identifier.hasPrefix("study.") { ids.append("\(depth):\(node.identifier)[\(node.elementType.rawValue)]") }
        node.children.forEach { walk($0, depth + 1) }
      }
      if let root = try? app.snapshot() { walk(root, 0) }
      note("\(what): no study.front; study ids in the tree: \(ids)")
    }
    assertStudyFront(app, what, file: file, line: line)
    let m = map.frame, card = el(app, "study.card").frame, window = app.windows.firstMatch.frame
    note("\(what): map \(m), card \(card), answer \(el(app, answer).frame)")
    if zoom(app) != nil {
      XCTAssertEqual(m.minX, window.minX, accuracy: 1, "\(what): zoomable map doesn't reach the left edge (061)",
                     file: file, line: line)
      XCTAssertEqual(m.maxX, window.maxX, accuracy: 1, "\(what): zoomable map doesn't reach the right edge (061)",
                     file: file, line: line)
    }
    XCTAssertEqual(m.midX, card.midX, accuracy: 1, "\(what): map not centred in the card", file: file, line: line)
    // Spec 061 N14: 049's static square is min(width, H) on a side, bottom-aligned under the lines card's title, at the
    // band's top on the fallback "?" card (the "?" stays where the zoomable map card puts it).
    let square: SquareAlign? = zoom(app) != nil ? nil : (answer == "study.lines" ? .bottom : .top)
    assertMapCardFrame(app, m, what, square: square, file: file, line: line)
    XCTAssertFalse(el(app, "study.map.credit").exists, "\(what): study.map.credit on the card", file: file, line: line)
    let shown = app.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", Self.credit)).allElementsBoundByIndex.filter(\.exists)
    XCTAssertTrue(shown.isEmpty, "\(what): '\(Self.credit)' shown on the card: \(shown.map(\.identifier))",
                  file: file, line: line)
    let block = el(app, answer)
    XCTAssertTrue(block.exists, "\(what): \(answer) missing", file: file, line: line)
    if answer == "study.lines" {
      // 061 AC 4: the lines ask's name and roundels sit above the map, in the block's name and badge rows (N1, N2).
      let station = el(app, "study.lines.station").frame, roundels = lineRoundels(app).map(\.frame)
      XCTAssertLessThan(block.frame.maxY, m.minY, "\(what): \(answer) not above the map", file: file, line: line)
      assertNameRow(app, station, map: m, badges: true, "\(what): lines name", file: file, line: line)
      if let first = roundels.first, let last = roundels.last {
        assertGap(station, first, MapCardStage.titleGap, "\(what): name → roundels", file: file, line: line)
        assertGap(last, m, MapCardStage.mapGap, "\(what): roundels → map", file: file, line: line)
      }
    } else {
      // 061 AC 3a / 11 (N3, N10): the hidden station's "?" (→ its name) is in the name row 24 above the map, no badge row.
      XCTAssertLessThan(block.frame.maxY, m.minY, "\(what): \(answer) not above the map (061 N3)", file: file, line: line)
      assertNameRow(app, block.frame, map: m, badges: false, "\(what): \(answer)", file: file, line: line)
      XCTAssertTrue(lineRoundels(app).isEmpty, "\(what): roundels in the hidden station's badge row (061 AC 3a)",
                    file: file, line: line)
    }
    // Spec 057 AC 6: no border, hairline or radius: the square's outermost rows and columns are the paper (the drawing
    // fades to 0 at the edge), 9 points along each side 0.5 pt inside, corners included.
    let paper = Palette.of(XCUIDevice.shared.appearance).background
    var checks: [(String, CGPoint, RGB)] = []
    for k in 0...8 {
      let t = CGFloat(k) / 8, x = m.minX + 0.5 + t * (m.width - 1), y = m.minY + 0.5 + t * (m.height - 1)
      checks += [("top \(k)", CGPoint(x: x, y: m.minY + 0.5), paper), ("bottom \(k)", CGPoint(x: x, y: m.maxY - 0.5), paper),
                 ("left \(k)", CGPoint(x: m.minX + 0.5, y: y), paper), ("right \(k)", CGPoint(x: m.maxX - 0.5, y: y), paper)]
    }
    waitForColors(app, checks, context: "\(what): square edges (057 AC 6)", timeout: 2, file: file, line: line)
  }

  /// The station's name is nowhere on screen before reveal (only "?" in the slot).
  @MainActor
  private func assertNameAbsent(_ app: XCUIApplication, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
    let texts = app.staticTexts.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
      .filter { $0.exists && !$0.frame.isEmpty }
    XCTAssertTrue(texts.isEmpty, "'\(name)' shown before reveal: \(texts.map(\.identifier))", file: file, line: line)
  }

  @MainActor
  private func answerText(_ app: XCUIApplication) -> String? {
    let slot = el(app, "study.map.answer")
    guard slot.exists else { return nil }
    return slot.staticTexts.allElementsBoundByIndex.first { $0.exists && !$0.frame.isEmpty }?.label
  }

  @MainActor
  private func waitForAnswer(_ app: XCUIApplication, _ text: String, timeout: TimeInterval = 10,
                             file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(poll(timeout: timeout) { self.answerText(app) == text },
                  "study.map.answer: expected '\(text)', got '\(answerText(app) ?? "nil")'", file: file, line: line)
  }

  /// Frames of the map, the answer block (slot or lines block) and the lines roundels.
  @MainActor
  private func frames(_ app: XCUIApplication, answer: String = "study.map.answer") -> [String: CGRect] {
    // The "?" → name row: its centre, top and height ("?" and the name differ in width; 061 AC 3a).
    let a = el(app, answer).frame
    var result = ["map": el(app, "study.map").frame,
                  "answer": answer == "study.map.answer" ? CGRect(x: a.midX, y: a.minY, width: 0, height: a.height) : a]
    if el(app, "study.lines.station").exists { result["station"] = el(app, "study.lines.station").frame }
    for (i, r) in lineRoundels(app).enumerated() { result["roundel\(i)"] = r.frame }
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

  @MainActor
  private func lineRoundels(_ app: XCUIApplication) -> [XCUIElement] {
    app.descendants(matching: .any).matching(identifier: "study.lines.roundel").allElementsBoundByIndex
  }

  @MainActor
  private func assertRatingsShown(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    for rating in Self.ratings {
      XCTAssertTrue(el(app, "study.rate.\(rating)").waitFor(timeout: 3), "study.rate.\(rating) missing", file: file, line: line)
    }
  }

  /// A point on the card away from the map and the answer, for the long press.
  @MainActor
  private func emptyCardPoint(_ app: XCUIApplication) -> XCUICoordinate {
    let card = el(app, "study.card").frame, map = el(app, "study.map").frame
    let point = CGPoint(x: card.minX + card.width * 0.5, y: max(card.minY + 12, (card.minY + map.minY) / 2))
    return app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
  }

  /// Every on-screen static text and every `study.map` in the accessibility tree (the map square should be one element).
  @MainActor
  private func noteTree(_ app: XCUIApplication, _ what: String) {
    let maps = app.descendants(matching: .any).matching(identifier: "study.map").allElementsBoundByIndex
    note("\(what): \(maps.count) study.map: \(maps.map(\.frame))")
    var texts: [String] = []
    func walk(_ node: XCUIElementSnapshot) {
      if node.elementType == .staticText, !node.frame.isEmpty { texts.append(node.label) }
      node.children.forEach(walk)
    }
    if let root = try? app.snapshot() { walk(root) }
    let counts = Dictionary(texts.map { ($0, 1) }, uniquingKeysWith: +)
    note("\(what): \(texts.count) static texts, per label \(counts)")
  }

  /// The spec's `study.map` is one accessibility element: no map label (or its 16 halo copies) as its own static
  /// text inside the square. Strict since the fix of QA bug 2 (qa/reports/049-station-map.md).
  @MainActor
  private func assertMapOneElement(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.map").frame
    var inside: [String] = []
    func walk(_ node: XCUIElementSnapshot) {
      if node.elementType == .staticText, node.identifier.isEmpty, map.contains(node.frame) { inside.append(node.label) }
      node.children.forEach(walk)
    }
    guard let root = try? app.snapshot() else { return XCTFail("no accessibility snapshot", file: file, line: line) }
    walk(root)
    // Recorded without stopping the test: the later map states still get checked and snapshotted.
    let stopOnFailure = continueAfterFailure
    continueAfterFailure = true
    XCTAssertTrue(inside.isEmpty, "\(inside.count) map label texts in the accessibility tree (study.map is one element): "
                  + "\(Set(inside).sorted())", file: file, line: line)
    continueAfterFailure = stopOnFailure
  }

  /// `assertTextsReadable` without the map square's own texts (it holds the drawn labels and their halo copies).
  @MainActor
  private func assertReadableOutsideMap(_ app: XCUIApplication, ignoring: Set<String> = [],
                                        file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.map")
    let square = map.exists ? map.frame : .null
    let window = app.windows.firstMatch.frame
    // One tree snapshot, not one query per text: the map's ~150 stacked texts made per-element queries take minutes.
    var texts: [(label: String, frame: CGRect)] = []
    func walk(_ node: XCUIElementSnapshot) {
      if node.elementType == .staticText, !node.frame.isEmpty, node.frame.intersects(window), !square.contains(node.frame),
         !ignoring.contains(node.label) {
        texts.append((node.label, node.frame))
      }
      node.children.forEach(walk)
    }
    if let root = try? app.snapshot() { walk(root) }
    for (i, a) in texts.enumerated() {
      XCTAssertTrue(window.minX - 0.5 <= a.frame.minX && a.frame.maxX <= window.maxX + 0.5, "'\(a.label)' clipped",
                    file: file, line: line)
      for b in texts[(i + 1)...] {
        let overlap = a.frame.intersection(b.frame)
        XCTAssertTrue(overlap.isNull || overlap.width < 1 || overlap.height < 1,
                      "'\(a.label)' \(a.frame) overlaps '\(b.label)' \(b.frame)", file: file, line: line)
      }
    }
  }

  private func note(_ line: String) {
    print(line)
    XCTContext.runActivity(named: line) { _ in }
  }
}
