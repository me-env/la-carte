import XCTest

/// docs/design-system.md, "Line breaking" (iOS), light and dark, on a stub deck:
/// - a short phrase stays one centred line;
/// - a long multi-word centred question is balanced: its two lines have even widths, not a full line over a stub;
/// - a one-word side (a long German compound) is not balanced: it wraps (hyphenates) with a full first line, and its
///   ink and frame stay inside the card column and the screen (no clipping);
/// - layout D: under a centred question whose widest line fills the column, a leading answer starts on that line's
///   left edge and never runs past its right edge;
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
      for (i, l) in a.enumerated() {
        XCTAssertEqual(l.minX, widest.minX, accuracy: 3, "layout D: answer line \(i + 1) not on the question's widest line edge \(l) vs \(widest)")
        XCTAssertLessThanOrEqual(l.maxX, widest.maxX + 3, "layout D: answer line \(i + 1) past the widest line \(l) vs \(widest)")
      }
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

  struct Line: CustomStringConvertible {
    var minY: CGFloat, maxY: CGFloat, minX: CGFloat, maxX: CGFloat
    var width: CGFloat { maxX - minX }
    var midX: CGFloat { (minX + maxX) / 2 }
    var description: String { String(format: "y %.1f–%.1f x %.1f–%.1f", minY, maxY, minX, maxX) }
  }

  /// Ink lines in the rows of `rect`, scanned across the whole card column (± 8 pt), 1/3 pt steps.
  @MainActor
  private func inkLines(_ app: XCUIApplication, _ rect: CGRect, _ card: CGRect) -> [Line] {
    let probe = ColorProbe(screenOf: app)
    let bg = probe.color(at: CGPoint(x: card.minX - 8, y: card.midY))
    var result: [Line] = []
    var inLine = false
    for y in stride(from: rect.minY, to: rect.maxY, by: 1.0 / 3) {
      let xs = stride(from: card.minX - 8, to: card.maxX + 8, by: 1.0 / 3)
        .filter { probe.color(at: CGPoint(x: $0, y: y)).distance(to: bg) > 60 }
      if let lo = xs.first, let hi = xs.last {
        if inLine, var last = result.popLast() {
          last.maxY = y; last.minX = min(last.minX, lo); last.maxX = max(last.maxX, hi)
          result.append(last)
        } else {
          result.append(Line(minY: y, maxY: y, minX: lo, maxX: hi))
        }
        inLine = true
      } else {
        inLine = false
      }
    }
    // Drop specks (e.g. an umlaut's dots or a hyphen alone in a row band are joined to their line by y overlap).
    return result.filter { $0.maxY - $0.minY > 4 }
  }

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
