import XCTest

/// Spec 041: card font options. A "Card font" menu picker (System / American Typewriter) and a "Heavier first letter"
/// toggle in Settings › Appearance (device-local, `cardFont` / `cardFirstLetter`, also readable from the launch
/// arguments `-cardFont americanTypewriter -cardFirstLetter "<true/>"`). Study draws the card text that way.
/// Study runs use a stub deck (short card, long question + long answer, CJK + emoji card, a person) and the launch
/// arguments; the Settings test taps the real controls, checks the change reaches Study without a relaunch and that it
/// survives one, then puts both back to the defaults (also on failure: the values are stored on the simulator and
/// would change every other suite's Study screen). Text-size and VoiceOver criteria are deferred (docs/testing.md).
final class CardFontUITests: XCTestCase {
  static let short = ("la mer", "the sea")
  static let long = ("Which treaty, signed in 1648, ended the Thirty Years' War and is often cited as the origin of "
                     + "the modern state system?",
                     "The Peace of Westphalia, a series of treaties signed in Osnabrück and Münster that ended "
                     + "the war and set out the principle of state sovereignty in Europe.")
  static let cjk = ("東京 — Tokyo 🗼", "日本の首都 🇯🇵")
  /// Inner apostrophes stay in the word and count towards its 3 graphemes (spec 041 decision 6): "I'm" is accented.
  static let apostrophe = ("l’homme", "I'm in the cell's hat")
  static let person = (name: "Ada Lovelace", description: "wrote the first published computer program")

  static let typewriter = ["-cardFont", "americanTypewriter"]
  static let accent = ["-cardFirstLetter", "<true/>"]
  static let systemNoAccent = ["-cardFont", "system", "-cardFirstLetter", "<false/>"]

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - AC 1, 5 (iOS): controls, defaults, applied without a relaunch, kept after one

  @MainActor
  func testCardFont_settingsControlsLiveAndRelaunch() throws {
    resetCardStyleOnTeardown()
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let server = try startStub()
      defer { server.stop() }
      var app = launch(api: .live(server.url))
      let front = el(app, "study.front")
      waitForLabel(front, Self.short.0)
      Thread.sleep(forTimeInterval: 0.6)
      let defaultFront = front.frame
      let defaultShot = XCUIScreen.main.screenshot().image.cgImage

      openSettings(app)
      let theme = el(app, "settings.theme"), font = el(app, "settings.cardFont"), toggle = el(app, "settings.firstLetter")
      for (id, e) in [("settings.theme", theme), ("settings.cardFont", font), ("settings.firstLetter", toggle)] {
        XCTAssertTrue(e.waitFor(timeout: 5), "\(id) missing")
      }
      // AC 1: under the theme control, in this order; defaults System and off.
      XCTAssertGreaterThanOrEqual(font.frame.minY, theme.frame.maxY - 1, "Card font row not under the theme control")
      XCTAssertGreaterThanOrEqual(toggle.frame.minY, font.frame.maxY - 1, "toggle not under the Card font row")
      XCTAssertTrue(font.label.contains("Card font"), "settings.cardFont label: \(font.label)")
      XCTAssertTrue(pickerShows(font, "System"), "default card font isn't System: \(font.label) / \(String(describing: font.value))")
      XCTAssertTrue(toggle.label.contains("Heavier first letter"), "settings.firstLetter label: \(toggle.label)")
      XCTAssertEqual(switchValue(toggle), "0", "toggle not off by default")
      snapshot("settings-cardtype-default", appearance: appearance)

      font.tap()
      for title in ["System", "American Typewriter"] {
        XCTAssertTrue(menuOption(app, title).waitFor(timeout: 5), "no \(title) in the Card font menu")
      }
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("settings-cardtype-menu", appearance: appearance)
      menuOption(app, "American Typewriter").tap()
      XCTAssertTrue(poll(timeout: 3) { self.pickerShows(font, "American Typewriter") }, "pick not shown: \(font.label)")
      setSwitch(app, toggle, on: true)
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("settings-cardtype", appearance: appearance)

      // AC 5: applies to Study at once (no relaunch): same card, the text drawn differently.
      closeSettings(app)
      waitForLabel(front, Self.short.0)
      Thread.sleep(forTimeInterval: 0.8)
      let styledShot = XCUIScreen.main.screenshot().image.cgImage
      let area = defaultFront.union(front.frame).insetBy(dx: -4, dy: -4)
      let changed = changedPoints(defaultShot, styledShot, in: area)
      note("CF \(appearance) live apply: front \(defaultFront) → \(front.frame), changed \(changed)")
      XCTAssertGreaterThan(changed, 40, "Study front unchanged after picking American Typewriter + the accent")
      XCTAssertEqual(front.label, Self.short.0, "the accent split or changed study.front's text")
      snapshot("study-cardtype-applied", appearance: appearance)
      app.terminate()

      // AC 5: kept after a relaunch; Study comes up in the stored style.
      app = launch(api: .live(server.url))
      waitForLabel(el(app, "study.front"), Self.short.0)
      Thread.sleep(forTimeInterval: 0.8)
      let relaunched = XCUIScreen.main.screenshot().image.cgImage
      XCTAssertLessThan(changedPoints(styledShot, relaunched, in: area), 10, "Study front differs after a relaunch")
      openSettings(app)
      XCTAssertTrue(pickerShows(el(app, "settings.cardFont"), "American Typewriter"), "card font not kept")
      XCTAssertEqual(switchValue(el(app, "settings.firstLetter")), "1", "toggle not kept")
      resetCardStyle(app)
      app.terminate()
    }
  }

  // MARK: - AC 2, 3, 4, 6, 7, 8, 9, 10, 11

  @MainActor func testCardFont_study_light() throws { try study(.light, theme: "system") }
  @MainActor func testCardFont_study_dark() throws { try study(.dark, theme: "system") }

  /// AC 6 forest: typewriter + accent on the long card and the person card.
  @MainActor
  func testCardFont_study_forest() throws {
    XCUIDevice.shared.appearance = .dark
    let server = try startStub()
    defer { server.stop() }
    let app = launch(api: .live(server.url), arguments: Self.typewriter + Self.accent, theme: "forest")
    waitForLabel(el(app, "study.front"), Self.short.0)
    rateGood(app, back: Self.short.1, next: Self.apostrophe.0)
    rateGood(app, back: Self.apostrophe.1, next: Self.long.0)
    reveal(app, Self.long.1)
    assertLongLayout(app, "forest")
    assertTextColor(app, "study.back", Palette.forest.ink, background: Palette.forest.background)
    snapshot("study-typewriter-firstletter-long-a-forest", appearance: .dark)
    rateGood(app, back: nil, next: Self.cjk.0)
    rateGood(app, back: Self.cjk.1, next: nil)
    assertPerson(app, "forest")
    snapshot("study-typewriter-firstletter-person-forest", appearance: .dark)
  }

  @MainActor
  private func study(_ appearance: XCUIDevice.Appearance, theme: String) throws {
    XCUIDevice.shared.appearance = appearance
    let palette = Palette.of(appearance)
    let receded = RGB(0x8A, 0x8A, 0x88)

    // AC 2: the defaults (stated explicitly, so a stored value can't leak in) draw Study as before.
    var server = try startStub()
    var app = launch(api: .live(server.url), arguments: Self.systemNoAccent, theme: theme)
    let front = el(app, "study.front"), back = el(app, "study.back")
    waitForLabel(front, Self.short.0)
    Thread.sleep(forTimeInterval: 0.6)
    let defaultQ = (shot: XCUIScreen.main.screenshot().image.cgImage, frame: front.frame)
    reveal(app, Self.short.1)
    let defaultA = (shot: XCUIScreen.main.screenshot().image.cgImage, front: front.frame, back: back.frame)
    snapshot("study-default-short-a", appearance: appearance)
    app.terminate()
    server.stop()

    // AC 3, 7, 8 (no accent), 9, 10: American Typewriter.
    server = try startStub()
    app = launch(api: .live(server.url), arguments: Self.typewriter, theme: theme)
    waitForLabel(front, Self.short.0)
    Thread.sleep(forTimeInterval: 0.6)
    let q = XCUIScreen.main.screenshot().image.cgImage
    let qArea = defaultQ.frame.union(front.frame).insetBy(dx: -4, dy: -4)
    XCTAssertGreaterThan(changedPoints(defaultQ.shot, q, in: qArea), 40, "AC 3: the question isn't drawn differently")
    snapshot("study-typewriter-short-q", appearance: appearance)
    reveal(app, Self.short.1)
    let a = XCUIScreen.main.screenshot().image.cgImage
    let aArea = defaultA.back.union(back.frame).insetBy(dx: -4, dy: -4)
    XCTAssertGreaterThan(changedPoints(defaultA.shot, a, in: aArea), 40, "AC 3: the answer isn't drawn differently")
    // AC 3 chrome stays SF: the rating row and the toolbar are pixel-identical to the default run.
    for id in ["study.rate.again", "study.rate.good", "study.deck"] {
      let f = el(app, id).frame
      XCTAssertLessThan(changedPoints(defaultA.shot, a, in: f), 10, "AC 3: chrome \(id) changed with the card font")
    }
    assertTextColor(app, "study.back", palette.ink, background: palette.background)
    assertTextColor(app, "study.front", receded, background: palette.background)
    snapshot("study-typewriter-short-a", appearance: appearance)
    rateGood(app, back: nil, next: Self.apostrophe.0)
    rateGood(app, back: Self.apostrophe.1, next: Self.long.0)

    // AC 7: long question leading at the column edge, long answer wrapping, nothing clipped.
    let card = el(app, "study.card")
    XCTAssertEqual(front.frame.minX, card.frame.minX, accuracy: 1, "long question not at the column edge: \(front.frame)")
    assertTextsReadable(in: app)
    snapshot("study-typewriter-long-q", appearance: appearance)
    reveal(app, Self.long.1)
    assertLongLayout(app, "typewriter")
    snapshot("study-typewriter-long-a", appearance: appearance)

    // AC 10: inline edit of the long answer: the field keeps the text's frame (font and line spacing), and the
    // text doesn't move against the question when editing starts or ends (the card may scroll above the keyboard).
    let backText = back.frame, frontText = front.frame
    let beforeEdit = XCUIScreen.main.screenshot().image.cgImage
    back.doubleTap()  // 050: double tap edits
    let field = el(app, "study.backField")
    XCTAssertTrue(field.waitFor(timeout: 5), "study.backField missing after the tap")
    XCTAssertTrue(app.keyboards.firstMatch.waitFor(timeout: 5), "no keyboard after the tap")
    Thread.sleep(forTimeInterval: 0.8)
    let dy = front.frame.minY - frontText.minY
    note("CF \(appearance) edit: text \(backText) field \(field.frame), card scrolled \(dy)")
    XCTAssertEqual(field.frame.minY - front.frame.maxY, backText.minY - frontText.maxY, accuracy: 1.5,
                   "AC 10: gap question → field changed \(backText) → \(field.frame)")
    XCTAssertEqual(field.frame.height, backText.height, accuracy: 2.5, "AC 10: field height \(field.frame) vs \(backText)")
    XCTAssertEqual(field.frame.minX, backText.minX, accuracy: 1.5, "AC 10: field left edge moved")
    let editing = XCUIScreen.main.screenshot().image.cgImage
    // Glyphs in place (the card's scroll aside): only the caret may differ inside the text's frame.
    let jump = changedPoints(beforeEdit, editing, in: backText, shiftedBy: dy)
    note("CF \(appearance) edit: changed points in the answer \(jump)")
    XCTAssertLessThan(jump, 300, "AC 10: the answer text jumped when editing started (\(jump) points changed)")
    snapshot("study-typewriter-editing-long-a", appearance: appearance)
    let done = app.keyboards.buttons.matching(NSPredicate(format: "label ==[c] 'done'")).firstMatch
    XCTAssertTrue(done.waitFor(timeout: 3), "keyboard has no Done key")
    done.tap()
    waitForAbsence(field, "backField still shown after Done")
    waitForLabel(back, Self.long.1)
    XCTAssertTrue(poll(timeout: 3) { !app.keyboards.firstMatch.exists }, "keyboard still up after Done")
    Thread.sleep(forTimeInterval: 1)
    XCTAssertEqual(back.frame.minY, backText.minY, accuracy: 1, "AC 10: answer moved after the edit")
    XCTAssertEqual(back.frame.height, backText.height, accuracy: 1, "AC 10: answer height changed after the edit")
    let afterEdit = XCUIScreen.main.screenshot().image.cgImage
    XCTAssertLessThan(changedPoints(beforeEdit, afterEdit, in: backText), 10, "AC 10: the answer moved after Done")
    rateGood(app, back: nil, next: Self.cjk.0)

    // AC 8 without the accent: every glyph drawn (judged on the screenshot).
    reveal(app, Self.cjk.1)
    assertTextsReadable(in: app)
    snapshot("study-typewriter-cjk-emoji-noaccent", appearance: appearance)
    rateGood(app, back: nil, next: nil)

    // AC 9: person card, name prompt → photo + description.
    assertPerson(app, "typewriter")
    snapshot("study-typewriter-person", appearance: appearance)
    app.terminate()
    server.stop()

    // AC 4: SF + accent.
    server = try startStub()
    app = launch(api: .live(server.url), arguments: Self.accent, theme: theme)
    waitForLabel(front, Self.short.0)
    reveal(app, Self.short.1)
    let accented = XCUIScreen.main.screenshot().image.cgImage
    XCTAssertGreaterThan(changedPoints(defaultA.shot, accented, in: aArea), 10, "AC 4: no heavier first letter on the answer")
    assertTextColor(app, "study.back", palette.ink, background: palette.background)
    assertTextColor(app, "study.front", receded, background: palette.background)
    snapshot("study-firstletter-short-a", appearance: appearance)
    rateGood(app, back: nil, next: Self.apostrophe.0)
    reveal(app, Self.apostrophe.1)
    snapshot("study-firstletter-apostrophe", appearance: appearance)
    app.terminate()
    server.stop()

    // AC 4, 7, 8, 9, 11: both on.
    server = try startStub()
    app = launch(api: .live(server.url), arguments: Self.typewriter + Self.accent, theme: theme)
    waitForLabel(front, Self.short.0)
    snapshot("study-typewriter-firstletter-short-q", appearance: appearance)
    rateGood(app, back: Self.short.1, next: Self.apostrophe.0)
    reveal(app, Self.apostrophe.1)
    snapshot("study-typewriter-firstletter-apostrophe", appearance: appearance)
    rateGood(app, back: nil, next: Self.long.0)
    reveal(app, Self.long.1)
    assertLongLayout(app, "both")
    assertTextColor(app, "study.back", palette.ink, background: palette.background)
    assertTextColor(app, "study.front", receded, background: palette.background)
    let liveLong = (shot: XCUIScreen.main.screenshot().image.cgImage, front: front.frame, back: back.frame)
    snapshot("study-typewriter-firstletter-long-a", appearance: appearance)
    rateGood(app, back: nil, next: Self.cjk.0)
    snapshot("study-typewriter-cjk-emoji-q", appearance: appearance)
    reveal(app, Self.cjk.1)
    assertTextsReadable(in: app)
    snapshot("study-typewriter-cjk-emoji", appearance: appearance)

    // AC 11: the past card (the long one) is drawn like the live one was: same frames, same glyphs.
    edgeSwipe(app, from: 0, to: 0.7)
    XCTAssertTrue(el(app, "study.pastCard").waitFor(timeout: 5), "no past card after the back swipe")
    waitForLabel(front, Self.long.0)
    waitForLabel(back, Self.long.1)
    Thread.sleep(forTimeInterval: 0.8)
    note("CF \(appearance) past: front \(liveLong.front) → \(front.frame), back \(liveLong.back) → \(back.frame)")
    XCTAssertEqual(front.frame.minX, liveLong.front.minX, accuracy: 1, "AC 11: past question placed differently")
    XCTAssertEqual(front.frame.size.height, liveLong.front.size.height, accuracy: 1, "AC 11: past question height")
    XCTAssertEqual(back.frame.size.height, liveLong.back.size.height, accuracy: 1, "AC 11: past answer height")
    let past = XCUIScreen.main.screenshot().image.cgImage
    let pastDy = front.frame.minY - liveLong.front.minY
    if abs(pastDy) < 0.5 {
      XCTAssertLessThan(changedPoints(liveLong.shot, past, in: liveLong.back), 20, "AC 11: past answer drawn differently")
    }
    snapshot("study-typewriter-firstletter-past", appearance: appearance)
    edgeSwipe(app, from: 1, to: 0.3)
    waitForLabel(front, Self.cjk.0)
    rateGood(app, back: Self.cjk.1, next: nil)
    assertPerson(app, "both")
    snapshot("study-typewriter-firstletter-person", appearance: appearance)
    app.terminate()
    server.stop()
  }

  // MARK: - Checks

  /// AC 7: the long question leads at the column edge, the long answer starts on the same edge, wraps to several lines
  /// inside the column, below the question; nothing overlaps or leaves the window.
  @MainActor
  private func assertLongLayout(_ app: XCUIApplication, _ context: String) {
    let card = el(app, "study.card").frame, front = el(app, "study.front").frame, back = el(app, "study.back").frame
    note("CF \(context) long: card \(card) front \(front) back \(back)")
    XCTAssertEqual(front.minX, card.minX, accuracy: 1, "\(context): long question not at the column edge")
    XCTAssertEqual(back.minX, card.minX, accuracy: 1, "\(context): long answer not at the column edge")
    XCTAssertLessThanOrEqual(back.maxX, card.maxX + 1, "\(context): long answer past the column")
    XCTAssertGreaterThanOrEqual(back.minY, front.maxY - 1, "\(context): answer not under the question")
    XCTAssertGreaterThan(back.height, 60, "\(context): long answer not wrapped onto several lines \(back)")
    assertTextsReadable(in: app)
  }

  /// AC 9: the person card (name prompt) reveals photo, name, description; texts are one element each.
  @MainActor
  private func assertPerson(_ app: XCUIApplication, _ context: String) {
    let name = app.staticTexts.matching(NSPredicate(format: "label == %@", Self.person.name)).firstMatch
    XCTAssertTrue(name.waitFor(timeout: 10), "\(context): person name not shown as one text")
    XCTAssertTrue(el(app, "study.reveal").waitFor(timeout: 5), "\(context): person card not unrevealed")
    el(app, "study.reveal").tap()
    let photo = el(app, "study.photo")
    XCTAssertTrue(photo.waitFor(timeout: 5), "\(context): no study.photo in the answer")
    waitForLabel(photo, "Photo")
    let description = app.staticTexts.matching(NSPredicate(format: "label == %@", Self.person.description)).firstMatch
    XCTAssertTrue(description.waitFor(timeout: 5), "\(context): description not shown as one text")
    Thread.sleep(forTimeInterval: 0.8)
    assertTextsReadable(in: app)
  }

  // MARK: - Helpers

  /// Four basic cards in order (short, long, CJK + emoji) then the person (name → photo + description), all due now.
  private func startStub() throws -> StubAPIServer {
    let base = Date(timeIntervalSince1970: 1_767_225_600)
    let pairs = [Self.short, Self.apostrophe, Self.long, Self.cjk]
    let cards = pairs.enumerated().map { i, c in
      StubDeck.Card(id: "C0F0C0F\(i)-0000-0000-0000-00000000000\(i)", front: c.0, back: c.1,
                    due: base.addingTimeInterval(Double(i) * 60), createdAt: base.addingTimeInterval(Double(i) * 60))
    }
    let server = StubAPIServer()
    try server.start()  // first: the photo URL needs its port
    let ada = StubDeck.Note(type: "person", fields: [
      "photo": server.url + "/photos/ada.png", "name": Self.person.name, "description": Self.person.description],
      cards: [.init(prompt: ["name"], answer: ["photo", "description"], due: base.addingTimeInterval(600))])
    let deck = StubDeck(cards, notes: [ada])
    server.handler = { request in
      let route = StubDeck.route(request.path)
      guard request.method == "POST", route.hasSuffix("/review") else { return deck.handle(request) }
      let id = String(route.dropFirst("/cards/".count).dropLast("/review".count))
      guard let found = deck.cards.first(where: { $0.id.lowercased() == id.lowercased() }) else {
        return .init(status: 404, body: "{}")
      }
      deck.remove(id: id)
      return .init(body: StubDeck.json(found))
    }
    return server
  }

  @MainActor
  private func reveal(_ app: XCUIApplication, _ answer: String) {
    revealCard(app, back: answer)
    XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 3), "ratings missing")
    Thread.sleep(forTimeInterval: 0.8)  // lift and crossfade settled
  }

  /// Reveals (when `back` is given), rates Good and waits for `next` (nil: the person card, which has no study.front
  /// label of its own to wait on).
  @MainActor
  private func rateGood(_ app: XCUIApplication, back: String?, next: String?) {
    if let back { reveal(app, back) }
    el(app, "study.rate.good").tap()
    if let next { waitForLabel(el(app, "study.front"), next) }
    Thread.sleep(forTimeInterval: 0.6)  // fade-in done
  }

  @MainActor
  private func edgeSwipe(_ app: XCUIApplication, from: Double, to: Double) {
    let window = app.windows.firstMatch.frame
    let origin = app.coordinate(withNormalizedOffset: .zero)
    let startX = from == 0 ? 0 : window.width * from - 1
    origin.withOffset(CGVector(dx: startX, dy: window.midY))
      .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: window.width * to, dy: window.midY)))
  }

  @MainActor
  private func openSettings(_ app: XCUIApplication) {
    let deck = el(app, "study.deck")
    XCTAssertTrue(deck.waitFor(timeout: 10), "study.deck missing")
    deck.tap()
    waitForDeckTitle(app)
    let gear = el(app, "deck.settings")
    XCTAssertTrue(gear.waitFor(timeout: 5), "deck.settings missing")
    gear.tap()
    waitForSheet(app, "Settings")
  }

  /// Closes Settings, then the deck under it.
  @MainActor
  private func closeSettings(_ app: XCUIApplication) {
    el(app, "settings.close").tap()
    waitForAbsence(sheetBar(app, "Settings"), "settings still open")
    swipeSheetDown(app, from: deckTitle(app))
    waitForAbsence(deckTitle(app), "deck still open")
  }

  /// In open Settings: System and off.
  @MainActor
  private func resetCardStyle(_ app: XCUIApplication) {
    let font = el(app, "settings.cardFont")
    if !pickerShows(font, "System") {
      font.tap()
      let system = menuOption(app, "System")
      XCTAssertTrue(system.waitFor(timeout: 5), "no System in the Card font menu")
      system.tap()
      XCTAssertTrue(poll(timeout: 3) { self.pickerShows(font, "System") }, "card font not back to System")
    }
    setSwitch(app, el(app, "settings.firstLetter"), on: false)
  }

  /// The Settings test writes the stored values: put them back even when it fails.
  @MainActor
  private func resetCardStyleOnTeardown() {
    addTeardownBlock { @MainActor in
      let app = self.launch(api: .mock)
      self.openSettings(app)
      self.resetCardStyle(app)
      app.terminate()
    }
  }

  private func pickerShows(_ picker: XCUIElement, _ title: String) -> Bool {
    (picker.value as? String) == title || picker.label.hasSuffix(title)
  }

  private func switchValue(_ toggle: XCUIElement) -> String {
    (toggle.value as? String) ?? "\(String(describing: toggle.value))"
  }

  /// Sets the switch to `on`: taps the switch itself (the row's inner UISwitch; a tap on the row's centre lands on
  /// the label, which doesn't toggle), then waits for the value. On a slow runner the value can take seconds to
  /// change: tap again only when it still shows the old value after that wait, so a late first tap can't be undone.
  @MainActor
  private func setSwitch(_ app: XCUIApplication, _ toggle: XCUIElement, on: Bool) {
    let want = on ? "1" : "0"
    for _ in 0..<2 where switchValue(toggle) != want {
      let inner = toggle.switches.firstMatch
      if inner.exists && inner.isHittable { inner.tap() } else {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
      }
      _ = poll(timeout: 10) { self.switchValue(toggle) == want }
    }
    XCTAssertEqual(switchValue(toggle), want, "settings.firstLetter not \(want)")
  }

  /// An option of an open menu Picker, matched by label or identifier (iOS 26 and 27 expose the titles differently).
  @MainActor
  private func menuOption(_ app: XCUIApplication, _ title: String) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", title, title)).firstMatch
  }

  /// Like `changedPoints`, with `b` read `dy` points lower than `a` (the content scrolled by `dy`).
  private func changedPoints(_ a: CGImage?, _ b: CGImage?, in rect: CGRect, shiftedBy dy: CGFloat) -> Int {
    guard let a, let b else { return .max }
    let pa = ColorProbe(at3x: a), pb = ColorProbe(at3x: b)
    let moved = rect.offsetBy(dx: 0, dy: dy)
    return zip(pa.colors(in: rect, step: 0.5), pb.colors(in: moved, step: 0.5)).filter { $0.distance(to: $1) > 60 }.count
  }

  private func note(_ line: String) {
    print(line)
    XCTContext.runActivity(named: line) { _ in }
  }
}
