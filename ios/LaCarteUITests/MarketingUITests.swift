import XCTest

/// Marketing frames (owner: marketing, `docs/marketing/app-demo.md`). Not a validation suite: it drives a scripted
/// demo on the in-process stub deck (the demo deck of `marketing/demo-deck.json`, made-up person, placeholder photo
/// from `StubPhoto`) and attaches one screenshot per shot. `marketing/build-demo.py` turns them into the video.
///
///   UI_WORKERS=1 scripts/ios-ui-test.sh marketing -only-testing:LaCarteUITests/MarketingUITests
///
/// Shots are named `vNN-<what>-light` (video), `readme-<what>-<light|dark>` (README), `theme-<name>-light`,
/// `widget-due-<light|dark>`, `store-<N>-<what>-dark` (App Store stills). No real server, token or person appears: the stub listens on 127.0.0.1 and no screen
/// that shows the URL is captured (the App Store's Settings still shows the Reminder section, the account scrolled off).
final class MarketingUITests: XCTestCase {
  static let base = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01: due now
  /// The demo's word card, first in every session here (the owner's own card, backlog 163; `marketing/demo-deck.json`).
  static let word = (front: "State invalidation bug",
                     back: "Mutating underlying data without clearing or updating cached/parallel state, leaving them "
                       + "out of sync (a common way to break a safety invariant).")

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - Video: one continuous study session (light)

  @MainActor
  func testMarketing_1_videoSession() throws {
    XCUIDevice.shared.appearance = .light
    let (server, _) = try demoDeck(halcyonBack: "calm")
    let app = launch(api: .live(server.url), arguments: ["-aiApp", "copyOnly"])

    // Front, then the answer with the two buttons.
    waitForLabel(el(app, "study.front"), Self.word.front)
    settle()
    snapshot("v01-front", appearance: .light)
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), Self.word.back)
    settle()
    snapshot("v02-reveal", appearance: .light)
    next(app)

    // Tap the answer to finish it in place.
    reveal(app, "halcyon", "calm")
    el(app, "study.back").doubleTap()  // 050: double tap edits
    let field = el(app, "study.backField")
    XCTAssertTrue(field.waitFor(timeout: 5), "no study.backField after the tap")
    XCTAssertTrue(app.keyboards.firstMatch.waitFor(timeout: 5), "no keyboard")
    dismissKeyboardTip(app)
    settle(0.8)
    field.typeText(" and peaceful")
    settle()
    snapshot("v04-edit", appearance: .light)
    let done = app.keyboards.buttons.matching(NSPredicate(format: "label ==[c] 'done'")).firstMatch
    XCTAssertTrue(done.waitFor(timeout: 3), "keyboard has no Done key")
    done.tap()
    waitForLabel(el(app, "study.back"), "calm and peaceful")
    settle(0.8)
    snapshot("v05-edited", appearance: .light)
    next(app)

    // A person: photo → name + description.
    waitForLabel(el(app, "study.photo"), "Photo")
    settle()
    snapshot("v06-person-front", appearance: .light)
    el(app, "study.reveal").tap()
    XCTAssertTrue(app.staticTexts["Nora Vale"].waitFor(timeout: 5), "person answer missing")
    settle()
    snapshot("v07-person-back", appearance: .light)
    next(app)

    // Long-press the card: the menu, then "Ask about this card" (copy only on the simulator).
    reveal(app, "Capital of Australia?", "Canberra")
    openMenu(app)
    snapshot("v08-menu", appearance: .light)
    menuButton(app, "ask", "Ask about this card").tap()
    waitForLabel(el(app, "study.reportNotice"), "Copied", timeout: 3)
    settle()
    snapshot("v09-copied", appearance: .light)
    waitForCounter(app, "5 to review", timeout: 5)
    next(app)

    // A wrong card (as an agent might write it): report it, it leaves the session.
    reveal(app, "Largest planet?", "Saturn")
    openMenu(app)
    snapshot("v10-report-menu", appearance: .light)
    el(app, "study.report.reasons").tap()  // 046: the reasons sit behind "Report a problem…"
    XCTAssertTrue(menuButton(app, "wrong", "This is wrong").waitFor(timeout: 3), "no reasons menu")
    menuButton(app, "wrong", "This is wrong").tap()
    waitForLabel(el(app, "study.reportNotice"), "Reported", timeout: 5)
    settle()
    snapshot("v11-reported", appearance: .light)
    app.terminate()
    server.stop()
  }

  // MARK: - Video: the drag ring (debug preview holds the drag at a fixed fraction of the card width)

  @MainActor
  func testMarketing_2_dragRing() throws {
    XCUIDevice.shared.appearance = .light
    for (name, f) in [("forgot", -0.3), ("gotit", 0.13), ("easy", 0.3)] {
      let (server, _) = try demoDeck()
      let app = launch(api: .live(server.url), arguments: ["-studySwipePreview", " \(f)"])
      reveal(app, Self.word.front, Self.word.back)
      let ring = app.descendants(matching: .any)
        .matching(NSPredicate(format: "identifier == 'study.swipeRing' OR label == 'Rating'")).firstMatch
      XCTAssertTrue(ring.waitFor(timeout: 5), "no drag ring (\(name))")
      settle(0.8)
      snapshot("v03-ring-\(name)", appearance: .light)
      app.terminate()
      server.stop()
    }
  }

  // MARK: - Video: the three themes, and the widget

  @MainActor
  func testMarketing_3_themesAndWidget() throws {
    XCUIDevice.shared.appearance = .light
    for theme in ["light", "dark", "forest"] {
      let (server, _) = try demoDeck()
      let app = launch(api: .live(server.url), theme: theme)
      reveal(app, Self.word.front, Self.word.back)
      settle()
      snapshot("theme-\(theme)", appearance: .light)
      app.terminate()
      server.stop()
    }
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock, screen: "widget")
      let tile = el(app, "widgetGallery.tile.small.nine")
      XCTAssertTrue(tile.waitFor(timeout: 10), "no widget tile")
      settle()
      let attachment = XCTAttachment(screenshot: tile.screenshot())
      attachment.name = "widget-small-nine-\(appearance == .dark ? "dark" : "light")"
      attachment.lifetime = .keepAlways
      add(attachment)
      app.terminate()
    }
  }

  // MARK: - README: the same four screens in light and dark

  @MainActor
  func testMarketing_4_readme() throws {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let (server, _) = try demoDeck()
      let app = launch(api: .live(server.url))
      waitForLabel(el(app, "study.front"), Self.word.front)
      settle()
      snapshot("readme-1-front", appearance: appearance)
      el(app, "study.reveal").tap()
      waitForLabel(el(app, "study.back"), Self.word.back)
      settle()
      snapshot("readme-2-reveal", appearance: appearance)
      next(app)
      next(app, reveal: "halcyon")
      waitForLabel(el(app, "study.photo"), "Photo")
      el(app, "study.reveal").tap()
      XCTAssertTrue(app.staticTexts["Nora Vale"].waitFor(timeout: 5), "person answer missing")
      settle()
      snapshot("readme-3-person", appearance: appearance)
      el(app, "study.deck").tap()
      waitForDeckTitle(app)
      settle(1)
      snapshot("readme-4-deck", appearance: appearance)
      app.terminate()
      server.stop()
    }
  }

  // MARK: - App Store screenshots (dark; run on iPhone 17 Pro Max for 1320×2868, `marketing/build-app-store.py`)

  /// The App Store set's appearance (stills and preview). `marketing/build-app-store.py`'s `SCHEME` must match.
  static let appStoreLook = XCUIDevice.Appearance.dark

  /// Stills `store-<N>-<what>-dark`: a word revealed (1), a person (2), the report menu (3), the deck list (4),
  /// sign-in (7), then the Paris map cards (12-14, `appStoreMaps`) and Settings with the streak reminder on (15,
  /// `appStoreReminder`).
  @MainActor
  func testMarketing_5_appStore() throws {
    let look = Self.appStoreLook
    XCUIDevice.shared.appearance = look
    // No wrong fact on the store; Ada Lovelace is a person row in the deck list.
    let (server, _) = try demoDeck(planetBack: "Jupiter", person: .ebbinghaus, listed: .lovelace)
    let app = launch(api: .live(server.url), arguments: ["-aiApp", "copyOnly"])
    reveal(app, Self.word.front, Self.word.back)
    snapshot("store-1-reveal", appearance: look)
    next(app)
    next(app, reveal: "halcyon")
    waitForPhoto(el(app, "study.photo"))
    el(app, "study.reveal").tap()
    XCTAssertTrue(app.staticTexts[DemoPerson.ebbinghaus.name].waitFor(timeout: 5), "person answer missing")
    settle()
    waitForPhoto(el(app, "study.photo"))
    snapshot("store-2-person", appearance: look)
    next(app)
    reveal(app, "Capital of Australia?", "Canberra")
    openMenu(app)
    el(app, "study.report.reasons").tap()  // 046: the reasons sit behind "Report a problem…"
    XCTAssertTrue(menuButton(app, "wrong", "This is wrong").waitFor(timeout: 3), "no reasons menu")
    settle(0.8)
    snapshot("store-3-menu", appearance: look)
    app.terminate()

    let deckApp = launch(api: .live(server.url))
    XCTAssertTrue(el(deckApp, "study.front").waitFor(timeout: 10), "no study card")  // next due card, not the word card
    el(deckApp, "study.deck").tap()
    waitForDeckTitle(deckApp)
    waitForPhoto(deckApp.descendants(matching: .any).matching(NSPredicate(format: "identifier ENDSWITH '.photo'"))
      .firstMatch)
    settle(1)
    snapshot("store-4-deck", appearance: look)
    deckApp.terminate()
    server.stop()

    let signIn = launch(api: .stored, environment: ["LA_CARTE_AUTH": "signed-out"])
    XCTAssertTrue(el(signIn, "signIn.google").waitFor(timeout: 10), "no sign-in screen")
    settle(1.5)  // let the launch mark finish drawing
    snapshot("store-7-signin", appearance: look)  // the App Preview's last 3 s (login disclosure)
    signIn.terminate()

    try appStoreMaps(look)
    try appStoreReminder(look)
  }

  /// Specs 049/051 from `LA_CARTE_API=mock-station-map` (Paris metro data from the bundle), served in this order:
  /// La Défense's place card (placed right: `store-14-place-right`), Châtelet's place card (skipped), Châtelet's map
  /// card, station hidden (`store-12-map`), then Châtelet's lines map card, revealed (`store-13-lines-revealed`).
  /// Same navigation as `PlaceMapUITests` / `StationMapUITests`.
  @MainActor
  private func appStoreMaps(_ look: XCUIDevice.Appearance) throws {
    let app = launch(api: .mockStationMap)
    waitForLabel(el(app, "study.place.station"), "La Défense")
    let place = el(app, "study.place")
    XCTAssertTrue(place.waitFor(timeout: 10), "La Défense: no place map")
    settle(1)
    // Decision 6 (051): a unit point of the network map → screen at 1×. Owner decision 2026-12-19: one tap on a
    // station dot reveals at once (no selected state, no confirm tap; the Inhale is for location cards' free pin).
    // Spec 057: the fit is on the clear area (frame minus its fades), as `PlaceMapUITests`. Spec 061 N13: the card
    // starts on the network's central box, La Défense in the left fade: pinch out to 1× first, then tap its dot.
    for _ in 0..<5 where (place.value as? String) != "Zoom 100%" {
      place.pinch(withScale: 0.25, velocity: -1)
      settle(0.8)
    }
    XCTAssertEqual(place.value as? String, "Zoom 100%", "La Défense: pinch out didn't reach 1×")
    let dot = PlaceMapUITests.screenPoint(place.frame, PlaceMapUITests.stations["La Défense"]!)
    app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: dot.x, dy: dot.y)).tap()
    waitForLabel(el(app, "study.place.result"), "Right")
    waitForLabel(el(app, "study.place.answer"), "La Défense")
    XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "no rating row on the place card")
    settle(1.2)
    snapshot("store-14-place-right", appearance: look)

    el(app, "study.rate.good").tap()
    waitForLabel(el(app, "study.place.station"), "Châtelet")
    XCTAssertTrue(el(app, "study.place").waitFor(timeout: 10), "Châtelet: no place map")
    // Spec 064 AC 4: the hidden place card names one line and a "+" (it used to count five roundels).
    let hidden = app.descendants(matching: .any).matching(identifier: "study.lines.roundel")
    let stop = continueAfterFailure
    continueAfterFailure = true  // soft: the store shots after it still get taken
    XCTAssertEqual(hidden.allElementsBoundByIndex.map(\.label), ["1"], "Châtelet place: hidden roundels")
    XCTAssertEqual(el(app, "study.lines.more").label, "and other lines", "Châtelet place: no 'other lines' mark")
    continueAfterFailure = stop
    el(app, "study.reveal").tap()
    XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "Châtelet place: no rating row")
    el(app, "study.rate.good").tap()

    XCTAssertTrue(el(app, "study.map").waitFor(timeout: 10), "no 049 map card after the place cards")
    let slot = el(app, "study.map.answer")
    XCTAssertTrue(poll(timeout: 10) {
      slot.exists && slot.staticTexts.allElementsBoundByIndex.first { $0.exists && !$0.frame.isEmpty }?.label == "?"
    }, "Châtelet map: no '?'")
    XCTAssertTrue(el(app, "study.map").label.hasPrefix("Map around the hidden station. Lines 1, 4, 7, 11, 14."),
                  "not Châtelet's map: \(el(app, "study.map").label)")
    settle(1.5)
    snapshot("store-12-map", appearance: look)

    el(app, "study.card").tap()
    waitForLabel(el(app, "study.back"), "Châtelet")
    XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "Châtelet map: no rating row")
    el(app, "study.rate.good").tap()
    waitForLabel(el(app, "study.lines.station"), "Châtelet")
    XCTAssertTrue(el(app, "study.map").waitFor(timeout: 5), "no map on the lines card")
    settle(0.8)
    el(app, "study.card").tap()
    let roundels = app.descendants(matching: .any).matching(identifier: "study.lines.roundel")
    XCTAssertTrue(poll(timeout: 5) { roundels.allElementsBoundByIndex.map(\.label) == ["1", "4", "7", "11", "14"] },
                  "Châtelet roundels not revealed: \(roundels.allElementsBoundByIndex.map(\.label))")
    XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "lines map: no rating row")
    settle(1.5)  // strokes and roundels fade in
    snapshot("store-13-lines-revealed", appearance: look)
    app.terminate()
  }

  /// Spec 055: Settings (deck → gear) with the streak reminder on at its default 8:00 PM, the Reminder section and its
  /// footer around the middle of the sheet, the Account rows (stub email) scrolled off the top. The fake reminder
  /// client grants permission (`LA_CARTE_NOTIFICATIONS=allow`, as `SettingsUITests`); `-aiApp copyOnly` so no AI app
  /// name shows. The switch is stored on the simulator: turned off again here, and in teardown when the test fails.
  @MainActor
  private func appStoreReminder(_ look: XCUIDevice.Appearance) throws {
    addTeardownBlock { @MainActor in
      guard self.testRun?.hasSucceeded == false else { return }
      let app = self.openReminderSettings()
      self.setReminder(app, on: false)
      app.terminate()
    }
    let app = openReminderSettings()
    setReminder(app, on: true)
    let time = el(app, "settings.reminderTime")
    XCTAssertTrue(time.waitFor(timeout: 5), "settings.reminderTime missing after turning on")
    let footer = app.staticTexts.matching(NSPredicate(format: "label == %@", SettingsUITests.reminderFooter)).firstMatch
    scrollIntoView(app, footer)
    // Centre the section (header → footer) in the window with one slow drag (no fling).
    let header = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Reminder")).firstMatch
    XCTAssertTrue(header.exists && footer.exists, "Reminder header or footer missing")
    let window = app.windows.firstMatch
    let offset = (header.frame.minY + footer.frame.maxY) / 2 - window.frame.midY
    if abs(offset) > 30 {
      let from = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -offset)),
                 withVelocity: .slow, thenHoldForDuration: 0.4)
    }
    settle(1)
    XCTAssertTrue(header.isHittable && footer.exists && footer.frame.maxY < window.frame.maxY,
                  "Reminder section not on screen: header \(header.frame), footer \(footer.frame), window \(window.frame)")
    XCTAssertFalse(el(app, "settings.account.email").isHittable, "the account email is on screen")
    snapshot("store-15-reminder", appearance: look)
    setReminder(app, on: false)
    app.terminate()
  }

  /// Mock deck → Settings, the fake reminder client allowing notifications, the Reminder switch scrolled in.
  @MainActor
  private func openReminderSettings() -> XCUIApplication {
    let app = launch(api: .mock, arguments: ["-aiApp", "copyOnly"], environment: ["LA_CARTE_NOTIFICATIONS": "allow"])
    let deck = el(app, "study.deck")
    XCTAssertTrue(deck.waitFor(timeout: 10), "study.deck missing")
    deck.tap()
    waitForDeckTitle(app)
    let gear = el(app, "deck.settings")
    XCTAssertTrue(gear.waitFor(timeout: 5), "deck.settings missing")
    gear.tap()
    waitForSheet(app, "Settings")
    let toggle = el(app, "settings.reminder")
    XCTAssertTrue(toggle.waitFor(timeout: 5), "settings.reminder missing")
    scrollIntoView(app, toggle)
    settle(0.5)
    return app
  }

  /// Taps the Reminder switch itself (not the row's label) until its value is `on`.
  @MainActor
  private func setReminder(_ app: XCUIApplication, on: Bool) {
    let toggle = el(app, "settings.reminder"), want = on ? "1" : "0"
    scrollBackIntoView(app, toggle)
    scrollIntoView(app, toggle)
    for _ in 0..<2 where (toggle.value as? String) != want {
      let inner = toggle.switches.firstMatch
      if inner.exists && inner.isHittable { inner.tap() } else {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
      }
      _ = poll(timeout: 10) { (toggle.value as? String) == want }
    }
    XCTAssertEqual(toggle.value as? String, want, "settings.reminder not \(want)")
  }

  // MARK: - App Preview (recorded with `--record`; `marketing/build-app-store.py` cuts it to 15 s)

  /// One card of each type in one session, in `appStoreLook`, so the counter runs on: a word (swiped to Got it), Ada Lovelace
  /// (swiped), Châtelet on line 1 (Got it button), then "All caught up". Each rest is marked `hold-<name>`: the cut
  /// keeps a set time of each mark's still run and trims every other pause (XCUITest's own waits).
  @MainActor
  func testAppStorePreview() throws {
    XCUIDevice.shared.appearance = Self.appStoreLook
    let server = StubAPIServer()
    try server.start()
    let at = { (i: Double) in Self.base.addingTimeInterval(i * 60) }
    let word = StubDeck.Card(id: UUID().uuidString.lowercased(), front: Self.word.front,
                             back: Self.word.back, due: at(0), createdAt: at(0))
    let station = StubDeck.Note(type: "station", fields: ["name": "Châtelet", "network": "Paris metro"],
                                cards: [.init(prompt: ["neighbours", "1"], answer: [], due: at(2))], createdAt: at(2))
    let deck = StubDeck([word], notes: [DemoPerson.lovelace.note(server, at: at(1)), station])
    server.handler = DemoPerson.serving(Self.withChatelet(deck.handle))
    let app = launch(api: .live(server.url))

    waitForLabel(el(app, "study.front"), Self.word.front)
    holdMark("word")
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), Self.word.back)
    holdMark("word-answer", settle: 3.0)  // a long answer: build-app-store holds it 2.8 s
    thumbSwipe(app, variant: 0)

    waitForPhoto(el(app, "study.photo"))
    holdMark("person")
    el(app, "study.reveal").tap()
    XCTAssertTrue(app.staticTexts[DemoPerson.lovelace.name].waitFor(timeout: 5), "person answer missing")
    waitForPhoto(el(app, "study.photo"))
    holdMark("person-answer")
    thumbSwipe(app, variant: 1)

    let hidden = el(app, "study.strip.hidden")
    waitForLabel(hidden, "?")
    holdMark("station")
    el(app, "study.card").tap()
    waitForLabel(hidden, "Châtelet")
    holdMark("station-answer")
    el(app, "study.rate.good").tap()
    XCTAssertTrue(el(app, "study.logo").waitFor(timeout: 10), "no study.logo on All caught up")
    waitForLabel(el(app, "study.message"), "All caught up")
    holdMark("done", settle: 3.0)  // the logo lays itself flat

    let ratings = server.reviewPosts.map(\.body)
    XCTAssertEqual(ratings.count, 3, "reviews: \(ratings)")
    XCTAssertTrue(ratings.allSatisfy { $0.contains("\"good\"") }, "a swipe missed Got it: \(ratings)")
    app.terminate()
    server.stop()
  }

  /// `handler`, with the station note's card given the `transit` drawing data `/cards/due` carries (spec 039):
  /// Châtelet on line 1, as in `[Card].transitFixtures`. `StubDeck` has no station support of its own.
  private static func withChatelet(_ handler: @escaping StubAPIServer.Handler) -> StubAPIServer.Handler {
    { request in
      var response = handler(request)
      guard response.data == nil, let json = try? JSONSerialization.jsonObject(with: Data(response.body.utf8)) else {
        return response
      }
      let patched: Any = (json as? [Any]).map { $0.map(chatelet) } ?? chatelet(json)
      response.body = String(decoding: try! JSONSerialization.data(withJSONObject: patched), as: UTF8.self)
      return response
    }
  }

  /// A station card's JSON object with Châtelet's line 1 strip; anything else unchanged.
  private static func chatelet(_ object: Any) -> Any {
    guard var card = object as? [String: Any], card["type"] as? String == "station" else { return object }
    card["transit"] = [
      "angle": "neighbours", "network": "Paris metro",
      "line": ["line": "1", "color": "#FFBE00", "text_color": "#000000"],
      "stops": ["Palais Royal–Musée du Louvre", "Louvre–Rivoli", "Châtelet", "Hôtel de Ville", "Saint-Paul"],
      "hidden": 2, "from": "La Défense", "to": "Château de Vincennes", "lines": [] as [Any],
    ] as [String: Any]
    card["front"] = "Line 1: Louvre–Rivoli · ? · Hôtel de Ville"
    card["back"] = "Châtelet"
    return card
  }

  /// A rest in the App Preview: lets the screen settle, waits until two screenshots 0.3 s apart are identical (a loaded
  /// CI runner draws seconds late), attaches `hold-<name>`, the cut's marker, then keeps the screen `seconds` more, so
  /// the recording rests at least that long on the marked screen (longer than the cut keeps) even when it only came to
  /// rest at the mark (CI 51742030605: "done" rested 0.27 s before `terminate`).
  @MainActor
  private func holdMark(_ name: String, settle seconds: TimeInterval = 2.0) {
    settle(seconds)
    var shot = XCUIScreen.main.screenshot()
    let still = poll(timeout: 10) {
      settle(0.3)
      let next = XCUIScreen.main.screenshot()
      defer { shot = next }
      return next.pngRepresentation == shot.pngRepresentation
    }
    if !still { print("hold-\(name): the screen still moves after 10 s") }
    let attachment = XCTAttachment(screenshot: shot)
    attachment.name = "hold-\(name)"
    attachment.lifetime = .keepAlways
    add(attachment)
    settle(seconds)
  }

  /// A right thumb's "Got it" swipe: touch down low on the card's right half (a different spot per `variant`), a
  /// short press, then an eased move (slow start, faster middle, soft stop) along a slight arc, to the right and a
  /// little up, a short hold on "Got it" so the dial reads, lift. One synthesized touch path (`TouchPath`), so the
  /// move is not the straight constant-speed line of `press(forDuration:thenDragTo:)`.
  @MainActor
  private func thumbSwipe(_ app: XCUIApplication, variant: Int) {
    let card = el(app, "study.card").frame, w = card.width
    // (start x, y in card fractions; move dx, dy and the arc's lift in card widths). Swipe fraction dx − dy ≈ 0.18:
    // mid "Got it" band (0.075…0.235, `StudyFeature.ease(forSwipe:)` + `RatingBands`).
    let spots: [(x: Double, y: Double, dx: Double, dy: Double, arc: Double)] = [
      (0.66, 0.78, 0.15, -0.03, 0.025),
      (0.60, 0.71, 0.14, -0.045, 0.02),
    ]
    let s = spots[variant % spots.count]
    let start = CGPoint(x: card.minX + s.x * w, y: card.minY + s.y * card.height)
    let end = CGPoint(x: start.x + s.dx * w, y: start.y + s.dy * w)
    // Quadratic Bézier: the control point lifted off the chord (a thumb pivots around the phone's lower corner).
    let control = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - s.arc * w)
    let point = { (u: Double) -> CGPoint in
      let a = (1 - u) * (1 - u), b = 2 * (1 - u) * u, c = u * u
      return CGPoint(x: a * start.x + b * control.x + c * end.x, y: a * start.y + b * control.y + c * end.y)
    }
    let press = 0.14, move = 0.5, hold = 0.45, steps = 30
    let path = TouchPath(start)
    for i in 1...steps {
      let t = Double(i) / Double(steps)
      let u = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2  // ease in-out (quadratic)
      path.move(to: point(u), at: press + t * move)
    }
    path.lift(at: press + move + hold)
    XCTAssertTrue(path.perform(), "thumb swipe not synthesized")
  }

  // MARK: - README motion clips (recorded with `--record`; `marketing/build-demo.py --clips` cuts them)
  //
  // `testMotion_*` record light (README clips, web demo); `testMotionDark_*` the same clips in dark (web demo,
  // `marketing/build-web-media.py`). Run each set on its own (`-only-testing`), into its own run folder.
  // Each clip starts and ends on a still screen, marked by `clip-<name>-start` / `clip-<name>-end` screenshots so
  // the cut finds them in Xcode's recording (which also shows the launch and the Home Screen).

  /// Tap to reveal a word card, then a person card.
  @MainActor func testMotion_1_reveal() throws { try motionReveal(.light) }
  @MainActor func testMotionDark_1_reveal() throws { try motionReveal(.dark) }

  @MainActor
  private func motionReveal(_ appearance: XCUIDevice.Appearance) throws {
    let (server, app) = try motionDeck(appearance, [Self.word.front, "person", "halcyon"])
    waitForLabel(el(app, "study.front"), Self.word.front)
    clipMark("reveal-start")
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), Self.word.back)
    settle(1.6)
    el(app, "study.rate.good").tap()
    waitForPhoto(el(app, "study.photo"))  // + 0.5 s settle
    settle(1.3)
    el(app, "study.reveal").tap()
    XCTAssertTrue(app.staticTexts[DemoPerson.nora.name].waitFor(timeout: 5), "person answer missing")
    waitForPhoto(el(app, "study.photo"))
    settle(1.1)
    clipMark("reveal-end")
    app.terminate()
    server.stop()
  }

  /// Forgot, then Got it, by tapping the buttons: the card leaves, the next one fades in.
  @MainActor func testMotion_2_tap() throws { try motionTap(.light) }
  @MainActor func testMotionDark_2_tap() throws { try motionTap(.dark) }

  @MainActor
  private func motionTap(_ appearance: XCUIDevice.Appearance) throws {
    let (server, app) = try motionDeck(appearance, ["luminous", "halcyon", "Au"])
    waitForLabel(el(app, "study.front"), "luminous")
    clipMark("tap-start")
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), "full of light")
    settle(1.2)
    el(app, "study.rate.again").tap()
    waitForLabel(el(app, "study.front"), "halcyon")
    settle(1.6)
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), "calm and peaceful")
    settle(1.2)
    el(app, "study.rate.good").tap()
    waitForLabel(el(app, "study.front"), "Au")
    settle(1.2)
    clipMark("tap-end")
    app.terminate()
    server.stop()
  }

  /// Forgot (drag left), then Got it (drag right): the dial follows the finger, the card leaves on release.
  @MainActor func testMotion_3_drag() throws { try motionDrag(.light) }
  @MainActor func testMotionDark_3_drag() throws { try motionDrag(.dark) }

  @MainActor
  private func motionDrag(_ appearance: XCUIDevice.Appearance) throws {
    let (server, app) = try motionDeck(appearance, ["mellifluous", "Capital of Australia?", "luminous"])
    reveal(app, "mellifluous", "sweet-sounding")
    clipMark("drag-start")
    slowDrag(app, -0.5)
    waitForLabel(el(app, "study.front"), "Capital of Australia?")
    settle(1.6)
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), "Canberra")
    settle(1.2)
    slowDrag(app, 0.15)
    waitForLabel(el(app, "study.front"), "luminous")
    settle(1.2)
    clipMark("drag-end")
    app.terminate()
    server.stop()
  }

  /// The last card of the day: Got it, then "All caught up" with the logo laying itself flat.
  @MainActor func testMotion_4_finish() throws { try motionFinish(.light) }
  @MainActor func testMotionDark_4_finish() throws { try motionFinish(.dark) }

  @MainActor
  private func motionFinish(_ appearance: XCUIDevice.Appearance) throws {
    let (server, app) = try motionDeck(appearance, ["Au"])
    waitForLabel(el(app, "study.front"), "Au")
    clipMark("finish-start")
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), "gold")
    settle(1.2)
    el(app, "study.rate.good").tap()
    XCTAssertTrue(el(app, "study.logo").waitFor(timeout: 10), "no study.logo on All caught up")
    waitForLabel(el(app, "study.message"), "All caught up")
    settle(3.0)
    clipMark("finish-end")
    app.terminate()
    server.stop()
  }

  /// README still (`marketing/readme/more-light.png`, recorded with `--record`): the word card revealed, a drag held on
  /// Easy, touched down low on the card so the ring (centred on the touch-down point) frames nothing. The preview hook
  /// (`-studySwipePreview`) centres the ring on the card, over the answer. `build-demo.py --readme` takes the held
  /// frame from the recording, after the `clip-ring-start` mark.
  @MainActor func testMotion_5_ringHeld() throws {
    let (server, app) = try motionDeck(  // 7 due, near the other README phones' counters
      .light, [Self.word.front, "halcyon", "person", "Capital of Australia?", "luminous", "Au", "mellifluous"])
    reveal(app, Self.word.front, Self.word.back)
    clipMark("ring-start")
    let card = el(app, "study.card").frame, w = card.width
    let start = CGPoint(x: card.midX, y: app.frame.height * 0.74)
    let path = TouchPath(start)
    for i in 1...20 {  // 0.3 card widths right (Easy: over 0.235) in 0.5 s, after a 0.2 s press
      path.move(to: CGPoint(x: start.x + 0.3 * w * Double(i) / 20, y: start.y), at: 0.2 + 0.5 * Double(i) / 20)
    }
    path.lift(at: 2.2)  // held 1.5 s
    XCTAssertTrue(path.perform(), "ring drag not synthesized")
    app.terminate()
    server.stop()
  }

  /// The app in `appearance` on a deck of just these due cards (fronts from `demoDeck`; "person" = Nora Vale).
  @MainActor
  private func motionDeck(_ appearance: XCUIDevice.Appearance, _ fronts: [String]) throws -> (StubAPIServer, XCUIApplication) {
    XCUIDevice.shared.appearance = appearance
    let server = StubAPIServer()
    try server.start()
    let backs = [Self.word.front: Self.word.back, "halcyon": "calm and peaceful", "luminous": "full of light",
                 "Au": "gold", "mellifluous": "sweet-sounding", "Capital of Australia?": "Canberra"]
    var cards: [StubDeck.Card] = []
    var notes: [StubDeck.Note] = []
    for (i, front) in fronts.enumerated() {
      let at = Self.base.addingTimeInterval(Double(i) * 60)
      if front == "person" {
        notes.append(DemoPerson.nora.note(server, at: at))
      } else {
        cards.append(.init(id: UUID().uuidString.lowercased(), front: front, back: backs[front] ?? "", due: at, createdAt: at))
      }
    }
    let deck = StubDeck(cards, notes: notes)
    server.handler = DemoPerson.serving(deck.handle)
    let app = launch(api: .live(server.url))
    return (server, app)
  }

  /// A still frame, then a full-screen screenshot the cut matches against the recording.
  @MainActor
  private func clipMark(_ name: String) {
    settle(1.2)
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = "clip-\(name)"
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  /// Drags from the card's centre to `0.5 + f` of its width at a readable pace, holds so the dial shows, releases.
  @MainActor
  private func slowDrag(_ app: XCUIApplication, _ f: Double) {
    let card = el(app, "study.card"), w = card.frame.width
    let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: f * w, dy: 0)),
                withVelocity: XCUIGestureVelocity(rawValue: 220), thenHoldForDuration: 1.0)
  }

  // MARK: - Demo deck (marketing/demo-deck.json, in study order) + one made-up person

  /// Due cards in this order: the word card (`word`), halcyon, the person, Capital of Australia?, Largest planet? (deliberately
  /// wrong: "Saturn", to be reported), luminous, Au, mellifluous = "8 to review". The rest are reviewed, due later.
  /// `planetBack: "Jupiter"` for stills that show the deck list without the report context (App Store).
  /// `listed`: one more person, reviewed and due later, added last so it heads the deck list.
  private func demoDeck(halcyonBack: String = "calm and peaceful", planetBack: String = "Saturn",
                        person: DemoPerson = .nora, listed: DemoPerson? = nil) throws -> (StubAPIServer, StubDeck) {
    let server = StubAPIServer()
    try server.start()  // first: the photo URL needs its port
    let due: [(String, String)] = [
      (Self.word.front, Self.word.back), ("halcyon", halcyonBack), ("", ""),
      ("Capital of Australia?", "Canberra"), ("Largest planet?", planetBack), ("luminous", "full of light"),
      ("Au", "gold"), ("mellifluous", "sweet-sounding"),
    ]
    var cards: [StubDeck.Card] = []
    var notes: [StubDeck.Note] = []
    for (i, (front, back)) in due.enumerated() {
      let at = Self.base.addingTimeInterval(Double(i) * 60)
      if front.isEmpty {
        notes.append(person.note(server, at: at))
      } else {
        cards.append(.init(id: UUID().uuidString.lowercased(), front: front, back: back, due: at, createdAt: at))
      }
    }
    let later: [(String, String, Double)] = [
      ("ubiquitous", "found everywhere", 3), ("candor", "honesty", 5), ("laconic", "using few words", 2),
      ("wistful", "gently longing", 9), ("ineffable", "too great for words", 4), ("Largest ocean?", "Pacific", 12),
    ]
    for (i, (front, back, days)) in later.enumerated() {
      cards.append(.init(id: UUID().uuidString.lowercased(), front: front, back: back, state: "review",
                         due: Date().addingTimeInterval(days * 86_400),
                         createdAt: Self.base.addingTimeInterval(Double(i) * 30)))
    }
    if let listed {
      notes.append(listed.note(server, at: Self.base.addingTimeInterval(Double(due.count) * 60), state: "review",
                               due: Date().addingTimeInterval(6 * 86_400)))
    }
    let deck = StubDeck(cards, notes: notes)
    server.handler = DemoPerson.serving(deck.handle)
    return (server, deck)
  }

  // MARK: - Helpers

  /// Waits until `photo` shows the picture, not the flat loading fill (its label is "Photo" either way).
  @MainActor
  private func waitForPhoto(_ photo: XCUIElement) {
    XCTAssertTrue(photo.waitFor(timeout: 10), "no photo")
    XCTAssertTrue(poll(timeout: 10) { NotesUITests.lumaSpread(photo.screenshot().image) > 20 },
                  "photo not drawn (luma spread \(NotesUITests.lumaSpread(photo.screenshot().image)))")
    settle(0.5)  // the fade-in
  }

  /// Lets animations finish so the frame is at rest.
  private func settle(_ seconds: TimeInterval = 0.6) { Thread.sleep(forTimeInterval: seconds) }

  @MainActor
  private func reveal(_ app: XCUIApplication, _ front: String, _ back: String) {
    waitForLabel(el(app, "study.front"), front)
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), back)
    settle()
  }

  /// "Got it" on the current card (revealing it first when `reveal` names its front), then waits for the next one.
  @MainActor
  private func next(_ app: XCUIApplication, reveal front: String? = nil) {
    if let front {
      waitForLabel(el(app, "study.front"), front)
      el(app, "study.reveal").tap()
    }
    let good = el(app, "study.rate.good")
    XCTAssertTrue(good.waitFor(timeout: 5), "no Got it button")
    good.tap()
    XCTAssertTrue(el(app, "study.reveal").waitFor(timeout: 10), "no next card")
    settle(0.8)
  }

  /// Long-presses the revealed card clear of its text (spec 015b, 046) and waits for the menu.
  @MainActor
  private func openMenu(_ app: XCUIApplication) {
    el(app, "study.card").coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).press(forDuration: 1.0)
    XCTAssertTrue(menuButton(app, "ask", "Ask about this card").waitFor(timeout: 5), "no menu after long press")
    settle(0.8)
  }

  @MainActor
  private func menuButton(_ app: XCUIApplication, _ id: String, _ title: String) -> XCUIElement {
    let byID = el(app, "study.report.\(id)")
    return byID.exists ? byID : app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
  }
}

/// The person card of the demo decks. `nora`: made up, the stub's generated silhouette (README, videos).
/// `ebbinghaus`, `lovelace`: the App Store set, public-domain portraits (Wikimedia Commons, see
/// docs/marketing/app-store-media.md) kept in `marketing/assets/` and served by the stub: demo data only.
struct DemoPerson {
  let photo: String  // path on the stub server
  let name: String
  let description: String

  static let nora = DemoPerson(photo: "/photos/nora.png", name: "Nora Vale", description: "runs the corner bakery")
  static let ebbinghaus = DemoPerson(photo: "/assets/hermann-ebbinghaus.jpg", name: "Hermann Ebbinghaus",
                                     description: "Discovered the forgetting curve")
  static let lovelace = DemoPerson(photo: "/assets/ada-lovelace-chalon.jpg", name: "Ada Lovelace",
                                   description: "Mathematician, first programmer")

  func note(_ server: StubAPIServer, at: Date, state: String = "new", due: Date? = nil) -> StubDeck.Note {
    .init(type: "person", fields: ["photo": server.url + photo, "name": name, "description": description],
          cards: [.init(prompt: ["photo"], answer: ["name", "description"], state: state, due: due ?? at)],
          createdAt: at)
  }

  /// `handler`, plus `GET /assets/<file>` answered from `marketing/assets/` (the simulator reads the host's files).
  static func serving(_ handler: @escaping StubAPIServer.Handler) -> StubAPIServer.Handler {
    { request in
      guard request.method == "GET", request.path.hasPrefix("/assets/") else { return handler(request) }
      let assets = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../marketing/assets").standardized
      guard let data = try? Data(contentsOf: assets.appendingPathComponent(String(request.path.dropFirst(8)))) else {
        return .init(status: 404)
      }
      return .init(data: data, contentType: "image/jpeg")
    }
  }
}

/// One finger's touch path, synthesized in a single event (marketing video only): XCTest's `XCPointerEventPath` /
/// `XCSynthesizedEventRecord`, reached through the Objective-C runtime because XCUITest's public drag only draws a
/// straight line at constant speed. Points are in screen points (portrait); offsets in seconds from touch-down.
final class TouchPath {
  private let path: NSObject

  init(_ start: CGPoint) {
    typealias Init = @convention(c) (AnyObject, Selector, CGPoint, Double) -> Unmanaged<NSObject>
    let type: AnyObject = NSClassFromString("XCPointerEventPath")!
    let alloc = (type as! NSObject.Type).perform(NSSelectorFromString("alloc"))!.takeUnretainedValue() as! NSObject
    let sel = NSSelectorFromString("initForTouchAtPoint:offset:")
    path = unsafeBitCast(alloc.method(for: sel), to: Init.self)(alloc, sel, start, 0).takeRetainedValue()
  }

  func move(to point: CGPoint, at offset: Double) {
    typealias Move = @convention(c) (NSObject, Selector, CGPoint, Double) -> Void
    let sel = NSSelectorFromString("moveToPoint:atOffset:")
    unsafeBitCast(path.method(for: sel), to: Move.self)(path, sel, point, offset)
  }

  func lift(at offset: Double) {
    typealias Lift = @convention(c) (NSObject, Selector, Double) -> Void
    let sel = NSSelectorFromString("liftUpAtOffset:")
    unsafeBitCast(path.method(for: sel), to: Lift.self)(path, sel, offset)
  }

  /// Plays the path on the device; false when the event could not be synthesized.
  func perform() -> Bool {
    typealias Init = @convention(c) (AnyObject, Selector, NSString, Int) -> Unmanaged<NSObject>
    typealias Add = @convention(c) (NSObject, Selector, NSObject) -> Void
    typealias Synthesize = @convention(c) (NSObject, Selector, UnsafeMutablePointer<NSError?>?) -> Bool
    let type: AnyObject = NSClassFromString("XCSynthesizedEventRecord")!
    let alloc = (type as! NSObject.Type).perform(NSSelectorFromString("alloc"))!.takeUnretainedValue() as! NSObject
    let initSel = NSSelectorFromString("initWithName:interfaceOrientation:")
    let record = unsafeBitCast(alloc.method(for: initSel), to: Init.self)(
      alloc, initSel, "thumb swipe", 1).takeRetainedValue()  // 1: UIInterfaceOrientationPortrait
    let addSel = NSSelectorFromString("addPointerEventPath:")
    unsafeBitCast(record.method(for: addSel), to: Add.self)(record, addSel, path)
    let synthSel = NSSelectorFromString("synthesizeWithError:")
    return unsafeBitCast(record.method(for: synthSel), to: Synthesize.self)(record, synthSel, nil)
  }
}
