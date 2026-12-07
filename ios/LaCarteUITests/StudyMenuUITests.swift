import XCTest

/// Spec 046b: a long press on Study opens the Study menu (the 015 sheet), which gains an app section: Settings,
/// Connect an AI App, Send Feedback. Mock = `LA_CARTE_API=mock` (serendipity first), `mock-notes` (person first).
/// Stub = `StubAPIServer` + `StubDeck` (records `POST /feedback`). "Long press" = `press(forDuration: 1.0)`;
/// "empty card area" = inside `study.card`, below the text, above the rating buttons, near the left edge.
final class StudyMenuUITests: XCTestCase {
  static let front = "serendipity"
  static let back = "finding something good without looking for it"
  static let reportRows = ["study.report.ask", "study.report.reasons"]
  /// Behind `study.report.reasons` (046 design note), in the 015 order.
  static let reasonRows = ["study.report.wrong", "study.report.drop", "study.report.doubt", "study.report.rephrase",
                           "study.report.other"]
  static let appRows = ["study.menu.settings", "study.menu.connect", "study.menu.feedback"]
  static let appTitles = ["Settings", "Connect an AI App", "Send Feedback"]

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - #6: revealed card, full menu

  /// #6 (light, dark): a long press on the revealed card's empty area opens Ask, "Report a problem…", then Settings,
  /// Connect an AI App, Send Feedback, top to bottom, all below the answer; "Report a problem…" shows the five
  /// reasons in order; the card stays revealed after the menu is dismissed. (#13, the double tap: below.)
  @MainActor
  func testStudyMenu_revealedLongPress() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      reveal(app)
      emptyCardPoint(app).press(forDuration: 1.0)
      assertMenu(app, rows: Self.reportRows + Self.appRows, "long press, revealed (\(appearance))")
      for (id, title) in zip(Self.appRows, Self.appTitles) {
        XCTAssertEqual(el(app, id).label, title, "\(id) title")
      }
      let rows = (Self.reportRows + Self.appRows).map { el(app, $0).frame }
      let heights = rows.map(\.height)
      XCTAssertEqual(heights.max()! - heights.min()!, 0, accuracy: 1, "menu rows differ in height: \(heights)")
      let window = app.windows.firstMatch.frame
      XCTAssertLessThanOrEqual(rows.last!.maxY, window.maxY, "Send Feedback off screen: \(rows.last!)")
      let answerMaxY = el(app, "study.back").frame.maxY
      print("046 menu: first row minY \(rows[0].minY), last row maxY \(rows.last!.maxY), window \(window.height), "
            + "study.back maxY \(answerMaxY)")
      XCTAssertGreaterThan(rows[0].minY, answerMaxY, "the menu covers the answer")
      snapshot("study-menu-revealed", appearance: appearance)

      el(app, "study.report.reasons").tap()
      XCTAssertTrue(el(app, Self.reasonRows.last!).waitFor(timeout: 3), "Report a problem… shows no reasons")
      Thread.sleep(forTimeInterval: 0.6)  // menu animation settled
      let reasonYs = Self.reasonRows.map { el(app, $0).frame.midY }
      XCTAssertEqual(reasonYs, reasonYs.sorted(), "reasons order: \(zip(Self.reasonRows, reasonYs).map { "\($0)=\($1)" })")
      snapshot("study-menu-reasons", appearance: appearance)
      app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
      waitForAbsence(el(app, Self.reasonRows[0]), "reasons menu still shown after a tap outside")
      dismissMenu(app)
      waitForLabel(el(app, "study.back"), Self.back)
      app.terminate()
    }
  }

  // MARK: - Owner 2026-12-06: the menu opens while the finger is held (#6, #7 amended)

  /// #6, #7 (amended; light, dark): a 3 s hold, still, on the hidden card's and on the revealed card's empty area shows
  /// the menu while the finger is still down: `study.menu.settings` is seen before 2.6 s (lift at 3.0 s). The touch is
  /// synthesized on a background queue while the main thread polls the screen.
  @MainActor
  func testStudyMenu_holdOpensWhileDown() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      waitForLabel(el(app, "study.front"), Self.front)
      Thread.sleep(forTimeInterval: 1)
      let hidden = timeHold(app, at: emptyCardPoint(app), "hidden")
      XCTAssertNotNil(hidden, "hidden (\(appearance)): no menu during a 3 s hold")
      XCTAssertLessThan(hidden ?? 99, 2.6, "hidden (\(appearance)): the menu opened only at the lift")
      assertMenu(app, rows: Self.appRows, "3 s hold, hidden (\(appearance))")
      XCTAssertFalse(el(app, "study.back").exists, "the 3 s hold revealed the hidden card")
      dismissMenu(app)
      Thread.sleep(forTimeInterval: 0.6)
      XCTAssertFalse(el(app, "study.back").exists, "hidden card revealed after the hold + dismiss")

      reveal(app)
      Thread.sleep(forTimeInterval: 1)
      let revealed = timeHold(app, at: emptyCardPoint(app), "revealed")
      XCTAssertNotNil(revealed, "revealed (\(appearance)): no menu during a 3 s hold")
      XCTAssertLessThan(revealed ?? 99, 2.6, "revealed (\(appearance)): the menu opened only at the lift")
      assertMenu(app, rows: Self.reportRows + Self.appRows, "3 s hold, revealed (\(appearance))")
      dismissMenu(app)
      waitForLabel(el(app, "study.back"), Self.back)
      waitForLabel(el(app, "study.front"), Self.front)
      app.terminate()
    }
  }

  /// #4 decision (amended): hold still 1 s, then slide 120 pt and lift. The menu opened during the hold, so it is shown
  /// afterwards, and the slide rated nothing (revealed: same card, same counter) and revealed nothing (hidden).
  @MainActor
  func testStudyMenu_holdThenSlide() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    waitForLabel(el(app, "study.front"), Self.front)
    let counter = el(app, "study.remaining").label
    Thread.sleep(forTimeInterval: 1)
    holdThenSlide(emptyCardPoint(app))
    assertMenu(app, rows: Self.appRows, "hold 1 s + slide, hidden")
    XCTAssertFalse(el(app, "study.back").exists, "hold + slide revealed the hidden card")
    snapshot("study-menu-hold-slide-hidden", appearance: .light)
    dismissMenu(app)

    reveal(app)
    Thread.sleep(forTimeInterval: 1)
    holdThenSlide(emptyCardPoint(app))
    assertMenu(app, rows: Self.reportRows + Self.appRows, "hold 1 s + slide, revealed")
    snapshot("study-menu-hold-slide-revealed", appearance: .light)
    dismissMenu(app)
    Thread.sleep(forTimeInterval: 1)
    XCTAssertEqual(el(app, "study.front").label, Self.front, "hold + slide rated the card")
    waitForLabel(el(app, "study.back"), Self.back)
    XCTAssertEqual(el(app, "study.remaining").label, counter, "hold + slide changed the counter")
  }

  // MARK: - 050 #7 (was 046 #10): a hold on editable text edits it

  /// 050 #7 (replaces 046 #10's hold + drag): hold 0.6 s still on editable `study.back`, then drag right past the
  /// rating threshold (0.3 × card width) and lift: the hold started the edit (field shown), so the drag rates nothing
  /// (same card, same counter) and no menu opens. Same on `study.front`. Each target gets a fresh launch.
  @MainActor
  func testStudyMenu_holdOnTextThenDragEdits() {
    XCUIDevice.shared.appearance = .light
    for target in ["study.back", "study.front"] {
      let app = launch(api: .mock)
      reveal(app)
      Thread.sleep(forTimeInterval: 0.8)
      let text = el(app, target).frame
      holdThenDrag(from: CGPoint(x: text.midX, y: text.midY), by: CGVector(dx: el(app, "study.card").frame.width * 0.3, dy: 0))
      Thread.sleep(forTimeInterval: 1)
      XCTAssertTrue(el(app, "\(target)Field").waitFor(timeout: 3), "hold on \(target) + drag: no \(target)Field")
      XCTAssertFalse(el(app, "study.menu.settings").exists, "hold on \(target) + drag opened the menu")
      XCTAssertFalse(el(app, "study.report.ask").exists, "hold on \(target) + drag opened a sheet")
      let field = el(app, "\(target)Field")
      XCTAssertEqual(field.value as? String, target == "study.back" ? Self.back : Self.front,
                     "hold on \(target) + drag: the field holds another card (rated?)")
      if target == "study.back" { snapshot("study-menu-hold-text-drag-edits", appearance: .light) }
      field.typeText("\n")  // Return commits (010); the counter is hidden while editing
      waitForAbsence(field, "\(target)Field still shown after Return")
      waitForCounter(app, "3 new")
      XCTAssertEqual(el(app, "study.front").label, Self.front, "hold on \(target) + drag rated the card")
      app.terminate()
    }
  }

  /// 050 #7 on an overflowing card (stub, ~1,000 characters, editable basic card): hold 0.6 s on `study.front`, then
  /// drag up 300 pt and lift: the edit starts (`study.frontField`), the card stays the same, no menu opens.
  @MainActor
  func testStudyMenu_holdOnLongTextThenDragEdits() throws {
    XCUIDevice.shared.appearance = .light
    let paragraph = String(repeating: "Spaced repetition schedules each review just before you would forget. ", count: 14)
      .trimmingCharacters(in: .whitespaces)
    let base = Date(timeIntervalSince1970: 1_767_225_600)
    let (server, _) = try stub([
      .init(id: "DDDDDDDD-0000-0000-0000-0000000000E1", front: paragraph, back: "The end of this answer.", due: base,
            createdAt: base),
    ])
    let app = launch(api: .live(server.url))
    let front = el(app, "study.front")
    waitForLabel(front, paragraph)
    el(app, "study.reveal").tap()
    XCTAssertTrue(el(app, "study.back").waitFor(timeout: 5), "long card not revealed")
    Thread.sleep(forTimeInterval: 0.8)
    let window = app.windows.firstMatch.frame
    let start = CGPoint(x: window.midX, y: min(max(front.frame.midY, window.height * 0.45), window.height * 0.65))
    holdThenDrag(from: start, by: CGVector(dx: 0, dy: -300))
    Thread.sleep(forTimeInterval: 0.8)
    let field = el(app, "study.frontField")
    XCTAssertTrue(field.waitFor(timeout: 3), "hold on the long front + drag: no study.frontField")
    XCTAssertEqual(field.value as? String, paragraph, "hold + drag changed the card (rated it?)")
    XCTAssertFalse(el(app, "study.menu.settings").exists, "hold + drag opened the menu")
    snapshot("study-menu-hold-longtext-edits", appearance: .light)
    app.terminate()
    server.stop()
  }

  /// 046 #9: a 1 s hold on the caught-up `study.logo`, then lift, opens no menu. 050 #7: on editable `study.back`
  /// and `study.front` of a revealed card it opens no menu and starts the edit.
  @MainActor
  func testStudyMenu_holdThenLiftNoMenu() {
    XCUIDevice.shared.appearance = .light
    var app = launch(api: .mock)
    for fixture in StudyUITests.fixtures {
      waitForLabel(el(app, "study.front"), fixture.front)
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "study.rate.good missing")
      el(app, "study.rate.good").tap()
    }
    waitForLabel(el(app, "study.message"), "All caught up")
    Thread.sleep(forTimeInterval: 1.5)
    let logo = el(app, "study.logo")
    XCTAssertTrue(logo.waitFor(timeout: 5), "study.logo missing on All caught up")
    logo.press(forDuration: 1.0)
    assertNoMenu(app, "hold + lift on study.logo")
    app.terminate()

    for target in ["study.back", "study.front"] {
      app = launch(api: .mock)
      reveal(app)
      Thread.sleep(forTimeInterval: 0.8)
      el(app, target).press(forDuration: 1.0)
      assertNoMenu(app, "hold + lift on \(target)")
      XCTAssertTrue(el(app, "\(target)Field").exists, "hold + lift on \(target) opened no field (050 #7)")
      if target == "study.back" { snapshot("study-menu-hold-text-lift", appearance: .light) }
      app.terminate()
    }
  }

  // MARK: - #13 (amended by 050): a double tap never opens the full menu

  /// 050 table (light, dark): on the revealed card a double tap on the empty area opens the quick report (no app rows,
  /// no "Report a problem…"), on `study.back` / `study.front` the matching field and no sheet. Hidden card: a double
  /// tap only reveals. Each target gets a fresh launch. (Person card: ReportUITests, 050 #3.)
  @MainActor
  func testStudyMenu_doubleTapNeverOpensFullMenu() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      for target in ["empty", "study.back", "study.front"] {
        let app = launch(api: .mock)
        reveal(app)
        Thread.sleep(forTimeInterval: 0.8)
        if target == "empty" { emptyCardPoint(app).doubleTap() } else { el(app, target).doubleTap() }
        if target == "empty" {
          XCTAssertTrue(el(app, "study.report.wrong").waitFor(timeout: 5), "double tap on the empty area: no quick report")
          assertNoMenuWithin2s(app, "double tap on the empty area (\(appearance))", quickReport: true)
          XCTAssertFalse(el(app, "study.backField").exists || el(app, "study.frontField").exists,
                         "double tap on the empty area opened a field (\(appearance))")
          snapshot("study-menu-doubletap-empty", appearance: appearance)
        } else {
          assertNoMenuWithin2s(app, "double tap on \(target), revealed (\(appearance))")
          XCTAssertTrue(el(app, "\(target)Field").exists, "double tap on \(target) did not end in \(target)Field")
          if target == "study.back" { snapshot("study-menu-doubletap-back", appearance: appearance) }
        }
        app.terminate()
      }

      let hidden = launch(api: .mock)
      waitForLabel(el(hidden, "study.front"), Self.front)
      Thread.sleep(forTimeInterval: 0.5)
      emptyCardPoint(hidden).doubleTap()
      waitForLabel(el(hidden, "study.back"), Self.back)
      assertNoMenuWithin2s(hidden, "double tap on the hidden card (\(appearance))")
      hidden.terminate()
    }
  }

  // MARK: - 050 #14: past card

  /// 050 #14 (light, dark): on the past card (038, left-edge swipe after one rating) a double tap on the card area and
  /// on its text opens nothing; a long press on its text opens the app-section menu only, with no field.
  @MainActor
  func testStudyMenu_pastCardGestures() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      reveal(app)
      el(app, "study.rate.good").tap()
      waitForLabel(el(app, "study.front"), StudyUITests.fixtures[1].front)
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.back").waitFor(timeout: 5), "second card not revealed")
      Thread.sleep(forTimeInterval: 0.6)
      let window = app.windows.firstMatch.frame, y = el(app, "study.back").frame.midY
      let origin = app.coordinate(withNormalizedOffset: .zero)
      origin.withOffset(CGVector(dx: 0, dy: y))
        .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: window.width * 0.7, dy: y)))
      XCTAssertTrue(el(app, "study.pastCard").waitFor(timeout: 5), "left-edge swipe did not show the past card")
      waitForLabel(el(app, "study.front"), Self.front)
      Thread.sleep(forTimeInterval: 0.8)

      for target in ["area", "study.back", "study.front"] {
        if target == "area" {
          el(app, "study.pastCard").coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).doubleTap()
        } else {
          el(app, target).doubleTap()
        }
        assertNoMenuWithin2s(app, "double tap on the past card's \(target) (\(appearance))")
        XCTAssertFalse(el(app, "study.report.wrong").exists, "double tap on the past card's \(target) opened the quick report")
        XCTAssertFalse(el(app, "study.backField").exists || el(app, "study.frontField").exists,
                       "double tap on the past card's \(target) opened a field")
        XCTAssertTrue(el(app, "study.pastCard").exists, "double tap on the past card's \(target) left it")
      }
      snapshot("study-menu-pastcard-doubletap", appearance: appearance)

      el(app, "study.back").press(forDuration: 1.0)
      assertMenu(app, rows: Self.appRows, "long press on the past card's study.back (\(appearance))")
      XCTAssertFalse(el(app, "study.backField").exists || el(app, "study.frontField").exists,
                     "long press on the past card's text opened a field")
      snapshot("study-menu-pastcard-longpress", appearance: appearance)
      dismissMenu(app)
      XCTAssertTrue(el(app, "study.pastCard").exists, "the menu on the past card left it")
      app.terminate()
    }
  }

  /// Decision 4: a quick tap on the hidden card's empty area still reveals at once, with no menu.
  @MainActor
  func testStudyMenu_quickTapReveals() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      waitForLabel(el(app, "study.front"), Self.front)
      Thread.sleep(forTimeInterval: 1)
      let point = emptyCardPoint(app)
      let start = Date()
      point.tap()
      XCTAssertTrue(el(app, "study.back").waitFor(timeout: 3), "quick tap did not reveal (\(appearance))")
      print(String(format: "046 quick tap (\(appearance == .dark ? "dark" : "light")): study.back seen %.2f s after the tap call", Date().timeIntervalSince(start)))
      assertNoMenuWithin2s(app, "quick tap on the hidden card (\(appearance))")
      waitForLabel(el(app, "study.back"), Self.back)
      snapshot("study-menu-quicktap-revealed", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - #7: hidden card

  /// #7 (light, dark): a long press on the hidden card opens only the three app rows; swiping the menu down leaves
  /// the card hidden (`study.back` never appears, `study.reveal` still there).
  @MainActor
  func testStudyMenu_hiddenLongPress() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      waitForLabel(el(app, "study.front"), Self.front)
      Thread.sleep(forTimeInterval: 0.5)
      emptyCardPoint(app).press(forDuration: 1.0)
      assertMenu(app, rows: Self.appRows, "long press, hidden (\(appearance))")
      for id in Self.reportRows {
        XCTAssertFalse(el(app, id).exists, "\(id) on the hidden card's menu")
      }
      XCTAssertFalse(el(app, "study.back").exists, "the long press revealed the card (behind the menu)")
      snapshot("study-menu-hidden", appearance: appearance)
      swipeMenuDown(app)
      waitForAbsence(el(app, "study.menu.settings"), "menu still shown after the swipe down")
      Thread.sleep(forTimeInterval: 1)
      XCTAssertFalse(el(app, "study.back").exists, "card revealed after the long press + swipe down")
      XCTAssertTrue(el(app, "study.reveal").exists, "study.reveal gone after the long press")
      waitForLabel(el(app, "study.front"), Self.front)
      app.terminate()
    }
  }

  // MARK: - #8: caught up, offline, empty deck

  /// #8 (light): "All caught up" → long press on the empty space below the message opens only the three app rows.
  /// #9 (logo): a long press on `study.logo` opens no menu.
  @MainActor
  func testStudyMenu_caughtUp() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    for fixture in StudyUITests.fixtures {
      waitForLabel(el(app, "study.front"), fixture.front)
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "study.rate.good missing")
      el(app, "study.rate.good").tap()
    }
    let message = el(app, "study.message")
    waitForLabel(message, "All caught up")
    Thread.sleep(forTimeInterval: 1.5)  // launch mark draw-in
    belowMessage(app).press(forDuration: 1.0)
    assertMenu(app, rows: Self.appRows, "long press, caught up")
    for id in Self.reportRows { XCTAssertFalse(el(app, id).exists, "\(id) on the caught-up menu") }
    snapshot("study-menu-caughtup", appearance: .light)
    dismissMenu(app)
    // On the message text itself too (it isn't editable).
    message.press(forDuration: 1.0)
    assertMenu(app, rows: Self.appRows, "long press on study.message")
    dismissMenu(app)

    // #9: the logo has its own gesture (035).
    let logo = el(app, "study.logo")
    XCTAssertTrue(logo.waitFor(timeout: 5), "study.logo missing on All caught up")
    logo.press(forDuration: 1.0)
    assertNoMenu(app, "long press on study.logo")
    snapshot("study-menu-logo-none", appearance: .light)
  }

  /// #8 (offline, empty deck; UI on top of the spec's unit check) and #9 (`study.retry`).
  @MainActor
  func testStudyMenu_offlineAndEmpty() throws {
    XCUIDevice.shared.appearance = .light
    let offline = StubAPIServer { _ in .init(status: 500, body: #"{"detail":"boom"}"#) }
    try offline.start()
    var app = launch(api: .live(offline.url))
    waitForLabel(el(app, "study.message"), "Can't reach your deck", timeout: 20)
    let retry = el(app, "study.retry")
    XCTAssertTrue(retry.waitFor(timeout: 5), "study.retry missing offline")
    retry.press(forDuration: 1.0)
    assertNoMenu(app, "long press on study.retry")
    waitForLabel(el(app, "study.message"), "Can't reach your deck", timeout: 20)
    el(app, "study.message").press(forDuration: 1.0)
    assertMenu(app, rows: Self.appRows, "long press, offline")
    snapshot("study-menu-offline", appearance: .light)
    app.terminate()
    offline.stop()

    let (empty, _) = try stub([])
    app = launch(api: .live(empty.url))
    let message = el(app, "study.message")
    XCTAssertTrue(message.waitFor(timeout: 15), "no study.message on the empty deck")
    Thread.sleep(forTimeInterval: 1.5)
    print("046 empty deck message: \(message.label)")
    message.press(forDuration: 1.0)
    assertMenu(app, rows: Self.appRows, "long press, empty deck")
    snapshot("study-menu-empty", appearance: .light)
    app.terminate()
    empty.stop()
  }

  // MARK: - #9, #10, #11: excluded targets, photo

  /// #9: a long press on `study.deck`, `study.add`, `study.rate.good` (revealed) opens no menu. #10 / 050 #7: on
  /// `study.back` / `study.front` (editable) neither (it edits). Each target gets a fresh launch: the button's own action may run on lift.
  @MainActor
  func testStudyMenu_excludedTargets() {
    XCUIDevice.shared.appearance = .light
    for target in ["study.deck", "study.add", "study.rate.good", "study.back", "study.front"] {
      let app = launch(api: .mock)
      reveal(app)
      Thread.sleep(forTimeInterval: 0.6)
      el(app, target).press(forDuration: 1.0)
      assertNoMenu(app, "long press on \(target)")
      if target == "study.back" { snapshot("study-menu-longpress-back", appearance: .light) }
      app.terminate()
    }
  }

  /// #11: a revealed person card's photo is not editable, so a long press on it opens the full menu.
  @MainActor
  func testStudyMenu_personPhoto() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mockNotes)
    let photo = el(app, "study.photo")
    XCTAssertTrue(photo.waitFor(timeout: 10), "first card has no study.photo")
    el(app, "study.reveal").tap()
    XCTAssertTrue(el(app, "study.back").waitFor(timeout: 5), "person card not revealed")
    Thread.sleep(forTimeInterval: 0.8)
    photo.press(forDuration: 1.0)
    assertMenu(app, rows: Self.reportRows + Self.appRows, "long press on study.photo")
    snapshot("study-menu-photo", appearance: .light)
  }

  // MARK: - #12: rating drag

  /// #12: a drag that starts on the empty card area and moves at once, released in Got it, rates the card; no menu.
  @MainActor
  func testStudyMenu_ratingDragUnchanged() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    reveal(app)
    Thread.sleep(forTimeInterval: 0.6)
    let start = emptyCardPoint(app)
    start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: el(app, "study.card").frame.width * 0.3, dy: 0)))
    waitForLabel(el(app, "study.front"), StudyUITests.fixtures[1].front)
    XCTAssertFalse(el(app, "study.menu.settings").exists, "the rating drag opened the menu")
    XCTAssertFalse(el(app, "study.back").exists, "next card shown revealed after the drag")
    waitForCounter(app, "2 new")
  }

  // MARK: - #15, #16, #20: Settings and Connect from the menu

  /// #15 (four times, light + dark): Settings closes the menu and shows Settings at once; Close returns to Study on
  /// the same revealed card. #16 (four times): Connect shows `settings.connect.url`; Back shows the Settings list.
  @MainActor
  func testStudyMenu_settingsAndConnect() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      reveal(app)
      for round in 1...4 {
        openMenuByLongPress(app, rows: Self.reportRows + Self.appRows)
        el(app, "study.menu.settings").tap()
        XCTAssertTrue(el(app, "settings.close").waitFor(timeout: 3), "round \(round): Settings not shown after study.menu.settings")
        XCTAssertFalse(el(app, "study.menu.settings").exists, "round \(round): menu still shown over Settings")
        if round == 1 { snapshot("settings-from-menu", appearance: appearance) }
        closeSettings(app, "round \(round)")
        waitForLabel(el(app, "study.front"), Self.front)
        waitForLabel(el(app, "study.back"), Self.back)
        waitForCounter(app, "3 new")
      }
      for round in 1...4 {
        openMenuByLongPress(app, rows: Self.reportRows + Self.appRows)
        el(app, "study.menu.connect").tap()
        XCTAssertTrue(el(app, "settings.connect.url").waitFor(timeout: 3),
                      "round \(round): settings.connect.url not shown after study.menu.connect")
        XCTAssertFalse(el(app, "study.menu.connect").exists, "round \(round): menu still shown over Connect")
        if round == 1 {
          Thread.sleep(forTimeInterval: 0.6)
          snapshot("settings-from-menu-connect", appearance: appearance)
        }
        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitFor(timeout: 3), "no back button on Connect")
        back.tap()
        XCTAssertTrue(el(app, "settings.connect").waitFor(timeout: 3), "round \(round): Back didn't show the Settings list")
        XCTAssertTrue(el(app, "settings.close").exists, "round \(round): no settings.close after Back")
        if round == 1 { snapshot("settings-from-menu-connect-back", appearance: appearance) }
        closeSettings(app, "round \(round)")
        waitForLabel(el(app, "study.back"), Self.back)
      }
      app.terminate()
    }
  }

  /// #20: a theme picked in Settings opened from the menu applies to Study at once.
  @MainActor
  func testStudyMenu_themeFromMenuApplies() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock, theme: nil)  // the picker writes the stored theme
    waitForLabel(el(app, "study.front"), Self.front)
    let probe = CGPoint(x: 3, y: app.windows.firstMatch.frame.height * 0.2)
    defer { setTheme(app, "System") }
    setTheme(app, "System")
    XCTAssertTrue(ColorProbe(screenOf: app).color(at: probe).isClose(to: Palette.light.background, tolerance: 6),
                  "Study not light under System + light appearance")
    setTheme(app, "Dark")
    Thread.sleep(forTimeInterval: 0.8)
    let color = ColorProbe(screenOf: app).color(at: probe)
    XCTAssertTrue(color.isClose(to: Palette.dark.background, tolerance: 6), "Study not dark after Dark from the menu: \(color)")
    snapshot("study-theme-from-menu", appearance: .light)
  }

  // MARK: - #17, #18, #19: Send Feedback

  /// #17 (light, dark): Send Feedback shows the alert with its field and Send, disabled while blank. #18: " Widget is
  /// late " → Send closes alert and menu, `POST /feedback` once with the trimmed text, "Feedback sent" in the counter
  /// slot for 2 s. #19 (UI on top of the unit test): a failed post shows "Couldn't send the feedback" and the text is
  /// kept for the next try.
  @MainActor
  func testStudyMenu_sendFeedback() throws {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let (server, deck) = try stub([StubDeck.Card(id: "aaaaaaaa-0000-0000-0000-000000000046", front: "alpha", back: "alpha back")])
      let app = launch(api: .live(server.url))
      waitForLabel(el(app, "study.front"), "alpha")
      Thread.sleep(forTimeInterval: 0.5)
      openMenuByLongPress(app, rows: Self.appRows)
      el(app, "study.menu.feedback").tap()
      XCTAssertTrue(app.alerts.firstMatch.waitFor(timeout: 5), "no alert after Send Feedback")
      XCTAssertTrue(app.alerts["Send Feedback"].exists, "alert title isn't \"Send Feedback\"")
      XCTAssertTrue(app.alerts.staticTexts["What's wrong or missing? It goes to the developer."].exists, "alert message")
      let field = el(app, "study.feedback.message"), send = el(app, "study.feedback.send")
      XCTAssertTrue(field.waitFor(timeout: 3), "no study.feedback.message in the alert")
      XCTAssertTrue(send.exists, "no study.feedback.send in the alert")
      XCTAssertFalse(send.isEnabled, "Send enabled while empty")
      field.tap()
      field.typeText("   ")
      XCTAssertFalse(send.isEnabled, "Send enabled while blank")
      field.typeText("Widget is late ")
      XCTAssertTrue(send.isEnabled, "Send disabled with a message")
      snapshot("study-feedback-alert", appearance: appearance)
      send.tap()
      let notice = el(app, "study.reportNotice")
      XCTAssertTrue(notice.waitFor(timeout: 5), "no study.reportNotice after Send")
      let shownAt = Date()
      XCTAssertEqual(notice.label, "Feedback sent")
      // The sheet's dismiss animation is still running when the notice appears.
      waitForAbsence(app.alerts.firstMatch, timeout: 1.5, "alert still shown after Send")
      waitForAbsence(el(app, "study.menu.feedback"), timeout: 1.5, "menu still shown 1.5 s after Send")
      snapshot("study-feedback-sent", appearance: appearance)
      XCTAssertEqual(deck.feedback, ["Widget is late"], "POST /feedback bodies")
      waitForAbsence(notice, timeout: 6, "Feedback sent never left the counter slot")
      let shown = Date().timeIntervalSince(shownAt)
      XCTAssertLessThan(shown, 3.5, "Feedback sent shown \(shown) s (spec: 2 s)")
      waitForCounter(app, "1 to review")
      XCTAssertFalse(el(app, "study.back").exists, "feedback flow revealed the card")

      // #19: failure keeps the text.
      deck.writeStatus = 500
      openMenuByLongPress(app, rows: Self.appRows)
      el(app, "study.menu.feedback").tap()
      XCTAssertTrue(field.waitFor(timeout: 3), "no study.feedback.message (second time)")
      field.tap()
      field.typeText("second try")
      send.tap()
      waitForLabel(notice, "Couldn't send the feedback", timeout: 5)
      waitForAbsence(el(app, "study.menu.feedback"), timeout: 1.5, "menu still shown 1.5 s after a failed Send")
      Thread.sleep(forTimeInterval: 0.3)  // counter cross-fade settled
      if appearance == .light { snapshot("study-feedback-failed", appearance: appearance) }
      XCTAssertEqual(deck.feedback.last, "second try")
      waitForAbsence(notice, timeout: 6, "failure notice never left")
      openMenuByLongPress(app, rows: Self.appRows)
      el(app, "study.menu.feedback").tap()
      XCTAssertTrue(field.waitFor(timeout: 3), "no study.feedback.message (after the failure)")
      XCTAssertEqual(field.value as? String, "second try", "typed text not kept after the failure")
      app.alerts.buttons["Cancel"].tap()
      waitForAbsence(field, "alert still shown after Cancel")
      XCTAssertEqual(deck.feedback.count, 2, "Cancel sent feedback: \(deck.feedback)")
      app.terminate()
      server.stop()
    }
  }

  // MARK: - #21 live

  /// #21 (scripts/e2e.sh, the unseeded API): long press on the empty deck → Send Feedback "e2e feedback 046" → Send →
  /// "Feedback sent"; MCP `list_feedback` then holds it (kind `other`), and it is closed again.
  @MainActor
  func testStudyMenu_sendFeedback_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    let message = el(app, "study.message")
    XCTAssertTrue(message.waitFor(timeout: 15), "no study.message on the empty live deck")
    Thread.sleep(forTimeInterval: 1.5)
    message.press(forDuration: 1.0)
    assertMenu(app, rows: Self.appRows, "long press, live empty deck")
    el(app, "study.menu.feedback").tap()
    let field = el(app, "study.feedback.message")
    XCTAssertTrue(field.waitFor(timeout: 5), "no study.feedback.message")
    field.tap()
    field.typeText("e2e feedback 046")
    el(app, "study.feedback.send").tap()
    waitForLabel(el(app, "study.reportNotice"), "Feedback sent", timeout: 10)
    snapshot("study-feedback-sent-live", appearance: .light)

    let items = try XCTUnwrap(mcpTool(url, "list_feedback", [:]) as? [[String: Any]], "list_feedback")
    let item = try XCTUnwrap(items.first { $0["message"] as? String == "e2e feedback 046" },
                             "feedback not in list_feedback: \(items)")
    XCTAssertEqual(item["kind"] as? String, "other")
    if let id = item["id"] as? String { _ = try? mcpTool(url, "close_feedback", ["feedback_id": id]) }
  }

  // MARK: - Helpers

  @MainActor
  private func reveal(_ app: XCUIApplication) {
    waitForLabel(el(app, "study.front"), Self.front)
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), Self.back)
    XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 3), "study.rate.good missing")
  }

  /// Inside `study.card`, 15 % from its left edge, halfway between the text's bottom and the rating buttons' top.
  @MainActor
  private func emptyCardPoint(_ app: XCUIApplication) -> XCUICoordinate {
    let card = el(app, "study.card").frame
    let back = el(app, "study.back")
    let text = back.exists ? back.frame : el(app, "study.front").frame
    var bottom = card.maxY - 16
    for id in ["study.rate.again", "study.rate.good"] where el(app, id).exists {
      bottom = min(bottom, el(app, id).frame.minY - 16)
    }
    let point = CGPoint(x: card.minX + card.width * 0.15, y: (text.maxY + bottom) / 2)
    XCTAssertGreaterThan(point.y, text.maxY + 20, "no empty card area below the text: text \(text), card \(card)")
    return app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
  }

  /// 80 pt below `study.message`, at the window's centre line.
  @MainActor
  private func belowMessage(_ app: XCUIApplication) -> XCUICoordinate {
    let message = el(app, "study.message").frame
    return app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: message.midX, dy: message.maxY + 80))
  }

  @MainActor
  private func openMenuByLongPress(_ app: XCUIApplication, rows: [String], file: StaticString = #filePath, line: UInt = #line) {
    Thread.sleep(forTimeInterval: 0.6)
    emptyCardPoint(app).press(forDuration: 1.0)
    assertMenu(app, rows: rows, "long press", file: file, line: line)
  }

  /// Exactly `rows` of the Study menu exist, top to bottom.
  @MainActor
  private func assertMenu(_ app: XCUIApplication, rows: [String], _ context: String,
                          file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(el(app, rows.last!).waitFor(timeout: 5), "no menu (\(rows.last!)) after \(context)", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.6)  // presentation settled
    // One snapshot of the tree, not one query per row: on a loaded CI runner each query got slower until one timed
    // out (CI 47593239036: 2 s, 4 s, 16 s, 31 s, then "Timed out while evaluating UI query" in round 3).
    let shown = menuFrames(app)
    for id in rows { XCTAssertNotNil(shown[id], "\(id) missing (\(context))", file: file, line: line) }
    for id in Self.reportRows + Self.reasonRows + Self.appRows where !rows.contains(id) {
      XCTAssertNil(shown[id], "\(id) shown (\(context))", file: file, line: line)
    }
    let ys = rows.map { shown[$0]?.midY ?? -1 }
    XCTAssertEqual(ys, ys.sorted(), "menu order (\(context)): \(zip(rows, ys).map { "\($0)=\($1)" })", file: file, line: line)
  }

  /// Frames of the menu rows in the tree, from a single snapshot.
  @MainActor
  private func menuFrames(_ app: XCUIApplication) -> [String: CGRect] {
    let ids = Set(Self.reportRows + Self.reasonRows + Self.appRows)
    guard let root = try? app.snapshot() else { return [:] }
    var found: [String: CGRect] = [:]
    func walk(_ node: XCUIElementSnapshot) {
      if ids.contains(node.identifier), found[node.identifier] == nil { found[node.identifier] = node.frame }
      node.children.forEach(walk)
    }
    walk(root)
    return found
  }

  @MainActor
  private func assertNoMenu(_ app: XCUIApplication, _ context: String, file: StaticString = #filePath, line: UInt = #line) {
    Thread.sleep(forTimeInterval: 1.2)
    for id in Self.appRows + ["study.report.ask"] {
      XCTAssertFalse(el(app, id).exists, "\(context) opened the menu (\(id))", file: file, line: line)
    }
  }

  /// No Study menu row appears for 2 s (with `quickReport`, the quick report's own rows are expected: only the
  /// long-press menu's rows must stay away).
  @MainActor
  private func assertNoMenuWithin2s(_ app: XCUIApplication, _ context: String, quickReport: Bool = false,
                                    file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(el(app, "study.menu.settings").waitFor(timeout: 2), "\(context) opened the menu", file: file, line: line)
    XCTAssertFalse(el(app, "study.report.reasons").exists, "\(context) opened the menu (study.report.reasons)", file: file, line: line)
    if !quickReport {
      XCTAssertFalse(el(app, "study.report.ask").exists, "\(context) opened a sheet (study.report.ask)", file: file, line: line)
    }
  }

  /// One touch at the window point of `coordinate`: still for 1.0 s, then 120 pt right over 0.3 s, lift at 1.5 s.
  @MainActor
  private func holdThenSlide(_ coordinate: XCUICoordinate) {
    let p = coordinate.screenPoint
    let path = TouchPath(p)
    path.move(to: p, at: 0.5)
    path.move(to: p, at: 1.0)
    for i in 1...10 { path.move(to: CGPoint(x: p.x + CGFloat(i) * 12, y: p.y), at: 1.0 + Double(i) * 0.03) }
    path.lift(at: 1.5)
    XCTAssertTrue(path.perform(), "hold + slide not synthesized")
  }

  /// One touch at window point `start`: still for 0.6 s, then moves by `offset` over 0.3 s (15 steps), lift at 1.0 s.
  @MainActor
  private func holdThenDrag(from start: CGPoint, by offset: CGVector) {
    let path = TouchPath(start)
    path.move(to: start, at: 0.3)
    path.move(to: start, at: 0.6)
    for i in 1...15 {
      let f = CGFloat(i) / 15
      path.move(to: CGPoint(x: start.x + offset.dx * f, y: start.y + offset.dy * f), at: 0.6 + Double(i) * 0.02)
    }
    path.lift(at: 1.0)
    XCTAssertTrue(path.perform(), "hold + drag not synthesized")
  }

  /// Holds still 3.0 s at `coordinate` (touch synthesized on a background queue) while the main thread polls for
  /// `study.menu.settings` every 0.1 s. Returns when it was first seen (s after the touch began), nil if never within
  /// 6 s; snapshots the screen at that moment (finger still down when < 3 s).
  @MainActor
  private func timeHold(_ app: XCUIApplication, at coordinate: XCUICoordinate, _ label: String) -> Double? {
    let p = coordinate.screenPoint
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
      if el(app, "study.menu.settings").exists { seen = Date().timeIntervalSince(start) } else {
        Thread.sleep(forTimeInterval: 0.1)
      }
    }
    if seen != nil { snapshot("study-menu-held-\(label)", appearance: XCUIDevice.shared.appearance) }
    let shotAt = Date().timeIntervalSince(start)
    done.wait()
    let look = XCUIDevice.shared.appearance == .dark ? "dark" : "light"
    print(String(format: "046 hold \(label) \(look): menu first seen at %@ s, held snapshot at %.2f s, perform returned %.2f s (lift at 3.0 s)",
                 seen.map { String(format: "%.2f", $0) } ?? "never", shotAt, Date().timeIntervalSince(start)))
    return seen
  }

  /// Taps the dimmed screen above the sheet.
  @MainActor
  private func dismissMenu(_ app: XCUIApplication) {
    app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
    waitForAbsence(el(app, "study.menu.settings"), "menu still shown after a tap above it")
  }

  /// Swipes the sheet down from just above its first row.
  @MainActor
  private func swipeMenuDown(_ app: XCUIApplication) {
    let first = el(app, "study.menu.settings").frame
    let window = app.windows.firstMatch
    let start = window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: first.midX, dy: first.minY - 8))
    start.press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)),
                withVelocity: .fast, thenHoldForDuration: 0)
  }

  /// Taps `settings.close` once the Settings sheet has settled, then waits for it to go. A tap while the sheet is
  /// still sliding in is swallowed by UIKit (no touches during a presentation), which is what a fast test does and
  /// a person doesn't. If it still stays, a second tap tells a lost tap from a stuck sheet.
  @MainActor
  private func closeSettings(_ app: XCUIApplication, _ context: String, file: StaticString = #filePath, line: UInt = #line) {
    let close = el(app, "settings.close")
    var last = CGRect.null
    let settled = poll(timeout: 5) {
      let frame = close.frame
      defer { last = frame }
      return close.isHittable && frame == last
    }
    XCTAssertTrue(settled, "\(context): Settings sheet never settled", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.2)
    close.tap()
    if poll(timeout: 5, { !close.exists }) { return }
    let lost = close.exists && close.isHittable
    if lost { close.tap() }
    let closedOnRetry = lost && poll(timeout: 5) { !close.exists }
    XCTFail("\(context): Settings still shown 5 s after Close on a settled sheet; "
            + (closedOnRetry ? "a second tap closed it (first tap lost)" : "a second tap did not close it either (stuck)"),
            file: file, line: line)
  }

  /// Opens Settings from the menu, picks `theme`, closes Settings.
  @MainActor
  private func setTheme(_ app: XCUIApplication, _ theme: String) {
    let hidden = el(app, "study.reveal").exists
    openMenuByLongPress(app, rows: hidden ? Self.appRows : Self.reportRows + Self.appRows)
    el(app, "study.menu.settings").tap()
    XCTAssertTrue(el(app, "settings.close").waitFor(timeout: 3), "Settings not shown")
    let segment = themeSegment(app, theme)
    XCTAssertTrue(segment.waitFor(timeout: 3), "no \(theme) theme segment")
    segment.tap()
    closeSettings(app, "setTheme(\(theme))")
  }

  private func stub(_ cards: [StubDeck.Card]) throws -> (StubAPIServer, StubDeck) {
    let deck = StubDeck(cards)
    let server = StubAPIServer(handler: deck.handle)
    try server.start()
    return (server, deck)
  }

  /// One stateless MCP `tools/call`; returns the tool's structured result (as RerateUITests).
  private func mcpTool(_ url: String, _ name: String, _ arguments: [String: Any]) throws -> Any {
    let body: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call",
                               "params": ["name": name, "arguments": arguments]]
    var request = URLRequest(url: URL(string: url + "/mcp")!)
    request.httpMethod = "POST"
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    if let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
    request.setValue("2025-06-18", forHTTPHeaderField: "MCP-Protocol-Version")
    var data: Data?
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: request) { d, _, _ in
      data = d
      done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + 10)
    let response = try XCTUnwrap(data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any],
                                 "MCP \(name): no JSON response")
    let result = try XCTUnwrap(response["result"] as? [String: Any], "MCP \(name): \(response)")
    XCTAssertNotEqual(result["isError"] as? Bool, true, "MCP \(name) error: \(result)")
    if let structured = result["structuredContent"] as? [String: Any], let value = structured["result"] {
      return value
    }
    let text = try XCTUnwrap(((result["content"] as? [[String: Any]])?.first)?["text"] as? String, "MCP \(name): \(result)")
    return try JSONSerialization.jsonObject(with: Data(text.utf8))
  }
}
