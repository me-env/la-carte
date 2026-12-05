import XCTest

/// Spec 045: filter the card list by type (iOS).
/// Mock = `LA_CARTE_API=mock-notes`: the person "Ada Example" / "runs the bakery" (…11, newest, listed first), then the
/// basics serendipity (…01), la carte (…02), ephemeral (…03). No stations (AC 7's empty state).
/// The menu rows are matched by label: XCUITest does not expose the `deck.filter.<type>` ids set on the Picker's
/// `Text` rows inside the `Menu` (probe 2026-12-05, iOS 27: rows are Buttons labelled "All", "Questions", …, no id).
final class DeckFilterUITests: XCTestCase {
  static let person = "00000000-0000-0000-0000-000000000011"
  static let basics = (1...3).map { "00000000-0000-0000-0000-00000000000\($0)" }
  static let all = [person] + basics
  static let options = ["All", "Questions", "People", "Stations"]
  static let appearances: [XCUIDevice.Appearance] = [.light, .dark]

  override func setUp() {
    continueAfterFailure = true  // QA: collect every deviation and still take the later screenshots
  }

  // MARK: - AC 1–5, 8, 16

  /// AC 1: `deck.filter` in the toolbar before Settings and Add, label "Filter", outline glyph, ink.
  /// (AC 4's accessibility value is not asserted: accessibility checks are deferred, docs/testing.md.)
  /// AC 2: All, Questions, People, Stations in order, checkmark on All. AC 3 + 4: People → the person row only,
  /// filled glyph, checkmark on People. AC 5: People + "bak" → the person. AC 8: People + "ephemeral" →
  /// `No Results for "ephemeral"` / "in People" / Search All Cards; tapping it → All (outline), text kept, ephemeral listed.
  @MainActor
  func testDeckFilter_menuActiveSearch() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let palette = Palette.of(appearance)
      let app = launch(api: .mockNotes)
      openDeck(app)
      waitForRows(app, Self.all)

      // AC 1: placement, label, outline ink glyph.
      let filter = el(app, "deck.filter")
      XCTAssertTrue(filter.waitFor(timeout: 5) && filter.isHittable, "deck.filter missing or not hittable")
      XCTAssertEqual(filter.label, "Filter", "deck.filter label")
      let f = filter.frame, gear = el(app, "deck.settings").frame, add = el(app, "deck.add").frame
      XCTAssertLessThan(f.maxX, gear.minX + 1, "deck.filter not left of deck.settings: \(f) vs \(gear)")
      XCTAssertLessThan(gear.maxX, add.minX + 1, "deck.settings not left of deck.add: \(gear) vs \(add)")
      XCTAssertEqual(f.midY, gear.midY, accuracy: 2, "deck.filter not on the toolbar row of deck.settings")
      print("QA deck.filter idle value='\(String(describing: filter.value))' frame=\(f) gear=\(gear) add=\(add)")
      let idleInk = glyphInk(app, palette)
      print("QA idle glyph \(idleInk)")
      XCTAssertGreaterThan(idleInk.ink, 10, "no ink glyph in deck.filter (idle)")
      XCTAssertEqual(idleInk.tinted, 0, "deck.filter idle has \(idleInk.tinted) coloured (accent/blue) pixels")
      snapshot("deck-filter-idle", appearance: appearance)

      // AC 2: the menu, in order, checkmark on All.
      filter.tap()
      let rows = Self.options.map { menuOption(app, $0) }
      XCTAssertTrue(rows[0].waitFor(timeout: 5), "filter menu did not open")
      for (option, row) in zip(Self.options, rows) { XCTAssertTrue(row.exists, "menu option \(option) missing") }
      let ys = rows.map(\.frame.minY)
      XCTAssertEqual(ys, ys.sorted(), "menu options not in order All, Questions, People, Stations: \(ys)")
      XCTAssertTrue(rows[0].isSelected, "All not checked at first")
      XCTAssertFalse(rows[1...].contains(where: \.isSelected), "another option checked at first")
      snapshot("deck-filter-menu", appearance: appearance)

      // AC 3 + 4: People.
      rows[2].tap()
      waitForAbsence(menuOption(app, "Stations"), "menu still open after picking People")
      waitForRows(app, [Self.person])
      // AC 4's accessibility value is deferred (no VoiceOver checks for now, docs/testing.md); logged only.
      print("QA deck.filter value with People on: '\(String(describing: filter.value))'")
      var activeInk = glyphInk(app, palette)
      _ = poll(timeout: 2) { activeInk = self.glyphInk(app, palette); return activeInk.ink > idleInk.ink * 2 }
      print("QA active glyph \(activeInk)")
      XCTAssertGreaterThan(activeInk.ink, idleInk.ink * 2,
                           "glyph not filled: \(activeInk.ink) ink pixels vs \(idleInk.ink) idle")
      XCTAssertEqual(activeInk.tinted, 0, "deck.filter active has \(activeInk.tinted) coloured (accent/blue) pixels")
      snapshot("deck-filter-active", appearance: appearance)
      filter.tap()
      XCTAssertTrue(menuOption(app, "People").waitFor(timeout: 5), "filter menu did not reopen")
      XCTAssertTrue(menuOption(app, "People").isSelected, "checkmark not on People")
      XCTAssertFalse(menuOption(app, "All").isSelected, "All still checked with People on")
      snapshot("deck-filter-menu-people", appearance: appearance)
      menuOption(app, "People").tap()
      waitForAbsence(menuOption(app, "Stations"), "menu still open after picking People again")

      // AC 5: People + "bak".
      deckSearch(app).tap()
      deckSearch(app).typeText("bak")
      waitForRows(app, [Self.person])
      snapshot("deck-filter-search", appearance: appearance)

      // While the search field is active, the iOS 26 search bar takes the toolbar's place: deck.filter is hidden.
      // AC 8: People + a basic's word → no results in People; Search All Cards → All, text kept.
      replaceText(deckSearch(app), with: "ephemeral", placeholders: ["Search"])
      waitForRows(app, [])
      waitForLabel(el(app, "deck.message"), "No Results for \"ephemeral\"")
      waitForLabel(el(app, "deck.detail"), "in People")
      let searchAll = el(app, "deck.filter.searchAll")
      XCTAssertTrue(searchAll.waitFor(timeout: 5), "deck.filter.searchAll missing")
      XCTAssertEqual(searchAll.label, "Search All Cards")
      assertQuietInk(app, "deck.filter.searchAll", palette)
      snapshot("deck-filter-search-empty", appearance: appearance)
      searchAll.tap()
      waitForRows(app, [Self.basics[2]])
      XCTAssertEqual(deckSearch(app).value as? String, "ephemeral", "search text not kept by Search All Cards")
      snapshot("deck-filter-search-all", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - AC 7

  /// AC 7: Stations on a deck without stations → "No Stations", "Show all cards to see the rest of your deck.",
  /// `deck.filter.showAll` "Show All" in quiet ink text; tapping it → All, outline glyph, every note listed.
  @MainActor
  func testDeckFilter_emptyTypeShowAll() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let palette = Palette.of(appearance)
      let app = launch(api: .mockNotes)
      openDeck(app)
      waitForRows(app, Self.all)
      let idleInk = glyphInk(app, palette)
      pick(app, "Stations")
      waitForRows(app, [])
      waitForLabel(el(app, "deck.message"), "No Stations")
      waitForLabel(el(app, "deck.detail"), "Show all cards to see the rest of your deck.")
      let showAll = el(app, "deck.filter.showAll")
      XCTAssertTrue(showAll.waitFor(timeout: 5), "deck.filter.showAll missing")
      XCTAssertEqual(showAll.label, "Show All")
      assertQuietInk(app, "deck.filter.showAll", palette)
      snapshot("deck-filter-empty", appearance: appearance)
      showAll.tap()
      waitForRows(app, Self.all)
      assertIdle(app, palette, idleInk: idleInk.ink, "after Show All")
      snapshot("deck-filter-show-all", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - AC 10

  /// AC 10: People, close the Cards sheet, open it again → All, outline glyph, every note. Also after a relaunch.
  @MainActor
  func testDeckFilter_resetWhenLeft() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let palette = Palette.of(appearance)
      let app = launch(api: .mockNotes)
      openDeck(app)
      waitForRows(app, Self.all)
      let idleInk = glyphInk(app, palette)
      pick(app, "People")
      waitForRows(app, [Self.person])

      swipeSheetDown(app, from: deckTitle(app))
      waitForAbsence(deckTitle(app), "deck sheet still open after swiping down")
      openDeck(app)
      waitForRows(app, Self.all)
      assertIdle(app, palette, idleInk: idleInk.ink, "after reopening the Cards sheet")
      snapshot("deck-filter-reopened", appearance: appearance)

      pick(app, "People")
      waitForRows(app, [Self.person])
      app.terminate()
      let relaunched = launch(api: .mockNotes)
      openDeck(relaunched)
      waitForRows(relaunched, Self.all)
      assertIdle(relaunched, palette, idleInk: idleInk.ink, "after a relaunch")
      relaunched.terminate()
    }
  }

  // MARK: - Helpers

  @MainActor
  private func openDeck(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let button = el(app, "study.deck")
    XCTAssertTrue(button.waitFor(timeout: 10), "study.deck missing", file: file, line: line)
    button.tap()
    waitForDeckTitle(app, file: file, line: line)
  }

  /// A row of the open filter menu, by label (the `deck.filter.<type>` ids are not exposed, see the class comment).
  @MainActor
  private func menuOption(_ app: XCUIApplication, _ title: String) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
  }

  @MainActor
  private func pick(_ app: XCUIApplication, _ title: String, file: StaticString = #filePath, line: UInt = #line) {
    let filter = el(app, "deck.filter")
    XCTAssertTrue(filter.waitFor(timeout: 5), "deck.filter missing", file: file, line: line)
    filter.tap()
    let option = menuOption(app, title)
    XCTAssertTrue(option.waitFor(timeout: 5), "menu option \(title) missing", file: file, line: line)
    option.tap()
    waitForAbsence(menuOption(app, "Stations"), "menu still open after picking \(title)", file: file, line: line)
  }

  /// Back on All: outline glyph (less than half the filled glyph's ink), checkmark on All.
  @MainActor
  private func assertIdle(_ app: XCUIApplication, _ palette: Palette, idleInk: Int, _ context: String,
                          file: StaticString = #filePath, line: UInt = #line) {
    var ink = 0
    _ = poll(timeout: 2) { ink = self.glyphInk(app, palette).ink; return ink < idleInk * 2 }
    XCTAssertLessThan(ink, idleInk * 2, "filled glyph \(context) (\(ink) vs \(idleInk) ink pixels)", file: file, line: line)
    el(app, "deck.filter").tap()
    let all = menuOption(app, "All")
    XCTAssertTrue(all.waitFor(timeout: 5), "menu did not open \(context)", file: file, line: line)
    XCTAssertTrue(all.isSelected, "checkmark not on All \(context)", file: file, line: line)
    all.tap()
    waitForAbsence(menuOption(app, "Stations"), "menu still open", file: file, line: line)
  }

  /// Ink-coloured and saturated (accent/blue) pixels inside the filter button's glyph area.
  @MainActor
  private func glyphInk(_ app: XCUIApplication, _ palette: Palette) -> (ink: Int, tinted: Int) {
    let f = el(app, "deck.filter").frame
    let glyph = f.insetBy(dx: f.width * 0.2, dy: f.height * 0.2)
    let samples = ColorProbe(screenOf: app).colors(in: glyph, step: 0.34)
    let ink = samples.filter { $0.isClose(to: palette.ink, tolerance: 40) }.count
    let tinted = samples.filter { max($0.r, $0.g, $0.b) - min($0.r, $0.g, $0.b) > 60 }.count
    return (ink, tinted)
  }

  /// The review's "quiet ink text": the empty-state button's text is ink, with no accent, blue or bordered fill.
  @MainActor
  private func assertQuietInk(_ app: XCUIApplication, _ id: String, _ palette: Palette,
                              file: StaticString = #filePath, line: UInt = #line) {
    assertNotTintedBlue(app, id, file: file, line: line)
    let f = el(app, id).frame
    let samples = ColorProbe(screenOf: app).colors(in: f, step: 0.34)
    let tinted = samples.filter { max($0.r, $0.g, $0.b) - min($0.r, $0.g, $0.b) > 60 }.count
    XCTAssertEqual(tinted, 0, "\(id): \(tinted) coloured pixels (accent / bordered fill?)", file: file, line: line)
    let ink = samples.filter { $0.isClose(to: palette.ink, tolerance: 30) }.count
    XCTAssertGreaterThan(ink, 20, "\(id): no ink text", file: file, line: line)
    print("QA \(id) frame=\(f) ink=\(ink) tinted=\(tinted)")
  }

  /// Note ids of the rows, top to bottom (sub-element ids like `.photo`, `.due` skipped).
  @MainActor
  private func rowIDs(_ app: XCUIApplication) -> [String] {
    guard let root = try? app.snapshot() else { return [] }
    var rows: [(String, CGFloat)] = []
    func walk(_ node: XCUIElementSnapshot) {
      let id = node.identifier
      if id.hasPrefix("deck.row."), id.dropFirst("deck.row.".count).count == 36, !node.frame.isEmpty,
         !rows.contains(where: { $0.0 == id }) {
        rows.append((id, node.frame.minY))
      }
      node.children.forEach(walk)
    }
    walk(root)
    return rows.sorted { $0.1 < $1.1 }.map { String($0.0.dropFirst("deck.row.".count)).uppercased() }
  }

  @MainActor
  private func waitForRows(_ app: XCUIApplication, _ expected: [String], timeout: TimeInterval = 10,
                           file: StaticString = #filePath, line: UInt = #line) {
    var ids: [String] = []
    _ = poll(timeout: timeout) {
      ids = self.rowIDs(app)
      return ids == expected.map { $0.uppercased() }
    }
    XCTAssertEqual(ids, expected.map { $0.uppercased() }, "deck rows", file: file, line: line)
  }
}
