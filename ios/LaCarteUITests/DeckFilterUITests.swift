import XCTest

/// Spec 045: filter the card list by type (iOS: system search scopes, amended 2026-12-05).
/// Mock = `LA_CARTE_API=mock-notes`: the person "Ada Example" / "runs the bakery" (…11, newest, listed first), then the
/// basics serendipity (…01), la carte (…02), ephemeral (…03). No stations (AC 7's empty state).
/// The scope segments expose no identifier (spec: match by label); their container is the system `scopeBar`.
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

  /// AC 1: toolbar is Settings · Add only, no scope bar before searching; tapping `deck.search` shows it under the field.
  /// AC 2: All, Questions, People, Stations left to right, All selected. AC 16: system segmented style, no accent fill.
  /// AC 3 + 4: People → the person only; keyboard dismissed → search, scope bar and People stay.
  /// AC 5: People + "bak" → the person; keyboard dismissed again → still filtered. AC 8: People + "ephemeral" →
  /// `No Results for "ephemeral"` / "in People" / Search All Cards; tapping it → All selected, text kept, ephemeral listed.
  @MainActor
  func testDeckFilter_scopesActiveSearch() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let palette = Palette.of(appearance)
      let app = launch(api: .mockNotes)
      openDeck(app)
      waitForRows(app, Self.all)

      // AC 1: Settings · Add only, no filter button, no scope bar yet.
      let gear = el(app, "deck.settings"), add = el(app, "deck.add")
      XCTAssertTrue(gear.waitFor(timeout: 5) && add.exists, "deck.settings / deck.add missing")
      XCTAssertLessThan(gear.frame.maxX, add.frame.minX + 1, "deck.settings not left of deck.add")
      XCTAssertFalse(el(app, "deck.filter").exists, "deck.filter still in the toolbar")
      XCTAssertEqual(deckTitle(app).buttons.count, 2, "toolbar is not Settings · Add only: \(deckTitle(app).buttons.debugDescription)")
      XCTAssertFalse(scopeBar(app).exists, "scope bar shown before the search is tapped")
      snapshot("deck-filter-idle", appearance: appearance)

      // AC 1 + 2 + 16: the scope bar under the field, in order, All selected, neutral.
      deckSearch(app).tap()
      XCTAssertTrue(scopeBar(app).waitFor(timeout: 5), "no scope bar after tapping the search field")
      let field = deckSearch(app).frame, bar = scopeBar(app).frame
      XCTAssertGreaterThanOrEqual(bar.minY, field.maxY - 1, "scope bar not under the search field: \(bar) vs \(field)")
      let segments = Self.options.map { segment(app, $0) }
      for (option, s) in zip(Self.options, segments) { XCTAssertTrue(s.exists, "segment \(option) missing") }
      let xs = segments.map(\.frame.minX)
      XCTAssertEqual(xs, xs.sorted(), "segments not in order All, Questions, People, Stations: \(xs)")
      assertSelected(app, "All", "at first")
      assertNeutral(app, palette, "idle")
      snapshot("deck-filter-menu", appearance: appearance)

      // AC 3 + 4: People, then dismiss the keyboard: search stays active, People stays selected.
      segment(app, "People").tap()
      waitForRows(app, [Self.person])
      assertSelected(app, "People", "after picking People")
      dismissKeyboard(app)
      XCTAssertTrue(scopeBar(app).exists, "scope bar gone after dismissing the keyboard")
      assertSelected(app, "People", "after dismissing the keyboard")
      waitForRows(app, [Self.person])
      assertNeutral(app, palette, "People selected")
      snapshot("deck-filter-active", appearance: appearance)

      // AC 5: People + "bak"; keyboard dismissed keeps the filter with a query.
      deckSearch(app).tap()
      deckSearch(app).typeText("bak")
      waitForRows(app, [Self.person])
      assertSelected(app, "People", "with \"bak\"")
      snapshot("deck-filter-search", appearance: appearance)
      dismissKeyboard(app)
      assertSelected(app, "People", "after dismissing the keyboard with \"bak\"")
      XCTAssertEqual(deckSearch(app).value as? String, "bak", "query lost when dismissing the keyboard")
      waitForRows(app, [Self.person])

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
      assertSelected(app, "All", "after Search All Cards")
      snapshot("deck-filter-search-all", appearance: appearance)
      // People can be picked again right after Search All Cards.
      segment(app, "People").tap()
      waitForRows(app, [], timeout: 5)
      waitForLabel(el(app, "deck.detail"), "in People")
      assertSelected(app, "People", "re-picked after Search All Cards")
      snapshot("deck-filter-search-all-repick", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - AC 7

  /// AC 7: Stations on a deck without stations → "No Stations", "Show all cards to see the rest of your deck.",
  /// `deck.filter.showAll` "Show All" in quiet ink text; tapping it → All selected, every note listed.
  @MainActor
  func testDeckFilter_emptyTypeShowAll() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let palette = Palette.of(appearance)
      let app = launch(api: .mockNotes)
      openDeck(app)
      waitForRows(app, Self.all)
      pick(app, "Stations")
      waitForRows(app, [])
      waitForLabel(el(app, "deck.message"), "No Stations")
      waitForLabel(el(app, "deck.detail"), "Show all cards to see the rest of your deck.")
      let showAll = el(app, "deck.filter.showAll")
      XCTAssertTrue(showAll.waitFor(timeout: 5), "deck.filter.showAll missing")
      XCTAssertEqual(showAll.label, "Show All")
      dismissKeyboard(app)
      assertQuietInk(app, "deck.filter.showAll", palette)
      snapshot("deck-filter-empty", appearance: appearance)
      showAll.tap()
      waitForRows(app, Self.all)
      assertSelected(app, "All", "after Show All")
      snapshot("deck-filter-show-all", appearance: appearance)
      // Stations can be picked again right after Show All.
      segment(app, "Stations").tap()
      waitForRows(app, [], timeout: 5)
      XCTAssertTrue(el(app, "deck.message").waitFor(timeout: 3), "re-picking Stations after Show All shows no \"No Stations\"")
      assertSelected(app, "Stations", "re-picked after Show All")
      snapshot("deck-filter-show-all-repick", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - AC 10, decision 11

  /// AC 10 / decision 11: People, then Close on the search → scope bar gone, the whole deck listed at once (no blank,
  /// no "No cards yet"); searching again starts on All. Also: People + a query, Close → whole deck, empty field.
  @MainActor
  func testDeckFilter_cancelResets() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockNotes)
      openDeck(app)
      waitForRows(app, Self.all)
      pick(app, "People")
      waitForRows(app, [Self.person])
      dismissKeyboard(app)
      closeSearch(app)
      assertNoBlankFlash(app, "after Close")
      waitForAbsence(scopeBar(app), "scope bar still shown after Close")
      waitForRows(app, Self.all)
      snapshot("deck-filter-cancelled", appearance: appearance)
      deckSearch(app).tap()
      XCTAssertTrue(scopeBar(app).waitFor(timeout: 5), "no scope bar on searching again")
      assertSelected(app, "All", "on searching again after Close")

      segment(app, "People").tap()
      deckSearch(app).typeText("bak")
      waitForRows(app, [Self.person])
      closeSearch(app)
      assertNoBlankFlash(app, "after Close with a query")
      waitForAbsence(scopeBar(app), "scope bar still shown after Close with a query")
      waitForRows(app, Self.all)
      let value = deckSearch(app).value as? String ?? ""
      XCTAssertTrue(value.isEmpty || value == "Search", "search text kept after Close: '\(value)'")
      app.terminate()
    }
  }

  /// AC 10: People, close the Cards sheet (search still active, keyboard down), open it again → All, every note.
  /// Also after a relaunch.
  @MainActor
  func testDeckFilter_resetWhenLeft() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockNotes)
      openDeck(app)
      waitForRows(app, Self.all)
      pick(app, "People")
      waitForRows(app, [Self.person])
      dismissKeyboard(app)

      swipeSheetDown(app, from: deckTitle(app))
      waitForAbsence(deckTitle(app), "deck sheet still open after swiping down")
      openDeck(app)
      waitForRows(app, Self.all)
      XCTAssertFalse(scopeBar(app).exists, "scope bar shown on reopening")
      deckSearch(app).tap()
      XCTAssertTrue(scopeBar(app).waitFor(timeout: 5), "no scope bar after reopening")
      assertSelected(app, "All", "after reopening the Cards sheet")
      snapshot("deck-filter-reopened", appearance: appearance)

      segment(app, "People").tap()
      waitForRows(app, [Self.person])
      app.terminate()
      let relaunched = launch(api: .mockNotes)
      openDeck(relaunched)
      waitForRows(relaunched, Self.all)
      deckSearch(relaunched).tap()
      XCTAssertTrue(scopeBar(relaunched).waitFor(timeout: 5), "no scope bar after a relaunch")
      assertSelected(relaunched, "All", "after a relaunch")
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

  /// The system scope bar under the search field (UIKit's own identifier).
  @MainActor
  private func scopeBar(_ app: XCUIApplication) -> XCUIElement {
    app.segmentedControls.matching(identifier: "scopeBar").firstMatch
  }

  /// A scope segment, by label (spec 045: segments expose no identifier).
  @MainActor
  private func segment(_ app: XCUIApplication, _ title: String) -> XCUIElement {
    scopeBar(app).buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
  }

  /// Taps the search field and picks a scope.
  @MainActor
  private func pick(_ app: XCUIApplication, _ title: String, file: StaticString = #filePath, line: UInt = #line) {
    deckSearch(app).tap()
    let option = segment(app, title)
    XCTAssertTrue(option.waitFor(timeout: 5), "segment \(title) missing", file: file, line: line)
    option.tap()
    _ = poll(timeout: 3) { option.isSelected }
  }

  /// Exactly `title` is the selected segment.
  @MainActor
  private func assertSelected(_ app: XCUIApplication, _ title: String, _ context: String,
                              file: StaticString = #filePath, line: UInt = #line) {
    _ = poll(timeout: 3) { self.segment(app, title).isSelected }
    let selected = Self.options.filter { segment(app, $0).isSelected }
    XCTAssertEqual(selected, [title], "selected segment \(context)", file: file, line: line)
  }

  /// An upward drag on the list drops the keyboard (`.scrollDismissesKeyboard(.immediately)`; search stays active). It
  /// starts 120 pt above the `keyboards` frame, clear of the suggestion strip drawn above it. Upward, because a downward
  /// swipe can hand over to the sheet and dismiss it (CI 47555815078: `app.swipeDown()` closed the Cards sheet).
  @MainActor
  private func dismissKeyboard(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let keyboard = app.keyboards.firstMatch
    guard keyboard.exists else { return }
    let window = app.windows.firstMatch
    let height = window.frame.height
    let startY = keyboard.frame.minY - 120, endY = max(startY - 200, height * 0.25)
    let point = { (y: CGFloat) in window.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: y / height)) }
    point(startY).press(forDuration: 0.05, thenDragTo: point(endY))
    XCTAssertTrue(poll(timeout: 3) { !app.keyboards.firstMatch.exists }, "keyboard still up", file: file, line: line)
    XCTAssertTrue(deckTitle(app).exists, "deck sheet closed while dismissing the keyboard", file: file, line: line)
  }

  /// The iOS 26 search bar's Close (x) button, beside the field.
  @MainActor
  private func closeSearch(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let close = deckTitle(app).buttons["Close"]
    XCTAssertTrue(close.waitFor(timeout: 5), "search Close button missing", file: file, line: line)
    close.tap()
  }

  /// Right after the search closes: the list is never empty and no message shows (decision 8, no blank flash).
  @MainActor
  private func assertNoBlankFlash(_ app: XCUIApplication, _ context: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
    let end = Date().addingTimeInterval(1.5)
    var samples: [Int] = []
    while Date() < end {
      samples.append(rowIDs(app).count)
      XCTAssertFalse(el(app, "deck.message").exists, "a message showed \(context)", file: file, line: line)
    }
    print("QA rows sampled \(context): \(samples)")
    XCTAssertFalse(samples.contains(0), "blank list \(context): \(samples)", file: file, line: line)
  }

  /// AC 16: the scope bar has no accent / blue fill (only greys and ink).
  @MainActor
  private func assertNeutral(_ app: XCUIApplication, _ palette: Palette, _ context: String,
                             file: StaticString = #filePath, line: UInt = #line) {
    let samples = ColorProbe(screenOf: app).colors(in: scopeBar(app).frame, step: 2)
    let tinted = samples.filter { max($0.r, $0.g, $0.b) - min($0.r, $0.g, $0.b) > 40 }.count
    let ink = samples.filter { $0.isClose(to: palette.ink, tolerance: 40) }.count
    print("QA scope bar \(context): \(samples.count) samples, tinted=\(tinted), ink=\(ink)")
    XCTAssertEqual(tinted, 0, "scope bar \(context): \(tinted) coloured (accent/blue) pixels", file: file, line: line)
    XCTAssertGreaterThan(ink, 20, "scope bar \(context): no ink labels", file: file, line: line)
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
