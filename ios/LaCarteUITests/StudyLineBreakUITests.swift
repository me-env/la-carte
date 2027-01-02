import XCTest

/// docs/design-system.md, "Line breaking" (iOS), light and dark, on a stub deck:
/// - a short phrase stays one centred line;
/// - a long multi-word centred question is balanced: its two lines have even widths, not a full line over a stub;
/// - a one-word side (a long German compound) is not balanced: it wraps (hyphenates) with a full first line, and its
///   ink and frame stay inside the card column and the screen (no clipping);
/// - layout D: under a centred question whose widest line fills the column, a leading answer is a block no wider than
///   that line and centred on it (spec 042 AC 3);
/// - the caught-up title (`study.message`), the empty message and its detail (`study.message`, `study.detail`) still
///   resolve now that `.balancedLines()` wraps them (reviewer's request).
final class StudyLineBreakUITests: XCTestCase {
  static let phrase = ("to run, ran, run", "courir, couru, courant (v., irregular)")
  static let question = ("What is the largest planet in the Solar System?",
                         "Jupiter, a gas giant mostly made of hydrogen and helium")
  static let wide = ("Which river flows through Vienna, Budapest, Belgrade and Bratislava?",
                     "The Danube, Europe's second-longest river: it rises in the Black Forest and runs through ten "
                       + "countries to the Black Sea")
  static let compound = ("Donaudampfschifffahrtsgesellschaftskapitän", "Danube steamship company captain")

  override func setUp() {
    continueAfterFailure = true
  }

  @MainActor func testStudyLineBreak_light() throws { try run(.light) }
  @MainActor func testStudyLineBreak_dark() throws { try run(.dark) }

  @MainActor
  private func run(_ appearance: XCUIDevice.Appearance) throws {
    XCUIDevice.shared.appearance = appearance
    let base = Date(timeIntervalSince1970: 1_767_225_600)
    let cases = [Self.phrase, Self.question, Self.wide, Self.compound]
    var cards = cases.enumerated().map { i, c in
      StubDeck.Card(id: "B0B0B0B\(i)-0000-0000-0000-00000000000\(i)", front: c.0, back: c.1,
                    due: base.addingTimeInterval(Double(i) * 60), createdAt: base.addingTimeInterval(Double(i) * 60))
    }
    // Due tomorrow: once the four are rated, the deck is caught up.
    let tomorrow = Date().addingTimeInterval(24 * 3600)
    cards.append(StubDeck.Card(id: "B0B0B0B9-0000-0000-0000-000000000009", front: "la mer", back: "the sea",
                               state: "review", due: tomorrow, createdAt: base))
    let server = try startReviewStub(cards)
    defer { server.stop() }
    let app = launch(api: .live(server.url))
    let card = el(app, "study.card"), front = el(app, "study.front"), back = el(app, "study.back")
    let window = app.windows.firstMatch.frame

    // Short phrase: one centred line, its answer centred too.
    waitForLabel(front, Self.phrase.0)
    Thread.sleep(forTimeInterval: 0.6)
    var lines = inkLines(app, front.frame, card.frame)
    note("LB \(appearance) phrase front \(front.frame) card \(card.frame) lines \(lines)")
    XCTAssertEqual(lines.count, 1, "phrase: not one line \(lines)")
    if let l = lines.first { XCTAssertEqual(l.midX, card.frame.midX, accuracy: 2, "phrase: not centred \(l)") }
    snapshot("study-wrap-phrase-front", appearance: appearance)
    reveal(app, Self.phrase.1)
    lines = inkLines(app, back.frame, card.frame)
    note("LB \(appearance) phrase back \(back.frame) lines \(lines)")
    for l in lines { XCTAssertEqual(l.midX, card.frame.midX, accuracy: 2, "phrase answer: line not centred \(l)") }
    snapshot("study-wrap-phrase-back", appearance: appearance)
    rateGood(app, next: Self.question.0)

    // Long multi-word question: two centred lines of even width (balanced).
    lines = inkLines(app, front.frame, card.frame)
    note("LB \(appearance) question front \(front.frame) lines \(lines)")
    XCTAssertEqual(lines.count, 2, "question: not two lines \(lines)")
    if lines.count == 2 {
      let ratio = min(lines[0].width, lines[1].width) / max(lines[0].width, lines[1].width)
      note("LB \(appearance) question line widths \(lines.map(\.width)) ratio \(ratio)")
      XCTAssertGreaterThan(ratio, 0.6, "question: lines not balanced \(lines)")
      XCTAssertLessThan(max(lines[0].width, lines[1].width), card.frame.width * 0.9,
                        "question: a line spans the column, so it isn't balanced \(lines)")
    }
    for l in lines { XCTAssertEqual(l.midX, card.frame.midX, accuracy: 2, "question: line not centred \(l)") }
    snapshot("study-wrap-question-front", appearance: appearance)
    reveal(app, Self.question.1)
    snapshot("study-wrap-question-back", appearance: appearance)
    rateGood(app, next: Self.wide.0)

    // Layout D: centred 2-line question whose widest line fills the column; the 3-line answer is leading on it.
    snapshot("study-wrap-wide-front", appearance: appearance)
    reveal(app, Self.wide.1)
    let q = inkLines(app, front.frame, card.frame), a = inkLines(app, back.frame, card.frame)
    note("LB \(appearance) wide front \(front.frame) back \(back.frame) q \(q) a \(a)")
    XCTAssertEqual(q.count, 2, "wide: question not two lines \(q)")
    XCTAssertGreaterThanOrEqual(a.count, 2, "wide: answer not multi-line \(a)")
    if let widest = q.max(by: { $0.width < $1.width }) {
      XCTAssertGreaterThanOrEqual(widest.width, card.frame.width * 0.85 - 2, "wide fixture: widest line < 85 % \(widest)")
      // Spec 042 AC 3: the answer block is no wider than that line and centred on it.
      assertLayoutD(a, widest, "wide \(appearance)")
    }
    snapshot("study-wrap-wide-back", appearance: appearance)
    rateGood(app, next: Self.compound.0)

    // One long word: wraps with a hyphen, not balanced (full first line), nothing clipped.
    let f = front.frame
    lines = inkLines(app, f, card.frame)
    note("LB \(appearance) compound front \(f) card \(card.frame) window \(window) lines \(lines)")
    XCTAssertGreaterThanOrEqual(lines.count, 2, "compound: doesn't wrap \(lines)")
    XCTAssertGreaterThanOrEqual(f.minX, window.minX, "compound: frame off screen \(f)")
    XCTAssertLessThanOrEqual(f.maxX, window.maxX, "compound: frame off screen \(f)")
    XCTAssertGreaterThanOrEqual(f.minX, card.frame.minX - 1, "compound: frame wider than the column \(f)")
    XCTAssertLessThanOrEqual(f.maxX, card.frame.maxX + 1, "compound: frame wider than the column \(f)")
    for l in lines {
      XCTAssertGreaterThanOrEqual(l.minX, card.frame.minX - 1, "compound: ink past the column \(l)")
      XCTAssertLessThanOrEqual(l.maxX, card.frame.maxX + 1, "compound: ink past the column \(l)")
      XCTAssertGreaterThan(l.minX, f.minX - 2, "compound: ink outside its frame (clipped?) \(l) vs \(f)")
      XCTAssertLessThan(l.maxX, f.maxX + 2, "compound: ink outside its frame (clipped?) \(l) vs \(f)")
    }
    if let first = lines.first {
      XCTAssertGreaterThan(first.width, card.frame.width * 0.8, "compound: first line not full, balanced? \(lines)")
    }
    snapshot("study-wrap-compound-front", appearance: appearance)
    reveal(app, Self.compound.1)
    snapshot("study-wrap-compound-back", appearance: appearance)

    // Caught up: the balanced title keeps its id.
    el(app, "study.rate.good").tap()
    let message = el(app, "study.message")
    waitForLabel(message, "All caught up")
    Thread.sleep(forTimeInterval: 0.6)
    note("LB \(appearance) caught up message \(message.frame) type \(message.elementType.rawValue)")
    XCTAssertTrue(window.contains(message.frame) && message.frame.width > 0, "caught up: message frame \(message.frame)")
    snapshot("study-wrap-caught-up", appearance: appearance)
    app.terminate()

    // Empty deck: message and detail keep their ids.
    let empty = try startReviewStub([])
    defer { empty.stop() }
    let app2 = launch(api: .live(empty.url))
    let message2 = el(app2, "study.message"), detail = el(app2, "study.detail")
    waitForLabel(message2, "No cards yet")
    waitForLabel(detail, "Ask your agent to add some")
    Thread.sleep(forTimeInterval: 0.6)
    note("LB \(appearance) empty message \(message2.frame) detail \(detail.frame)")
    XCTAssertTrue(window.contains(message2.frame) && message2.frame.width > 0, "empty: message frame \(message2.frame)")
    XCTAssertTrue(window.contains(detail.frame) && detail.frame.width > 0, "empty: detail frame \(detail.frame)")
    XCTAssertGreaterThanOrEqual(detail.frame.minY, message2.frame.maxY - 1, "empty: detail not under the message")
    XCTAssertEqual(message2.frame.midX, window.midX, accuracy: 2, "empty: message not centred")
    XCTAssertEqual(detail.frame.midX, window.midX, accuracy: 2, "empty: detail not centred")
    snapshot("study-wrap-empty", appearance: appearance)
    app2.terminate()
  }

  // MARK: - Helpers

  @MainActor
  private func reveal(_ app: XCUIApplication, _ answer: String) {
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), answer)
    XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 3), "ratings missing")
    Thread.sleep(forTimeInterval: 0.8)  // lift and crossfade settled
  }

  @MainActor
  private func rateGood(_ app: XCUIApplication, next: String) {
    el(app, "study.rate.good").tap()
    waitForLabel(el(app, "study.front"), next)
    Thread.sleep(forTimeInterval: 0.6)  // fade-in done
  }

  @MainActor
  private func startReviewStub(_ cards: [StubDeck.Card]) throws -> StubAPIServer {
    let deck = StubDeck(cards)
    let server = StubAPIServer { request in
      let route = StubDeck.route(request.path)
      guard request.method == "POST", route.hasSuffix("/review") else { return deck.handle(request) }
      let id = String(route.dropFirst("/cards/".count).dropLast("/review".count))
      guard let found = deck.cards.first(where: { $0.id.lowercased() == id.lowercased() }) else {
        return .init(status: 404, body: "{}")
      }
      deck.remove(id: id)
      return .init(body: StubDeck.json(found))
    }
    try server.start()
    return server
  }

  private func note(_ line: String) {
    print(line)
    XCTContext.runActivity(named: line) { _ in }
  }
}

// MARK: - Person card description rows (docs/design-system.md, "Line breaking", user feedback Dec 2026)

/// A long person description, as the question (description → name + photo) and as the caption (name → photo +
/// description), plus one with the user's own newline. Light, dark and forest; the 041 typewriter font with the
/// heavier first letter in light and forest. Checks: the text is found by its full label (VoiceOver string unchanged);
/// as the question it's left-aligned (even left edge), its block centred on the card, the last line at least about
/// half the widest; as the caption every line is centred on the photo, the block within the caption width (photo +
/// Theme.Spacing.l each side, 288 pt), a notch (a line wider than the one above) at most 15 % of that width; frames
/// inside the screen; one copy of the text after reveal and on the past card.
extension StudyLineBreakUITests {
  /// One sentence, no " — ": unshaped, so it keeps 042's paragraph (spec 063 AC 16). A "role — details" text is
  /// drawn as shaped lines instead (063 AC 12, 14), checked in `PersonDescriptionUITests`.
  static let longDescription = "Solutions Engineer, Field Engineering EMEA, Lyon, SE staffed full-time on the "
    + "Harbor Freight Assistant project (Jul 2026–Feb 2027), joined Acme in Jun 2026."
  static let newlineDescription = "Head baker at the corner bakery since 2019.\nRuns the Saturday bread class for "
    + "kids and the Sunday market stall by the river."
  static let systemFont = ["-cardFont", "system", "-cardFirstLetter", "<false/>"]
  static let typewriter = ["-cardFont", "americanTypewriter", "-cardFirstLetter", "<true/>"]
  /// Theme.Spacing.l: the caption is the photo plus this on each side.
  static let captionInset: CGFloat = 24

  @MainActor func testStudyLineBreak_personDescription_light() throws {
    try runPerson(.light, theme: "system", font: Self.systemFont, suffix: "")
  }
  @MainActor func testStudyLineBreak_personDescription_dark() throws {
    try runPerson(.dark, theme: "system", font: Self.systemFont, suffix: "")
  }
  @MainActor func testStudyLineBreak_personDescription_forest() throws {
    try runPerson(.light, theme: "forest", font: Self.systemFont, suffix: "-forest")
  }
  @MainActor func testStudyLineBreak_personDescription_typewriter_light() throws {
    try runPerson(.light, theme: "system", font: Self.typewriter, suffix: "-typewriter")
  }
  @MainActor func testStudyLineBreak_personDescription_typewriter_forest() throws {
    try runPerson(.light, theme: "forest", font: Self.typewriter, suffix: "-typewriter-forest")
  }

  private enum Prompt { case name, description }

  @MainActor
  private func runPerson(_ appearance: XCUIDevice.Appearance, theme: String, font: [String], suffix: String) throws {
    XCUIDevice.shared.appearance = appearance
    let server = StubAPIServer()
    try server.start()  // first: the photo URLs need its port
    let base = Date(timeIntervalSince1970: 1_767_225_600)
    let cases: [(name: String, description: String, prompt: Prompt, tag: String)] = [
      ("Camille Durand", Self.longDescription, .description, "long-q"),
      ("Bastien Roy", Self.longDescription, .name, "long-caption"),
      ("Mila Hart", Self.newlineDescription, .description, "newline-q"),
      ("Jonas Peel", Self.newlineDescription, .name, "newline-caption"),
    ]
    let notes = cases.enumerated().map { i, c -> StubDeck.Note in
      let (prompt, answer): ([String], [String]) = c.prompt == .name
        ? (["name"], ["photo", "description"]) : (["description"], ["name", "photo"])
      return StubDeck.Note(type: "person", fields: ["photo": server.url + "/photos/e\(i).png", "name": c.name,
                                                    "description": c.description],
                           cards: [.init(prompt: prompt, answer: answer, state: "review",
                                         due: base.addingTimeInterval(Double(i) * 60))])
    }
    // A last plain card, so the deck isn't caught up after the four.
    let sea = StubDeck.Card(id: "B0B0B0C0-0000-0000-0000-000000000010", front: "la mer", back: "the sea",
                            state: "review", due: base.addingTimeInterval(600), createdAt: base)
    let deck = StubDeck([sea], notes: notes)
    server.handler = deck.handle
    defer { server.stop() }
    let app = launch(api: .live(server.url), arguments: font, theme: theme)
    let window = app.windows.firstMatch.frame
    let card = el(app, "study.card")
    var pastCaption: CGRect = .null

    for (i, c) in cases.enumerated() {
      let ctx = "\(c.tag)\(suffix) \(appearance)"
      let desc = text(app, c.description)
      if c.prompt == .description {
        XCTAssertTrue(desc.waitFor(timeout: 10), "\(ctx): description question not found by its label")
        XCTAssertTrue(el(app, "study.answerHint").waitFor(timeout: 5), "\(ctx): no hint")
        Thread.sleep(forTimeInterval: 0.6)
        let f = desc.frame, cardF = card.frame
        let lines = inkLines(app, f, cardF)
        note("PE \(ctx) question frame \(f) card \(cardF) lines \(lines) widths \(lines.map { Int($0.width) })")
        assertOnScreen(f, window, ctx)
        XCTAssertGreaterThanOrEqual(lines.count, 3, "\(ctx): question not 3+ lines \(lines)")
        XCTAssertEqual(f.midX, cardF.midX, accuracy: 2, "\(ctx): question block not centred on the card \(f)")
        if let first = lines.first {
          for l in lines {
            XCTAssertEqual(l.minX, first.minX, accuracy: 4, "\(ctx): question line not left-aligned \(l) vs \(first)")
          }
        }
        if c.description == Self.longDescription, let last = lines.last, let widest = lines.map(\.width).max() {
          XCTAssertGreaterThanOrEqual(last.width, widest * 0.45, "\(ctx): stub last line \(last) widest \(widest)")
        }
        snapshot("person-even-\(c.tag)\(suffix)", appearance: appearance)
      } else {
        XCTAssertTrue(text(app, c.name).waitFor(timeout: 10), "\(ctx): name question not shown")
        Thread.sleep(forTimeInterval: 0.6)
      }

      el(app, "study.reveal").tap()
      Thread.sleep(forTimeInterval: 0.12)
      snapshot("person-even-\(c.tag)-revealing\(suffix)", appearance: appearance)
      let photo = el(app, "study.photo")
      XCTAssertTrue(photo.waitFor(timeout: 5), "\(ctx): no photo after reveal")
      waitForLabel(photo, "Photo")
      XCTAssertTrue(desc.waitFor(timeout: 5), "\(ctx): caption not found by its label")
      Thread.sleep(forTimeInterval: 0.9)
      XCTAssertEqual(copies(app, c.description), 1, "\(ctx): description shown more than once after reveal")
      let f = desc.frame, p = photo.frame
      assertCaption(app, f, photo: p, card: card.frame, window: window,
                    monotonic: c.description == Self.longDescription, ctx)
      if i == 1 { pastCaption = f }
      snapshot("person-even-\(c.tag)-revealed\(suffix)", appearance: appearance)
      el(app, "study.rate.good").tap()

      // Past card: swipe back to the long caption, same frame, one copy, then forward again.
      if i == 1 {
        XCTAssertTrue(text(app, cases[2].description).waitFor(timeout: 10), "\(ctx): next card not shown")
        Thread.sleep(forTimeInterval: 0.6)
        edgeSwipe(app, from: 0, to: 0.7)
        XCTAssertTrue(el(app, "study.pastCard").waitFor(timeout: 5), "\(ctx): no past card after the back swipe")
        Thread.sleep(forTimeInterval: 0.9)
        let past = text(app, c.description)
        XCTAssertTrue(past.waitFor(timeout: 5), "\(ctx): past caption not found by its label")
        XCTAssertEqual(copies(app, c.description), 1, "\(ctx): description shown more than once on the past card")
        note("PE \(ctx) past caption \(past.frame) live \(pastCaption)")
        XCTAssertEqual(past.frame.minX, pastCaption.minX, accuracy: 1, "\(ctx): past caption placed differently")
        XCTAssertEqual(past.frame.width, pastCaption.width, accuracy: 1, "\(ctx): past caption broken differently")
        XCTAssertEqual(past.frame.height, pastCaption.height, accuracy: 1, "\(ctx): past caption broken differently")
        snapshot("person-even-\(c.tag)-past\(suffix)", appearance: appearance)
        edgeSwipe(app, from: 1, to: 0.3)
        XCTAssertTrue(poll(timeout: 5) { !self.el(app, "study.pastCard").exists }, "\(ctx): still on the past card")
        Thread.sleep(forTimeInterval: 0.6)
        snapshot("person-even-\(c.tag)-back-to-live\(suffix)", appearance: appearance)
      }
    }
    waitForLabel(el(app, "study.front"), "la mer")
    app.terminate()
  }

  /// Caption: inside the screen and within the caption width (photo + `captionInset` each side, ± 1 pt), every line
  /// centred on the photo, and (for a text without the user's newline) no notch above 15 % of the caption width.
  /// A notch is allowed only where unbreakable words force it (docs/design-system.md, "Line breaking").
  @MainActor @discardableResult
  private func assertCaption(_ app: XCUIApplication, _ f: CGRect, photo p: CGRect, card: CGRect, window: CGRect,
                             monotonic: Bool, _ ctx: String) -> [Line] {
    let lines = inkLines(app, f, card)
    note("PE \(ctx) caption frame \(f) photo \(p) lines \(lines) widths \(lines.map { Int($0.width) })")
    assertOnScreen(f, window, ctx)
    let cap = p.insetBy(dx: -Self.captionInset, dy: 0)
    XCTAssertGreaterThanOrEqual(f.minX, cap.minX - 1, "\(ctx): caption wider than the caption width \(f) vs \(cap)")
    XCTAssertLessThanOrEqual(f.maxX, cap.maxX + 1, "\(ctx): caption wider than the caption width \(f) vs \(cap)")
    XCTAssertGreaterThan(f.minY, p.maxY, "\(ctx): caption not under the photo")
    XCTAssertGreaterThanOrEqual(lines.count, 3, "\(ctx): caption not 3+ lines \(lines)")
    for l in lines {
      XCTAssertEqual(l.midX, p.midX, accuracy: 3, "\(ctx): caption line not centred on the photo \(l)")
      XCTAssertGreaterThanOrEqual(l.minX, cap.minX - 1, "\(ctx): caption ink past the caption width \(l)")
      XCTAssertLessThanOrEqual(l.maxX, cap.maxX + 1, "\(ctx): caption ink past the caption width \(l)")
    }
    if monotonic {
      for (a, b) in zip(lines, lines.dropFirst()) {
        XCTAssertLessThanOrEqual(b.width - a.width, cap.width * 0.15,
                                 "\(ctx): caption notch > 15 % of \(cap.width) pt \(b) vs \(a)")
      }
    }
    return lines
  }

  private func assertOnScreen(_ f: CGRect, _ window: CGRect, _ ctx: String) {
    XCTAssertTrue(f.width > 0 && window.contains(f), "\(ctx): text frame \(f) not inside the screen \(window)")
  }

  @MainActor
  private func text(_ app: XCUIApplication, _ label: String) -> XCUIElement {
    app.staticTexts.matching(NSPredicate(format: "label == %@", label)).firstMatch
  }

  /// On-screen static texts with this label (a ghost copy of a crossfade would make it 2).
  @MainActor
  private func copies(_ app: XCUIApplication, _ label: String) -> Int {
    let window = app.windows.firstMatch.frame
    return app.staticTexts.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
      .filter { $0.exists && !$0.frame.isEmpty && $0.frame.intersects(window) }.count
  }

  /// A horizontal pan at mid-height (CardFontUITests' edge swipe: 0 = x 0, 1 = the screen's last point).
  @MainActor
  private func edgeSwipe(_ app: XCUIApplication, from: Double, to: Double) {
    let window = app.windows.firstMatch.frame
    let origin = app.coordinate(withNormalizedOffset: .zero)
    let start = origin.withOffset(CGVector(dx: from == 0 ? 0 : window.width * from - 1, dy: window.midY))
    let end = origin.withOffset(CGVector(dx: window.width * to, dy: window.midY))
    start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0)
  }
}

// MARK: - Spec 042: long answer layout

/// Spec 042 (docs/specs/042-long-answer-layout.md), light and dark, synthetic cards only:
/// - AC 1, 2: basic card, centred question, long back B: 3+ lines on one left edge, last ≥ 50 % of the widest, the block
///   (left edge + widest / 2) within 4 pt of the column centre;
/// - AC 3: layout D (question's widest line ≥ 85 % of the column): the answer block no wider than that line, centred on it;
/// - AC 4: under a 3+ line (leading) question, the answer shares the question's left edge (±1 pt frame, ±3 pt ink);
/// - AC 5 (amended): a 1–2 line answer: lines centred, line widths unchanged from main (a notch is only logged);
/// - AC 6, 7: person card with no photo, name → description: long P as AC 1/2 and wider than the caption width;
///   short: 1–2 centred lines, no notch;
/// - AC 8: with a photo: the caption (centred on the photo, within the caption width, balanced);
/// - manager decision (1): description → name with no photo keeps the full column after reveal, in body like any
///   revealed prompt description (with a photo it
///   becomes the caption: `testStudyLineBreak_personDescription_*`, case long-q);
/// - AC 9: nothing past the column, text found by its full label (unchanged). Breaks at spaces only: checked by OCR
///   on the screenshots (qa/reports/042-long-answer-layout.md).
extension StudyLineBreakUITests {
  static let longBack = "The shared configuration repository and build system that owns service routes, releases, "
    + "and cluster settings."
  /// One sentence, no " — ": unshaped, so spec 042's P layout applies (spec 063 AC 16); several sentences would be
  /// shaped into centred lines (063 AC 5, 14). Same text as web `long-answer.spec.ts`.
  static let longPerson = "PRX (radio side), head of audio/video distribution projects at North Radio group, main "
    + "scoping contact for the ingest workflow and the SFTP drop to the partner portal, entry point for the named radio "
    + "tech contact (compliance referent still TBD)."
  static let shortPerson = "Audio lead, North Radio."
  static let layoutDFront = "Which internal tool owns the service routes and the release settings?"
  static let leadingFront = "Which shared repository holds the service routes, the release settings, the cluster "
    + "configuration and the build system for every team in the company?"
  static let shortBack = "The shared configuration repository and its build system"
  /// `shortBack`'s line count on main (spec 042 AC 5). Widths are not pinned: font metrics differ between simulators.
  static let shortBackLinesOnMain = 2

  @MainActor func testStudyLineBreak_longAnswer_light() throws { try runLongAnswer(.light) }
  @MainActor func testStudyLineBreak_longAnswer_dark() throws { try runLongAnswer(.dark) }

  @MainActor
  private func runLongAnswer(_ appearance: XCUIDevice.Appearance) throws {
    XCUIDevice.shared.appearance = appearance
    let server = StubAPIServer()
    try server.start()  // first: the photo URL needs its port
    let base = Date(timeIntervalSince1970: 1_767_225_600)
    let at = { (i: Int) in base.addingTimeInterval(Double(i) * 60) }
    let basics = [("Platform repo?", Self.longBack), (Self.layoutDFront, Self.longBack),
                  (Self.leadingFront, Self.longBack), ("Config repo?", Self.shortBack)]
    var cards = basics.enumerated().map { i, c in
      StubDeck.Card(id: "B0B0B0D\(i)-0000-0000-0000-00000000000\(i)", front: c.0, back: c.1, state: "review",
                    due: at(i), createdAt: at(i))
    }
    cards.append(StubDeck.Card(id: "B0B0B0D9-0000-0000-0000-000000000009", front: "la mer", back: "the sea",
                               state: "review", due: at(20), createdAt: base))
    let person = { (i: Int, name: String, description: String, photo: Bool, prompt: [String], answer: [String]) in
      var fields = ["name": name, "description": description]
      if photo { fields["photo"] = server.url + "/photos/p\(i).png" }
      return StubDeck.Note(type: "person", fields: fields,
                           cards: [.init(prompt: prompt, answer: answer, state: "review", due: at(i))])
    }
    let notes = [
      person(4, "Lise Moreau", Self.longPerson, false, ["name"], ["description"]),
      person(5, "Noa Lindqvist", Self.shortPerson, false, ["name"], ["description"]),
      person(6, "Ines Varga", Self.longPerson, false, ["description"], ["name"]),
      person(7, "Theo Marchal", Self.longPerson, true, ["name"], ["photo", "description"]),
    ]
    let deck = StubDeck(cards, notes: notes)
    server.handler = deck.handle
    defer { server.stop() }
    let app = launch(api: .live(server.url))
    let card = el(app, "study.card"), front = el(app, "study.front"), back = el(app, "study.back")
    let window = app.windows.firstMatch.frame
    let ctx = { (tag: String) in "042 \(tag) \(appearance)" }

    // AC 1, 2, 9: centred question, long answer B.
    waitForLabel(front, basics[0].0)
    Thread.sleep(forTimeInterval: 0.6)
    reveal(app, Self.longBack)
    var q = inkLines(app, front.frame, card.frame)
    var a = inkLines(app, back.frame, card.frame)
    note("\(ctx("B")) card \(card.frame) front \(front.frame) back \(back.frame) q \(q) a \(a) widths \(a.map(\.width))")
    XCTAssertEqual(q.count, 1, "\(ctx("B")): question not one centred line \(q)")
    assertEvenBlock(a, column: card.frame, ctx("B"))
    assertInside(a, back.frame, card: card.frame, window: window, ctx("B"))
    snapshot("study-basic-long-answer", appearance: appearance)
    rateGood(app, next: basics[1].0)

    // AC 3: layout D.
    reveal(app, Self.longBack)
    q = inkLines(app, front.frame, card.frame)
    a = inkLines(app, back.frame, card.frame)
    note("\(ctx("D")) front \(front.frame) back \(back.frame) q \(q) a \(a) widths q \(q.map(\.width)) a \(a.map(\.width))")
    XCTAssertEqual(q.count, 2, "\(ctx("D")): question not two lines \(q)")
    if let widest = q.max(by: { $0.width < $1.width }) {
      XCTAssertGreaterThanOrEqual(widest.width, card.frame.width * 0.85, "\(ctx("D")) fixture: widest < 85 % \(widest)")
      for l in q { XCTAssertEqual(l.midX, card.frame.midX, accuracy: 3, "\(ctx("D")): question not centred \(l)") }
      assertLayoutD(a, widest, ctx("D"))
    }
    XCTAssertGreaterThanOrEqual(a.count, 3, "\(ctx("D")): answer not 3+ lines \(a)")
    assertInside(a, back.frame, card: card.frame, window: window, ctx("D"))
    snapshot("study-basic-long-answer-layoutD", appearance: appearance)
    rateGood(app, next: basics[2].0)

    // AC 4: under a 3+ line (leading) question the answer shares its left edge (#16).
    reveal(app, Self.longBack)
    q = inkLines(app, front.frame, card.frame)
    a = inkLines(app, back.frame, card.frame)
    note("\(ctx("lead")) front \(front.frame) back \(back.frame) q \(q) a \(a)")
    XCTAssertGreaterThanOrEqual(q.count, 3, "\(ctx("lead")) fixture: question not 3+ lines \(q)")
    XCTAssertEqual(back.frame.minX, front.frame.minX, accuracy: 1, "\(ctx("lead")): answer frame edge \(back.frame) vs \(front.frame)")
    if let qe = q.map(\.minX).min(), let ae = a.map(\.minX).min() {
      XCTAssertEqual(ae, qe, accuracy: 3, "\(ctx("lead")): answer ink edge \(ae) vs question \(qe)")
    }
    snapshot("study-basic-leading-question", appearance: appearance)
    rateGood(app, next: basics[3].0)

    reveal(app, Self.shortBack)
    a = inkLines(app, back.frame, card.frame)
    note("\(ctx("short")) back \(back.frame) a \(a) widths \(a.map(\.width))")
    // AC 5 (amended): centred, same line count as on main.
    assertCentredAsMain(a, column: card.frame, mainLines: Self.shortBackLinesOnMain, ctx("short"))
    snapshot("study-basic-short-answer", appearance: appearance)
    el(app, "study.rate.good").tap()

    // AC 6: person, no photo, long description revealed.
    let longDesc = text(app, Self.longPerson)
    XCTAssertTrue(text(app, "Lise Moreau").waitFor(timeout: 10), "\(ctx("P")): name question not shown")
    Thread.sleep(forTimeInterval: 0.6)
    el(app, "study.reveal").tap()
    XCTAssertTrue(longDesc.waitFor(timeout: 5), "\(ctx("P")): description not found by its full label")
    XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 3), "ratings missing")
    Thread.sleep(forTimeInterval: 0.9)
    XCTAssertFalse(el(app, "study.photo").exists, "\(ctx("P")) fixture: a photo is shown")
    XCTAssertEqual(copies(app, Self.longPerson), 1, "\(ctx("P")): description shown more than once")
    a = inkLines(app, longDesc.frame, card.frame)
    note("\(ctx("P")) desc \(longDesc.frame) card \(card.frame) a \(a) widths \(a.map(\.width))")
    assertEvenBlock(a, column: card.frame, ctx("P"))
    assertWiderThanCaption(a, ctx("P"))
    assertInside(a, longDesc.frame, card: card.frame, window: window, ctx("P"))
    snapshot("study-person-nophoto-description-long", appearance: appearance)
    el(app, "study.rate.good").tap()

    // AC 7: person, no photo, short description revealed.
    XCTAssertTrue(text(app, "Noa Lindqvist").waitFor(timeout: 10), "\(ctx("Pshort")): name question not shown")
    Thread.sleep(forTimeInterval: 0.6)
    el(app, "study.reveal").tap()
    let shortDesc = text(app, Self.shortPerson)
    XCTAssertTrue(shortDesc.waitFor(timeout: 5), "\(ctx("Pshort")): description not found by its label")
    Thread.sleep(forTimeInterval: 0.9)
    a = inkLines(app, shortDesc.frame, card.frame)
    note("\(ctx("Pshort")) desc \(shortDesc.frame) a \(a) widths \(a.map(\.width))")
    assertCentredBalanced(a, column: card.frame, ctx("Pshort"))
    snapshot("study-person-nophoto-description-short", appearance: appearance)
    el(app, "study.rate.good").tap()

    // Manager decision (1): description → name, no photo: the full column before and after reveal.
    let promptDesc = text(app, Self.longPerson)
    XCTAssertTrue(promptDesc.waitFor(timeout: 10), "\(ctx("Pq")): description question not shown")
    XCTAssertTrue(el(app, "study.answerHint").waitFor(timeout: 5), "\(ctx("Pq")): no hint")
    Thread.sleep(forTimeInterval: 0.6)
    let before = inkLines(app, promptDesc.frame, card.frame)
    note("\(ctx("Pq")) question \(promptDesc.frame) lines \(before) widths \(before.map(\.width))")
    // As the prompt: the design system's rule for the question (last line ≥ 45 %, docs/design-system.md).
    assertEvenBlock(before, column: card.frame, minLast: 0.45, ctx("Pq question"))
    snapshot("study-person-nophoto-description-prompt", appearance: appearance)
    el(app, "study.reveal").tap()
    XCTAssertTrue(text(app, "Ines Varga").waitFor(timeout: 5), "\(ctx("Pq")): name not revealed")
    Thread.sleep(forTimeInterval: 0.9)
    let after = inkLines(app, promptDesc.frame, card.frame)
    note("\(ctx("Pq")) revealed \(promptDesc.frame) lines \(after) widths \(after.map(\.width))")
    assertEvenBlock(after, column: card.frame, ctx("Pq revealed"))
    assertWiderThanCaption(after, ctx("Pq revealed"))
    snapshot("study-person-nophoto-description-prompt-revealed", appearance: appearance)
    el(app, "study.rate.good").tap()

    // AC 8: with a photo, the caption is unchanged.
    XCTAssertTrue(text(app, "Theo Marchal").waitFor(timeout: 10), "\(ctx("photo")): name question not shown")
    Thread.sleep(forTimeInterval: 0.6)
    el(app, "study.reveal").tap()
    let photo = el(app, "study.photo")
    XCTAssertTrue(photo.waitFor(timeout: 5), "\(ctx("photo")): no photo after reveal")
    waitForLabel(photo, "Photo")
    let caption = text(app, Self.longPerson)
    XCTAssertTrue(caption.waitFor(timeout: 5), "\(ctx("photo")): caption not found by its label")
    Thread.sleep(forTimeInterval: 0.9)
    a = inkLines(app, caption.frame, card.frame)
    note("\(ctx("photo")) caption \(caption.frame) photo \(photo.frame) a \(a) widths \(a.map(\.width))")
    let cap = photo.frame.insetBy(dx: -Self.captionInset, dy: 0)
    XCTAssertGreaterThanOrEqual(a.count, 3, "\(ctx("photo")): caption not 3+ lines \(a)")
    for l in a {
      XCTAssertEqual(l.midX, photo.frame.midX, accuracy: 3, "\(ctx("photo")): caption line not centred \(l)")
      XCTAssertGreaterThanOrEqual(l.minX, cap.minX - 1, "\(ctx("photo")): caption past the caption width \(l)")
      XCTAssertLessThanOrEqual(l.maxX, cap.maxX + 1, "\(ctx("photo")): caption past the caption width \(l)")
    }
    for (x, y) in zip(a, a.dropFirst()) {
      XCTAssertLessThanOrEqual(y.width - x.width, cap.width * 0.15, "\(ctx("photo")): caption notch \(y) vs \(x)")
    }
    snapshot("study-person-photo-description", appearance: appearance)
    el(app, "study.rate.good").tap()
    waitForLabel(front, "la mer")
    app.terminate()
  }

  /// 3+ lines on one left edge (±4 pt of ink), the last ≥ `minLast` (50 %) of the widest, the block centre (left edge + widest / 2)
  /// within 4 pt of the column centre.
  private func assertEvenBlock(_ lines: [Line], column: CGRect, minLast: CGFloat = 0.5, _ ctx: String,
                               file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertGreaterThanOrEqual(lines.count, 3, "\(ctx): not 3+ lines \(lines)", file: file, line: line)
    guard let edge = lines.map(\.minX).min(), let widest = lines.map(\.width).max(), let last = lines.last else { return }
    for l in lines {
      XCTAssertEqual(l.minX, edge, accuracy: 4, "\(ctx): line not on the left edge \(l) vs \(edge)", file: file, line: line)
    }
    XCTAssertGreaterThanOrEqual(last.width, widest * minLast, "\(ctx): last line \(last.width) < \(minLast) × \(widest)",
                                file: file, line: line)
    let centre = edge + widest / 2
    note("\(ctx) block centre \(centre) column centre \(column.midX) last/widest \(last.width / widest)")
    XCTAssertEqual(centre, column.midX, accuracy: 4, "\(ctx): block centre \(centre) vs column \(column.midX)",
                   file: file, line: line)
  }

  /// Layout D: the answer block no wider than the question's widest line, centred on it (±4 pt).
  private func assertLayoutD(_ a: [Line], _ widest: Line, _ ctx: String) {
    guard let edge = a.map(\.minX).min(), let right = a.map(\.maxX).max() else {
      return XCTFail("\(ctx): no answer lines")
    }
    XCTAssertGreaterThanOrEqual(edge, widest.minX - 2, "\(ctx): answer starts left of the widest line \(edge) vs \(widest)")
    XCTAssertLessThanOrEqual(right, widest.maxX + 2, "\(ctx): answer past the widest line \(right) vs \(widest)")
    let centre = edge + (right - edge) / 2
    XCTAssertEqual(centre, widest.midX, accuracy: 4, "\(ctx): answer block centre \(centre) vs widest line \(widest.midX)")
  }

  /// 1–2 lines, each centred (±4 pt of the column centre), no line wider than the one above (+1 pt).
  private func assertCentredBalanced(_ lines: [Line], column: CGRect, _ ctx: String) {
    XCTAssertTrue((1...2).contains(lines.count), "\(ctx): not 1–2 lines \(lines)")
    for l in lines { XCTAssertEqual(l.midX, column.midX, accuracy: 4, "\(ctx): line not centred \(l)") }
    for (x, y) in zip(lines, lines.dropFirst()) {
      XCTAssertLessThanOrEqual(y.width, x.width + 1, "\(ctx): line wider than the one above \(y) vs \(x)")
    }
  }

  /// AC 5 (amended): every line centred (±4 pt), the same line count as on main. Widths and a wider second line
  /// (a notch, main's too) are logged, not failed: absolute widths depend on the simulator's font metrics.
  private func assertCentredAsMain(_ lines: [Line], column: CGRect, mainLines: Int, _ ctx: String) {
    for l in lines { XCTAssertEqual(l.midX, column.midX, accuracy: 4, "\(ctx): line not centred \(l)") }
    XCTAssertEqual(lines.count, mainLines, "\(ctx): line count \(lines.count) differs from main's \(mainLines)")
    let notch = zip(lines, lines.dropFirst()).map { $1.width - $0.width }.max() ?? 0
    note("\(ctx) notch (widest growth over the line above) \(notch) pt, widths \(lines.map(\.width))")
  }

  /// Wider than the caption width (photo 240 + 2 × 24 = 288 pt): the block uses the column.
  private func assertWiderThanCaption(_ lines: [Line], _ ctx: String) {
    let widest = lines.map(\.width).max() ?? 0
    XCTAssertGreaterThan(widest, 240 + 2 * Self.captionInset, "\(ctx): widest line \(widest) within the caption width")
  }

  /// Ink inside the column and the screen; the frame inside the screen.
  private func assertInside(_ lines: [Line], _ frame: CGRect, card: CGRect, window: CGRect, _ ctx: String) {
    XCTAssertTrue(frame.width > 0 && window.contains(frame), "\(ctx): frame \(frame) not inside the screen")
    for l in lines {
      XCTAssertGreaterThanOrEqual(l.minX, card.minX - 1, "\(ctx): ink past the column \(l)")
      XCTAssertLessThanOrEqual(l.maxX, card.maxX + 1, "\(ctx): ink past the column \(l)")
    }
  }
}
