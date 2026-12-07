import XCTest

/// Specs 050 (double tap outside the text = quick report: Ask + the five reasons), 015b (report a card from the menu, broken_photo auto-report) and 016a (ask about this card:
/// copy the card as text, "Copied" notice). Mock = `LA_CARTE_API=mock` (serendipity first). Stub = `StubAPIServer` +
/// `StubDeck`, which records each `POST /cards/{id}/report` and then holds that card out of `/cards/due`.
/// "Double-tap the card" = on `study.card` at normalized (0.08, 0.08), clear of the text (spec 015b, 050).
final class ReportUITests: XCTestCase {
  static let appearances: [XCUIDevice.Appearance] = [.light, .dark]
  static let front = "serendipity"
  static let back = "finding something good without looking for it"
  static let base = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01: due now
  /// Debug-only `-noticeSeconds` (016b #4): notices stay 10 s instead of 2 s, so a slow CI runner still sees them.
  static let noticeSeconds: TimeInterval = 10
  static let longNotices = ["-noticeSeconds", "\(Int(noticeSeconds))"]
  /// testAsk_copiesCardText makes more slow queries while its notice is up (snapshot, counter, label checks).
  static let askNoticeSeconds: TimeInterval = 20
  /// The sheet's card rows (016a #1, 046 design note): Ask, then "Report a problem…", which holds the reasons.
  static let menu: [(id: String, title: String)] = [("ask", "Ask about this card"), ("reasons", "Report a problem…")]
  /// The five reasons of 015b behind "Report a problem…", in order. Ids and the titles the spec gives them.
  static let reasons: [(id: String, title: String)] = [
    ("wrong", "This is wrong"), ("drop", "I don't want this card"), ("doubt", "I doubt this is correct"),
    ("rephrase", "I want it phrased differently"), ("other", "Other…"),
  ]

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - Menu (015b #1, #4; 016a #1)

  /// 015b #1 / 016a #1 (light, dark, forest): double-tapping the revealed card outside the text opens the menu with no
  /// title: Ask, then "Report a problem…" (its menu holds the five reasons in order), all the same height, below the
  /// answer, with the screen behind dimmed (audit 2026-11-22 P0-1/2/3).
  /// #4: dismissing it closes it, the card stays revealed, nothing changes.
  @MainActor
  func testReport_menuOpensAndCancels() {
    let looks: [(appearance: XCUIDevice.Appearance, theme: String, name: String)] = [
      (.light, "system", ""), (.dark, "system", ""), (.light, "forest", "-forest"),
    ]
    for (appearance, theme, name) in looks {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock, theme: theme)
      reveal(app)
      // Audit P0-3: the menu dims what's behind it. Probe the page left of the card, above the sheet.
      let behind = CGPoint(x: 3, y: app.windows.firstMatch.frame.height * 0.2)
      let undimmed = ColorProbe(screenOf: app).color(at: behind)
      openMenu(app)
      let dimmed = ColorProbe(screenOf: app).color(at: behind)
      XCTAssertLessThan(dimmed.luminance, undimmed.luminance - (appearance == .dark || theme == "forest" ? 3 : 20),
                        "nothing dims behind the menu: \(undimmed) -> \(dimmed)")
      for item in Self.menu {
        XCTAssertTrue(el(app, "study.report.\(item.id)").exists, "dialog button '\(item.title)' has no study.report.\(item.id) id")
      }
      let buttons = Self.menu.map { menuButton(app, $0.id, $0.title) }
      for (button, item) in zip(buttons, Self.menu) {
        XCTAssertTrue(button.exists, "menu has no '\(item.title)'")
        XCTAssertEqual(button.label, item.title, "study.report.\(item.id) title")
      }
      let ys = buttons.map(\.frame.midY)
      XCTAssertEqual(ys, ys.sorted(), "menu order: \(zip(Self.menu.map(\.id), ys).map { "\($0)=\($1)" })")
      let heights = buttons.map(\.frame.height)
      XCTAssertEqual(heights.max()! - heights.min()!, 0, accuracy: 1, "menu items differ in height: \(heights)")
      XCTAssertLessThanOrEqual(el(app, "study.back").frame.maxY, buttons[0].frame.minY,
                               "the menu covers the answer")
      XCTAssertFalse(app.staticTexts["Report this card"].exists, "dialog still has the title 'Report this card' (016 #5)")
      snapshot("study-report-menu\(name)", appearance: appearance)
      snapshot("study-ask-menu\(name)", appearance: appearance)

      // 015b #1 (046 design note): "Report a problem…" shows the five reasons in order.
      let reasons = Self.reasons.map { reasonButton(app, $0.id, $0.title) }
      for (button, item) in zip(reasons, Self.reasons) {
        XCTAssertTrue(el(app, "study.report.\(item.id)").exists, "reason '\(item.title)' has no study.report.\(item.id) id")
        XCTAssertEqual(button.label, item.title, "study.report.\(item.id) title")
      }
      let reasonYs = reasons.map(\.frame.midY)
      XCTAssertEqual(reasonYs, reasonYs.sorted(), "reasons order: \(zip(Self.reasons.map(\.id), reasonYs).map { "\($0)=\($1)" })")
      XCTAssertFalse(app.buttons["Broken photo"].exists || el(app, "study.report.broken_photo").exists,
                     "menu offers broken_photo")
      cancelMenu(app)  // closes the reasons menu
      waitForAbsence(reasons[0], "reasons menu still shown after a tap outside")

      cancelMenu(app)
      waitForAbsence(buttons[1], "dialog still shown after Cancel")
      waitForLabel(el(app, "study.back"), Self.back)
      assertRatingsEnabled(app)
      waitForCounter(app, "3 new")
      app.terminate()
    }
  }

  // MARK: - Quick report (050 #1, #3, #4, #12)

  /// The quick report's rows (050 decision 1): Ask, then the five reasons, in one section.
  static let quickRows = ["study.report.ask"] + reasons.map { "study.report.\($0.id)" }
  /// Rows that belong only to the long-press menu (046), absent from the quick report.
  static let fullOnlyRows = ["study.report.reasons", "study.menu.settings", "study.menu.connect", "study.menu.feedback",
                             "study.menu.mapCredit"]

  /// 050 #1 (light, dark): a double tap outside the text of the revealed basic card opens the quick report: exactly
  /// Ask + the five reasons in order, no "Report a problem…", no app rows, no map credit, the first row below the
  /// answer (spec risk: minY > `study.back` maxY). Rows the same height, titles as 015. The card stays revealed.
  @MainActor
  func testReport_quickReportRows() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      reveal(app)
      openQuickReport(app)
      let shown = rowFrames(app, Self.quickRows + Self.fullOnlyRows)
      for id in Self.quickRows { XCTAssertNotNil(shown[id], "\(id) missing from the quick report (\(appearance))") }
      for id in Self.fullOnlyRows { XCTAssertNil(shown[id], "\(id) shown in the quick report (\(appearance))") }
      let ys = Self.quickRows.map { shown[$0]?.midY ?? -1 }
      XCTAssertEqual(ys, ys.sorted(), "quick report order: \(zip(Self.quickRows, ys).map { "\($0)=\($1)" })")
      let heights = Self.quickRows.compactMap { shown[$0]?.height }
      XCTAssertEqual((heights.max() ?? 0) - (heights.min() ?? 0), 0, accuracy: 1, "quick report rows differ in height: \(heights)")
      for item in [(id: "ask", title: "Ask about this card")] + Self.reasons {
        XCTAssertEqual(el(app, "study.report.\(item.id)").label, item.title, "study.report.\(item.id) title")
      }
      let answer = el(app, "study.back").frame, first = shown[Self.quickRows[0]] ?? .null
      note("QA050 #1 (\(appearance == .dark ? "dark" : "light")): first row \(first), last row "
           + "\(shown[Self.quickRows.last!] ?? .null), study.back \(answer), window \(app.windows.firstMatch.frame)")
      XCTAssertGreaterThan(first.minY, answer.maxY, "the quick report covers the answer (first row \(first), answer \(answer))")
      XCTAssertFalse(el(app, "study.backField").exists || el(app, "study.frontField").exists, "the double tap opened a field")
      snapshot("study-quickreport-revealed", appearance: appearance)
      cancelMenu(app)
      waitForAbsence(el(app, "study.report.wrong"), "quick report still shown after a tap above it")
      waitForLabel(el(app, "study.back"), Self.back)
      assertRatingsEnabled(app)

      // 050 #8 / #11: a long press after a quick report opens the full menu again.
      openMenu(app)
      XCTAssertTrue(el(app, "study.report.reasons").exists, "long press after a quick report: no Report a problem…")
      XCTAssertTrue(el(app, "study.menu.settings").exists, "long press after a quick report: no app section")
      XCTAssertFalse(el(app, "study.report.wrong").exists, "long press after a quick report shows the reasons inline")
      app.terminate()
    }
  }

  /// 050 #3 (light; mock-notes): on the revealed person card a double tap on `study.photo` and on the name text opens
  /// the quick report of #1 (neither is editable text); no field opens.
  @MainActor
  func testReport_quickReportPerson() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mockNotes)
    let photo = el(app, "study.photo")
    XCTAssertTrue(photo.waitFor(timeout: 10), "first mock-notes card has no study.photo")
    el(app, "study.reveal").tap()
    XCTAssertTrue(el(app, "study.back").waitFor(timeout: 5), "person card not revealed")
    Thread.sleep(forTimeInterval: 0.8)
    let targets: [(String, XCUICoordinate)] = [
      ("study.photo", photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))),
      ("the name", el(app, "study.back").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))),
    ]
    for (what, point) in targets {
      point.doubleTap()
      XCTAssertTrue(el(app, "study.report.wrong").waitFor(timeout: 5), "double tap on \(what) opened no quick report")
      Thread.sleep(forTimeInterval: 0.6)
      let shown = rowFrames(app, Self.quickRows + Self.fullOnlyRows)
      for id in Self.quickRows { XCTAssertNotNil(shown[id], "\(id) missing (double tap on \(what))") }
      for id in Self.fullOnlyRows { XCTAssertNil(shown[id], "\(id) shown (double tap on \(what))") }
      XCTAssertEqual(app.textViews.count + app.textFields.count, 0, "a text input appeared after a double tap on \(what)")
      if what == "study.photo" { snapshot("study-quickreport-person", appearance: .light) }
      cancelMenu(app)
      waitForAbsence(el(app, "study.report.wrong"), "quick report still shown after a tap above it")
      Thread.sleep(forTimeInterval: 0.6)
    }
    app.terminate()
  }

  /// 050 #4 (light, dark): on the hidden card a double tap on the empty card area, and one on `study.front`, reveals
  /// it and opens no sheet and no field.
  @MainActor
  func testReport_doubleTapHiddenOnlyReveals() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      for target in ["area", "study.front"] {
        let app = launch(api: .mock)
        waitForLabel(el(app, "study.front"), Self.front)
        XCTAssertFalse(el(app, "study.back").exists, "back visible before the reveal")
        Thread.sleep(forTimeInterval: 0.8)
        if target == "area" {
          el(app, "study.card").coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).doubleTap()
        } else {
          el(app, "study.front").doubleTap()
        }
        waitForLabel(el(app, "study.back"), Self.back)
        XCTAssertFalse(el(app, "study.report.ask").waitFor(timeout: 2), "double tap on the hidden \(target) opened a sheet")
        XCTAssertFalse(menuButton(app, "ask", "Ask about this card").exists, "double tap on the hidden \(target) opened a sheet")
        XCTAssertFalse(el(app, "study.backField").exists || el(app, "study.frontField").exists,
                       "double tap on the hidden \(target) opened a field")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "keyboard after a double tap on the hidden \(target)")
        assertRatingsEnabled(app)
        if target == "area" { snapshot("study-quickreport-hidden-doubletap", appearance: appearance) }
        app.terminate()
      }
    }
  }

  /// 050 #12 (light; stub): a double tap outside the text never rates: after the quick report is swiped down, the same
  /// card is still shown, revealed, and no review was sent.
  @MainActor
  func testReport_doubleTapNeverRates() throws {
    XCUIDevice.shared.appearance = .light
    let (server, deck) = try stub([
      .init(id: "aaaaaaaa-0000-0000-0000-000000000001", front: Self.front, back: Self.back, due: Self.base),
      .init(id: "aaaaaaaa-0000-0000-0000-000000000002", front: "la carte", back: "the menu",
            due: Self.base.addingTimeInterval(60)),
    ])
    let app = launch(api: .live(server.url))
    reveal(app)
    waitForCounter(app, "2 to review")
    openQuickReport(app)
    let first = el(app, "study.report.ask").frame
    let window = app.windows.firstMatch
    window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: first.midX, dy: first.minY - 8))
      .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)),
             withVelocity: .fast, thenHoldForDuration: 0)
    waitForAbsence(el(app, "study.report.wrong"), "quick report still shown after the swipe down")
    Thread.sleep(forTimeInterval: 1)
    waitForLabel(el(app, "study.front"), Self.front)
    waitForLabel(el(app, "study.back"), Self.back)
    assertRatingsEnabled(app)
    waitForCounter(app, "2 to review")
    XCTAssertEqual(server.reviewPosts.count, 0, "a double tap sent a review: \(server.reviewPosts.map(\.path))")
    XCTAssertTrue(deck.reports.isEmpty, "dismissing the quick report sent a report: \(deck.reports)")
    snapshot("study-quickreport-dismissed", appearance: .light)
    app.terminate()
    server.stop()
  }

  /// 050 #2 (light; stub): from the quick report, "This is wrong" sends `wrong` (no comment), the next card shows and
  /// "Reported" takes the counter slot; "Other…" opens "What's wrong?" (`study.report.comment`, `study.report.send`)
  /// and sends the trimmed comment.
  @MainActor
  func testReport_quickReportSends() throws {
    XCUIDevice.shared.appearance = .light
    let cards = ["alpha", "bravo", "charlie"].enumerated().map { i, w in
      StubDeck.Card(id: "aaaaaaaa-0000-0000-0000-00000000005\(i + 1)", front: w, back: "\(w) back",
                    due: Self.base.addingTimeInterval(Double(i) * 60))
    }
    let (server, deck) = try stub(cards)
    let app = launch(api: .live(server.url), arguments: Self.longNotices)
    reveal(app, front: "alpha", back: "alpha back")
    openQuickReport(app)
    el(app, "study.report.wrong").tap()
    waitForLabel(el(app, "study.reportNotice"), "Reported", timeout: 5)
    waitForLabel(el(app, "study.front"), "bravo")
    XCTAssertFalse(el(app, "study.back").exists, "next card shown revealed after a quick report")
    XCTAssertTrue(poll(timeout: 5) { deck.reports.count == 1 }, "reports: \(deck.reports)")
    let wrong = try XCTUnwrap(deck.reports.first)
    XCTAssertEqual(wrong.cardID, cards[0].id, "reported the wrong card")
    XCTAssertEqual(wrong.reason, "wrong")
    XCTAssertFalse(wrong.hasCommentKey, "wrong body has a comment key")
    Thread.sleep(forTimeInterval: 0.5)
    snapshot("study-quickreport-reported", appearance: .light)

    reveal(app, front: "bravo", back: "bravo back")
    openQuickReport(app)
    el(app, "study.report.other").tap()
    XCTAssertTrue(app.alerts["What's wrong?"].waitFor(timeout: 5), "no \"What's wrong?\" alert after Other…")
    let comment = el(app, "study.report.comment"), send = el(app, "study.report.send")
    XCTAssertTrue(comment.waitFor(timeout: 3), "no study.report.comment in the alert")
    XCTAssertTrue(send.exists, "no study.report.send in the alert")
    XCTAssertFalse(send.isEnabled, "Report enabled with an empty comment")
    comment.tap()
    comment.typeText(" answer is outdated ")
    snapshot("study-quickreport-other", appearance: .light)
    send.tap()
    XCTAssertTrue(poll(timeout: 5) { deck.reports.count == 2 }, "no report for Other…")
    let other = try XCTUnwrap(deck.reports.last)
    XCTAssertEqual(other.cardID, cards[1].id)
    XCTAssertEqual(other.reason, "other")
    XCTAssertEqual(other.comment, "answer is outdated")
    waitForLabel(el(app, "study.front"), "charlie")
    app.terminate()
    server.stop()
  }

  /// 015b #2 / 050 #6: a double tap on the revealed back text opens the inline editor, not a sheet.
  @MainActor
  func testReport_doubleTapTextStillEdits() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    reveal(app)
    Thread.sleep(forTimeInterval: 0.6)
    el(app, "study.back").doubleTap()
    XCTAssertTrue(el(app, "study.backField").waitFor(timeout: 5), "double tap on study.back opened no editor")
    Thread.sleep(forTimeInterval: 1)
    XCTAssertFalse(menuButton(app, "ask", "Ask about this card").exists, "double tap on the text opened a sheet")
    snapshot("study-report-doubletap-text", appearance: .light)
    app.terminate()
  }

  // MARK: - Reasons (015b #5, #6, #7, #8)

  /// 015b #5–#8 (stub): each of the four reasons sends its `reason` with no `comment` key; the card leaves at once,
  /// the next one shows unrevealed, "Reported" takes the counter slot, then the count comes back. "Other…" opens the
  /// "What's wrong?" alert right after the menu: Report is disabled while blank, Cancel sends nothing, the trimmed
  /// comment is sent. The last card reported → "All caught up".
  @MainActor
  func testReport_eachReasonSent() throws {
    XCUIDevice.shared.appearance = .light
    let words = ["alpha", "bravo", "charlie", "delta", "echo"]
    let cards = words.enumerated().map { i, w in
      StubDeck.Card(id: "aaaaaaaa-0000-0000-0000-00000000000\(i + 1)", front: w, back: "\(w) back",
                    due: Self.base.addingTimeInterval(Double(i) * 60))
    }
    let (server, deck) = try stub(cards)
    let app = launch(api: .live(server.url), arguments: Self.longNotices)

    for (i, reason) in ["wrong", "drop", "doubt", "rephrase"].enumerated() {
      reveal(app, front: words[i], back: "\(words[i]) back")
      openMenu(app)
      reasonButton(app, reason, Self.reasons.first { $0.id == reason }!.title).tap()
      waitForLabel(el(app, "study.reportNotice"), "Reported", timeout: 5)
      XCTAssertEqual(el(app, "study.reportNotice").frame.midX, app.windows.firstMatch.frame.midX, accuracy: 1,
                     "notice not centered in the counter slot")
      Thread.sleep(forTimeInterval: 0.5)  // counter cross-fade (Theme.Motion.standard) settled
      if i == 0 { snapshot("study-reported", appearance: .light) }
      waitForLabel(el(app, "study.front"), words[i + 1])
      XCTAssertFalse(el(app, "study.back").exists, "next card shown revealed after a report")
      let report = try XCTUnwrap(deck.reports.last, "no POST /cards/{id}/report for \(reason)")
      XCTAssertEqual(deck.reports.count, i + 1, "reports: \(deck.reports)")
      XCTAssertEqual(report.cardID, cards[i].id, "reported the wrong card")
      XCTAssertEqual(report.reason, reason)
      XCTAssertFalse(report.hasCommentKey, "\(reason) body has a comment key")
      // The notice lasts `noticeSeconds` here (2 s by default), then the counter (decremented) comes back.
      waitForCounter(app, "\(4 - i) to review", timeout: Self.noticeSeconds + 5)
    }

    // Other…: alert straight after the menu, Cancel sends nothing.
    reveal(app, front: "echo", back: "echo back")
    openMenu(app)
    reasonButton(app, "other", "Other…").tap()
    // The id the spec asks for; the flow goes on with the alert's only text field so the rest is still checked,
    // and the missing id fails the test at the end.
    XCTAssertTrue(app.alerts.firstMatch.waitFor(timeout: 5), "no alert after Other…")
    let commentHasID = el(app, "study.report.comment").waitFor(timeout: 2)
    let comment = commentHasID ? el(app, "study.report.comment") : app.alerts.textFields.firstMatch
    XCTAssertTrue(comment.waitFor(timeout: 3), "no text field in the alert")
    XCTAssertTrue(app.alerts["What's wrong?"].exists, "alert title isn't \"What's wrong?\"")
    let send = el(app, "study.report.send")
    XCTAssertFalse(send.isEnabled, "Report enabled with an empty comment")
    comment.tap()
    comment.typeText("   ")
    XCTAssertFalse(send.isEnabled, "Report enabled with a blank comment")
    snapshot("study-report-other", appearance: .light)
    app.alerts.buttons["Cancel"].tap()
    waitForAbsence(comment, "alert still shown after Cancel")
    waitForLabel(el(app, "study.back"), "echo back")
    XCTAssertEqual(deck.reports.count, 4, "Cancel sent a report")

    openMenu(app)
    reasonButton(app, "other", "Other…").tap()
    XCTAssertTrue(comment.waitFor(timeout: 3), "no study.report.comment on the second Other…")
    comment.tap()
    comment.typeText(" typo in the answer ")
    XCTAssertTrue(send.isEnabled, "Report disabled with a comment")
    send.tap()
    XCTAssertTrue(poll(timeout: 5) { deck.reports.count == 5 }, "no report for Other…")
    let other = try XCTUnwrap(deck.reports.last)
    XCTAssertEqual(other.cardID, cards[4].id)
    XCTAssertEqual(other.reason, "other")
    XCTAssertEqual(other.comment, "typo in the answer")
    // #8: that was the last due card.
    waitForLabel(el(app, "study.message"), "All caught up")
    Thread.sleep(forTimeInterval: 0.5)  // counter cross-fade (Theme.Motion.standard) settled
    snapshot("study-report-caught-up", appearance: .light)
    app.terminate()
    server.stop()
    XCTAssertTrue(commentHasID, "the alert's text field has no study.report.comment id (015b ids)")
  }

  // MARK: - Last card (015b #6, #8)

  /// Reporting the only due card: "Reported" shows, then "All caught up" (not "No cards yet": the deck holds
  /// the held-out card).
  @MainActor
  func testReport_lastCardShowsReportedThenCaughtUp() throws {
    XCUIDevice.shared.appearance = .light
    let (server, _) = try stub([
      .init(id: "aaaaaaaa-0000-0000-0000-000000000001", front: Self.front, back: Self.back, due: Self.base)
    ])
    let app = launch(api: .live(server.url), arguments: Self.longNotices)
    reveal(app)
    openMenu(app)
    reasonButton(app, "drop", "I don't want this card").tap()
    var sawReported = false
    let caughtUp = poll(timeout: Self.noticeSeconds + 10) {
      let n = self.el(app, "study.reportNotice")
      if n.exists && n.label == "Reported" {
        if !sawReported { Thread.sleep(forTimeInterval: 0.5); self.snapshot("study-report-last-reported", appearance: .light) }
        sawReported = true
      }
      return self.el(app, "study.message").exists
    }
    XCTAssertTrue(caughtUp, "no message screen after reporting the last card")
    XCTAssertTrue(sawReported, "'Reported' never shown after reporting the last card")
    XCTAssertEqual(el(app, "study.message").label, "All caught up")
    XCTAssertFalse(app.staticTexts["No cards yet"].exists, "empty-deck message instead of caught-up")
    Thread.sleep(forTimeInterval: 0.5)
    snapshot("study-report-last-caught-up", appearance: .light)
    app.terminate()
    server.stop()
  }

  // MARK: - Failure (015b #9)

  /// 015b #9 (stub 500): the card stays revealed, the ratings stay enabled, the counter slot says
  /// "Couldn't send the report"; a rating clears it.
  @MainActor
  func testReport_failureKeepsCard() throws {
    XCUIDevice.shared.appearance = .light
    let (server, deck) = try stub([
      .init(id: "aaaaaaaa-0000-0000-0000-000000000001", front: Self.front, back: Self.back, due: Self.base),
      .init(id: "aaaaaaaa-0000-0000-0000-000000000002", front: "la carte", back: "the menu",
            due: Self.base.addingTimeInterval(60)),
    ])
    deck.writeStatus = 500
    let app = launch(api: .live(server.url))
    reveal(app)
    openMenu(app)
    reasonButton(app, "wrong", "This is wrong").tap()
    waitForLabel(el(app, "study.reportNotice"), "Couldn't send the report", timeout: 5)
    XCTAssertEqual(deck.reports.count, 1, "reports: \(deck.reports)")
    waitForLabel(el(app, "study.back"), Self.back)
    waitForLabel(el(app, "study.front"), Self.front)
    assertRatingsEnabled(app)
    XCTAssertFalse(el(app, "study.message").exists, "went to a message screen on a failed report")
    Thread.sleep(forTimeInterval: 0.5)  // counter cross-fade (Theme.Motion.standard) settled
    snapshot("study-report-failed", appearance: .light)
    Thread.sleep(forTimeInterval: 2.5)
    XCTAssertTrue(el(app, "study.reportNotice").exists, "the failure notice expired by itself")

    deck.writeStatus = 0
    el(app, "study.rate.good").tap()
    waitForLabel(el(app, "study.front"), "la carte")
    waitForAbsence(el(app, "study.reportNotice"), "failure notice not cleared by a rating")
    app.terminate()
    server.stop()
  }

  // MARK: - Held on refresh (015b #10)

  /// 015b #10 (mock): a reported card doesn't come back on a reload (spec 018: background → foreground, no pull).
  @MainActor
  func testReport_heldAfterRefresh() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    reveal(app)
    openMenu(app)
    reasonButton(app, "drop", "I don't want this card").tap()
    // 021: the report refetches the ladder ("3 new" → "2 new") without a step notice.
    var sawStepNotice = false
    _ = poll(timeout: 4) {
      if el(app, "study.milestoneNotice").exists { sawStepNotice = true }
      return false
    }
    XCTAssertFalse(sawStepNotice, "a step notice showed after a report")
    waitForLabel(el(app, "study.front"), "la carte")
    waitForCounter(app, "2 new", timeout: 4)
    snapshot("study-report-counter-updated", appearance: .light)
    backgroundAndReactivate(app)
    Thread.sleep(forTimeInterval: 2)
    waitForLabel(el(app, "study.front"), "la carte")
    waitForCounter(app, "2 new")
    app.terminate()
  }

  // MARK: - Ask (016a #1, #2, #4)

  /// 016a #2, #4 (stub, light + dark): "Ask about this card" shows "Copied" in the counter slot for about 2 s, sends
  /// nothing, leaves the card revealed with the ratings enabled and the count unchanged. The pasteboard holds the
  /// exact spec text: pasted inside the app into the New card editor (multi-line field) and read back.
  @MainActor
  func testAsk_copiesCardText() throws {
    let id = "AAAAAAAA-0000-0000-0000-0000000000A1"
    let expected = "This is the card \(id.lowercased()) in the Alfred la Carte flashcard app.\n"
      + "Question: \(Self.front)\nAnswer: \(Self.back)\n\n"
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let (server, deck) = try stub([
        .init(id: id, front: Self.front, back: Self.back, due: Self.base),
        .init(id: "BBBBBBBB-0000-0000-0000-0000000000B2", front: "la carte", back: "the menu",
              due: Self.base.addingTimeInterval(60)),
      ])
      // Vibe explicitly (the default, checked by SettingsUITests): it opens a plain link, the prompt goes by clipboard.
      // 20 s notices here: on a loaded runner the queries between the notice's update and the "still up past 2 s"
      // check once took 14 s, past the 10 s window (run 45939275007), and the notice was gone.
      let app = launch(api: .live(server.url), arguments: ["-aiApp", "vibe", "-noticeSeconds", "\(Int(Self.askNoticeSeconds))"])
      reveal(app)
      waitForCounter(app, "2 to review")
      let before = server.requests.count
      openMenu(app)
      menuButton(app, "ask", "Ask about this card").tap()
      // 016 #4: "Copied" shows at once, without waiting for the open call (the universal-link lookup can stall:
      // ~58 s once on a loaded CI runner, run 45071709294). XCUITest's tap waits for the app to idle, which can
      // outlast a fast "not installed" answer, so the first label seen may already be the second notice; the
      // stalled-open ordering is the unit test's job (copiedShowsAtOnceAndASlowOpenAddsNotInstalledWhenItReturns).
      let notice = el(app, "study.reportNotice")
      XCTAssertTrue(notice.waitForExistence(timeout: 2), "no notice right after the Ask tap")
      XCTAssertTrue(notice.label.hasPrefix("Copied"), "first notice: \(notice.label)")
      if notice.label == "Copied" { snapshot("study-ask-copied", appearance: appearance) }
      // 016b #6: default Vibe isn't installed on the simulator; when the open call returns, the notice says so.
      waitForLabel(el(app, "study.reportNotice"), "Copied · Vibe isn't installed", timeout: 90)
      let notInstalledSeen = Date()  // the notice's expiry restarted at or before this moment
      XCTAssertTrue(el(app, "study.reportNotice").label.hasPrefix("Copied"))
      XCTAssertFalse(el(app, "study.remaining").exists, "counter shown next to the Copied notice")
      Thread.sleep(forTimeInterval: 0.5)  // counter cross-fade (Theme.Motion.standard) settled
      snapshot("study-ask-not-installed", appearance: appearance)
      // Past the 2 s default: the long -noticeSeconds keeps it up.
      Thread.sleep(forTimeInterval: max(0, 3.5 - Date().timeIntervalSince(notInstalledSeen)))
      let shownFor = Date().timeIntervalSince(notInstalledSeen)
      XCTAssertEqual(el(app, "study.reportNotice").label, "Copied · Vibe isn't installed",
                     String(format: "notice gone %.1f s after it was seen despite -noticeSeconds %.0f", shownFor,
                            Self.askNoticeSeconds))
      waitForLabel(el(app, "study.back"), Self.back)
      assertRatingsEnabled(app)
      waitForCounter(app, "2 to review", timeout: Self.askNoticeSeconds + 5)
      XCTAssertTrue(deck.reports.isEmpty, "Ask sent a report")
      // POST /activity is spec 029's lazy flush, not Ask: it sends events logged before the tap once the oldest is
      // 60 s old, and this window outlasts that when the open call stalls (CI run 46324872714). Ask itself logs
      // nothing (029, Out of scope), so a flushed batch may only hold the pre-Ask kinds.
      let isActivity = { (request: StubAPIServer.Request) in
        request.method == "POST" && request.path.hasSuffix("/activity")
      }
      let window = server.requests.dropFirst(before)
      let writes = window.filter { $0.method != "GET" && !isActivity($0) }
      XCTAssertTrue(writes.isEmpty, "Ask sent a request: \(writes.map { "\($0.method) \($0.path)" })")
      let preAsk: Set = ["app_foreground", "queue_fetched", "card_shown", "answer_revealed"]
      let flushedKinds = window.filter(isActivity).flatMap { request -> [String] in
        let body = try? JSONSerialization.jsonObject(with: Data(request.body.utf8)) as? [String: Any]
        return (body?["events"] as? [[String: Any]] ?? []).compactMap { $0["kind"] as? String }
      }
      XCTAssertTrue(Set(flushedKinds).isSubset(of: preAsk), "Ask logged activity: \(flushedKinds)")

      if appearance == .light {
        XCTAssertEqual(pastedText(app), expected, "pasteboard text isn't the 016 template")
      }
      app.terminate()
      server.stop()
    }
  }

  /// 016b #5: with "Copy only" chosen (`-aiApp copyOnly`, the stored value), Ask shows just "Copied".
  @MainActor
  func testAsk_copyOnlyShowsCopied() throws {
    XCUIDevice.shared.appearance = .light
    let (server, _) = try stub([
      .init(id: "AAAAAAAA-0000-0000-0000-0000000000A1", front: Self.front, back: Self.back, due: Self.base),
    ])
    let app = launch(api: .live(server.url), arguments: ["-aiApp", "copyOnly"] + Self.longNotices)
    reveal(app)
    openMenu(app)
    menuButton(app, "ask", "Ask about this card").tap()
    waitForLabel(el(app, "study.reportNotice"), "Copied", timeout: 5)
    snapshot("study-ask-copy-only", appearance: .light)
    app.terminate()
    server.stop()
  }

  // MARK: - Broken photo (015b #13, #14)

  /// 015b #13 (stub): a card whose prompt photo fails to load is never shown broken: it's skipped silently (no
  /// dialog, no notice) and a `broken_photo` report with the URL is sent. #14: a card whose answer photo fails shows
  /// with the placeholder and is reported once; rating it goes on with the session.
  @MainActor
  func testReport_brokenPhotos() throws {
    XCUIDevice.shared.appearance = .light
    let server = StubAPIServer()
    try server.start()  // first: the photo URLs need its port
    let promptURL = server.url + "/photos/broken-ada.png"
    let answerURL = server.url + "/photos/broken-lee.png"
    let promptCard = StubDeck.NoteCard(id: "cccccccc-0000-0000-0000-000000000001", prompt: ["photo"],
                                       answer: ["name"], due: Self.base)
    let answerCard = StubDeck.NoteCard(id: "cccccccc-0000-0000-0000-000000000002", prompt: ["name"],
                                       answer: ["photo"], due: Self.base.addingTimeInterval(60))
    let deck = StubDeck(
      [.init(id: "aaaaaaaa-0000-0000-0000-000000000001", front: "greeting", back: "hello",
             due: Self.base.addingTimeInterval(120))],
      notes: [
        .init(type: "person", fields: ["photo": promptURL, "name": "Ada Byron"], cards: [promptCard]),
        .init(type: "person", fields: ["photo": answerURL, "name": "Lee Park"], cards: [answerCard]),
      ])
    server.handler = deck.handle
    let app = launch(api: .live(server.url))

    // #13: watch the screen until the next card shows; the broken prompt must never be on screen as broken.
    // Since 014d `study.front` on a name prompt is the prompt Text itself, so match its label, not a descendant.
    let photo = el(app, "study.photo")
    let lee = app.descendants(matching: .any)
      .matching(NSPredicate(format: "identifier == 'study.front' AND label == 'Lee Park'")).firstMatch
    var sawBrokenPrompt = false, sawNotice = false
    let skipped = poll(timeout: 15) {
      // A snapshot, not `photo.label`: the card can be skipped between the check and the read (seen on CI), and
      // reading the label of a vanished element fails the test.
      if el(app, "study.reveal").exists, (try? photo.snapshot())?.label == "Photo, not loaded" { sawBrokenPrompt = true }
      if el(app, "study.reportNotice").exists { sawNotice = true }
      return lee.exists
    }
    XCTAssertTrue(skipped, "the card after the broken prompt photo never showed")
    XCTAssertFalse(sawBrokenPrompt, "the broken prompt photo was shown (placeholder) before the skip")
    XCTAssertFalse(sawNotice, "a notice was shown for the silent broken_photo report")
    XCTAssertFalse(menuButton(app, "ask", "Ask about this card").exists, "a dialog opened")
    waitForCounter(app, "2 to review")
    snapshot("study-broken-photo-skipped", appearance: .light)
    XCTAssertTrue(poll(timeout: 5) { deck.reports.contains { $0.cardID == promptCard.id } }, "no report for the prompt photo")
    let promptReports = deck.reports.filter { $0.cardID == promptCard.id }
    XCTAssertEqual(promptReports.count, 1, "prompt reports: \(promptReports)")
    XCTAssertEqual(promptReports.first?.reason, "broken_photo")
    XCTAssertTrue([nil, promptURL].contains(promptReports.first?.comment), "comment: \(String(describing: promptReports.first?.comment))")

    // #14: answer-side broken photo → placeholder, reported once, the session goes on.
    el(app, "study.reveal").tap()
    XCTAssertTrue(photo.waitFor(timeout: 5), "no study.photo in the answer")
    waitForLabel(photo, "Photo, not loaded", timeout: 15)
    XCTAssertTrue(lee.exists, "answer-broken card not shown normally")
    assertRatingsEnabled(app)
    XCTAssertFalse(el(app, "study.reportNotice").exists, "a notice was shown for the answer photo report")
    snapshot("study-broken-photo-answer", appearance: .light)
    XCTAssertTrue(poll(timeout: 5) { deck.reports.contains { $0.cardID == answerCard.id } }, "no report for the answer photo")
    Thread.sleep(forTimeInterval: 2)
    el(app, "study.rate.good").tap()
    waitForLabel(el(app, "study.front"), "greeting")
    Thread.sleep(forTimeInterval: 1)
    let answerReports = deck.reports.filter { $0.cardID == answerCard.id }
    XCTAssertEqual(answerReports.map(\.reason), ["broken_photo"], "answer reports: \(answerReports)")
    XCTAssertTrue([nil, answerURL].contains(answerReports.first?.comment))
    XCTAssertEqual(deck.reports.count, 2, "reports: \(deck.reports)")
    app.terminate()
    server.stop()
  }

  // MARK: - Live API (015b #12)

  /// 015b #12 (scripts/e2e.sh, on the unseeded API): the runner adds a card, the app reveals it and reports
  /// "I don't want this card", then `GET /cards/due` doesn't include it. The card is deleted again so the
  /// empty-deck live check still holds.
  @MainActor
  func testReport_dropCard_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    let created = try XCTUnwrap(
      liveJSON(url + "/cards", method: "POST", body: #"{"front":"obsolete","back":"no longer used"}"#)
        as? [String: Any])
    let id = try XCTUnwrap(created["id"] as? String, "POST /cards: \(created)")
    addTeardownBlock { _ = self.liveJSON(url + "/cards/\(id)", method: "DELETE") }  // runs even after a failure
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    reveal(app, front: "obsolete", back: "no longer used")
    openMenu(app)
    reasonButton(app, "drop", "I don't want this card").tap()
    // #6: "Reported" for 2 s; #8: the last card reported → "All caught up". Watch for both.
    var sawNotice = false
    let caughtUp = poll(timeout: 10) {
      if self.el(app, "study.reportNotice").exists { sawNotice = true }
      return self.el(app, "study.message").exists && self.el(app, "study.message").label == "All caught up"
    }
    Thread.sleep(forTimeInterval: 0.5)
    snapshot("study-report-live", appearance: .light)
    XCTAssertTrue(caughtUp, "no 'All caught up' after reporting the last card")
    let due = try XCTUnwrap(liveJSON(url + "/cards/due") as? [[String: Any]], "GET /cards/due")
    XCTAssertFalse(due.contains { ($0["id"] as? String)?.lowercased() == id.lowercased() }, "reported card still due")
    XCTAssertTrue(sawNotice || el(app, "study.reportNotice").waitFor(timeout: 1),
                  "no 'Reported' confirmation after reporting the last card")
  }

  // MARK: - Helpers

  @MainActor
  private func reveal(_ app: XCUIApplication, front: String = ReportUITests.front, back: String = ReportUITests.back,
                      file: StaticString = #filePath, line: UInt = #line) {
    waitForLabel(el(app, "study.front"), front, file: file, line: line)
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), back, file: file, line: line)
    assertRatingsEnabled(app, file: file, line: line)
  }

  /// Long-presses the revealed card clear of its text (015b, 046 since 2026-12-06) and waits for the dialog.
  @MainActor
  private func openMenu(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    Thread.sleep(forTimeInterval: 0.5)  // reveal animation settled
    el(app, "study.card").coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).press(forDuration: 1.0)
    XCTAssertTrue(menuButton(app, "ask", "Ask about this card").waitFor(timeout: 5),
                  "long press on the revealed card opened no menu", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.6)  // presentation animation
  }

  /// Double-taps the revealed card clear of its text (050 #1) and waits for the quick report.
  @MainActor
  private func openQuickReport(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    Thread.sleep(forTimeInterval: 0.6)  // 050 decision 2: a double tap within 0.5 s of the reveal does nothing
    el(app, "study.card").coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).doubleTap()
    XCTAssertTrue(el(app, "study.report.wrong").waitFor(timeout: 5),
                  "double tap on the revealed card opened no quick report", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.6)  // presentation animation
  }

  /// Frames of `ids` present in the tree, from one snapshot.
  @MainActor
  private func rowFrames(_ app: XCUIApplication, _ ids: [String]) -> [String: CGRect] {
    let wanted = Set(ids)
    guard let root = try? app.snapshot() else { return [:] }
    var found: [String: CGRect] = [:]
    func walk(_ node: XCUIElementSnapshot) {
      if wanted.contains(node.identifier), found[node.identifier] == nil { found[node.identifier] = node.frame }
      node.children.forEach(walk)
    }
    walk(root)
    return found
  }

  private func note(_ line: String) {
    print(line)
    XCTContext.runActivity(named: line) { _ in }
  }

  /// Opens "Report a problem…" and returns one of its reasons.
  @MainActor
  private func reasonButton(_ app: XCUIApplication, _ id: String, _ title: String) -> XCUIElement {
    let reason = menuButton(app, id, title)
    if !reason.exists {
      el(app, "study.report.reasons").tap()
      _ = reason.waitFor(timeout: 3)
    }
    return menuButton(app, id, title)
  }

  /// A dialog button by its id; the spec allows its label when the system drops ids inside a dialog.
  @MainActor
  private func menuButton(_ app: XCUIApplication, _ id: String, _ title: String) -> XCUIElement {
    let byID = el(app, "study.report.\(id)")
    return byID.exists ? byID : app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
  }

  /// A dialog's Cancel (a system button, no id); the menu sheet has none, so tap the dimmed screen above it.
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
  private func assertRatingsEnabled(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    for rating in ["again", "good"] {
      let button = el(app, "study.rate.\(rating)")
      XCTAssertTrue(button.waitFor(timeout: 3), "study.rate.\(rating) missing", file: file, line: line)
      XCTAssertTrue(poll(timeout: 3) { button.isEnabled }, "study.rate.\(rating) disabled", file: file, line: line)
    }
  }

  /// Opens New card from Study and pastes the pasteboard into its multi-line front field (a user paste from the
  /// edit menu: no paste-permission prompt), then reads the field back.
  @MainActor
  private func pastedText(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> String? {
    el(app, "study.add").tap()
    waitForSheet(app, "New card", file: file, line: line)
    let field = el(app, "editor.front")
    XCTAssertTrue(field.waitFor(timeout: 5), "no editor.front", file: file, line: line)
    field.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitFor(timeout: 5), "no keyboard in editor.front", file: file, line: line)
    let paste = app.menuItems.matching(NSPredicate(format: "label == 'Paste'")).firstMatch
    let pasteButton = app.buttons.matching(NSPredicate(format: "label == 'Paste'")).firstMatch
    for _ in 0..<3 where !(paste.exists || pasteButton.exists) {
      Thread.sleep(forTimeInterval: 0.5)
      field.tap()
      if !poll(timeout: 2, { paste.exists || pasteButton.exists }) { field.press(forDuration: 1) }
      _ = poll(timeout: 2) { paste.exists || pasteButton.exists }
    }
    XCTAssertTrue(paste.exists || pasteButton.exists, "no Paste in the edit menu", file: file, line: line)
    // CI once pasted nothing: log what the edit menu offered (logs/<test>.txt).
    print("pastedText: menu items \(app.menuItems.allElementsBoundByIndex.map(\.label)), Paste button \(pasteButton.exists)")
    (paste.exists ? paste : pasteButton).tap()
    Thread.sleep(forTimeInterval: 1)
    snapshot("study-ask-pasted", appearance: .light)
    return field.value as? String
  }

  private func stub(_ cards: [StubDeck.Card]) throws -> (StubAPIServer, StubDeck) {
    let deck = StubDeck(cards)
    let server = StubAPIServer(handler: deck.handle)
    try server.start()
    return (server, deck)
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
