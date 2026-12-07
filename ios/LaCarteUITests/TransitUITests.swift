import XCTest

/// Spec 039 (iOS, 039b): station cards drawn as a line strip or a row of line roundels, the Deck's station rows and
/// the read-only station editor. Deck = `LA_CARTE_API=mock-transit` (`[Card].transitFixtures`): Châtelet on line 1
/// (+ its `lines` card, held back by the siblings rule), La Défense (terminus), Les Agnettes (line 13, long names),
/// Pelleport (3bis), République (`lines`, 5 lines), served in that order.
/// Pure logic (layout model, decoding, read-only reducer, edit action ignored) is in the engineer's unit tests;
/// Dynamic Type and VoiceOver are deferred (docs/testing.md). `_liveAPI` imports Paris lines 1, 3bis and 13 into the
/// empty e2e API and removes the network again (net zero).
final class TransitUITests: XCTestCase {
  static let chatelet = "00000000-0000-0000-0000-000000000061".uppercased()
  static let ratings = ["again", "good"]
  /// Spec ids seen missing during the run (reported once at the end, so the screenshots are still taken).
  private var missingIDs: Set<String> = []

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - AC 17, 18, 19, 20, 21, 22 (strip, terminus, long names, bis, lines)

  /// Walks the whole mock deck in one appearance: every strip / lines state the spec lists, front and revealed, with
  /// the frames of every label checked unchanged across the reveal.
  @MainActor
  func testTransit_studyStrips() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockTransit)

      // Châtelet, line 1: roundel, ↑ La Défense, 4 stops around "?", ↓ Château de Vincennes (AC 17).
      waitForHidden(app, "?")
      let strip = stripContainer(app)
      XCTAssertTrue(el(app, "study.front").exists, "study.front doesn't wrap the strip")
      XCTAssertEqual(el(app, "study.strip.roundel").label, "1", "roundel label")
      XCTAssertEqual(el(app, "study.strip.from").label, "↑ La Défense", "from label")
      XCTAssertEqual(el(app, "study.strip.to").label, "↓ Château de Vincennes", "to label")
      XCTAssertEqual(stopLabels(app), ["Palais Royal–Musée du Louvre", "Louvre–Rivoli", "Hôtel de Ville", "Saint-Paul"])
      assertStripOrder(app, hiddenIndex: 2)
      assertStripCentred(app)
      for r in Self.ratings { XCTAssertFalse(el(app, "study.rate.\(r)").exists, "rating shown before reveal") }
      assertOnlyShownLabel(app, hidden: "Châtelet")
      let before = stripFrames(app)
      note("châtelet front frames: \(before)")
      snapshot("study-strip-front", appearance: appearance)

      // AC 18: tap the card → "?" becomes Châtelet in place, nothing else moves, rating row appears.
      el(app, "study.card").tap()
      waitForHidden(app, "Châtelet")
      assertRatingsShown(app)
      Thread.sleep(forTimeInterval: 0.5)  // cross-fade settled
      let after = stripFrames(app)
      note("châtelet revealed frames: \(after)")
      XCTAssertEqual(before.count, after.count, "strip elements changed on reveal")
      for (id, frame) in before {
        guard let moved = after[id] else { XCTFail("\(id) gone on reveal"); continue }
        XCTAssertTrue(same(frame, moved), "AC 18: \(id) moved on reveal \(frame) → \(moved)")
      }
      assertOnlyShownLabel(app, hidden: "?")
      assertTextsReadable(in: app)
      snapshot("study-strip-revealed", appearance: appearance)

      // AC 19: La Défense, terminus: no `from`, "?" is the first stop, ↓ Château de Vincennes.
      rateGood(app, nextHidden: "?")
      XCTAssertEqual(stopLabels(app), ["Esplanade de La Défense", "Pont de Neuilly"], "La Défense card not second")
      XCTAssertFalse(el(app, "study.strip.from").exists, "AC 19: a from label on the terminus card")
      XCTAssertEqual(el(app, "study.strip.to").label, "↓ Château de Vincennes")
      assertStripOrder(app, hiddenIndex: 0)
      assertStripCentred(app)
      snapshot("study-strip-terminus", appearance: appearance)
      revealHidden(app, "La Défense")
      snapshot("study-strip-terminus-revealed", appearance: appearance)

      // AC 21: Les Agnettes on line 13: long names wrap (≤ 2 lines), never overlap the next stop.
      rateGood(app, nextHidden: "?")
      XCTAssertEqual(stopLabels(app), ["Mairie de Clichy", "Gabriel Péri", "Asnières–Gennevilliers–Les Courtilles"])
      XCTAssertEqual(el(app, "study.strip.roundel").label, "13")
      XCTAssertEqual(el(app, "study.strip.from").label, "↑ Châtillon–Montrouge")
      XCTAssertFalse(el(app, "study.strip.to").exists, "AC 19: a to label when the last stop is the terminus")
      assertStripOrder(app, hiddenIndex: 2)
      assertTextsReadable(in: app)
      let longName = stops(app).last!
      note("long name frame: \(longName.frame)")
      XCTAssertLessThanOrEqual(longName.frame.maxX, strip.frame.maxX + 0.5, "long name past the strip column")
      snapshot("study-strip-longnames", appearance: appearance)
      revealHidden(app, "Les Agnettes")
      assertTextsReadable(in: app)
      snapshot("study-strip-longnames-revealed", appearance: appearance)

      // 3bis: a capsule roundel, both ends are stops (no from / to).
      rateGood(app, nextHidden: "?")
      XCTAssertEqual(el(app, "study.strip.roundel").label, "3bis")
      XCTAssertEqual(stopLabels(app), ["Gambetta", "Saint-Fargeau", "Porte des Lilas"])
      XCTAssertFalse(el(app, "study.strip.from").exists)
      XCTAssertFalse(el(app, "study.strip.to").exists)
      assertStripOrder(app, hiddenIndex: 1)
      snapshot("study-strip-bis", appearance: appearance)
      revealHidden(app, "Pelleport")
      snapshot("study-strip-bis-revealed", appearance: appearance)

      // AC 20: République over 5 empty roundels, "?" each; revealed: filled 3 5 8 9 11, same frames.
      el(app, "study.rate.good").tap()
      waitForLabel(el(app, "study.lines.station"), "République")
      if !el(app, "study.lines").exists { missingIDs.insert("study.lines"); note("study.lines missing") }
      XCTAssertFalse(el(app, "study.strip.roundel").exists, "a strip on the lines card")
      let roundels = lineRoundels(app)
      XCTAssertEqual(roundels.map(\.label), Array(repeating: "?", count: 5), "lines front labels")
      let station = el(app, "study.lines.station").frame
      for r in roundels {
        XCTAssertEqual(r.frame.width, r.frame.height, accuracy: 0.5, "lines roundel not a circle: \(r.frame)")
        XCTAssertGreaterThan(r.frame.minY, station.maxY, "roundel not below the station name")
      }
      XCTAssertEqual(Set(roundels.map { $0.frame.midY.rounded() }).count, 1, "5 roundels not on one row")
      let row = roundels.map(\.frame).reduce(CGRect.null) { $0.union($1) }
      XCTAssertEqual(row.midX, app.windows.firstMatch.frame.midX, accuracy: 1, "roundel row not centred: \(row)")
      XCTAssertEqual(station.midX, app.windows.firstMatch.frame.midX, accuracy: 1, "station name not centred")
      let linesBefore = roundels.map(\.frame) + [station]
      for r in Self.ratings { XCTAssertFalse(el(app, "study.rate.\(r)").exists, "rating shown before reveal") }
      snapshot("study-lines-front", appearance: appearance)
      el(app, "study.card").tap()
      XCTAssertTrue(poll(timeout: 5) { self.lineRoundels(app).map(\.label) == ["3", "5", "8", "9", "11"] },
                    "lines revealed labels: \(lineRoundels(app).map(\.label))")
      assertRatingsShown(app)
      Thread.sleep(forTimeInterval: 0.5)
      let linesAfter = lineRoundels(app).map(\.frame) + [el(app, "study.lines.station").frame]
      for (a, b) in zip(linesBefore, linesAfter) { XCTAssertTrue(same(a, b), "lines card moved on reveal \(a) → \(b)") }
      snapshot("study-lines-revealed", appearance: appearance)
      app.terminate()
    }
    XCTAssertTrue(missingIDs.isEmpty, "spec 039 accessibility ids missing: \(missingIDs.sorted())")
  }

  /// AC 22: one strip in forest (line colours unchanged, measured on the PNG in the report).
  @MainActor
  func testTransit_stripForest() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mockTransit, theme: "forest")
    waitForHidden(app, "?")
    snapshot("study-strip-forest", appearance: .light)
    el(app, "study.card").tap()
    waitForHidden(app, "Châtelet")
    Thread.sleep(forTimeInterval: 0.5)
    snapshot("study-strip-forest-revealed", appearance: .light)
  }

  // MARK: - AC 23

  /// AC 23: on a revealed station card, a double-tap on the revealed name opens no inline editor (no field, no
  /// keyboard) but, since 050, the quick report; a long press on the card opens the report menu.
  @MainActor
  func testTransit_noInlineEditReportMenu() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mockTransit)
    waitForHidden(app, "?")
    el(app, "study.card").tap()
    waitForHidden(app, "Châtelet")
    Thread.sleep(forTimeInterval: 0.6)
    el(app, "study.strip.hidden").doubleTap()
    Thread.sleep(forTimeInterval: 1)
    XCTAssertFalse(el(app, "study.frontField").exists, "front editor opened on a station card")
    XCTAssertFalse(el(app, "study.backField").exists, "back editor opened on a station card")
    XCTAssertFalse(app.keyboards.firstMatch.exists, "keyboard up on a station card")
    // 050 #3 / table: station text is not editable text, so a double tap on it (or the card) opens the quick report.
    XCTAssertTrue(el(app, "study.report.wrong").waitFor(timeout: 5), "double-tap on the station name opened no quick report")
    XCTAssertFalse(el(app, "study.report.reasons").exists, "double-tap on the station name opened the full menu")
    Thread.sleep(forTimeInterval: 0.6)
    snapshot("study-strip-quickreport", appearance: .light)
    cancelMenu(app)
    waitForAbsence(el(app, "study.report.wrong"), "quick report still shown after a tap above it")
    Thread.sleep(forTimeInterval: 0.6)
    let corner = el(app, "study.card").coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08))
    corner.doubleTap()
    XCTAssertTrue(el(app, "study.report.wrong").waitFor(timeout: 5), "double-tap on the station card opened no quick report")
    cancelMenu(app)
    waitForAbsence(el(app, "study.report.wrong"), "quick report still shown after a tap above it")
    Thread.sleep(forTimeInterval: 0.6)
    corner.press(forDuration: 1.0)
    XCTAssertTrue(menuButton(app, "ask", "Ask about this card").waitFor(timeout: 5), "long press on a station card opened no menu")
    XCTAssertTrue(el(app, "study.report.reasons").waitFor(timeout: 3), "long press on a station card opened no full menu (050 #8)")
    for (id, title) in [("wrong", "Wrong"), ("drop", "Drop this card")] {
      note("report menu \(id): \(menuButton(app, id, title).exists)")
    }
    Thread.sleep(forTimeInterval: 0.6)
    snapshot("study-strip-report-menu", appearance: .light)
    cancelMenu(app)
  }

  // MARK: - AC 24, 25

  /// AC 24: station rows (name, then network); "ch" and "châtelet" find Châtelet. AC 25: the read-only station view;
  /// the new-note type picker has no Station.
  @MainActor
  func testTransit_deckAndEditor() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockTransit)
      openDeck(app)
      let row = el(app, "deck.row.\(Self.chatelet)")
      XCTAssertTrue(row.waitFor(timeout: 10), "Châtelet row missing")
      let texts = row.staticTexts.allElementsBoundByIndex.map(\.label)
      note("châtelet row texts: \(texts)")
      if let name = texts.firstIndex(of: "Châtelet"), let network = texts.firstIndex(of: "Paris metro") {
        XCTAssertLessThan(name, network, "network above the name")
      } else {
        XCTFail("row texts \(texts) lack the name and the network")
      }
      snapshot("deck-stations-all", appearance: appearance)
      let search = deckSearch(app)
      replaceText(search, with: "ch")
      XCTAssertTrue(poll(timeout: 5) { self.rowCount(app) == 1 && row.exists }, "'ch' rows: \(rowCount(app)), expected Châtelet only")
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("deck-stations", appearance: appearance)
      replaceText(search, with: "châtelet")
      XCTAssertTrue(poll(timeout: 5) { self.rowCount(app) == 1 && row.exists }, "'châtelet' doesn't find only Châtelet")

      // AC 25: read-only editor.
      row.tap()
      let section = el(app, "editor.station")
      XCTAssertTrue(section.waitFor(timeout: 5), "editor.station missing")
      XCTAssertTrue(section.staticTexts.matching(NSPredicate(format: "label == 'Châtelet'")).firstMatch.exists)
      XCTAssertTrue(section.staticTexts.matching(NSPredicate(format: "label == 'Paris metro'")).firstMatch.exists)
      let lines = el(app, "editor.station.lines").descendants(matching: .any).matching(identifier: "editor.station.line")
        .allElementsBoundByIndex.map(\.label)
      XCTAssertEqual(lines, ["1", "4", "7", "11", "14"], "editor roundels")
      let cards = app.descendants(matching: .any).matching(identifier: "editor.station.cards").allElementsBoundByIndex
        .map(\.label)
      XCTAssertEqual(cards, ["Neighbours · 1", "Lines"], "editor cards")
      waitForLabel(el(app, "editor.station.attribution"),
                   "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)")
      XCTAssertFalse(el(app, "editor.save").exists, "Save on a station")
      XCTAssertFalse(el(app, "editor.type").exists, "type picker on a station")
      XCTAssertEqual(app.textFields.count + app.textViews.count, 0, "editable fields on a station")
      snapshot("editor-station", appearance: appearance)
      el(app, "editor.close").tap()
      waitForAbsence(section)
      app.terminate()

      // New note: the type picker never offers Station.
      app.launch()
      openDeck(app)
      XCTAssertTrue(el(app, "deck.add").waitFor(timeout: 5), "deck.add missing")
      el(app, "deck.add").tap()
      let picker = app.segmentedControls.matching(identifier: "editor.type").firstMatch
      XCTAssertTrue(picker.waitFor(timeout: 5), "editor.type missing on a new note")
      let segments = picker.buttons.allElementsBoundByIndex.map(\.label)
      XCTAssertFalse(segments.contains { $0.localizedCaseInsensitiveContains("station") }, "picker offers \(segments)")
      note("new-note picker: \(segments)")
      app.terminate()
    }
  }

  // MARK: - live

  /// Live: Lyon metro line A imported into the empty e2e API (a bundle without map data: strips, spec 049 AC 3, 29;
  /// since 049 bundled Paris is drawn on a map, `StationMapUITests` covers it). The first card is Perrache's strip (a
  /// terminus), revealed in place; the network is removed again (net zero for the other live tests).
  @MainActor
  func testTransit_importedStrip_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    let imported = liveJSON("\(url)/networks", method: "POST",
                            body: #"{"network":"Lyon metro","angles":["neighbours","lines"],"lines":["A"]}"#)
    let network = (imported as? [String: Any])?["network"] as? [String: Any]
    let id = try XCTUnwrap(network?["id"] as? String, "import failed: \(String(describing: imported))")
    addTeardownBlock { _ = self.liveJSON("\(url)/networks/\(id)", method: "DELETE") }
    XCTAssertEqual(network?["map"] as? Bool, false, "Lyon metro has no map data (spec 049)")
    note("imported: \((imported as? [String: Any])?.filter { $0.key != "network" } ?? [:])")

    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    waitForHidden(app, "?", timeout: 15)
    XCTAssertFalse(el(app, "study.map").exists, "a map for Lyon (no map data)")
    XCTAssertEqual(el(app, "study.strip.roundel").label, "A")
    XCTAssertFalse(el(app, "study.strip.from").exists, "Perrache card has a from label")
    XCTAssertEqual(el(app, "study.strip.to").label, "↓ Vaulx-en-Velin La Soie")
    XCTAssertEqual(stopLabels(app), ["Ampère - Victor Hugo", "Bellecour"])
    let before = stripFrames(app)
    snapshot("study-strip-live-front", appearance: .light)
    el(app, "study.card").tap()
    waitForHidden(app, "Perrache")
    assertRatingsShown(app)
    Thread.sleep(forTimeInterval: 0.5)
    for (key, frame) in before { XCTAssertTrue(same(frame, stripFrames(app)[key] ?? .null), "\(key) moved on reveal") }
    snapshot("study-strip-live-revealed", appearance: .light)
    app.terminate()
  }

  // MARK: - helpers

  @MainActor
  private func openDeck(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let button = el(app, "study.deck")
    XCTAssertTrue(button.waitFor(timeout: 10), "study.deck missing", file: file, line: line)
    button.tap()
    waitForDeckTitle(app, file: file, line: line)
  }

  @MainActor
  private func waitForHidden(_ app: XCUIApplication, _ label: String, timeout: TimeInterval = 10,
                             file: StaticString = #filePath, line: UInt = #line) {
    waitForLabel(el(app, "study.strip.hidden"), label, timeout: timeout, file: file, line: line)
  }

  @MainActor
  private func revealHidden(_ app: XCUIApplication, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
    assertOnlyShownLabel(app, hidden: name, file: file, line: line)
    let before = stripFrames(app)
    el(app, "study.card").tap()
    waitForHidden(app, name, file: file, line: line)
    assertRatingsShown(app, file: file, line: line)
    Thread.sleep(forTimeInterval: 0.5)
    assertOnlyShownLabel(app, hidden: "?", file: file, line: line)
    let after = stripFrames(app)
    for (key, frame) in before {
      XCTAssertTrue(same(frame, after[key] ?? .null), "\(key) moved on reveal \(frame) → \(String(describing: after[key]))",
                    file: file, line: line)
    }
  }

  @MainActor
  private func rateGood(_ app: XCUIApplication, nextHidden: String, file: StaticString = #filePath, line: UInt = #line) {
    let previous = stopLabels(app)
    el(app, "study.rate.good").tap()
    XCTAssertTrue(poll(timeout: 10) { self.stopLabels(app) != previous && self.el(app, "study.strip.hidden").label == nextHidden },
                  "next strip not shown", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.6)  // fade-in done
  }

  /// `study.strip`, or `study.front` (which wraps it) when the strip's own id is missing (recorded in `missingIDs`).
  @MainActor
  private func stripContainer(_ app: XCUIApplication) -> XCUIElement {
    let strip = el(app, "study.strip")
    if strip.exists { return strip }
    if !missingIDs.contains("study.strip") { note("study.strip missing: using study.front for the strip's frame") }
    missingIDs.insert("study.strip")
    return el(app, "study.front")
  }

  @MainActor
  private func stops(_ app: XCUIApplication) -> [XCUIElement] {
    app.descendants(matching: .any).matching(identifier: "study.strip.stop").allElementsBoundByIndex
      .filter { $0.exists && !$0.frame.isEmpty }
  }

  @MainActor
  private func stopLabels(_ app: XCUIApplication) -> [String] { stops(app).map(\.label) }

  @MainActor
  private func lineRoundels(_ app: XCUIApplication) -> [XCUIElement] {
    app.descendants(matching: .any).matching(identifier: "study.lines.roundel").allElementsBoundByIndex
  }

  @MainActor
  private func rowCount(_ app: XCUIApplication) -> Int {
    guard let root = try? app.snapshot() else { return -1 }
    var ids: Set<String> = []
    func walk(_ node: XCUIElementSnapshot) {
      if node.identifier.hasPrefix("deck.row."), node.identifier.count == "deck.row.".count + 36, !node.frame.isEmpty {
        ids.insert(node.identifier)
      }
      node.children.forEach(walk)
    }
    walk(root)
    return ids.count
  }

  /// Frames of every strip element: roundel, from, to, each stop (by order) and the hidden row.
  @MainActor
  private func stripFrames(_ app: XCUIApplication) -> [String: CGRect] {
    var frames: [String: CGRect] = ["strip": stripContainer(app).frame, "hidden": el(app, "study.strip.hidden").frame]
    for id in ["roundel", "from", "to"] where el(app, "study.strip.\(id)").exists {
      frames[id] = el(app, "study.strip.\(id)").frame
    }
    for (i, s) in stops(app).enumerated() { frames["stop\(i)"] = s.frame }
    return frames
  }

  /// Top to bottom: roundel, from, stops with the hidden one at `hiddenIndex`, to; no two rows overlapping.
  @MainActor
  private func assertStripOrder(_ app: XCUIApplication, hiddenIndex: Int, file: StaticString = #filePath, line: UInt = #line) {
    var rows = stops(app).map(\.frame)
    rows.insert(el(app, "study.strip.hidden").frame, at: hiddenIndex)
    if el(app, "study.strip.from").exists { rows.insert(el(app, "study.strip.from").frame, at: 0) }
    rows.insert(el(app, "study.strip.roundel").frame, at: 0)
    if el(app, "study.strip.to").exists { rows.append(el(app, "study.strip.to").frame) }
    for (a, b) in zip(rows, rows.dropFirst()) {
      XCTAssertLessThanOrEqual(a.maxY, b.minY + 0.5, "strip rows out of order or overlapping: \(a) then \(b)", file: file, line: line)
    }
    // Labels share one leading edge (the dot column + 16).
    let labels = stops(app).map(\.frame.minX) + [el(app, "study.strip.hidden").frame.minX]
    XCTAssertLessThanOrEqual((labels.max() ?? 0) - (labels.min() ?? 0), 0.5, "stop labels not on one edge: \(labels)",
                             file: file, line: line)
  }

  /// The strip's column is 340 pt (at most the card's width), centred in the card: its accessibility frame only spans
  /// its content, so check where the column starts (the roundel's leading edge) and that nothing passes its end.
  @MainActor
  private func assertStripCentred(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let card = el(app, "study.card").frame, strip = stripContainer(app).frame
    let column = min(340, card.width), start = card.midX - column / 2
    XCTAssertEqual(el(app, "study.strip.roundel").frame.minX, start, accuracy: 0.5,
                   "strip column doesn't start at \(start) (340 pt centred in \(card))", file: file, line: line)
    XCTAssertLessThanOrEqual(strip.maxX, start + column + 0.5, "strip content past its 340 pt column: \(strip)", file: file, line: line)
  }

  /// Only the shown label of the hidden stop is in the accessibility tree: `hidden` (the name before reveal, the "?"
  /// after) must not be there as text.
  @MainActor
  private func assertOnlyShownLabel(_ app: XCUIApplication, hidden: String, file: StaticString = #filePath, line: UInt = #line) {
    let texts = app.staticTexts.matching(NSPredicate(format: "label == %@", hidden)).allElementsBoundByIndex
      .filter { $0.exists && !$0.frame.isEmpty }
    XCTAssertTrue(texts.isEmpty, "faded-out \"\(hidden)\" still in the accessibility tree: \(texts.map(\.identifier))",
                  file: file, line: line)
    if hidden != "?" {
      XCTAssertFalse(el(app, "study.back").exists, "study.back exists before reveal", file: file, line: line)
    }
  }

  private func same(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.minX - b.minX) <= 0.5 && abs(a.minY - b.minY) <= 0.5 && abs(a.width - b.width) <= 0.5
      && abs(a.height - b.height) <= 0.5
  }

  @MainActor
  private func assertRatingsShown(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    for rating in Self.ratings {
      XCTAssertTrue(el(app, "study.rate.\(rating)").waitFor(timeout: 3), "study.rate.\(rating) missing", file: file, line: line)
    }
  }

  @MainActor
  private func menuButton(_ app: XCUIApplication, _ id: String, _ title: String) -> XCUIElement {
    let byID = el(app, "study.report.\(id)")
    return byID.exists ? byID : app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
  }

  @MainActor
  private func cancelMenu(_ app: XCUIApplication) {
    let cancel = app.buttons.matching(NSPredicate(format: "label == 'Cancel'")).firstMatch
    if cancel.exists && cancel.isHittable {
      cancel.tap()
    } else {
      app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
    }
  }

  private func note(_ line: String) {
    print(line)
    XCTContext.runActivity(named: line) { _ in }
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
