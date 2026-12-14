import XCTest

/// Spec 049 (iOS, 049b): Paris station cards drawn on a small map. Deck = `LA_CARTE_API=mock-station-map`
/// (`[Card].stationMapFixtures`), served after spec 051's two place cards (skipped here, `PlaceMapUITests`) in this
/// order: Châtelet map, Châtelet lines map (a separate note in the mock),
/// La Défense, Grands Boulevards, République, Sentier. The map square is one accessibility element (`study.map`), so
/// which names are drawn is judged on the screenshots (and asserted per label on the web, `web/e2e/station-map.spec.ts`);
/// here: structure, the reveal (nothing moves, the map's pixels don't change), no credit on the card (decision 17: it
/// lives only in the menu row and the station view footer), the menu row, the station view. Pure layout (label placement, shared layout on both faces) is in the engineer's unit tests; Dynamic Type and
/// VoiceOver are deferred (docs/testing.md). `_liveAPI` imports Paris line 1 into the empty e2e API (net zero).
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

  /// The 340 pt map square centred in the card, no credit drawn on it (AC 19/21, decision 17), the answer block under it.
  @MainActor
  private func assertMapBlock(_ app: XCUIApplication, _ what: String, answer: String = "study.map.answer",
                              file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.map")
    XCTAssertTrue(map.waitFor(timeout: 5), "\(what): study.map missing", file: file, line: line)
    XCTAssertTrue(el(app, "study.front").exists, "\(what): study.front missing", file: file, line: line)
    let m = map.frame, card = el(app, "study.card").frame
    note("\(what): map \(m), card \(card), answer \(el(app, answer).frame)")
    XCTAssertEqual(m.width, 340, accuracy: 0.5, "\(what): map not 340 pt wide", file: file, line: line)
    XCTAssertEqual(m.height, 340, accuracy: 0.5, "\(what): map not square", file: file, line: line)
    XCTAssertEqual(m.midX, card.midX, accuracy: 1, "\(what): map not centred in the card", file: file, line: line)
    XCTAssertFalse(el(app, "study.map.credit").exists, "\(what): study.map.credit on the card", file: file, line: line)
    let shown = app.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", Self.credit)).allElementsBoundByIndex.filter(\.exists)
    XCTAssertTrue(shown.isEmpty, "\(what): '\(Self.credit)' shown on the card: \(shown.map(\.identifier))",
                  file: file, line: line)
    let block = el(app, answer)
    XCTAssertTrue(block.exists, "\(what): \(answer) missing", file: file, line: line)
    XCTAssertGreaterThanOrEqual(block.frame.minY, m.maxY + 8, "\(what): \(answer) not under the map", file: file, line: line)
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
    var result = ["map": el(app, "study.map").frame, "answer": el(app, answer).frame]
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
