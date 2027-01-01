import XCTest

/// Spec 063: a person description shaped from its punctuation (a centred headline over one line per sentence or "; "
/// item). Synthetic people only, photos from the stub server (made-up PNGs), the renders' fixtures
/// (`StudyRenders.personDescriptionShapes`) plus the one-sentence unshaped fixture of `personDescriptionWrapsEvenly`
/// and a spaced en dash range that must stay one paragraph.
/// Screenshots: `study-063-<shape>-<side>-<light|dark>`, side = desc-q | desc-rev | name-rev | nophoto-rev;
/// `study-063-list-desc-q-typewriter-light`; `cards-063-editor-list-<light|dark>`.
final class PersonDescriptionUITests: XCTestCase {
  static let appearances: [XCUIDevice.Appearance] = [.light, .dark]

  struct Fixture {
    var shape: String, text: String, shaped: Bool
    /// Lines drawn only by the shaping (display capitals / full stops): never an accessibility label.
    var shownOnly: [String] = []
  }

  static let short = Fixture(shape: "short", text: "Pastry chef, Lyon.", shaped: false)
  static let dash = Fixture(
    shape: "dash",
    text: "Head of Platform Partnerships, Northern Europe, Copenhagen. — Previously ran developer relations at "
      + "Contoso (2019–2024) and co-founded a small analytics studio; joined Fabrikam in Sep 2025.",
    shaped: true, shownOnly: ["Joined Fabrikam in Sep 2025.",
                              "Head of Platform Partnerships, Northern Europe, Copenhagen."])
  static let list = Fixture(
    shape: "list",
    text: "Staff Engineer, Payments, Oslo. — Works on the ledger: refunds, payouts and reconciliation; runs the "
      + "on-call rota; also mentors two new hires.",
    shaped: true, shownOnly: ["Runs the on-call rota.", "Also mentors two new hires.", "Staff Engineer, Payments, Oslo."])
  static let unshaped = Fixture(
    shape: "unshaped",
    text: "Solutions Engineer, Field Engineering EMEA, Lyon, SE staffed full-time on the Harbor Freight Assistant "
      + "project (Jul 2026–Feb 2027), joined Acme in Jun 2026.",
    shaped: false)
  /// AC 4 on screen: a spaced en dash is not a separator.
  static let range = Fixture(
    shape: "range",
    text: "Board member 2019 – 2024 at the Oslo rowing club, then treasurer of the regional federation in Bergen",
    shaped: false)

  enum Side: String { case descQ = "desc-q", nameRev = "name-rev", nophotoRev = "nophoto-rev" }

  struct Step { var fixture: Fixture, side: Side }

  /// The spec's QA screenshot list, in due order.
  static let steps: [Step] = [
    .init(fixture: short, side: .descQ), .init(fixture: dash, side: .descQ), .init(fixture: list, side: .descQ),
    .init(fixture: unshaped, side: .descQ), .init(fixture: range, side: .descQ),
    .init(fixture: short, side: .nameRev), .init(fixture: dash, side: .nameRev), .init(fixture: list, side: .nameRev),
    .init(fixture: unshaped, side: .nameRev),
    .init(fixture: dash, side: .nophotoRev), .init(fixture: list, side: .nophotoRev),
  ]

  static let receded = RGB(0x8A, 0x8A, 0x88)
  static let caption: CGFloat = 288

  override func setUp() {
    continueAfterFailure = true
  }

  @MainActor
  private func deck(_ server: StubAPIServer, _ steps: [Step]) -> StubDeck {
    let base = Date(timeIntervalSince1970: 1_767_225_600)
    let notes = steps.enumerated().map { i, s -> StubDeck.Note in
      var fields = ["name": "Ada Example", "description": s.fixture.text]
      if s.side != .nophotoRev { fields["photo"] = server.url + "/photos/p\(i).png" }
      let (prompt, answer): ([String], [String]) = s.side == .descQ
        ? (["description"], ["name", "photo"]) : (["name"], ["photo", "description"])
      return StubDeck.Note(type: "person", fields: fields,
                           cards: [.init(prompt: prompt, answer: answer, state: "review",
                                         due: base.addingTimeInterval(Double(i) * 60))])
    }
    return StubDeck([], notes: notes)
  }

  private func text(_ app: XCUIApplication, _ label: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
  }

  /// Rows 12-19, light + dark: every QA screenshot state, with measured layout, colour and accessibility.
  @MainActor
  func testPersonDescription_shapes() throws {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let server = StubAPIServer()
      try server.start()
      let deck = deck(server, Self.steps)
      server.handler = deck.handle
      let app = launch(api: .live(server.url))
      for step in Self.steps {
        XCTContext.runActivity(named: "\(step.fixture.shape) \(step.side.rawValue) \(appearance == .dark ? "dark" : "light")") { _ in
          check(app, step, appearance)
        }
        el(app, "study.rate.good").tap()
      }
      XCTAssertTrue(el(app, "study.message").waitFor(timeout: 10), "not all caught up after the fixtures")
      // Row 18: no request carried a shaped line.
      for r in server.requests where !r.body.isEmpty {
        let body = r.body
        for line in Self.dash.shownOnly + Self.list.shownOnly where !Self.dash.text.contains(line) && !Self.list.text.contains(line) {
          XCTAssertFalse(body.contains(line), "\(r.method) \(r.path) carries a shaped line: \(line)")
        }
      }
      app.terminate()
      server.stop()
    }
  }

  @MainActor
  private func check(_ app: XCUIApplication, _ step: Step, _ appearance: XCUIDevice.Appearance) {
    let f = step.fixture, ctx = "\(f.shape) \(step.side.rawValue) \(appearance == .dark ? "dark" : "light")"
    let ink = Palette.of(appearance).ink
    let desc = text(app, f.text)
    let card = el(app, "study.card"), hint = el(app, "study.answerHint")

    if step.side == .descQ {
      XCTAssertTrue(desc.waitFor(timeout: 10), "\(ctx): description prompt (raw string label) not shown")
      XCTAssertTrue(hint.waitFor(timeout: 5), "\(ctx): no hint")
      Thread.sleep(forTimeInterval: 0.6)  // entrance settles
      assertReadOnce(app, f, in: "study.front", ctx)
      // Row 13: hint xl (40) under a shaped description, m (16) under an unshaped one.
      let gap = hint.frame.minY - desc.frame.maxY
      XCTContext.runActivity(named: "hint gap \(gap) desc \(desc.frame) hint \(hint.frame)") { _ in }
      XCTAssertEqual(gap, f.shaped ? 40 : 16, accuracy: 3, "\(ctx): hint gap \(gap)")
      let probe = ColorProbe(screenOf: app)
      let bg = probe.color(at: CGPoint(x: 6, y: desc.frame.midY))
      if f.shaped {
        checkShaped(probe, desc.frame, card.frame, bg: bg, colour: ink, question: true, ctx)
      } else {
        XCTAssertTrue(textColour(probe, desc.frame, bg: bg).isClose(to: ink, tolerance: 3), "\(ctx): not ink")
      }
      snapshot("study-063-\(f.shape)-desc-q", appearance: appearance)
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.photo").waitFor(timeout: 5), "\(ctx): no photo after reveal")
      Thread.sleep(forTimeInterval: 0.9)  // crossfade + rows fade in
      if f.shape == "list" {
        // Rows 15 / 17: revealed, the prompt recedes, read once as the raw string.
        assertReadOnce(app, f, in: "study.front", ctx + " rev")
        let p = ColorProbe(screenOf: app)
        let bg2 = p.color(at: CGPoint(x: 6, y: desc.frame.midY))
        checkShaped(p, desc.frame, card.frame, bg: bg2, colour: Self.receded, question: false, ctx + " rev",
                    sizes: false)
        snapshot("study-063-list-desc-rev", appearance: appearance)
      }
      return
    }

    XCTAssertTrue(text(app, "Ada Example").waitFor(timeout: 10), "\(ctx): name prompt not shown")
    Thread.sleep(forTimeInterval: 0.5)
    el(app, "study.reveal").tap()
    XCTAssertTrue(desc.waitFor(timeout: 5), "\(ctx): description (raw string label) not shown after reveal")
    if step.side == .nameRev {
      XCTAssertTrue(el(app, "study.photo").waitFor(timeout: 5), "\(ctx): no photo")
      waitForLabel(el(app, "study.photo"), "Photo")
    } else {
      XCTAssertFalse(el(app, "study.photo").exists, "\(ctx): a photo on a no-photo card")
    }
    Thread.sleep(forTimeInterval: 0.9)
    assertReadOnce(app, f, in: "study.back", ctx)
    let name = text(app, "Ada Example").frame
    XCTAssertLessThanOrEqual(name.maxY, desc.frame.minY + 1, "\(ctx): description not under the name")
    XCTAssertEqual(desc.frame.midX, card.frame.midX, accuracy: 1, "\(ctx): description block not centred")
    let probe = ColorProbe(screenOf: app)
    let bg = probe.color(at: CGPoint(x: 6, y: desc.frame.midY))
    if f.shaped {
      checkShaped(probe, desc.frame, card.frame, bg: bg, colour: ink, question: false, ctx)
    } else {
      XCTAssertTrue(textColour(probe, desc.frame, bg: bg).isClose(to: ink, tolerance: 3), "\(ctx): not ink")
    }
    snapshot("study-063-\(f.shape)-\(step.side.rawValue)", appearance: appearance)
  }

  /// Row 17: one element labelled with the raw string, inside `id`, and no element for a shaped line. The spec's
  /// UI check: `staticTexts[raw]` inside `study.front` / `study.back`.
  @MainActor
  private func assertReadOnce(_ app: XCUIApplication, _ f: Fixture, in id: String, _ ctx: String) {
    let any = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", f.text))
    let texts = app.staticTexts.matching(NSPredicate(format: "label == %@", f.text))
    let container = el(app, id)
    let dump = container.debugDescription
    XCTContext.runActivity(named: "\(ctx) \(id) tree") { a in
      a.add(XCTAttachment(string: dump))
    }
    XCTAssertEqual(any.count, 1, "\(ctx): raw string not read exactly once (any type: \(any.count))")
    XCTAssertEqual(texts.count, 1, "\(ctx): no single static text labelled with the raw string (\(texts.count))")
    let inside = container.descendants(matching: .any).matching(NSPredicate(format: "label == %@", f.text)).firstMatch
    XCTAssertTrue(inside.exists || container.label == f.text, "\(ctx): raw string not inside \(id)")
    for line in f.shownOnly where !f.text.contains(line) {
      let own = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", line))
      XCTAssertEqual(own.count, 0, "\(ctx): a shaped line is its own element: \(line)")
    }
  }

  struct Band: CustomStringConvertible {
    var minY: CGFloat, maxY: CGFloat, minX: CGFloat, maxX: CGFloat
    var height: CGFloat { maxY - minY }
    var width: CGFloat { maxX - minX }
    var midX: CGFloat { (minX + maxX) / 2 }
    var description: String { String(format: "y %.1f–%.1f x %.1f–%.1f", minY, maxY, minX, maxX) }
  }

  /// Rows 12 / 14 / 15 / 19, measured on the pixels: the drawn lines, grouped into blocks by the gaps between
  /// them (a wrapped line's gap is a few pt; `Spacing.m` between blocks), centred on the card, detail lines within
  /// 288 pt, the headline drawn larger than the details (question side), every line in `colour`.
  @MainActor
  private func checkShaped(_ probe: ColorProbe, _ rect: CGRect, _ card: CGRect, bg: RGB, colour: RGB, question: Bool,
                           _ ctx: String, sizes: Bool = true) {
    let lines = bands(probe, rect.insetBy(dx: -4, dy: -4), bg: bg).filter { $0.height > 4 }
    var blocks: [[Band]] = []
    for l in lines {
      if let prev = blocks.last?.last, l.minY - prev.maxY < 11 { blocks[blocks.count - 1].append(l) } else { blocks.append([l]) }
    }
    XCTContext.runActivity(named: "\(ctx) blocks \(blocks)") { _ in }
    XCTAssertGreaterThanOrEqual(blocks.count, 3, "\(ctx): expected a headline and 2+ detail blocks, got \(blocks.count)")
    guard let head = blocks.first else { return }
    let details = blocks.dropFirst()
    for b in blocks {
      for l in b {
        XCTAssertEqual(l.midX, card.midX, accuracy: 3, "\(ctx): line \(l) not centred on the card \(card.midX)")
      }
    }
    for l in details.joined() {
      XCTAssertLessThanOrEqual(l.width, Self.caption + 1, "\(ctx): detail line \(l) wider than 288 pt")
    }
    for (a, b) in zip(blocks, blocks.dropFirst()) {
      let gap = b.first!.minY - a.last!.maxY
      // Ink-to-ink: Spacing.m plus each font's space above / below its glyphs (American Typewriter's glyphs fill
      // more of their line: ≈ 11 pt, the system font ≈ 18).
      XCTAssertTrue((10...28).contains(gap), "\(ctx): gap between blocks \(gap) (Spacing.m + leading expected)")
    }
    if sizes {
      let headH = head.map(\.height).max() ?? 0, detailH = details.joined().map(\.height).max() ?? 0
      XCTContext.runActivity(named: "\(ctx) headline ink height \(headH), details \(detailH)") { _ in }
      XCTAssertGreaterThan(headH, detailH + (question ? 2 : 0.6), "\(ctx): headline not larger than details")
    }
    for b in blocks {
      let r = CGRect(x: b.map(\.minX).min()!, y: b.first!.minY, width: b.map(\.width).max()!,
                     height: b.last!.maxY - b.first!.minY + 1)
      let c = textColour(probe, r, bg: bg)
      XCTAssertTrue(c.isClose(to: colour, tolerance: 3), "\(ctx): block at \(r.minY) colour \(c), expected \(colour)")
    }
  }

  private func textColour(_ probe: ColorProbe, _ rect: CGRect, bg: RGB) -> RGB {
    var counts: [Int: Int] = [:]
    for c in probe.colors(in: rect, step: 1.0 / 3) where c.distance(to: bg) > 90 {
      counts[(c.r << 16) | (c.g << 8) | c.b, default: 0] += 1
    }
    guard let key = counts.max(by: { $0.value < $1.value })?.key else { return bg }
    return RGB(key >> 16, (key >> 8) & 0xFF, key & 0xFF)
  }

  private func bands(_ probe: ColorProbe, _ rect: CGRect, bg: RGB) -> [Band] {
    var result: [Band] = []
    var inBand = false
    for y in stride(from: rect.minY, to: rect.maxY, by: 1.0 / 3) {
      let xs = stride(from: rect.minX, to: rect.maxX, by: 1.0 / 3)
        .filter { probe.color(at: CGPoint(x: $0, y: y)).distance(to: bg) > 60 }
      if let lo = xs.first, let hi = xs.last {
        if inBand, var last = result.popLast() {
          last.maxY = y; last.minX = min(last.minX, lo); last.maxX = max(last.maxX, hi)
          result.append(last)
        } else {
          result.append(Band(minY: y, maxY: y, minX: lo, maxX: hi))
        }
        inBand = true
      } else {
        inBand = false
      }
    }
    return result
  }

  /// Row 19: with the typewriter card style the headline is visibly larger than the details (one face, size only).
  @MainActor
  func testPersonDescription_typewriter() throws {
    XCUIDevice.shared.appearance = .light
    let server = StubAPIServer()
    try server.start()
    server.handler = deck(server, [.init(fixture: Self.list, side: .descQ)]).handle
    let app = launch(api: .live(server.url), arguments: ["-cardFont", "americanTypewriter"])
    let desc = text(app, Self.list.text)
    XCTAssertTrue(desc.waitFor(timeout: 10), "typewriter: description prompt not shown")
    Thread.sleep(forTimeInterval: 0.6)
    let probe = ColorProbe(screenOf: app)
    let bg = probe.color(at: CGPoint(x: 6, y: desc.frame.midY))
    checkShaped(probe, desc.frame, el(app, "study.card").frame, bg: bg, colour: Palette.light.ink, question: true,
                "typewriter")
    snapshot("study-063-list-desc-q-typewriter", appearance: .light)
    app.terminate()
    server.stop()
  }

  /// Row 18: the note editor shows the raw stored string of a shaped person; the card list row stays a preview.
  @MainActor
  func testPersonDescription_editorRawString() throws {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let server = StubAPIServer()
      try server.start()
      let deck = deck(server, [.init(fixture: Self.list, side: .nameRev)])
      server.handler = deck.handle
      let app = launch(api: .live(server.url))
      let button = el(app, "study.deck")
      XCTAssertTrue(button.waitFor(timeout: 10), "study.deck missing")
      button.tap()
      waitForDeckTitle(app)
      let id = try XCTUnwrap(deck.notes.first?.id).uppercased()
      let row = el(app, "deck.row.\(id)")
      XCTAssertTrue(row.waitFor(timeout: 10), "person row missing")
      XCTAssertFalse(app.staticTexts["Runs the on-call rota."].exists, "card list shows a shaped line")
      row.tap()
      waitForSheet(app, "Edit person")
      let field = el(app, "editor.description")
      XCTAssertTrue(field.waitFor(timeout: 5), "editor.description missing")
      XCTAssertEqual(field.value as? String, Self.list.text, "editor does not show the raw string")
      snapshot("cards-063-editor-list", appearance: appearance)
      app.terminate()
      server.stop()
    }
  }

  /// Row 18 against the real API: a shaped person added through `POST /notes` is drawn shaped, studied and rated,
  /// and the stored description is still the raw string afterwards.
  @MainActor
  func testPersonDescription_studyKeepsRaw_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    let raw = Self.list.text
    let payload: [String: Any] = ["type": "person", "fields": ["name": "Ada Example", "description": raw],
                                  "directions": [["prompt": ["description"]]]]
    let body = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
    let created = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(live(url + "/notes", "POST", body).1))
                                  as? [String: Any])
    let id = try XCTUnwrap(created["id"] as? String, "POST /notes: \(created)")
    addTeardownBlock { _ = self.live(url + "/notes/\(id)", "DELETE") }
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    let desc = text(app, raw)
    XCTAssertTrue(desc.waitFor(timeout: 30), "shaped description prompt never showed")
    Thread.sleep(forTimeInterval: 0.6)
    assertReadOnce(app, Self.list, in: "study.front", "live")
    snapshot("study-063-list-desc-q-live", appearance: .light)
    el(app, "study.reveal").tap()
    XCTAssertTrue(text(app, "Ada Example").waitFor(timeout: 5), "name not shown after reveal")
    el(app, "study.rate.good").tap()
    _ = el(app, "study.message").waitFor(timeout: 10)
    let note = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(live(url + "/notes/\(id)").1))
                               as? [String: Any])
    let fields = note["fields"] as? [String: Any]
    XCTAssertEqual(fields?["description"] as? String, raw, "stored description changed: \(note)")
  }

  private func live(_ url: String, _ method: String = "GET", _ body: String? = nil) -> (Int, Data?) {
    var request = URLRequest(url: URL(string: url)!)
    request.httpMethod = method
    if let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    if let body {
      request.httpBody = Data(body.utf8)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    nonisolated(unsafe) var result: (Int, Data?) = (0, nil)
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: request) { data, response, _ in
      result = ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
      done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + liveRequestTimeout)
    return result
  }
}
