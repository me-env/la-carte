import XCTest

/// Spec 002: Deck list + add / edit card.
/// Mock deck = `LA_CARTE_API=mock`: serendipity (…01), la carte (…02), ephemeral (…03); all new: every row reads "New" (spec 028).
final class DeckUITests: XCTestCase {
  static let ids = (1...3).map { "00000000-0000-0000-0000-00000000000\($0)" }
  static let fixtures: [(front: String, back: String)] = [
    ("serendipity", "finding something good without looking for it"),
    ("la carte", "the menu — and the map"),
    ("ephemeral", "lasting a very short time"),
  ]

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - #1 list, #12 swipe-down close

  /// #1: `study.deck` → "Cards", one row per card in API order, due/state meta line, front + back preview,
  /// styled like ref 04 (surface rows, radius 12, 8pt gap, no separators, background behind). #12: swipe down closes.
  @MainActor
  func testDeck_openFromStudy() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    openDeck(app)
    waitForRows(app, Self.ids)
    for (i, id) in Self.ids.enumerated() {
      assertRow(app, id, front: Self.fixtures[i].front, back: Self.fixtures[i].back, due: "New", state: nil)
    }
    assertDeckChrome(app)
    assertRowSpacing(app)
    assertDeckColors(app, appearance: .light)
    snapshot("deck", appearance: .light)

    // #12: swipe down closes the sheet, back to study.
    swipeSheetDown(app, from: deckTitle(app))
    waitForAbsence(deckTitle(app), "deck sheet still open after swiping down")
    waitForLabel(el(app, "study.front"), Self.fixtures[0].front)
  }

  /// #1 against API-shaped data: rows keep the API order (newest first), "In 3 days" / "New" (spec 028),
  /// long text on one line each; the live client asks for `limit=500`.
  @MainActor
  func testDeck_rowsFromAPI() throws {
    XCUIDevice.shared.appearance = .light
    let now = Date()
    let long = "a very long front that would never fit on a single line of an iPhone list row at all"
    let deck = StubDeck([
      .init(id: "aaaaaaaa-0000-0000-0000-000000000001", front: "gratitude", back: "thank you", state: "review",
            due: now.addingTimeInterval(3 * 86_400 + 3_600), createdAt: now.addingTimeInterval(-7_200)),
      .init(id: "aaaaaaaa-0000-0000-0000-000000000002", front: long, back: long + " (back)",
            createdAt: now.addingTimeInterval(-3_600)),
    ])
    let server = StubAPIServer(handler: deck.handle)
    try server.start()
    let app = launch(api: .live(server.url))
    openDeck(app)
    let newest = "aaaaaaaa-0000-0000-0000-000000000002", older = "aaaaaaaa-0000-0000-0000-000000000001"
    waitForRows(app, [newest, older])
    assertRow(app, older, front: "gratitude", back: "thank you", due: Self.inDaysLabel(now.addingTimeInterval(3 * 86_400 + 3_600)),
              state: nil)
    assertRow(app, newest, front: long, back: long + " (back)", due: "New", state: nil)
    // 1 line each: the long row is as tall as the short one.
    XCTAssertEqual(row(app, newest).frame.height, row(app, older).frame.height, accuracy: 1,
                   "long text row is taller than a short one: front/back not limited to 1 line")
    snapshot("deck-api-rows", appearance: .light)
    // Spec 014c #1: the deck lists notes.
    let lists = server.requests.filter { StubDeck.route($0.path) == "/notes" && $0.method == "GET" }
    XCTAssertFalse(lists.isEmpty, "no GET /notes")
    for r in lists {
      XCTAssertEqual(StubDeck.queryItems(r.path)["limit"], "500", "GET /notes without limit=500: \(r.path)")
    }
    server.stop()
  }

  // MARK: - #2 search

  /// #2 + 009a #3: the system search field ("Search" prompt) filters: "ser" leaves only serendipity; its clear button
  /// brings all three back. (Debounce / query logic: DeckFeatureTests.searchIsDebouncedAndClearingShowsEveryCard.)
  @MainActor
  func testDeck_search() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    openDeck(app)
    waitForRows(app, Self.ids)
    let search = deckSearch(app)
    XCTAssertEqual(search.placeholderValue, "Search", "search prompt")
    replaceText(search, with: "ser")  // waits for focus, checks the field reads "ser"
    waitForRows(app, [Self.ids[0]])
    snapshot("deck-search", appearance: .light)
    // The field's own clear button ("Clear text" in English), not delete keystrokes (flaky on CI).
    let named = search.buttons["Clear text"]
    XCTAssertTrue(poll(timeout: 3) { named.exists || search.buttons.firstMatch.exists },
                  "no clear button in the search field")
    (named.exists ? named : search.buttons.firstMatch).tap()
    waitForRows(app, Self.ids)
    snapshot("deck-search-cleared", appearance: .light)
  }

  /// Bug search-clear: clearing a no-match search flashed "No cards yet" until the reload landed. The stub holds
  /// every unfiltered `GET /notes` after the first load, so a list that waits for the reload shows nothing for as
  /// long as the hold lasts: the rows must be back at once and `deck.message` must never appear while it's held.
  @MainActor
  func testDeck_clearNoMatchSearchShowsDeckAtOnce() throws {
    let now = Date()
    let cards = Self.fixtures.enumerated().map { i, f in
      StubDeck.Card(id: "bbbbbbbb-0000-0000-0000-00000000000\(i + 1)", front: f.front, back: f.back,
                    createdAt: now.addingTimeInterval(-Double(i) * 60))
    }
    let ids = cards.map(\.id)
    let deck = StubDeck(cards)
    let hold = DispatchGroup()
    let holding = HoldFlag()
    let server = StubAPIServer { request in
      var response = deck.handle(request)
      if request.method == "GET", StubDeck.route(request.path) == "/notes",
         (StubDeck.queryItems(request.path)["query"] ?? "").isEmpty, holding.on {
        response.hold = hold
      }
      return response
    }
    try server.start()
    var held = false
    defer {
      if held { hold.leave() }  // a failed assertion must not leave a request hanging
      server.stop()
    }
    func unfilteredLoads() -> Int {
      server.requests.filter {
        $0.method == "GET" && StubDeck.route($0.path) == "/notes" && (StubDeck.queryItems($0.path)["query"] ?? "").isEmpty
      }.count
    }

    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .live(server.url))
      openDeck(app)
      waitForRows(app, ids)
      let message = el(app, "deck.message")

      // No-match query: the system search state, no rows, no "No cards yet".
      hold.enter()
      held = true
      holding.on = true
      let search = deckSearch(app)
      replaceText(search, with: "zzz")
      waitForRows(app, [])
      let noMatches = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'zzz'")).firstMatch
      XCTAssertTrue(noMatches.waitFor(timeout: 5), "no ContentUnavailableView.search title mentioning the query")
      XCTAssertFalse(message.exists, "deck.message shown for a no-match search: '\(message.label)'")
      snapshot("deck-search-no-matches", appearance: appearance)

      // Clear while the unfiltered reload is held: the loaded deck is back right away.
      let loadsBefore = unfilteredLoads()
      let named = search.buttons["Clear text"]
      XCTAssertTrue(poll(timeout: 3) { named.exists || search.buttons.firstMatch.exists },
                    "no clear button in the search field")
      (named.exists ? named : search.buttons.firstMatch).tap()
      waitForRows(app, ids, timeout: 1.5)
      XCTAssertFalse(message.exists, "deck.message on screen right after clearing: '\(message.label)'")
      snapshot("deck-search-cleared-reload-held", appearance: appearance)
      XCTAssertTrue(poll(timeout: 5) { unfilteredLoads() > loadsBefore }, "clearing sent no unfiltered GET /notes")
      // Spec 058 AC 11: one request for the clear (after the 0.3 s debounce), not one per binding.
      Thread.sleep(forTimeInterval: 1)
      XCTAssertEqual(unfilteredLoads() - loadsBefore, 1, "unfiltered GET /notes sent for one clear")
      // For 2 s with the reload still held: rows stay, the empty-deck message never shows.
      let until = Date().addingTimeInterval(2)
      while Date() < until {
        XCTAssertFalse(message.exists, "deck.message appeared while the reload was held: '\(message.label)'")
        XCTAssertEqual(rowIDs(app), ids.map { $0.uppercased() }, "rows changed while the reload was held")
      }

      // Release the reload: same rows, still no message.
      holding.on = false
      hold.leave()
      held = false
      waitForRows(app, ids)
      XCTAssertFalse(message.exists, "deck.message after the reload landed: '\(message.label)'")
      snapshot("deck-search-cleared-reload-done", appearance: appearance)
      app.terminate()
    }
  }

  /// Bug search-clear, counterpart: on a truly empty deck, clearing a no-match search still ends on "No cards yet".
  @MainActor
  func testDeck_clearNoMatchSearchOnEmptyDeck() throws {
    let server = StubAPIServer(handler: StubDeck([]).handle)
    try server.start()
    defer { server.stop() }
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .live(server.url))
      openDeck(app)
      let message = el(app, "deck.message")
      waitForLabel(message, "No cards yet")
      let search = deckSearch(app)
      replaceText(search, with: "zzz")
      let noMatches = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'zzz'")).firstMatch
      XCTAssertTrue(noMatches.waitFor(timeout: 5), "no ContentUnavailableView.search title mentioning the query")
      let named = search.buttons["Clear text"]
      XCTAssertTrue(poll(timeout: 3) { named.exists || search.buttons.firstMatch.exists },
                    "no clear button in the search field")
      (named.exists ? named : search.buttons.firstMatch).tap()
      waitForLabel(message, "No cards yet")
      waitForRows(app, [])
      snapshot("deck-empty-search-cleared", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - #3 messages

  /// #3: empty deck → "No cards yet".
  @MainActor
  func testDeck_emptyDeck() throws {
    let deck = StubDeck([])
    let server = StubAPIServer(handler: deck.handle)
    try server.start()
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(server.url))
    openDeck(app)
    waitForLabel(el(app, "deck.message"), "No cards yet")
    waitForRows(app, [])
    snapshot("deck-empty", appearance: .light)
    server.stop()
  }

  /// #3: failed load → "Can't reach your deck".
  @MainActor
  func testDeck_loadFailed() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(unreachableAPIURL))
    waitForLabel(el(app, "study.message"), "Can't reach your deck", timeout: 20)
    openDeck(app)
    waitForLabel(el(app, "deck.message"), "Can't reach your deck", timeout: 20)
    waitForRows(app, [])
    XCTAssertFalse(el(app, "deck.loading").exists, "spinner over the offline message (spec 058 AC 5)")
    snapshot("deck-offline", appearance: .light)
  }

  /// Offline Deck shows `deck.retry`; tapping it reloads once the stub is back up.
  @MainActor
  func testDeck_offlineThenRetry() throws {
    XCUIDevice.shared.appearance = .light
    let server = StubAPIServer { request in
      if request.path.hasPrefix("/notes") || request.path.hasPrefix("/cards") { return .init(body: "[]") }
      return .init(status: 404, body: "{}")
    }
    try server.start()
    server.stop()
    let app = launch(api: .live(server.url))
    openDeck(app)
    waitForLabel(el(app, "deck.message"), "Can't reach your deck", timeout: 20)
    XCTAssertTrue(el(app, "deck.retry").waitFor(timeout: 5), "deck.retry missing offline")
    XCTAssertFalse(el(app, "deck.loading").exists, "spinner over the offline message (spec 058 AC 5)")
    snapshot("deck-offline-retry", appearance: .light)
    try server.start()
    el(app, "deck.retry").tap()
    waitForLabel(el(app, "deck.message"), "No cards yet", timeout: 10)
    XCTAssertFalse(el(app, "deck.retry").exists, "deck.retry still shown after reload")
    server.stop()
  }

  // MARK: - #4 swipe to delete

  /// #4: swipe left reveals "Delete"; confirming removes the row immediately; it stays gone on reopen.
  @MainActor
  func testDeck_swipeToDelete() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    openDeck(app)
    waitForRows(app, Self.ids)
    row(app, Self.ids[1]).swipeLeft()
    let delete = deleteAction(app, Self.ids[1])
    XCTAssertTrue(delete.waitFor(timeout: 3), "no deck.row.<id>.delete after swiping left")
    XCTAssertEqual(delete.label, "Delete")
    assertSystemRed(app, delete)
    snapshot("deck-swipe", appearance: .light)
    delete.tap()
    waitForRows(app, [Self.ids[0], Self.ids[2]], timeout: 1.5)
    swipeSheetDown(app, from: deckTitle(app))
    waitForAbsence(deckTitle(app))
    openDeck(app)
    waitForRows(app, [Self.ids[0], Self.ids[2]])
  }

  // MARK: - #5 edit

  /// #5: tapping a row → "Edit card" prefilled; changing the back + save → dismissed, row shows the new back.
  @MainActor
  func testDeck_editRow() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    openDeck(app)
    waitForRows(app, Self.ids)
    row(app, Self.ids[2]).tap()
    waitForSheet(app, "Edit card")
    XCTAssertEqual(fieldText(app, "editor.front"), Self.fixtures[2].front)
    XCTAssertEqual(fieldText(app, "editor.back"), Self.fixtures[2].back)
    assertEditorChrome(app)
    snapshot("editor-edit", appearance: .light)
    replaceText(app, "editor.back", with: "short-lived")
    XCTAssertTrue(el(app, "editor.save").isEnabled)
    el(app, "editor.save").tap()
    waitForAbsence(editorBar(app), "editor still open after saving")
    waitUntil("row shows the new back") { self.rowText(app, Self.ids[2], "short-lived").exists }
    XCTAssertFalse(rowText(app, Self.ids[2], Self.fixtures[2].back).exists, "old back still shown")
    waitForRows(app, Self.ids)  // replaced in place
    snapshot("deck-after-edit", appearance: .light)
  }

  // MARK: - #6 add from deck, #8 save disabled

  /// #6: `deck.add` → "New card", empty fields, front focused; #8 save disabled while a field is empty
  /// (after trimming); saving puts the new row at the top.
  @MainActor
  func testDeck_addFromDeck() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    openDeck(app)
    waitForRows(app, Self.ids)
    el(app, "deck.add").tap()
    assertNewCardEditor(app)
    snapshot("editor-new", appearance: .light)
    keepOnlyFrontToBack(app)
    replaceText(app, "editor.front", with: "feline")
    XCTAssertFalse(el(app, "editor.save").isEnabled, "editor.save enabled with an empty back")
    replaceText(app, "editor.back", with: "   ")
    XCTAssertFalse(el(app, "editor.save").isEnabled, "editor.save enabled with a whitespace-only back")
    replaceText(app, "editor.back", with: "cat")
    XCTAssertTrue(el(app, "editor.save").isEnabled, "editor.save disabled with front + back filled")
    snapshot("editor-filled", appearance: .light)
    el(app, "editor.save").tap()
    waitForAbsence(editorBar(app), "editor still open after saving")
    waitUntil("new row at the top") { self.rowIDs(app).count == 4 }
    let top = rowIDs(app)[0]
    XCTAssertFalse(Self.ids.contains(top), "new card is not the top row: \(rowIDs(app))")
    assertRow(app, top, front: "feline", back: "cat", due: "New", state: nil)
    XCTAssertEqual(Array(rowIDs(app).dropFirst()), Self.ids)
    snapshot("deck-after-add", appearance: .light)
  }

  // MARK: - #7 add from study

  /// #7: `study.add` over a caught-up study → "New card", front focused; saving dismisses and study shows it.
  @MainActor
  func testStudy_addWhenCaughtUp() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    for card in Self.fixtures {
      waitForLabel(el(app, "study.front"), card.front)
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 3))
      el(app, "study.rate.good").tap()
    }
    waitForLabel(el(app, "study.message"), "All caught up")
    el(app, "study.add").tap()
    assertNewCardEditor(app)
    keepOnlyFrontToBack(app)
    replaceText(app, "editor.front", with: "feline")
    replaceText(app, "editor.back", with: "cat")
    el(app, "editor.save").tap()
    waitForAbsence(editorBar(app), "editor still open after saving")
    waitForLabel(el(app, "study.front"), "feline")
    waitForCounter(app, "1 new")
    snapshot("study-after-add", appearance: .light)
  }

  // MARK: - #11 study refresh

  /// #11: deleting the current study card in the deck → study shows the next card once the deck is closed;
  /// editing / adding in the deck are picked up too.
  @MainActor
  func testDeck_changesRefreshStudy() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    waitForLabel(el(app, "study.front"), Self.fixtures[0].front)
    waitForCounter(app, "3 new")

    // Delete the current card.
    openDeck(app)
    waitForRows(app, Self.ids)
    swipeAndDelete(app, Self.ids[0])
    waitForRows(app, Array(Self.ids.dropFirst()))
    swipeSheetDown(app, from: deckTitle(app))
    waitForAbsence(deckTitle(app))
    waitForLabel(el(app, "study.front"), Self.fixtures[1].front)
    waitForCounter(app, "2 new")
    snapshot("study-after-delete", appearance: .light)

    // Edit the (new) current card's front.
    openDeck(app)
    waitForRows(app, Array(Self.ids.dropFirst()))
    row(app, Self.ids[1]).tap()
    waitForSheet(app, "Edit card")
    replaceText(app, "editor.front", with: "la carta")
    el(app, "editor.save").tap()
    waitForAbsence(editorBar(app))
    swipeSheetDown(app, from: deckTitle(app))
    waitForAbsence(deckTitle(app))
    waitForLabel(el(app, "study.front"), "la carta")

    // Add from the deck.
    openDeck(app)
    el(app, "deck.add").tap()
    assertNewCardEditor(app)
    keepOnlyFrontToBack(app)
    replaceText(app, "editor.front", with: "feline")
    replaceText(app, "editor.back", with: "cat")
    el(app, "editor.save").tap()
    waitForAbsence(editorBar(app))
    swipeSheetDown(app, from: deckTitle(app))
    waitForAbsence(deckTitle(app))
    waitForCounter(app, "3 new")
  }

  // MARK: - #13 live API

  /// #13: scripts/e2e.sh (seeded greeting/gratitude). Add "feline"/"cat" from study → in the deck at the top;
  /// swipe-delete it → gone after reopening the deck, and gone from the API.
  @MainActor
  func testDeck_addFromStudyThenDelete_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_API_URL not set — run scripts/e2e.sh")
    }
    addTeardownBlock { [self] in try? self.deleteLiveCards(url, front: "feline") }
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    XCTAssertTrue(el(app, "study.front").waitFor(timeout: 10) || el(app, "study.message").exists)
    el(app, "study.add").tap()
    // CI runners are slow to present the sheet and focus the field: wait generously, tap the field if focus never comes.
    XCTAssertTrue(editorBar(app).waitFor(timeout: 15), "editor sheet missing")
    let front = el(app, "editor.front")
    XCTAssertTrue(front.waitFor(timeout: 15), "editor.front missing")
    if !poll(timeout: 10, { self.hasFocus(front) || app.keyboards.firstMatch.exists }) || !hasFocus(front) {
      front.tap()
      waitUntil("editor.front focused after tapping it") { self.hasFocus(front) }
    }
    keepOnlyFrontToBack(app)
    replaceText(app, "editor.front", with: "feline")
    replaceText(app, "editor.back", with: "cat")
    el(app, "editor.save").tap()
    waitForAbsence(editorBar(app), timeout: 10, "editor still open after saving")

    openDeck(app)
    waitUntil("3 rows in the live deck") { self.rowIDs(app).count == 3 }
    let felineID = rowIDs(app)[0]
    assertRow(app, felineID, front: "feline", back: "cat", due: "New", state: nil)
    snapshot("deck-live", appearance: .light)
    XCTAssertTrue(try liveCards(url).contains { $0["front"] as? String == "feline" }, "feline not in the API")

    swipeAndDelete(app, felineID)
    waitForAbsence(row(app, felineID), "feline row still shown after delete")
    // On CI the synthesized drag right after the delete moved the sheet halfway and it sprang back (recording):
    // swipe once more if it's still up. Dismissal by swipe is checked in testDeck_openFromStudy.
    swipeSheetDown(app, from: deckTitle(app))
    if !poll(timeout: 3, { !self.deckTitle(app).exists }) { swipeSheetDown(app, from: deckTitle(app)) }
    waitForAbsence(deckTitle(app))
    openDeck(app)
    waitUntil("2 rows after reopening") { self.rowIDs(app).count == 2 }
    XCTAssertFalse(row(app, felineID).exists, "feline row back after reopening the deck")
    snapshot("deck-live-after-delete", appearance: .light)
    XCTAssertFalse(try liveCards(url).contains { $0["front"] as? String == "feline" }, "feline still in the API")
  }

  // MARK: - Spec 009a: native deck

  /// (theme argument, device appearance, palette, screenshot suffix): light, dark, forest. Only for checks whose
  /// colours differ per look.
  static let looks: [(theme: String, appearance: XCUIDevice.Appearance, palette: Palette, name: String)] = [
    ("system", .light, .light, ""), ("system", .dark, .dark, ""), ("forest", .light, .forest, "-forest"),
  ]

  /// 009a #1: a large "Cards" navigation title on the left that collapses to an inline, centered title when the
  /// list scrolls.
  @MainActor
  func testDeck_largeTitleCollapsesOnScroll() throws {
    let base = Date(timeIntervalSince1970: 1_767_225_600)
    let deck = StubDeck((1...24).map { i in
      .init(id: String(format: "bbbbbbbb-0000-0000-0000-%012d", i), front: "word \(i)", back: "answer \(i)",
            createdAt: base.addingTimeInterval(-Double(i) * 60))
    })
    let server = StubAPIServer(handler: deck.handle)
    try server.start()
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(server.url))
    openDeck(app)
    waitUntil("rows loaded") { self.rowIDs(app).count >= 5 }
    let window = app.windows.firstMatch.frame
    let large = deckTitleText(app).frame
    XCTAssertLessThan(large.minX, 30, "large title not on the left: \(large)")
    XCTAssertGreaterThanOrEqual(large.height, 34, "title not large before scrolling: \(large)")
    snapshot("deck-large-title", appearance: .light)
    let start = row(app, rowIDs(app)[2]).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    start.press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
    waitUntil("title collapsed to inline") {
      let f = self.deckTitleText(app).frame
      return f.height < 30 && abs(f.midX - window.midX) < 20
    }
    XCTAssertTrue(deckTitle(app).exists, "navigation bar gone after scrolling")
    snapshot("deck-collapsed", appearance: .light)
    server.stop()
  }

  /// 009a #2: `deck.settings` (gearshape) and `deck.add` (plus) are toolbar buttons tinted ink, never pink; they open
  /// Settings and the "New card" editor. Light, dark, forest (the tint differs per look).
  @MainActor
  func testDeck_toolbarButtons() {
    for look in Self.looks {
      XCUIDevice.shared.appearance = look.appearance
      let app = launch(api: .mock, theme: look.theme)
      openDeck(app)
      waitForRows(app, Self.ids)
      assertDeckChrome(app)
      let ink = look.palette.ink
      let probe = ColorProbe(screenOf: app)
      for id in ["deck.settings", "deck.add"] {
        let f = el(app, id).frame
        XCTAssertTrue(pinkPoints(probe, in: f, theme: look.theme, appearance: look.appearance).isEmpty, "\(id) is pink")
        let glyph = inkiest(probe, in: f.insetBy(dx: f.width * 0.25, dy: f.height * 0.25), ink: ink)
        XCTAssertLessThan(glyph, 60, "\(id) glyph not ink \(ink) (closest distance \(glyph))")
      }
      if look.theme == "system", look.appearance == .light {  // navigation: once is enough
        el(app, "deck.settings").tap()
        waitForSheet(app, "Settings", timeout: 5)
        snapshot("deck-settings-open", appearance: .light)
        el(app, "settings.close").tap()
        waitForAbsence(sheetBar(app, "Settings"))
        el(app, "deck.add").tap()
        waitForSheet(app, "New card")
        el(app, "editor.close").tap()
        waitForAbsence(editorBar(app))
      }
      app.terminate()
    }
  }

  /// 009a #4: no matches → the system search empty state (`ContentUnavailableView.search`).
  @MainActor
  func testDeck_noMatchesSystemSearchState() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    openDeck(app)
    waitForRows(app, Self.ids)
    deckSearch(app).tap()
    deckSearch(app).typeText("zzz")
    waitForRows(app, [])
    // The system view has no identifier of ours: its title is "No Results for “zzz”".
    let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'zzz'")).firstMatch
    XCTAssertTrue(title.waitFor(timeout: 5), "no ContentUnavailableView.search title mentioning the query")
    snapshot("deck-no-matches", appearance: .light)
  }

  /// 009a #5: "No cards yet" / "Can't reach your deck" are ContentUnavailableViews, also in forest.
  @MainActor
  func testDeck_messagesForest() throws {
    XCUIDevice.shared.appearance = .light
    let deck = StubDeck([])
    let server = StubAPIServer(handler: deck.handle)
    try server.start()
    var app = launch(api: .live(server.url), theme: "forest")
    openDeck(app)
    waitForLabel(el(app, "deck.message"), "No cards yet")
    snapshot("deck-empty-forest", appearance: .light)
    app.terminate()
    server.stop()
    app = launch(api: .live(unreachableAPIURL), theme: "forest")
    openDeck(app)
    waitForLabel(el(app, "deck.message"), "Can't reach your deck", timeout: 20)
    snapshot("deck-offline-forest", appearance: .light)
  }

  /// 009a #6: long-press → "Edit" (`deck.row.<id>.edit`) opens the editor for that card, "Delete"
  /// (`deck.row.<id>.contextDelete`) removes the row.
  @MainActor
  func testDeck_contextMenu() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    openDeck(app)
    waitForRows(app, Self.ids)
    row(app, Self.ids[2]).press(forDuration: 1)
    let edit = el(app, "deck.row.\(Self.ids[2].uppercased()).edit")
    let delete = el(app, "deck.row.\(Self.ids[2].uppercased()).contextDelete")
    XCTAssertTrue(edit.waitFor(timeout: 3), "no deck.row.<id>.edit after a long press")
    XCTAssertTrue(delete.exists, "no deck.row.<id>.contextDelete after a long press")
    XCTAssertEqual(edit.label, "Edit")
    XCTAssertEqual(delete.label, "Delete")
    XCTAssertLessThan(edit.frame.midY, delete.frame.midY, "Edit not above Delete")
    snapshot("deck-context-menu", appearance: .light)
    edit.tap()
    waitForSheet(app, "Edit card")
    XCTAssertEqual(fieldText(app, "editor.front"), Self.fixtures[2].front)
    el(app, "editor.close").tap()
    waitForAbsence(editorBar(app))

    row(app, Self.ids[1]).press(forDuration: 1)
    let delete1 = el(app, "deck.row.\(Self.ids[1].uppercased()).contextDelete")
    XCTAssertTrue(delete1.waitFor(timeout: 3), "no contextDelete on the second long press")
    delete1.tap()
    waitForRows(app, [Self.ids[0], Self.ids[2]], timeout: 3)
  }

  /// 009a #8 + design-system accent rule: with the search field focused and text typed, pink shows only inside the
  /// search field (cursor); toolbar, rows and the system Cancel button stay un-pinked. Light, dark, forest.
  @MainActor
  func testDeck_searchAccentOnly() {
    for look in Self.looks {
      XCUIDevice.shared.appearance = look.appearance
      let app = launch(api: .mock, theme: look.theme)
      openDeck(app)
      waitForRows(app, Self.ids)
      let search = deckSearch(app)
      // Waits for focus and checks the field reads "ser": typing right after the tap left "s" on CI (rows 1 and 3).
      replaceText(search, with: "ser")
      waitForRows(app, [Self.ids[0]])
      // The cursor blinks (~0.5 s on, ~0.5 s off): one screenshot can land in the off phase (seen on CI, iOS 26).
      // Capture frames back to back over ~1.2 s first (no pixel work in between, so the sampling stays dense),
      // then pass if any frame shows the accent inside the field, and that frame shows it nowhere else.
      let field = search.frame, window = app.windows.firstMatch.frame
      var frames: [CGImage] = []
      let end = Date().addingTimeInterval(1.2)
      repeat {
        frames.append(XCUIScreen.main.screenshot().image.cgImage!)
        Thread.sleep(forTimeInterval: 0.05)
      } while Date() < end
      snapshot("deck-search-focused\(look.name)", appearance: look.appearance)
      // Scan only the field per frame (cheap); then the whole screen of the frame that shows the cursor.
      let probes = frames.map { ColorProbe($0, pointWidth: window.width) }
      let lit = probes.first { !pinkPoints($0, in: field, theme: look.theme, appearance: look.appearance).isEmpty }
      XCTAssertNotNil(lit, "search cursor is not Theme.accent (no pink inside \(field) in \(frames.count) frames over 1.2 s)")
      let pink = pinkPoints(lit ?? probes[0], in: window, theme: look.theme, appearance: look.appearance)
      let outside = pink.filter { !field.insetBy(dx: -2, dy: -2).contains($0) }
      if let box = outside.first.map({ p in outside.reduce(CGRect(origin: p, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) } }) {
        XCTFail("pink outside the search field (\(outside.count) pt) in \(box), look \(look.theme)/\(look.appearance)")
      }
      app.terminate()
    }
  }

  // MARK: 009a pixel helpers

  /// Points (1pt grid) whose color is `Theme.accent` (#B8325A light, #ED6E8C dark/forest) within 45 per channel.
  @MainActor
  private func pinkPoints(_ probe: ColorProbe, in rect: CGRect, theme: String,
                          appearance: XCUIDevice.Appearance) -> [CGPoint] {
    let accent = (theme == "forest" || appearance == .dark) ? RGB(237, 110, 140) : RGB(184, 50, 90)
    var out: [CGPoint] = []
    var y = rect.minY.rounded(.up)
    while y < rect.maxY {
      var x = rect.minX.rounded(.up)
      while x < rect.maxX {
        for dx in [0.0, 0.34, 0.67] {  // the cursor is ~2pt wide: sample at sub-point steps horizontally
          let c = probe.color(at: CGPoint(x: x + dx, y: y))
          if c.isClose(to: accent, tolerance: 44), c.r > c.g + 60 {
            out.append(CGPoint(x: x, y: y)); break
          }
        }
        x += 1
      }
      y += 1
    }
    return out
  }

  /// Smallest max-channel distance to `ink` among the points of `rect`.
  @MainActor
  private func inkiest(_ probe: ColorProbe, in rect: CGRect, ink: RGB) -> Int {
    probe.colors(in: rect, step: 0.34).map { max(abs($0.r - ink.r), abs($0.g - ink.g), abs($0.b - ink.b)) }.min() ?? 255
  }

  // MARK: - Helpers

  @MainActor
  private func openDeck(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let button = el(app, "study.deck")
    XCTAssertTrue(button.waitFor(timeout: 10), "study.deck missing", file: file, line: line)
    button.tap()
    waitForDeckTitle(app, file: file, line: line)
  }

  @MainActor
  private func row(_ app: XCUIApplication, _ id: String) -> XCUIElement { el(app, "deck.row.\(id.uppercased())") }

  /// The swipe action `deck.row.<id>.delete` (spec 002 #4, as changed by 003).
  @MainActor
  private func deleteAction(_ app: XCUIApplication, _ id: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier ==[c] %@", "deck.row.\(id).delete")).firstMatch
  }

  @MainActor
  private func swipeAndDelete(_ app: XCUIApplication, _ id: String, file: StaticString = #filePath, line: UInt = #line) {
    row(app, id).swipeLeft()
    let delete = deleteAction(app, id)
    XCTAssertTrue(delete.waitFor(timeout: 3), "no deck.row.\(id).delete after swiping left", file: file, line: line)
    delete.tap()
  }

  /// The swipe action is filled with the system destructive red (not ink, not a token).
  @MainActor
  private func assertSystemRed(_ app: XCUIApplication, _ action: XCUIElement,
                               file: StaticString = #filePath, line: UInt = #line) {
    let f = action.frame
    let c = ColorProbe(screenOf: app).color(at: CGPoint(x: f.midX, y: f.minY + f.height * 0.2))
    XCTAssertTrue(c.r > 200 && c.g < 110 && c.b < 110, "Delete action fill \(c) at \(f) is not system red",
                  file: file, line: line)
  }

  @MainActor
  private func rowText(_ app: XCUIApplication, _ id: String, _ text: String) -> XCUIElement {
    row(app, id).staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
  }

  /// Card ids (uppercase, as Swift prints UUIDs) of the rows, top to bottom, from one atomic hierarchy snapshot.
  @MainActor
  private func rowIDs(_ app: XCUIApplication) -> [String] {
    guard let root = try? app.snapshot() else { return [] }
    var rows: [(String, CGFloat)] = []
    func walk(_ node: XCUIElementSnapshot) {
      let id = node.identifier
      if id.hasPrefix("deck.row."), !id.hasSuffix(".due"), !id.hasSuffix(".state"), !id.lowercased().hasSuffix(".delete"), !id.hasSuffix(".edit"), !id.lowercased().hasSuffix(".contextdelete"), !id.hasSuffix(".photo"), !node.frame.isEmpty,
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

  @MainActor
  private func waitUntil(_ what: String, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line,
                         _ condition: () -> Bool) {
    XCTAssertTrue(poll(timeout: timeout, condition), "timed out waiting for: \(what)", file: file, line: line)
  }

  /// Text of an editor field, or "" when it only shows its placeholder.
  @MainActor
  private func fieldText(_ app: XCUIApplication, _ id: String) -> String {
    let value = el(app, id).value as? String ?? ""
    return Self.editorPlaceholders.contains(value) ? "" : value
  }

  private static let editorPlaceholders = ["Word or question", "Answer", "Front", "Back"]

  /// Types through a focus-checked step: never relies on the new-card auto-focus surviving (on a cold CI simulator
  /// the keyboard can drop first responder seconds after the focus assertion passed).
  @MainActor
  private func replaceText(_ app: XCUIApplication, _ id: String, with text: String,
                           file: StaticString = #filePath, line: UInt = #line) {
    replaceText(el(app, id), with: text, placeholders: Self.editorPlaceholders, file: file, line: line)
  }

  /// Spec 027: a new basic note starts with both directions; tests that expect one card uncheck back → front
  /// (also AC 3 end to end: back-front off, front-back still on).
  @MainActor
  private func keepOnlyFrontToBack(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let frontBack = el(app, "editor.direction.front-back"), backFront = el(app, "editor.direction.back-front")
    XCTAssertTrue(backFront.waitFor(timeout: 5), "editor.direction.back-front missing", file: file, line: line)
    scrollIntoView(app, backFront)
    XCTAssertTrue(backFront.isSelected, "spec 027: back-front not on by default", file: file, line: line)
    backFront.tap()
    XCTAssertTrue(poll(timeout: 3) { !backFront.isSelected }, "back-front still on after tapping it", file: file, line: line)
    XCTAssertTrue(frontBack.isSelected, "front-back off after unchecking back-front", file: file, line: line)
  }

  @MainActor
  private func assertNewCardEditor(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    waitForSheet(app, "New card", file: file, line: line)
    XCTAssertEqual(fieldText(app, "editor.front"), "", "editor.front not empty", file: file, line: line)
    XCTAssertEqual(fieldText(app, "editor.back"), "", "editor.back not empty", file: file, line: line)
    // Spec 002 #6: the front field is focused when the sheet opens. On CI (no GPU) the sheet + Form take several
    // seconds to build and each accessibility query takes ≈ 1 s, so allow 30 s. A shown keyboard also counts (a
    // `hasKeyboardFocus` read can lag). Run 45925206158 recorded the sheet idle 35 s with no caret and no keyboard,
    // and typing without a tap failed: when this fails, the app dropped its auto-focus (app bug, not timing).
    let front = el(app, "editor.front")
    XCTAssertTrue(poll(timeout: 30) { self.hasFocus(front) || app.keyboards.firstMatch.exists },
                  "spec 002 #6: New card opened without focus on editor.front (no keyboard after 30 s)",
                  file: file, line: line)
    XCTAssertFalse(el(app, "editor.save").isEnabled, "editor.save enabled with empty fields", file: file, line: line)
    assertEditorChrome(app, file: file, line: line)
  }

  /// Spec 009b #1: native sheet. Inline nav title centred; `editor.close` in the leading slot, `editor.save` in the
  /// trailing slot, same line; Front above Back under the bar.
  @MainActor
  private func assertEditorChrome(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    let bar = editorBar(app)
    XCTAssertTrue(bar.exists, "no editor navigation bar", file: file, line: line)
    let title = sheetTitle(app, bar.identifier).frame
    let save = el(app, "editor.save").frame, close = el(app, "editor.close").frame
    for id in ["editor.save", "editor.close"] {
      // Native iOS 26 toolbar glass buttons: system size (36pt frame, larger hit area), accepted by 009b QA.
      XCTAssertTrue(el(app, id).exists && el(app, id).isHittable, "\(id) missing or not hittable", file: file, line: line)
    }
    XCTAssertEqual(title.midX, window.midX, accuracy: 4, "inline title not centred: \(title)", file: file, line: line)
    XCTAssertLessThan(close.minX, window.width / 4, "editor.close not leading: \(close)", file: file, line: line)
    XCTAssertGreaterThan(save.maxX, window.width * 3 / 4, "editor.save not trailing: \(save)", file: file, line: line)
    XCTAssertEqual(save.midY, close.midY, accuracy: 1, "save/close not aligned", file: file, line: line)
    XCTAssertEqual(title.midY, close.midY, accuracy: 3, "title not on the buttons' line", file: file, line: line)
    XCTAssertEqual(el(app, "editor.save").label, "Save", "editor.save label", file: file, line: line)
    let front = el(app, "editor.front").frame, back = el(app, "editor.back").frame
    XCTAssertGreaterThanOrEqual(front.minY, max(title.maxY, close.maxY) - 1, "editor.front under the bar",
                                file: file, line: line)
    XCTAssertGreaterThanOrEqual(back.minY, front.maxY - 1, "editor.back not below editor.front", file: file, line: line)
  }

  @MainActor
  /// `state`: the right side of the meta line ("N directions"), `nil` = absent (one-card note, spec 028 #11).
  private func assertRow(_ app: XCUIApplication, _ id: String, front: String, back: String, due: String, state: String?,
                         file: StaticString = #filePath, line: UInt = #line) {
    let row = row(app, id)
    XCTAssertTrue(row.waitFor(timeout: 5), "deck.row.\(id) missing", file: file, line: line)
    let dueEl = el(app, "deck.row.\(id.uppercased()).due"), stateEl = el(app, "deck.row.\(id.uppercased()).state")
    waitForLabel(dueEl, due, file: file, line: line)
    if let state {
      waitForLabel(stateEl, state, file: file, line: line)
    } else {
      XCTAssertFalse(stateEl.exists, "deck.row.\(id).state shown on a one-card note: '\(stateEl.label)'",
                     file: file, line: line)
    }
    let frontEl = rowText(app, id, front), backEl = rowText(app, id, back)
    XCTAssertTrue(frontEl.exists, "deck.row.\(id) doesn't show front '\(front)'", file: file, line: line)
    XCTAssertTrue(backEl.exists, "deck.row.\(id) doesn't show back '\(back)'", file: file, line: line)
    let r = row.frame, d = dueEl.frame, f = frontEl.frame, b = backEl.frame
    // Meta line: due left, state right, same line, on top.
    XCTAssertLessThan(d.midX, r.midX, "due not on the left", file: file, line: line)
    var parts = [("due", d), ("front", f), ("back", b)]
    if state != nil {
      let s = stateEl.frame
      XCTAssertGreaterThan(s.midX, r.midX, "state not on the right", file: file, line: line)
      XCTAssertEqual(d.midY, s.midY, accuracy: 1, "due/state not on one line", file: file, line: line)
      parts.append(("state", s))
    }
    XCTAssertGreaterThanOrEqual(f.minY, d.maxY - 1, "front not under the meta line", file: file, line: line)
    XCTAssertGreaterThanOrEqual(b.minY, f.maxY - 1, "back not under the front", file: file, line: line)
    XCTAssertEqual(f.minX, d.minX, accuracy: 1, "front not left-aligned with the meta line", file: file, line: line)
    // 1 line each: front and back are as tall as each other (same .body style).
    XCTAssertEqual(f.height, b.height, accuracy: 1, "front/back heights differ (wrapping?)", file: file, line: line)
    XCTAssertLessThan(f.height, d.height * 2.2, "front taller than one line: \(f)", file: file, line: line)
    for (name, t) in parts {
      XCTAssertTrue(r.insetBy(dx: -0.5, dy: -0.5).contains(t), "\(name) outside its row: \(t) in \(r)", file: file, line: line)
    }
  }

  /// Spec 028 label of a future `readyAt` from the calendar-day distance (device calendar), for d in 0…13.
  static func inDaysLabel(_ readyAt: Date, now: Date = Date()) -> String {
    let calendar = Calendar.current
    let d = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                    to: calendar.startOfDay(for: readyAt)).day ?? -1
    switch d {
    case 0: return "Later today"
    case 1: return "Tomorrow"
    default: return "In \(d) days"
    }
  }

  /// Spec 009a #1-#3: large "Cards" title on the left, settings + add toolbar buttons top-right (above the title),
  /// the system search field under the title, rows under the search field.
  @MainActor
  private func assertDeckChrome(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    let title = deckTitleText(app).frame, add = el(app, "deck.add").frame, gear = el(app, "deck.settings").frame
    let search = deckSearch(app).frame
    XCTAssertTrue(deckTitleText(app).exists, "no \"Cards\" text in the navigation bar", file: file, line: line)
    XCTAssertLessThan(title.minX, 30, "large title not left-aligned: \(title)", file: file, line: line)
    XCTAssertGreaterThanOrEqual(title.height, 34, "title not large: \(title)", file: file, line: line)
    XCTAssertGreaterThan(add.maxX, window.width - 30, "deck.add not right: \(add)", file: file, line: line)
    XCTAssertLessThan(gear.maxX, add.minX + 1, "deck.settings not left of deck.add", file: file, line: line)
    XCTAssertEqual(gear.midY, add.midY, accuracy: 1, "settings and add not on one line", file: file, line: line)
    XCTAssertLessThanOrEqual(max(add.maxY, gear.maxY), title.minY + 1, "toolbar not above the large title",
                             file: file, line: line)
    XCTAssertGreaterThanOrEqual(search.minY, title.maxY - 1, "search not under the title", file: file, line: line)
    XCTAssertGreaterThan(search.width, window.width * 0.6, "search field not full width: \(search)", file: file, line: line)
    if let first = rowIDs(app).first {
      XCTAssertGreaterThanOrEqual(row(app, first).frame.minY, search.maxY, "rows overlap search", file: file, line: line)
    }
  }

  /// Ref 04: rows inset from the edges, ~8pt apart.
  @MainActor
  private func assertRowSpacing(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    let frames = rowIDs(app).map { row(app, $0).frame }
    for f in frames {
      XCTAssertGreaterThanOrEqual(f.minX, 12, "row not inset from the left: \(f)", file: file, line: line)
      XCTAssertLessThanOrEqual(f.maxX, window.maxX - 12, "row not inset from the right: \(f)", file: file, line: line)
    }
    for (a, b) in zip(frames, frames.dropFirst()) {
      XCTAssertEqual(b.minY - a.maxY, 8, accuracy: 2, "gap between rows is not 8pt: \(a) / \(b)", file: file, line: line)
    }
  }

  /// Pixel checks on a screenshot: rows are `surface`, the gaps and the area around/below rows are `background`
  /// (no separators, no list background). List rows can't be rendered in unit
  /// tests (`ImageRenderer` draws a List as a placeholder), so this stays here.
  @MainActor
  private func assertDeckColors(_ app: XCUIApplication, appearance: XCUIDevice.Appearance,
                                file: StaticString = #filePath, line: UInt = #line) {
    let p = Palette.of(appearance)
    let window = app.windows.firstMatch.frame
    let frames = rowIDs(app).map { row(app, $0).frame }
    guard frames.count >= 2 else { return XCTFail("need 2 rows for colour checks", file: file, line: line) }
    waitForColors(app, [
      ("row fill", CGPoint(x: frames[0].minX + 6, y: frames[0].midY), p.surface),
      ("gap between rows", CGPoint(x: frames[0].midX, y: (frames[0].maxY + frames[1].minY) / 2), p.background),
      ("left of a row", CGPoint(x: frames[0].minX / 2, y: frames[0].midY), p.background),
      ("below the rows", CGPoint(x: window.midX, y: frames.last!.maxY + 60), p.background),
      ("near the bottom edge", CGPoint(x: window.midX, y: window.maxY - 4), p.background),
    ], timeout: 0, file: file, line: line)
  }

  // MARK: Live API helpers

  private func liveRequest(_ url: String, method: String = "GET") -> Data? {
    var request = URLRequest(url: URL(string: url)!)
    request.httpMethod = method
    if let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    var result: Data?
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: request) { data, _, _ in
      result = data
      done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + liveRequestTimeout)
    return result
  }

  private func liveCards(_ url: String) throws -> [[String: Any]] {
    let data = try XCTUnwrap(liveRequest(url + "/cards?limit=500"), "no response from \(url)/cards")
    return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
  }

  private func deleteLiveCards(_ url: String, front: String) throws {
    for card in try liveCards(url) where card["front"] as? String == front {
      _ = liveRequest(url + "/cards/\(card["id"] as? String ?? "")", method: "DELETE")
    }
  }
}

// MARK: - Spec 009b: native editor sheet, discard protection

extension DeckUITests {
  /// 009b #2: with unsaved changes swipe-down doesn't dismiss and `editor.close` asks "Discard changes?";
  /// Keep editing leaves the text, Discard dismisses. Without changes (incl. whitespace-only, or an edit typed
  /// back to the original), `editor.close` and swipe-down dismiss at once.
  @MainActor
  func testEditor_discardProtection() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    openDeck(app)
    waitForRows(app, Self.ids)

    // New card: typed text → swipe-down blocked → dialog → Keep editing → Discard.
    el(app, "deck.add").tap()
    waitForSheet(app, "New card")
    replaceText(app, "editor.front", with: "feline")
    for _ in 0..<2 {  // first drag may only drop the keyboard; nothing to poll for: the sheet must stay
      swipeSheetDown(app, from: editorBar(app))
      Thread.sleep(forTimeInterval: 0.8)
    }
    XCTAssertTrue(editorBar(app).exists, "swipe-down dismissed the editor with unsaved changes")
    XCTAssertEqual(fieldText(app, "editor.front"), "feline", "text lost after the blocked swipe")
    el(app, "editor.close").tap()
    let discard = el(app, "editor.discard")
    XCTAssertTrue(discard.waitFor(timeout: 3), "editor.discard not reachable by id")
    XCTAssertEqual(discard.label, "Discard")
    XCTAssertTrue(app.staticTexts["Discard changes?"].exists, "dialog title missing")
    snapshot("editor-discard", appearance: .light)
    // "Keep editing": by id / label if iOS shows it; on iOS 26+ the dialog is a popover without its cancel
    // button, so keeping the text means tapping outside it (see the 009b report).
    let keep = el(app, "editor.keepEditing")
    if keep.exists {
      keep.tap()
    } else if app.buttons["Keep editing"].exists {
      app.buttons["Keep editing"].tap()
    } else {
      app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.45)).tap()
    }
    waitForAbsence(discard, "dialog still shown after Keep editing")
    XCTAssertTrue(editorBar(app).exists, "Keep editing closed the editor")
    XCTAssertEqual(fieldText(app, "editor.front"), "feline", "Keep editing changed the text")
    discardEdits(app)
    waitForRows(app, Self.ids)

    // New card, whitespace only: no change → close dismisses without a dialog.
    el(app, "deck.add").tap()
    waitForSheet(app, "New card")
    replaceText(app, "editor.front", with: "   ")
    el(app, "editor.close").tap()
    waitForAbsence(editorBar(app), "whitespace-only new card asked to discard / stayed open")
    XCTAssertFalse(el(app, "editor.discard").exists || app.buttons["Discard"].exists, "dialog for whitespace only")

    // Edit card: change then type the original back → no change → swipe-down dismisses.
    row(app, Self.ids[2]).tap()
    waitForSheet(app, "Edit card")
    replaceText(app, "editor.back", with: Self.fixtures[2].back + " ")
    for _ in 0..<2 where editorBar(app).exists {  // first drag may only drop the keyboard
      swipeSheetDown(app, from: editorBar(app))
      _ = poll(timeout: 1.5) { !self.editorBar(app).exists }
    }
    waitForAbsence(editorBar(app), "edit sheet with only trailing whitespace added didn't swipe away")

    // Edit card: real change → close → Discard → row unchanged.
    row(app, Self.ids[2]).tap()
    waitForSheet(app, "Edit card")
    replaceText(app, "editor.back", with: "short-lived")
    discardEdits(app)
    XCTAssertTrue(rowText(app, Self.ids[2], Self.fixtures[2].back).exists, "row changed after Discard")
  }
}

extension XCTestCase {
  /// Confirmation-dialog button: by its id (spec 009b), else by label. Records which one matched in the log.
  @MainActor
  func dialogButton(_ app: XCUIApplication, _ id: String, _ label: String,
                    file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
    let byID = el(app, id)
    if byID.waitFor(timeout: 3) {
      XCTContext.runActivity(named: "dialog button \(id): found by id") { _ in }
      return byID
    }
    let byLabel = app.buttons.matching(identifier: label).firstMatch
    XCTAssertTrue(byLabel.waitFor(timeout: 2), "\(id) / '\(label)' missing", file: file, line: line)
    XCTContext.runActivity(named: "dialog button \(id): NOT reachable by id, fell back to label") { _ in }
    print("QA-FALLBACK: \(id) not reachable by id, used label '\(label)'")
    return byLabel
  }

  /// `editor.close` with unsaved changes → "Discard changes?" → Discard → editor gone (spec 009b #2).
  @MainActor
  func discardEdits(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    el(app, "editor.close").tap()
    dialogButton(app, "editor.discard", "Discard", file: file, line: line).tap()
    waitForAbsence(editorBar(app), "editor still open after Discard", file: file, line: line)
  }
}

// MARK: - Spec 028: card list labels match the study queue

extension DeckUITests {
  static let labelIDs = (31...38).map { "00000000-0000-0000-0000-0000000000\($0)" }

  /// 028 #15 + #11: the `mock-labels` deck shows one row per label, every row on screen, no state text on these
  /// one-card notes. Light pass, then (028 #2 seen from the app): Study serves exactly the "In queue" and "New" rows.
  @MainActor
  func testDeckLabels_everyLabel() {
    continueAfterFailure = true  // QA: record every deviation, still take the later screenshots
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let launchedAt = Date()
      let app = launch(api: .mockLabels)
      openDeck(app)
      Thread.sleep(forTimeInterval: 1)
      snapshot("deck-labels", appearance: appearance)
      // Eight 104 pt rows don't fit one screen: the first six show, the last two after a scroll (deck-labels-bottom).
      waitUntil("first label rows") { self.rowIDs(app).first == Self.labelIDs[0].uppercased() }
      let labels = ["In queue", "New", Self.inDaysLabel(launchedAt.addingTimeInterval(1_800)), "Tomorrow", "In 3 days",
                    "In 2 weeks", "In 4 months", "Reported"]
      let fronts = ["in queue", "new", "later today", "tomorrow", "in 3 days", "in 2 weeks", "in 4 months", "reported"]
      for (i, id) in Self.labelIDs.enumerated() {
        let r = row(app, id), window = app.windows.firstMatch
        for _ in 0..<4 where !(r.exists && r.isHittable) {
          window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
          Thread.sleep(forTimeInterval: 0.5)
        }
        assertRow(app, id, front: fronts[i], back: "a deck row label", due: labels[i], state: nil)
      }
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("deck-labels-bottom", appearance: appearance)
      if appearance == .light {
        swipeSheetDown(app, from: deckTitle(app))
        waitForAbsence(deckTitle(app), "deck sheet still open after swiping down")
        // Study serves the "In queue" review, then the "New" card, then nothing.
        for front in ["in queue", "new"] {
          rateGood(app, front: front)
        }
        XCTAssertTrue(poll(timeout: 10) { self.el(app, "study.message").label == "All caught up" },
                      "Study served more than the In queue + New rows: front '\(el(app, "study.front").label)'")
        snapshot("study-labels-caught-up", appearance: appearance)
      }
      app.terminate()
    }
  }

  /// 028 #12: the mock deck reads "New" on every row; rating the first card Good in Study turns its row "Tomorrow"
  /// (the mock pushes a review one day out), the others stay "New".
  @MainActor
  func testDeckLabels_afterRatingGood() {
    continueAfterFailure = true  // QA: record every deviation, still take the later screenshots
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      openDeck(app)
      waitForRows(app, Self.ids)
      for (i, id) in Self.ids.enumerated() {
        assertRow(app, id, front: Self.fixtures[i].front, back: Self.fixtures[i].back, due: "New", state: nil)
      }
      swipeSheetDown(app, from: deckTitle(app))
      waitForAbsence(deckTitle(app), "deck sheet still open after swiping down")
      rateGood(app, front: Self.fixtures[0].front)
      waitForLabel(el(app, "study.front"), Self.fixtures[1].front)
      openDeck(app)
      waitForRows(app, Self.ids)
      let labels = ["Tomorrow", "New", "New"]
      for (i, id) in Self.ids.enumerated() {
        assertRow(app, id, front: Self.fixtures[i].front, back: Self.fixtures[i].back, due: labels[i], state: nil)
      }
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("deck-after-rating", appearance: appearance)
      app.terminate()
    }
  }

  /// 028 #13 + #11: `mock-notes`, rate cards Good until the first direction of "la carte" is rated; its sibling is
  /// buried 6 h, so the row reads the bury's end ("Later today" / "Tomorrow"), never "In queue" or "New"; its right side
  /// reads "2 directions", a one-card row has none.
  @MainActor
  func testDeckLabels_buriedSibling() throws {
    continueAfterFailure = true  // QA: record every deviation, still take the later screenshots
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mockNotes)
    let laCarte = "00000000-0000-0000-0000-000000000002", serendipity = "00000000-0000-0000-0000-000000000001"
    var ratedAt: Date?
    for _ in 0..<6 {
      XCTAssertTrue(el(app, "study.reveal").waitFor(timeout: 10), "study.reveal missing")
      let front = el(app, "study.front")
      let isLaCarte = front.exists && front.label == "la carte"
      rateGood(app, front: nil)
      if isLaCarte { ratedAt = Date(); break }
    }
    let rated = try XCTUnwrap(ratedAt, "Study never served 'la carte' front → back within 6 cards")
    openDeck(app)
    let due = el(app, "deck.row.\(laCarte).due")
    XCTAssertTrue(due.waitFor(timeout: 10), "la carte row missing")
    waitForLabel(due, Self.inDaysLabel(rated.addingTimeInterval(6 * 3_600)))
    XCTAssertFalse(["In queue", "New"].contains(due.label), "buried sibling reads '\(due.label)'")
    waitForLabel(el(app, "deck.row.\(laCarte).state"), "2 directions")
    XCTAssertTrue(row(app, serendipity).waitFor(timeout: 5), "serendipity row missing")
    XCTAssertFalse(el(app, "deck.row.\(serendipity).state").exists, "one-card note shows deck.row.<id>.state")
    Thread.sleep(forTimeInterval: 0.5)
    snapshot("deck-sibling-buried", appearance: .light)
  }

  /// 028 #14: report the first card (a one-card note) from Study ("I don't want this card"); its row reads "Reported".
  @MainActor
  func testDeckLabels_reported() {
    continueAfterFailure = true  // QA: record every deviation, still take the later screenshots
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    waitForLabel(el(app, "study.front"), Self.fixtures[0].front)
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), Self.fixtures[0].back)
    Thread.sleep(forTimeInterval: 0.5)  // reveal animation settled
    el(app, "study.card").coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).press(forDuration: 1.0)
    XCTAssertTrue(el(app, "study.report.reasons").waitFor(timeout: 5), "long press on the revealed card opened no report menu")
    Thread.sleep(forTimeInterval: 0.6)
    el(app, "study.report.reasons").tap()  // 046: the reasons sit behind "Report a problem…"
    XCTAssertTrue(reportButton(app, "drop", "I don't want this card").waitFor(timeout: 3), "no reasons menu")
    reportButton(app, "drop", "I don't want this card").tap()
    waitForLabel(el(app, "study.front"), Self.fixtures[1].front)
    openDeck(app)
    waitForRows(app, Self.ids)
    assertRow(app, Self.ids[0], front: Self.fixtures[0].front, back: Self.fixtures[0].back, due: "Reported", state: nil)
    assertRow(app, Self.ids[1], front: Self.fixtures[1].front, back: Self.fixtures[1].back, due: "New", state: nil)
    Thread.sleep(forTimeInterval: 0.5)
    snapshot("deck-reported", appearance: .light)
  }

  /// 028 live (scripts/e2e.sh, EMPTY API): three notes posted, "flagged" reported, "sibling"'s first direction rated
  /// Good in the app. Study then serves "fresh" (not the buried sibling, not the reported card); the deck reads
  /// "Reported", the bury's end (not "In queue"/"New") with "2 directions", and "New"; a row reads "In queue"/"New"
  /// exactly when `GET /cards/due` holds its note. Notes deleted again (net zero for the empty-deck check).
  @MainActor
  func testDeckLabels_matchStudy_liveAPI() throws {
    continueAfterFailure = true  // QA: record every deviation, still take the later screenshots
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    clearLiveDeck(url)  // exactly these 3 notes: an earlier test's leftovers would add rows and Study cards
    addTeardownBlock { clearLiveDeck(url) }  // also a note whose POST answered after the wait gave up
    func post(_ body: String) throws -> [String: Any] {
      try XCTUnwrap(liveJSON(url + "/notes", method: "POST", body: body) as? [String: Any], "POST /notes \(body)")
    }
    let sibling = try post(#"{"type":"basic","fields":{"front":"sibling","back":"held"}}"#)
    let fresh = try post(#"{"type":"basic","fields":{"front":"fresh","back":"new card"},"directions":[{"prompt":["front"]}]}"#)
    let flagged = try post(#"{"type":"basic","fields":{"front":"flagged","back":"reported card"},"directions":[{"prompt":["front"]}]}"#)
    let notes = [sibling, fresh, flagged]
    let ids = notes.map { ($0["id"] as? String ?? "").uppercased() }
    XCTAssertEqual((sibling["cards"] as? [Any])?.count, 2, "sibling note doesn't have 2 directions: \(sibling)")
    let flaggedCard = try XCTUnwrap((flagged["cards"] as? [[String: Any]])?.first?["id"] as? String)
    XCTAssertNotNil(liveJSON(url + "/cards/\(flaggedCard)/report", method: "POST", body: #"{"reason":"drop"}"#),
                    "POST report")

    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    waitForLabel(el(app, "study.front"), "sibling")
    rateGood(app, front: "sibling")
    let ratedAt = Date()
    waitForLabel(el(app, "study.front"), "fresh")
    snapshot("study-live-after-sibling", appearance: .light)

    openDeck(app)
    waitUntil("3 live rows") { Set(self.rowIDs(app)) == Set(ids) }
    assertRow(app, ids[2], front: "flagged", back: "reported card", due: "Reported", state: nil)
    assertRow(app, ids[1], front: "fresh", back: "new card", due: "New", state: nil)
    let siblingDue = el(app, "deck.row.\(ids[0]).due")
    XCTAssertTrue(siblingDue.waitFor(timeout: 5), "sibling row missing")
    XCTAssertFalse(["In queue", "New"].contains(siblingDue.label), "held sibling reads '\(siblingDue.label)'")
    // Reviewed card's new due (learning step) or the 6 h bury, whichever first: never before today.
    XCTAssertTrue(["Later today", "Tomorrow"].contains(siblingDue.label), "sibling label '\(siblingDue.label)'")
    waitForLabel(el(app, "deck.row.\(ids[0]).state"), "2 directions")
    Thread.sleep(forTimeInterval: 0.5)
    snapshot("deck-labels-live", appearance: .light)

    // The list and Study agree: a row says "In queue"/"New" exactly when /cards/due holds its note.
    let due = try XCTUnwrap(liveJSON(url + "/cards/due?limit=200") as? [[String: Any]], "GET /cards/due")
    let dueNotes = Set(due.compactMap { ($0["note_id"] as? String)?.uppercased() })
    for id in ids {
      let label = el(app, "deck.row.\(id).due").label
      XCTAssertEqual(["In queue", "New"].contains(label), dueNotes.contains(id),
                     "row \(id) '\(label)' vs /cards/due notes \(dueNotes)")
    }
    let listed = try XCTUnwrap(liveJSON(url + "/notes?limit=500") as? [[String: Any]], "GET /notes")
    let next = Dictionary(uniqueKeysWithValues: listed.map { (($0["id"] as? String ?? "").uppercased(), $0["next"]) })
    XCTAssertTrue(next[ids[2]] is NSNull, "reported note next: \(String(describing: next[ids[2]]))")
    let siblingNext = try XCTUnwrap(next[ids[0]] as? [String: Any], "sibling next")
    let readyAt = try XCTUnwrap((siblingNext["ready_at"] as? String).flatMap(Self.parseISO), "sibling ready_at")
    XCTAssertGreaterThan(readyAt, ratedAt, "sibling next.ready_at \(readyAt) not after the review")
    XCTAssertLessThanOrEqual(readyAt, ratedAt.addingTimeInterval(6 * 3_600 + 60), "sibling held past 6 h")
  }

  /// Reveals the current card (`front` checked when given) and rates it Good.
  @MainActor
  private func rateGood(_ app: XCUIApplication, front: String?, file: StaticString = #filePath, line: UInt = #line) {
    if let front { waitForLabel(el(app, "study.front"), front, file: file, line: line) }
    let reveal = el(app, "study.reveal")
    XCTAssertTrue(reveal.waitFor(timeout: 10), "study.reveal missing", file: file, line: line)
    reveal.tap()
    let good = el(app, "study.rate.good")
    XCTAssertTrue(good.waitFor(timeout: 5), "study.rate.good missing", file: file, line: line)
    XCTAssertTrue(poll(timeout: 3) { good.isEnabled }, "study.rate.good disabled", file: file, line: line)
    good.tap()
  }

  /// A report-dialog button by id; its label when the system drops ids inside a dialog (as in ReportUITests).
  @MainActor
  private func reportButton(_ app: XCUIApplication, _ id: String, _ title: String) -> XCUIElement {
    let byID = el(app, "study.report.\(id)")
    return byID.exists ? byID : app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
  }

  static func parseISO(_ s: String) -> Date? {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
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

/// Whether the stub holds unfiltered `GET /notes` (set by the test, read on the server's queue).
private final class HoldFlag: @unchecked Sendable {
  private let lock = NSLock()
  private var _on = false
  var on: Bool { get { lock.withLock { _on } } set { lock.withLock { _on = newValue } } }
}

// MARK: - Spec 058: gap under the search bar, loading cue, one-step search close

/// Stub deck (live client, so requests can be held and counted): two people "Ada Example" / "runs the bakery" (newest)
/// and "Bob Sample" / "plays chess", then the three basics serendipity, la carte, ephemeral.
extension DeckUITests {
  static let ada = "dddddddd-0000-0000-0000-000000000011"
  static let bob = "dddddddd-0000-0000-0000-000000000012"

  private static func deck058() -> StubDeck {
    let now = Date()
    let cards = Self.fixtures.enumerated().map { i, f in
      StubDeck.Card(id: String(format: "cccccccc-0000-0000-0000-%012d", i + 1), front: f.front, back: f.back,
                    createdAt: now.addingTimeInterval(-Double(i + 1) * 60))
    }
    let people = [(ada, "Ada Example", "runs the bakery", now), (bob, "Bob Sample", "plays chess", now.addingTimeInterval(-30))]
      .map { id, name, description, created in
        StubDeck.Note(id: id, type: "person", fields: ["name": name, "description": description],
                      cards: [.init(prompt: ["name"], answer: ["description"])], createdAt: created)
      }
    return StubDeck(cards, notes: people)
  }

  /// Every `GET /notes` the app sent, in order.
  private func notesGets(_ server: StubAPIServer) -> [StubAPIServer.Request] {
    server.requests.filter { $0.method == "GET" && StubDeck.route($0.path) == "/notes" }
  }

  /// One atomic look at the list: row ids (top to bottom), whether `deck.message` / `deck.loading` are on screen.
  private struct DeckSample: Equatable {
    var rows: [String] = []
    var message = false
    var spinner = false
  }

  @MainActor
  private func deckSample(_ app: XCUIApplication) -> DeckSample {
    guard let root = try? app.snapshot() else { return DeckSample() }
    var sample = DeckSample(), rows: [(String, CGFloat)] = []
    func walk(_ node: XCUIElementSnapshot) {
      let id = node.identifier
      if id == "deck.message" { sample.message = true }
      if id == "deck.loading" { sample.spinner = true }
      if id.hasPrefix("deck.row."), id.dropFirst("deck.row.".count).count == 36, !node.frame.isEmpty,
         !rows.contains(where: { $0.0 == id }) {
        rows.append((id, node.frame.minY))
      }
      node.children.forEach(walk)
    }
    walk(root)
    sample.rows = rows.sorted { $0.1 < $1.1 }.map { String($0.0.dropFirst("deck.row.".count)).uppercased() }
    return sample
  }

  /// Visible gap (pt) between the bar above the list and the first row's card, on pixels: up from the row's middle
  /// (column 40 pt inside its right edge) to the first background pixel = card top, then on up through background to
  /// the bar's lowest drawn pixel. Accessibility frames sit a few points off the pixels (engineer's note), so the
  /// criterion is judged here.
  @MainActor
  private func visibleGap(_ app: XCUIApplication, row: CGRect, bar: CGRect, palette: Palette) -> (gap: CGFloat, barBottom: CGFloat, cardTop: CGFloat) {
    let probe = ColorProbe(screenOf: app)
    let x = row.maxX - 40, step: CGFloat = 1.0 / 3
    let isBackground = { (y: CGFloat) in probe.color(at: CGPoint(x: x, y: y)).isClose(to: palette.background, tolerance: 1) }
    var y = row.midY
    while y > bar.midY, !isBackground(y) { y -= step }
    let cardTop = y + step
    while y > bar.midY, isBackground(y) { y -= step }
    let barBottom = y + step
    return (cardTop - barBottom, barBottom, cardTop)
  }

  @MainActor
  private func assertListGap(_ app: XCUIApplication, bar: XCUIElement, palette: Palette, _ context: String,
                             file: StaticString = #filePath, line: UInt = #line) {
    guard let first = rowIDs(app).first else { return XCTFail("no rows \(context)", file: file, line: line) }
    Thread.sleep(forTimeInterval: 0.5)  // let the bar finish animating in
    let r = row(app, first).frame, b = bar.frame
    let pixels = visibleGap(app, row: r, bar: b, palette: palette)
    let note = String(format: "QA gap %@: frame gap %.2f (bar maxY %.2f, row minY %.2f); visible gap %.2f (bar bottom %.2f, card top %.2f)",
                      context, r.minY - b.maxY, b.maxY, r.minY, pixels.gap, pixels.barBottom, pixels.cardTop)
    XCTContext.runActivity(named: note) { _ in }
    print(note)
    XCTAssertEqual(pixels.gap, 16, accuracy: 1, "visible gap under the bar \(context)", file: file, line: line)
  }

  /// AC 3: rows 16 pt from both screen edges, 8 pt apart.
  @MainActor
  private func assertRowGeometry(_ app: XCUIApplication, _ context: String, file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    let frames = rowIDs(app).map { row(app, $0).frame }.filter { $0.minY > 0 && $0.maxY < window.maxY }
    XCTAssertGreaterThanOrEqual(frames.count, 2, "need 2 rows \(context)", file: file, line: line)
    for f in frames {
      XCTAssertEqual(f.minX, 16, accuracy: 1, "row left inset \(context): \(f)", file: file, line: line)
      XCTAssertEqual(window.maxX - f.maxX, 16, accuracy: 1, "row right inset \(context): \(f)", file: file, line: line)
    }
    for (a, b) in zip(frames, frames.dropFirst()) {
      XCTAssertEqual(b.minY - a.maxY, 8, accuracy: 1, "gap between rows \(context): \(a) / \(b)", file: file, line: line)
    }
  }

  /// AC 1–3: 16 pt (visible) between the search field / scope bar and the first card, idle, searching on All, on
  /// People; rows 8 pt apart, 16 pt from the edges; the last row scrolls clear of the bottom edge.
  @MainActor
  func testDeck_listGap() throws {
    continueAfterFailure = true
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      // Five rows first: they fit on screen, so the drag that drops the keyboard can't scroll the list.
      let deck = Self.deck058()
      let server = StubAPIServer(handler: deck.handle)
      try server.start()
      defer { server.stop() }
      XCUIDevice.shared.appearance = appearance
      let palette = Palette.of(appearance)
      let app = launch(api: .live(server.url))
      openDeck(app)
      XCTAssertTrue(poll(timeout: 10) { self.rowIDs(app).first == Self.ada.uppercased() }, "deck rows not loaded")

      // AC 1: idle.
      assertListGap(app, bar: deckSearch(app), palette: palette, "idle \(appearance)")
      assertRowGeometry(app, "idle")
      snapshot("deck-gap-idle", appearance: appearance)

      // AC 2: searching, scope bar on All, keyboard down.
      deckSearch(app).tap()
      XCTAssertTrue(deckScopeBar(app).waitFor(timeout: 5), "no scope bar")
      dismissDeckKeyboard(app)
      assertListGap(app, bar: deckScopeBar(app), palette: palette, "scopes All \(appearance)")
      assertRowGeometry(app, "scopes All")
      snapshot("deck-gap-scopes", appearance: appearance)

      // AC 2: People.
      deckScope(app, "People").tap()
      waitForRows(app, [Self.ada, Self.bob])
      assertListGap(app, bar: deckScopeBar(app), palette: palette, "scopes People \(appearance)")
      assertRowGeometry(app, "scopes People")
      snapshot("deck-gap-scopes-people", appearance: appearance)

      // AC 3: 18 more cards arrive with the reload Close sends; scrolled to the end, the last row clears the bottom edge.
      let now = Date()
      for i in 4...21 {
        deck.add(.init(id: String(format: "cccccccc-0000-0000-0000-%012d", i), front: "extra card \(i)", back: "extra back \(i)",
                       createdAt: now.addingTimeInterval(-Double(i) * 3_600)))
      }
      closeDeckSearch(app)
      XCTAssertTrue(poll(timeout: 5) { self.rowIDs(app).count > 5 }, "the 18 extra cards never showed after Close")
      let last = row(app, String(format: "cccccccc-0000-0000-0000-%012d", 21))
      let window = app.windows.firstMatch.frame
      let clear = { last.exists && last.frame.maxY <= window.maxY - 20 }
      for _ in 0..<8 where !clear() { app.swipeUp(velocity: .fast) }
      // A fast swipe's momentum outlasts XCUITest's idle wait on a loaded runner: the frame was once read mid-scroll
      // with the row still at y 862, while the screenshot right after showed it at rest, clear (CI run 53229097410).
      // Wait until the row stands still before measuring.
      var previous = CGRect.null
      _ = poll(timeout: 5) {
        let frame = last.frame
        defer { previous = frame }
        return last.exists && frame == previous
      }
      XCTAssertTrue(last.exists, "last row never reached")
      XCTAssertLessThanOrEqual(last.frame.maxY, window.maxY - 20, "last row not clear of the bottom edge: \(last.frame)")
      print("QA last row \(appearance): \(last.frame), window \(window)")
      assertRowGeometry(app, "scrolled to the end")
      snapshot("deck-gap-bottom", appearance: appearance)
      app.terminate()
    }
  }

  /// AC 4–6: the first load held → `deck.loading` centred, no `deck.message`, no rows; released → rows, no spinner.
  /// Then with every `/notes` held again: reactivating the scene, a filter change with an empty search, clearing the
  /// field and closing the search all keep cached rows and never show the spinner.
  @MainActor
  func testDeck_firstLoadSpinner() throws {
    continueAfterFailure = true
    let deck = Self.deck058()
    let hold = DispatchGroup(), holding = HoldFlag()
    let server = StubAPIServer { request in
      var response = deck.handle(request)
      if request.method == "GET", StubDeck.route(request.path) == "/notes", holding.on { response.hold = hold }
      return response
    }
    try server.start()
    var held = false
    defer {
      if held { hold.leave() }
      server.stop()
    }
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      hold.enter(); held = true; holding.on = true
      let app = launch(api: .live(server.url))
      openDeck(app)
      let spinner = el(app, "deck.loading")
      XCTAssertTrue(spinner.waitFor(timeout: 10), "no deck.loading while the first /notes is held")
      XCTAssertTrue(poll(timeout: 5) { !self.notesGets(server).isEmpty }, "no GET /notes sent")
      // AC 4: centred in the list area, alone, for as long as the request is held.
      let window = app.windows.firstMatch.frame, search = deckSearch(app).frame, f = spinner.frame
      let areaMid = (search.maxY + window.maxY) / 2
      print("QA spinner \(appearance): \(f), list area \(search.maxY)…\(window.maxY) (mid \(areaMid)), window mid \(window.midX)")
      XCTAssertEqual(f.midX, window.midX, accuracy: 2, "spinner not centred horizontally: \(f)")
      XCTAssertEqual(f.midY, areaMid, accuracy: 40, "spinner not centred in the list area: \(f)")
      var samples: [DeckSample] = []
      let until = Date().addingTimeInterval(1.5)
      while Date() < until { samples.append(deckSample(app)) }
      XCTAssertTrue(samples.allSatisfy { $0 == DeckSample(rows: [], message: false, spinner: true) },
                    "while held: spinner alone expected, got \(Set(samples.map { "\($0)" }))")
      snapshot("deck-loading", appearance: appearance)

      // AC 5: released → rows, spinner gone.
      holding.on = false; hold.leave(); held = false
      XCTAssertTrue(poll(timeout: 10) { self.rowIDs(app).count == 5 }, "rows after the hold: \(rowIDs(app))")
      let full = rowIDs(app)
      waitForAbsence(spinner, "deck.loading still shown after the load returned")
      XCTAssertFalse(el(app, "deck.message").exists, "deck.message after the load returned")
      snapshot("deck-loading-done", appearance: appearance)

      // AC 6: cached deck, every reload held: never a spinner.
      hold.enter(); held = true; holding.on = true
      func assertNoSpinner(_ context: String, rows expected: [String]) {
        var seen: [DeckSample] = []
        let end = Date().addingTimeInterval(1.5)
        while Date() < end { seen.append(deckSample(app)) }
        XCTAssertFalse(seen.contains { $0.spinner }, "spinner \(context)")
        XCTAssertTrue(seen.allSatisfy { $0.rows == expected.map { $0.uppercased() } },
                      "rows \(context): \(Set(seen.map(\.rows)))")
      }
      let sent0 = notesGets(server).count
      backgroundAndReactivate(app)
      waitForDeckTitle(app)
      assertNoSpinner("after the scene became active", rows: full)
      deckSearch(app).tap()
      XCTAssertTrue(deckScopeBar(app).waitFor(timeout: 5), "no scope bar")
      deckScope(app, "People").tap()
      assertNoSpinner("after picking People with an empty search", rows: [Self.ada, Self.bob])
      deckSearch(app).typeText("bak")
      Thread.sleep(forTimeInterval: 0.6)  // the query request is held: the People rows stay
      let field = deckSearch(app)
      let clear = field.buttons["Clear text"]
      XCTAssertTrue(poll(timeout: 3) { clear.exists || field.buttons.firstMatch.exists }, "no clear button")
      (clear.exists ? clear : field.buttons.firstMatch).tap()
      assertNoSpinner("after clearing the field", rows: [Self.ada, Self.bob])
      closeDeckSearch(app)
      assertNoSpinner("after closing the search", rows: full)
      XCTAssertGreaterThan(notesGets(server).count, sent0, "no reload sent while held (the hold proved nothing)")
      holding.on = false; hold.leave(); held = false
      waitForRows(app, full)
      app.terminate()
    }
  }

  /// Closes the search; for 1.5 s samples the list: it must go from `before` (with or without `deck.message`, as in
  /// the search state) to `full` in one step, never a spinner, blank list or other rows; then exactly one `GET /notes`,
  /// unfiltered (no query, no type).
  @MainActor
  private func assertOneStepClose(_ app: XCUIApplication, _ server: StubAPIServer, before: [String], messageBefore: Bool,
                                  full: [String], _ context: String, file: StaticString = #filePath, line: UInt = #line) {
    let sentBefore = notesGets(server).count
    let search = DeckSample(rows: before.map { $0.uppercased() }, message: messageBefore, spinner: false)
    let done = DeckSample(rows: full.map { $0.uppercased() }, message: false, spinner: false)
    let tapped = Date()
    XCTContext.runActivity(named: "QA close tap: \(context)") { _ in closeDeckSearch(app, file: file, line: line) }
    var samples: [DeckSample] = []
    let end = Date().addingTimeInterval(1.5)
    while Date() < end { samples.append(deckSample(app)) }
    var steps: [String] = []
    for s in samples {
      let name = s == search ? "search" : s == done ? "full" : "other(\(s.rows.count) rows, message \(s.message), spinner \(s.spinner))"
      if steps.last != name { steps.append(name) }
    }
    let note = "QA close \(context): \(samples.count) samples, steps \(steps)"
    XCTContext.runActivity(named: note) { _ in }
    print(note)
    XCTAssertTrue(steps == ["full"] || steps == ["search", "full"], "close \(context) not one step: \(steps)", file: file, line: line)
    waitForAbsence(deckScopeBar(app), "scope bar still shown after Close (\(context))")
    Thread.sleep(forTimeInterval: 1)  // past the 0.3 s debounce
    let sent = notesGets(server).dropFirst(sentBefore)
    let timed = sent.map { String(format: "%@ at +%.3f s", $0.path, $0.time.timeIntervalSince(tapped)) }
    XCTContext.runActivity(named: "QA requests after Close (\(context)): \(timed)") { _ in }
    XCTAssertEqual(sent.count, 1, "GET /notes after Close (\(context)): \(timed)", file: file, line: line)
    for r in sent {
      let items = StubDeck.queryItems(r.path)
      XCTAssertTrue((items["query"] ?? "").isEmpty && (items["type"] ?? "").isEmpty,
                    "Close (\(context)) sent a filtered request: \(r.path)", file: file, line: line)
    }
  }

  /// AC 8–10: Close from All + "ser", People + "bak" and People + "ephemeral" (no match, message): one step to the
  /// full deck, one unfiltered request each (recordings: `--record`). AC 11: the field's clear button on People + "bak"
  /// shows the cached People deck at once, one request (the whole deck: no type, no query).
  @MainActor
  func testDeck_closeSearchOneStep() throws {
    continueAfterFailure = true
    let deck = Self.deck058()
    let server = StubAPIServer(handler: deck.handle)
    try server.start()
    defer { server.stop() }
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .live(server.url))
      openDeck(app)
      XCTAssertTrue(poll(timeout: 10) { self.rowIDs(app).count == 5 }, "deck rows: \(rowIDs(app))")
      let full = rowIDs(app)
      let serendipity = String(format: "cccccccc-0000-0000-0000-%012d", 1)

      // AC 8: All + query.
      replaceText(deckSearch(app), with: "ser")
      waitForRows(app, [serendipity])
      dismissDeckKeyboard(app)
      snapshot("deck-close-all-before", appearance: appearance)
      assertOneStepClose(app, server, before: [serendipity], messageBefore: false, full: full, "All + ser \(appearance)")

      // AC 9: People + query.
      deckSearch(app).tap()
      XCTAssertTrue(deckScopeBar(app).waitFor(timeout: 5), "no scope bar")
      deckScope(app, "People").tap()
      waitForRows(app, [Self.ada, Self.bob])
      deckSearch(app).typeText("bak")
      waitForRows(app, [Self.ada])
      dismissDeckKeyboard(app)
      snapshot("deck-close-people-before", appearance: appearance)
      assertOneStepClose(app, server, before: [Self.ada], messageBefore: false, full: full, "People + bak \(appearance)")
      snapshot("deck-search-closed", appearance: appearance)

      // AC 9: People + no match (message shown).
      deckSearch(app).tap()
      XCTAssertTrue(deckScopeBar(app).waitFor(timeout: 5), "no scope bar")
      deckScope(app, "People").tap()
      waitForRows(app, [Self.ada, Self.bob])
      deckSearch(app).typeText("ephemeral")
      waitForRows(app, [])
      waitForLabel(el(app, "deck.message"), "No Results for \"ephemeral\"")
      dismissDeckKeyboard(app)
      snapshot("deck-close-nomatch-before", appearance: appearance)
      assertOneStepClose(app, server, before: [], messageBefore: true, full: full, "People + ephemeral \(appearance)")
      snapshot("deck-close-nomatch-after", appearance: appearance)

      // AC 11: the field's clear button keeps the search open on People: cached People deck at once, one whole-deck request.
      deckSearch(app).tap()
      XCTAssertTrue(deckScopeBar(app).waitFor(timeout: 5), "no scope bar")
      deckScope(app, "People").tap()
      waitForRows(app, [Self.ada, Self.bob])
      deckSearch(app).typeText("bak")
      waitForRows(app, [Self.ada])
      Thread.sleep(forTimeInterval: 1)
      let sentBefore = notesGets(server).count
      let search = deckSearch(app)
      let clear = search.buttons["Clear text"]
      XCTAssertTrue(poll(timeout: 3) { clear.exists || search.buttons.firstMatch.exists }, "no clear button")
      (clear.exists ? clear : search.buttons.firstMatch).tap()
      waitForRows(app, [Self.ada, Self.bob], timeout: 0.5)
      XCTAssertTrue(deckScopeBar(app).exists, "scope bar gone after the field's clear button")
      snapshot("deck-clear-people", appearance: appearance)
      Thread.sleep(forTimeInterval: 1)
      let sent = notesGets(server).dropFirst(sentBefore)
      XCTAssertEqual(sent.count, 1, "GET /notes after clearing the field: \(sent.map(\.path))")
      for r in sent {
        let items = StubDeck.queryItems(r.path)
        XCTAssertTrue((items["query"] ?? "").isEmpty && items["type"] == nil, "clear sent \(r.path)")
      }
      app.terminate()
    }
  }
}
