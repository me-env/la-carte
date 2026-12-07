import XCTest

/// Spec 050 (amends 044): on the revealed basic card's question or answer a single tap does nothing, a double tap or a
/// long press edits it in place; a double tap elsewhere on the revealed card opens the quick report (ReportUITests).
/// Drags, edge swipes, the reveal tap and the card's long-press menu keep working (044 #3, #5, #7 → 050 #13).
/// Mock = `LA_CARTE_API=mock` (serendipity, la carte, ephemeral), `mock-notes` for the person card. Stub =
/// `StubAPIServer` + `StubDeck` to see the review POST. Edits themselves (commit, PATCH, layout) are covered by
/// StudyEditUITests (010, opened with a double tap).
final class TapEditUITests: XCTestCase {
  static let front = "serendipity"
  static let back = "finding something good without looking for it"
  static let second = (front: "la carte", back: "the menu — and the map")
  static let base = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01: due now
  static let idA = "AAAAAAAA-0000-0000-0000-0000000004A1"
  static let idB = "BBBBBBBB-0000-0000-0000-0000000004B2"

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - 050 #5, #6, #7

  /// 050 #5 (light, dark): one tap on the revealed `study.back`, then on `study.front`, opens no field, no keyboard, no
  /// sheet and changes nothing; the rating buttons stay.
  @MainActor
  func testTapEdit_singleTapOnTextDoesNothing() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      reveal(app)
      Thread.sleep(forTimeInterval: 0.6)
      for side in ["back", "front"] {
        el(app, "study.\(side)").tap()
        Thread.sleep(forTimeInterval: 1.2)
        assertNoEditNoMenu(app, "one tap on the revealed study.\(side)")
        waitForLabel(el(app, "study.front"), Self.front)
        waitForLabel(el(app, "study.back"), Self.back)
        assertRatingsShown(app)
      }
      snapshot("study-tap-text-nothing", appearance: appearance)
      app.terminate()
    }
  }

  /// 050 #6 (light, dark): a double tap on the revealed back → `study.backField`, focused, with the back; no sheet, no
  /// rating buttons. (light) Same on the front → `study.frontField` "serendipity"; the back stays visible.
  @MainActor
  func testTapEdit_doubleTapEditsBackAndFront() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      reveal(app)
      let field = startEdit(app, "back") { $0.doubleTap() }
      XCTAssertEqual(field.value as? String, Self.back, "backField content")
      for rating in ["again", "good"] {
        XCTAssertFalse(el(app, "study.rate.\(rating)").exists, "study.rate.\(rating) shown while editing")
      }
      snapshot("study-doubletap-editing-back", appearance: appearance)
      tapDone(app)
      waitForAbsence(field, "backField still shown after Done")
      assertRatingsShown(app)

      if appearance == .light {
        let front = startEdit(app, "front") { $0.doubleTap() }
        XCTAssertEqual(front.value as? String, Self.front, "frontField content")
        waitForLabel(el(app, "study.back"), Self.back)
        snapshot("study-doubletap-editing-front", appearance: appearance)
        tapDone(app)
        waitForAbsence(front, "frontField still shown after Done")
      }
      app.terminate()
    }
  }

  /// 050 #7 (light): a long press (`press(forDuration: 1.0)`) on the revealed back → `study.backField`, focused, no
  /// menu; same on the front. The field shows while the finger is still down: a 3 s hold on the back, synthesized in
  /// the background while the main thread polls, sees `study.backField` before the lift.
  @MainActor
  func testTapEdit_longPressEditsBackAndFront() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    reveal(app)
    let field = startEdit(app, "back") { $0.press(forDuration: 1.0) }
    XCTAssertEqual(field.value as? String, Self.back, "backField content")
    XCTAssertFalse(el(app, "study.menu.settings").exists, "long press on study.back opened the Study menu")
    snapshot("study-longpress-editing-back", appearance: .light)
    tapDone(app)
    waitForAbsence(field, "backField still shown after Done")
    assertRatingsShown(app)

    let front = startEdit(app, "front") { $0.press(forDuration: 1.0) }
    XCTAssertEqual(front.value as? String, Self.front, "frontField content")
    XCTAssertFalse(el(app, "study.menu.settings").exists, "long press on study.front opened the Study menu")
    tapDone(app)
    waitForAbsence(front, "frontField still shown after Done")
    Thread.sleep(forTimeInterval: 0.6)

    // While held: 3 s still on the back, the field must appear before 2.6 s.
    let p = el(app, "study.back").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).screenPoint
    let path = TouchPath(p)
    path.move(to: p, at: 1.5)
    path.move(to: p, at: 3.0)
    path.lift(at: 3.0)
    nonisolated(unsafe) let background = path
    let done = DispatchSemaphore(value: 0)
    let start = Date()
    DispatchQueue.global().async { _ = background.perform(); done.signal() }
    var seen: Double?
    while seen == nil, Date().timeIntervalSince(start) < 6 {
      if el(app, "study.backField").exists { seen = Date().timeIntervalSince(start) } else {
        Thread.sleep(forTimeInterval: 0.1)
      }
    }
    if seen != nil { snapshot("study-longpress-editing-back-held", appearance: .light) }
    done.wait()
    note(String(format: "QA050 #7: backField first seen %@ s after the touch began (lift at 3.0 s)",
                seen.map { String(format: "%.2f", $0) } ?? "never"))
    XCTAssertLessThan(seen ?? 99, 2.6, "the long press edit started only at the lift (or never)")
    XCTAssertFalse(el(app, "study.menu.settings").exists, "the 3 s hold on study.back opened the Study menu")
    app.terminate()
  }

  // MARK: - #3

  /// 044 #3 / 050 #13: before reveal, one tap on `study.front` reveals (no field) at once: no double-tap wait on the text. 3 front and
  /// 3 card-area taps, alternating, over the three mock cards and a relaunch.
  ///
  /// "At once" is checked by order, not by wall clock (CI 47570263474: front [1.20, 1.08, 3.27] s vs area [0.78, 1.47,
  /// 0.69] s, runner noise of seconds). `tap()` returns once its event has played and the app is idle; a reveal made
  /// by the touch itself is on screen ~0.17 s before that (recordings: 0.16-0.18 s before the end of "Synthesize
  /// event"), so the first query after `tap()`, made without polling, finds `study.back`. A single tap held back by a
  /// double-tap recognizer fires from a timer ~0.3 s after the touch ends; a pending timer doesn't keep the app busy,
  /// so `tap()` returns (~0.2 s after the touch locally) with the card still hidden and the query misses the back.
  /// A slow runner only widens that gap, so it can hide a wait but never invent one; a stray late sample (the touch
  /// still in flight to the app) is outvoted: it fails when most front taps are late and more than the area taps.
  @MainActor
  func testTapEdit_frontTapBeforeRevealOnlyRevealsAtOnce() {
    XCUIDevice.shared.appearance = .light
    var late: [String: [Int]] = ["front": [], "area": []]
    for order in [["front", "area", "front"], ["area", "front", "area"]] {
      let app = launch(api: .mock)
      for (i, target) in order.enumerated() {
        XCTAssertTrue(el(app, "study.reveal").waitFor(timeout: 10), "card \(i) not unrevealed")
        Thread.sleep(forTimeInterval: 0.8)  // settled: nothing animating
        let back = el(app, "study.back")
        XCTAssertFalse(back.exists, "back shown before the \(target) tap (card \(i))")
        let tapped = target == "front" ? el(app, "study.front").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
          : cardArea(app).coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08))
        tapped.tap()
        let t1 = Date()
        let atOnce = back.exists  // one query, no polling: the app was idle when tap() returned
        XCTAssertTrue(poll(timeout: 5) { back.exists }, "\(target) tap did not reveal card \(i)")
        note(String(format: "QA044 #3: %@ tap (card %d): back %@ when tap() returned; shown %.3f s after it", target, i,
                    atOnce ? "present" : "ABSENT", Date().timeIntervalSince(t1)))
        if !atOnce { late[target]!.append(i) }
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(el(app, "study.frontField").exists, "\(target) tap before reveal opened the front field")
        XCTAssertFalse(el(app, "study.backField").exists, "\(target) tap before reveal opened the back field")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "keyboard after a \(target) tap before reveal")
        if i == 0, target == "front" { snapshot("study-tap-front-reveals", appearance: .light) }
        el(app, "study.rate.again").tap()
      }
      app.terminate()
    }
    let front = late["front"]!.count, area = late["area"]!.count
    XCTAssertFalse(front >= 2 && front > area,
                   "front taps that left the card hidden once the app was idle (a deferred, double-tap reveal): \(late)")
  }

  // MARK: - #4

  /// 044 #4 / 050 #4 (light, dark): a quick double-tap on the hidden card's front reveals it and opens no field and no
  /// sheet (the second tap lands within 0.5 s of the reveal).
  @MainActor
  func testTapEdit_doubleTapHiddenFrontOnlyReveals() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      waitForLabel(el(app, "study.front"), Self.front)
      XCTAssertFalse(el(app, "study.back").exists, "back visible before reveal")
      Thread.sleep(forTimeInterval: 0.5)
      el(app, "study.front").doubleTap()
      waitForLabel(el(app, "study.back"), Self.back)
      Thread.sleep(forTimeInterval: 1.2)
      assertNoEditNoMenu(app, "double-tap on the hidden front")
      assertRatingsShown(app)
      snapshot("study-tap-doubletap-hidden", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - #5

  /// #5 (light, dark; stub): a drag that starts on `study.back` and is released in the Got it zone rates the card
  /// (review POST "good", next card) and no field appears. Screenshot mid-drag (finger down, dial over the text).
  @MainActor
  func testTapEdit_dragOnTextRates() throws {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let server = try startStub()
      let app = launch(api: .live(server.url))
      reveal(app)
      Thread.sleep(forTimeInterval: 0.6)
      let back = el(app, "study.back"), w = cardArea(app).frame.width
      let start = back.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      let end = start.withOffset(CGVector(dx: 0.15 * w, dy: 0))
      let box = PNGBox()
      let capture = Thread {
        Thread.sleep(forTimeInterval: 1.0)  // press 0.05 s + 60 pt at 200 pt/s, then held for 2 s
        box.set(screenshotPNGOffMain())
      }
      capture.start()
      start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity(rawValue: 200),
                  thenHoldForDuration: 2)
      if let png = box.get() {
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = "study-drag-on-text-\(appearance == .dark ? "dark" : "light")"
        attachment.lifetime = .keepAlways
        add(attachment)
      } else {
        XCTFail("no mid-drag screenshot")
      }
      let sawField = poll(timeout: 1.5) {
        self.el(app, "study.backField").exists || self.el(app, "study.frontField").exists
      }
      XCTAssertFalse(sawField, "a drag that started on study.back opened a field")
      waitForLabel(el(app, "study.front"), "gratitude", timeout: 5)
      XCTAssertTrue(poll(timeout: 5) { server.reviewPosts.count == 1 }, "review POSTs: \(server.reviewPosts.map(\.path))")
      let post = try XCTUnwrap(server.reviewPosts.first)
      XCTAssertTrue(post.path.lowercased().contains(Self.idA.lowercased()), "rated card: \(post.path)")
      XCTAssertTrue(post.body.contains("\"good\""), "rating sent: \(post.body)")
      XCTAssertFalse(app.keyboards.firstMatch.exists, "keyboard after the drag")
      XCTAssertEqual(server.requests.filter { $0.method == "PATCH" }.count, 0, "a drag on text sent a PATCH")
      app.terminate()
      server.stop()
    }
  }

  // MARK: - #6

  /// #6 (light, dark; stub): short drags that start on `study.back` and end in the dead zone (019: |f| < 0.075 w)
  /// leave the card revealed and unrated, with no field; also a short vertical drag on the text.
  @MainActor
  func testTapEdit_deadZoneDragOnTextDoesNothing() throws {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let server = try startStub()
      let app = launch(api: .live(server.url))
      reveal(app)
      let back = el(app, "study.back"), w = cardArea(app).frame.width
      for (dx, dy) in [(0.04, 0.0), (-0.04, 0.0), (0.06, 0.0), (0.0, 0.05)] {
        Thread.sleep(forTimeInterval: 0.6)
        let start = back.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx * w, dy: dy * w)))
        Thread.sleep(forTimeInterval: 1)
        let what = String(format: "dead-zone drag (%.2f, %.2f) w on study.back", dx, dy)
        XCTAssertFalse(el(app, "study.backField").exists || el(app, "study.frontField").exists, "\(what) opened a field")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "\(what): keyboard shown")
        waitForLabel(el(app, "study.front"), Self.front)
        waitForLabel(el(app, "study.back"), Self.back)
        assertRatingsShown(app)
      }
      XCTAssertEqual(server.reviewPosts.count, 0, "dead-zone drags on the text sent a review")
      XCTAssertEqual(server.requests.filter { $0.method == "PATCH" }.count, 0, "dead-zone drags sent a PATCH")
      snapshot("study-tap-deadzone-on-text", appearance: appearance)
      app.terminate()
      server.stop()
    }
  }

  // MARK: - #7, #12

  /// #7 (light, dark): after one rating, on the revealed next card, a left-edge swipe from x = 0 to 70 % of the width
  /// across the answer shows the past card, and no field exists. #12: taps on the past card's front and back open no
  /// field. Back on the live card (right-edge swipe): no field either.
  @MainActor
  func testTapEdit_edgeSwipeAcrossTextGoesBack() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      reveal(app)
      el(app, "study.rate.good").tap()
      waitForLabel(el(app, "study.front"), Self.second.front)
      el(app, "study.reveal").tap()
      waitForLabel(el(app, "study.back"), Self.second.back)
      Thread.sleep(forTimeInterval: 0.6)
      let window = app.windows.firstMatch.frame, text = el(app, "study.back").frame
      XCTAssertLessThan(text.minX, window.width * 0.7, "the swipe does not cross the answer \(text)")
      let origin = app.coordinate(withNormalizedOffset: .zero)
      origin.withOffset(CGVector(dx: 0, dy: text.midY))
        .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: window.width * 0.7, dy: text.midY)))
      XCTAssertTrue(el(app, "study.pastCard").waitFor(timeout: 5), "left-edge swipe across the text did not go back")
      waitForLabel(el(app, "study.rated"), "Rated Got it", timeout: 5)
      waitForLabel(el(app, "study.front"), Self.front, timeout: 5)
      Thread.sleep(forTimeInterval: 0.6)
      assertNoEditNoMenu(app, "edge swipe across the text")
      snapshot("study-tap-edge-swipe-past", appearance: appearance)

      // #12: the past card's texts are not editable.
      for side in ["front", "back"] {
        el(app, "study.\(side)").tap()
        Thread.sleep(forTimeInterval: 1)
        assertNoEditNoMenu(app, "tap on the past card's study.\(side)")
        XCTAssertTrue(el(app, "study.pastCard").exists, "tap on the past card's \(side) left it")
      }
      snapshot("study-tap-past-card-tapped", appearance: appearance)

      origin.withOffset(CGVector(dx: window.width - 1, dy: text.midY))
        .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: window.width * 0.3, dy: text.midY)))
      waitForAbsence(el(app, "study.rated"), "still on the past card after the right-edge swipe")
      waitForLabel(el(app, "study.front"), Self.second.front)
      Thread.sleep(forTimeInterval: 0.6)
      assertNoEditNoMenu(app, "back on the live card")
      app.terminate()
    }
  }

  // MARK: - #8

  /// #8 (light, dark): a tap on the empty card area below the answer does nothing: no field, still revealed, no menu.
  @MainActor
  func testTapEdit_tapEmptyAreaDoesNothing() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      reveal(app)
      Thread.sleep(forTimeInterval: 0.6)
      let card = cardArea(app).frame, text = el(app, "study.back").frame
      let rateTop = el(app, "study.rate.good").frame.minY
      let y = min(text.maxY + 60, (text.maxY + min(rateTop, card.maxY)) / 2)
      XCTAssertGreaterThan(y, text.maxY + 16, "no empty card area below the answer (text \(text), card \(card))")
      app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: card.midX, dy: y)).tap()
      Thread.sleep(forTimeInterval: 1.2)
      note("QA044 #8: tapped (\(card.midX), \(y)); answer \(text), card \(card), ratings top \(rateTop)")
      assertNoEditNoMenu(app, "tap on the empty card area")
      waitForLabel(el(app, "study.front"), Self.front)
      waitForLabel(el(app, "study.back"), Self.back)
      assertRatingsShown(app)
      snapshot("study-tap-empty-area", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - #9 (050)

  /// 050 table (light, dark): on the revealed card a double tap on the empty area opens the quick report (Ask + the
  /// reasons, no "Report a problem…"), a long press there opens the full menu, a double tap on `study.back` ends with
  /// `study.backField` and no sheet.
  @MainActor
  func testTapEdit_doubleTapAreaReportsTextEdits() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      reveal(app)
      Thread.sleep(forTimeInterval: 0.6)
      cardArea(app).coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).doubleTap()
      XCTAssertTrue(el(app, "study.report.wrong").waitFor(timeout: 5), "double-tap on the empty card area opened no quick report")
      XCTAssertFalse(el(app, "study.report.reasons").exists, "the quick report shows Report a problem…")
      XCTAssertFalse(el(app, "study.backField").exists || el(app, "study.frontField").exists, "double-tap on the area opened a field")
      cancelMenu(app)
      waitForAbsence(el(app, "study.report.wrong"), "quick report still shown after a tap above it")
      XCTAssertEqual(el(app, "study.back").label, Self.back, "the double tap changed the reveal")
      Thread.sleep(forTimeInterval: 0.6)

      // The same spot's long press opens the full menu (046 #6, 050 #8).
      cardArea(app).coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).press(forDuration: 1.0)
      XCTAssertTrue(el(app, "study.report.reasons").waitFor(timeout: 5), "long press on the empty card area opened no full menu")
      Thread.sleep(forTimeInterval: 0.6)
      snapshot("study-tap-longpress-area-menu", appearance: appearance)
      cancelMenu(app)
      waitForAbsence(menuButton(app, "ask", "Ask about this card"), "menu still shown after cancel")
      waitForLabel(el(app, "study.back"), Self.back)
      Thread.sleep(forTimeInterval: 0.6)

      el(app, "study.back").doubleTap()
      let field = el(app, "study.backField")
      XCTAssertTrue(field.waitFor(timeout: 5), "double-tap on study.back opened no field")
      Thread.sleep(forTimeInterval: 1.2)
      XCTAssertTrue(field.exists, "backField gone after the double-tap settled")
      XCTAssertFalse(menuButton(app, "ask", "Ask about this card").exists, "double-tap on the text opened a sheet")
      app.terminate()
    }
  }

  // MARK: - #10

  /// #10 (amended by 050; light, dark; mock-notes): on the revealed person card a tap on `study.photo` does nothing,
  /// a long press on it opens the report menu, and taps on the name and the description open no field. (Its double
  /// tap opens the quick report: ReportUITests, 050 #3.)
  @MainActor
  func testTapEdit_personCardNotEditable() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockNotes)
      let photo = el(app, "study.photo")
      XCTAssertTrue(photo.waitFor(timeout: 10), "first card has no study.photo")
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.back").waitFor(timeout: 5), "person card not revealed")
      Thread.sleep(forTimeInterval: 0.8)

      photo.tap()
      Thread.sleep(forTimeInterval: 1.2)
      assertNoEditNoMenu(app, "tap on the person photo")
      XCTAssertTrue(el(app, "study.back").exists, "tap on the photo hid the answer")

      photo.press(forDuration: 1.0)
      XCTAssertTrue(menuButton(app, "ask", "Ask about this card").waitFor(timeout: 5),
                    "long press on the person photo opened no menu")
      Thread.sleep(forTimeInterval: 0.6)
      snapshot("study-tap-person-photo-menu", appearance: appearance)
      cancelMenu(app)
      waitForAbsence(menuButton(app, "ask", "Ask about this card"), "menu still shown after cancel")
      Thread.sleep(forTimeInterval: 0.6)

      // Name (top of the answer block) and description (bottom).
      for (part, dy) in [("name", 0.2), ("description", 0.8)] {
        el(app, "study.back").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy)).tap()
        Thread.sleep(forTimeInterval: 1.2)
        assertNoEditNoMenu(app, "tap on the person \(part)")
        XCTAssertEqual(app.textViews.count + app.textFields.count, 0, "a text input appeared after a tap on the \(part)")
      }
      snapshot("study-tap-person-text", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - Helpers

  /// Spec 050 decision 2: an edit gesture within 0.5 s of the reveal is ignored, so wait past it, then `gesture` the
  /// text and return its field, checked focused with the keyboard up.
  @MainActor
  private func startEdit(_ app: XCUIApplication, _ side: String, file: StaticString = #filePath, line: UInt = #line,
                         _ gesture: (XCUIElement) -> Void) -> XCUIElement {
    Thread.sleep(forTimeInterval: 0.6)
    gesture(el(app, "study.\(side)"))
    let field = el(app, "study.\(side)Field")
    XCTAssertTrue(field.waitFor(timeout: 5), "study.\(side)Field missing after the gesture", file: file, line: line)
    XCTAssertTrue(app.keyboards.firstMatch.waitFor(timeout: 5), "no keyboard after the gesture", file: file, line: line)
    XCTAssertTrue(hasFocus(field), "study.\(side)Field not focused", file: file, line: line)
    XCTAssertFalse(el(app, "study.\(side)").exists, "study.\(side) still shown next to its field", file: file, line: line)
    XCTAssertFalse(menuButton(app, "ask", "Ask about this card").exists, "the edit gesture opened a sheet", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.6)
    return field
  }

  @MainActor
  private func reveal(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    waitForLabel(el(app, "study.front"), Self.front, file: file, line: line)
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), Self.back, file: file, line: line)
    assertRatingsShown(app, file: file, line: line)
  }

  /// No field, no keyboard, no report menu.
  @MainActor
  private func assertNoEditNoMenu(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(el(app, "study.frontField").exists, "\(what) opened study.frontField", file: file, line: line)
    XCTAssertFalse(el(app, "study.backField").exists, "\(what) opened study.backField", file: file, line: line)
    XCTAssertFalse(app.keyboards.firstMatch.exists, "\(what) showed the keyboard", file: file, line: line)
    XCTAssertFalse(menuButton(app, "ask", "Ask about this card").exists, "\(what) opened the report menu", file: file, line: line)
  }

  /// The card's scroll view (`study.card`), not the ring that may carry the same identifier.
  @MainActor
  private func cardArea(_ app: XCUIApplication) -> XCUIElement {
    app.scrollViews.matching(identifier: "study.card").firstMatch
  }

  /// A dialog button by its id; its label when the system drops ids inside a dialog (as ReportUITests).
  @MainActor
  private func menuButton(_ app: XCUIApplication, _ id: String, _ title: String) -> XCUIElement {
    let byID = el(app, "study.report.\(id)")
    return byID.exists ? byID : app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
  }

  /// The menu sheet has no Cancel button: tap the dimmed screen above it (as ReportUITests).
  @MainActor
  private func cancelMenu(_ app: XCUIApplication) {
    let cancel = app.buttons.matching(NSPredicate(format: "label == 'Cancel'")).firstMatch
    if cancel.exists && cancel.isHittable {
      cancel.tap()
    } else {
      app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
    }
  }

  @MainActor
  private func tapDone(_ app: XCUIApplication) {
    let done = app.keyboards.buttons.matching(NSPredicate(format: "label ==[c] 'done'")).firstMatch
    XCTAssertTrue(done.waitFor(timeout: 3), "keyboard has no Done key")
    done.tap()
  }

  @MainActor
  private func assertRatingsShown(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    for rating in ["again", "good"] {
      XCTAssertTrue(el(app, "study.rate.\(rating)").waitFor(timeout: 3), "study.rate.\(rating) missing",
                    file: file, line: line)
    }
  }

  private func note(_ line: String) {
    print(line)
    XCTContext.runActivity(named: line) { _ in }
  }

  /// serendipity then gratitude; a review removes the card from the due list and echoes it.
  private func startStub() throws -> StubAPIServer {
    let deck = StubDeck([
      .init(id: Self.idA, front: Self.front, back: Self.back, due: Self.base, createdAt: Self.base),
      .init(id: Self.idB, front: "gratitude", back: "thank you", due: Self.base.addingTimeInterval(60),
            createdAt: Self.base.addingTimeInterval(60)),
    ])
    let server = StubAPIServer { request in
      let route = StubDeck.route(request.path)
      guard request.method == "POST", route.hasSuffix("/review") else { return deck.handle(request) }
      let id = String(route.dropFirst("/cards/".count).dropLast("/review".count))
      guard let card = deck.cards.first(where: { $0.id.lowercased() == id.lowercased() }) else {
        return .init(status: 404, body: "{}")
      }
      deck.remove(id: id)
      return .init(body: StubDeck.json(card))
    }
    try server.start()
    return server
  }
}
