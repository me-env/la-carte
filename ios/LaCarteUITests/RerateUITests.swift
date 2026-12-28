import XCTest

/// Spec 038 (iOS, 038b): swipe back from the left edge to a card rated in this session, see the rating given, and
/// change it. Mock deck (`LA_CARTE_API=mock`): serendipity, la carte, ephemeral (all new, fixture order; the mock
/// schedules Forgot in 10 min, anything else in a day). Edge pans are real synthesized drags from x = 0 (back) or the
/// last point of the screen (forward); "slow" drags use `.slow` velocity and hold at the end so the release has no
/// flick and only the distance decides.
final class RerateUITests: XCTestCase {
  static let cards: [(front: String, back: String)] = [
    ("serendipity", "finding something good without looking for it"),
    ("la carte", "the menu — and the map"),
    ("ephemeral", "lasting a very short time"),
  ]

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - AC 13 + AC 16 (right edge): back swipe shows the rated card; forward swipe returns unchanged

  @MainActor
  func testRerate_backSwipeShowsRatedCard() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      rateFirstCardGood(app)
      waitForCounter(app, "2 new")
      edgeSwipe(app, from: 0, to: 0.7)
      assertPast(app, card: 0, rated: "Got it")
      XCTAssertEqual(el(app, "study.rate.good").label, "Got it", "echo side label")
      XCTAssertFalse(el(app, "study.remaining").exists, "counter still shown on a past card")
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("study-revisit", appearance: appearance)

      // AC 16: a right-edge swipe returns to the live card unchanged (same front, counter back).
      edgeSwipe(app, from: 1, to: 0.3)
      assertLive(app, front: Self.cards[1].front, counter: "2 new")
      XCTAssertFalse(el(app, "study.back").exists, "live card revealed after coming back")
      // "Unchanged": the forward swipe must not have re-rated the past card.
      edgeSwipe(app, from: 0, to: 0.7)
      XCTAssertTrue(el(app, "study.rated").waitFor(timeout: 5), "no past card on the second back swipe")
      XCTAssertEqual(el(app, "study.rated").label, "Rated Got it", "the right-edge forward swipe changed the rating")
      app.terminate()
    }
  }

  // MARK: - AC 14 + review checks: slow short drags spring back, slow long forward drag commits, inner drag rates

  @MainActor
  func testRerate_edgeDragThresholds() {
    continueAfterFailure = true  // each step is judged on its own; the state is re-established after a miss
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    rateFirstCardGood(app)
    waitForCounter(app, "2 new")

    // 1. Slow left-edge drag to 20 %, held, released: springs back to the live card.
    edgeSwipe(app, from: 0, to: 0.2, velocity: .slow, hold: 0.4)
    Thread.sleep(forTimeInterval: 1)
    XCTAssertFalse(el(app, "study.rated").exists, "step 1: a slow 20 % left-edge drag went back")
    assertLive(app, front: Self.cards[1].front, counter: "2 new")

    // 2. Same on a revealed live card: springs back, no rating dial result (card still revealed, nothing rated).
    revealCard(app, back: Self.cards[1].back)
    edgeSwipe(app, from: 0, to: 0.2, velocity: .slow, hold: 0.4)
    Thread.sleep(forTimeInterval: 1)
    XCTAssertFalse(el(app, "study.rated").exists, "step 2: a slow 20 % left-edge drag on a revealed card went back")
    XCTAssertEqual(el(app, "study.front").label, Self.cards[1].front, "step 2: the edge drag rated the live card")
    XCTAssertTrue(el(app, "study.back").exists, "step 2: card no longer revealed after a cancelled edge drag")

    // 3. A drag that starts 40 pt inside the (revealed) card is a rating drag, never a back swipe.
    let card = el(app, "study.card").frame, w = app.windows.firstMatch.frame.width
    let origin = app.coordinate(withNormalizedOffset: .zero)
    let start = origin.withOffset(CGVector(dx: card.minX + 40, dy: card.midY))
    start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0.6 * w, dy: 0)),
                withVelocity: .slow, thenHoldForDuration: 0.3)
    XCTContext.runActivity(named: "inner drag from x = \(card.minX + 40) pt, card \(card)") { _ in }
    XCTAssertFalse(el(app, "study.rated").exists, "step 3: a drag 40 pt inside the card went back")
    assertLive(app, front: Self.cards[2].front, counter: "1 new")
    edgeSwipe(app, from: 0, to: 0.7)
    XCTAssertTrue(el(app, "study.rated").waitFor(timeout: 5), "step 3: no past card after the inner drag")
    let inner = String(el(app, "study.rated").label.dropFirst("Rated ".count))  // the inner drag's grade
    XCTContext.runActivity(named: "inner drag rated la carte: \(inner)") { _ in }
    XCTAssertTrue(["Got it", "Easy"].contains(inner), "step 3: inner rightward drag rated '\(inner)'")
    assertPast(app, card: 1, rated: inner)

    // 4. Slow right-edge drag to 80 % (20 % travel), held: stays on the past card, rating unchanged.
    edgeSwipe(app, from: 1, to: 0.8, velocity: .slow, hold: 0.4)
    Thread.sleep(forTimeInterval: 1.5)
    let afterShort = state(app)
    XCTContext.runActivity(named: "step 4 (slow 20 % right-edge drag): \(afterShort)") { _ in }
    XCTAssertEqual(afterShort, "past la carte: Rated \(inner)", "step 4: a slow 20 % right-edge drag didn't spring back")
    if afterShort.hasPrefix("live") {
      edgeSwipe(app, from: 0, to: 0.7)
      let rerated = state(app)
      XCTContext.runActivity(named: "step 4 aftermath, back again: \(rerated)") { _ in }
      XCTAssertEqual(rerated, "past la carte: Rated \(inner)", "step 4: the right-edge drag re-rated the past card")
    }

    // 5. Slow right-edge drag past half (to 40 %, 60 % travel), held, released without a flick: commits forward.
    edgeSwipe(app, from: 1, to: 0.4, velocity: .slow, hold: 0.4)
    Thread.sleep(forTimeInterval: 1.5)
    let afterLong = state(app)
    XCTContext.runActivity(named: "step 5 (slow 60 % right-edge drag): \(afterLong)") { _ in }
    XCTAssertEqual(afterLong, "live ephemeral", "step 5: a slow right-edge drag past half didn't go forward")
    if afterLong.hasPrefix("live") {
      edgeSwipe(app, from: 0, to: 0.7)
      let after = state(app)
      XCTContext.runActivity(named: "step 5 aftermath, back again: \(after)") { _ in }
      XCTAssertTrue(after.hasPrefix("past la carte"), "step 5: back swipe after the forward drag: \(after)")
    }
    snapshot("study-edge-steps-end", appearance: .light)
  }

  /// "live <front>" or "past <front>: <study.rated>" (study.rated shows only on a past card at rest).
  @MainActor
  private func state(_ app: XCUIApplication) -> String {
    let rated = el(app, "study.rated")
    if rated.exists { return "past \(el(app, "study.front").label): \(rated.label)" }
    return "live \(el(app, "study.front").label)"
  }

  // MARK: - Two steps back, then forward (one per swipe)

  @MainActor
  func testRerate_stepsBackAndForward() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    rateFirstCardGood(app)
    revealCard(app, back: Self.cards[1].back)
    el(app, "study.rate.again").tap()
    waitForLabel(el(app, "study.front"), Self.cards[2].front)
    edgeSwipe(app, from: 0, to: 0.7)
    assertPast(app, card: 1, rated: "Forgot")
    edgeSwipe(app, from: 0, to: 0.7)
    assertPast(app, card: 0, rated: "Got it")
    edgeSwipe(app, from: 0, to: 0.7)  // oldest entry: nothing older
    Thread.sleep(forTimeInterval: 1)
    assertPast(app, card: 0, rated: "Got it")
    edgeSwipe(app, from: 1, to: 0.3)
    assertPast(app, card: 1, rated: "Forgot")
    edgeSwipe(app, from: 1, to: 0.3)
    assertLive(app, front: Self.cards[2].front, counter: nil)
  }

  // MARK: - Edge pans at the other speed: fast left edge on a revealed card, slow left edge on a past card

  @MainActor
  func testRerate_edgeSwipesOtherSpeeds() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    rateFirstCardGood(app)
    // Fast (default velocity, no hold) 70 % left-edge swipe on a revealed live card: goes back, rates nothing.
    revealCard(app, back: Self.cards[1].back)
    edgeSwipe(app, from: 0, to: 0.7)
    assertPast(app, card: 0, rated: "Got it")
    edgeSwipe(app, from: 1, to: 0.3)
    assertLive(app, front: Self.cards[1].front, counter: "2 new")
    // Rate la carte Forgot, then slow 70 % left-edge drags step back one card at a time without re-rating.
    // QA 061 R3: the Forgot tap below is sometimes ignored for good (app bug, also on main): no settle hides it.
    revealCard(app, back: Self.cards[1].back)
    el(app, "study.rate.again").tap()
    waitForLabel(el(app, "study.front"), Self.cards[2].front)
    edgeSwipe(app, from: 0, to: 0.7, velocity: .slow, hold: 0.4)
    assertPast(app, card: 1, rated: "Forgot")
    edgeSwipe(app, from: 0, to: 0.7, velocity: .slow, hold: 0.4)
    assertPast(app, card: 0, rated: "Got it")
    // Slow 70 % right-edge drags step forward without re-rating.
    edgeSwipe(app, from: 1, to: 0.3, velocity: .slow, hold: 0.4)
    assertPast(app, card: 1, rated: "Forgot")
    edgeSwipe(app, from: 1, to: 0.3, velocity: .slow, hold: 0.4)
    assertLive(app, front: Self.cards[2].front, counter: nil)
    edgeSwipe(app, from: 0, to: 0.7)
    assertPast(app, card: 1, rated: "Forgot")
    edgeSwipe(app, from: 0, to: 0.7)
    assertPast(app, card: 0, rated: "Got it")
  }

  // MARK: - Spec 061 AC 8a (manager decision, QA R3): the edge pans begin anywhere in the 20 pt strip; taps there stay taps

  /// The back pan begins for a horizontal pan from 10 pt in (not only x = 0), the forward pan from 10 pt inside the
  /// right edge; a tap 10 pt in from the left edge reveals the card, one inside the right edge on a revealed card does
  /// nothing (no navigation either way); a vertical drag in the strip rates, a horizontal drag from 40 pt in never goes
  /// back. The downward drag right after the right-edge tap also checks QA 061 R3 bug B: a revealed card's tap no
  /// longer holds the touch, so the drag rates at once (no wait).
  @MainActor
  func testRerate_edgeStripPansAndTaps() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    rateFirstCardGood(app)
    let window = app.windows.firstMatch.frame, origin = app.coordinate(withNormalizedOffset: .zero)
    func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { origin.withOffset(CGVector(dx: x, dy: y)) }
    func drag(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
      point(x0, y0).press(forDuration: 0.05, thenDragTo: point(x1, y1))
    }

    // A tap 10 pt in from the left edge is a card tap: the live card reveals, no past card.
    point(10, window.midY).tap()
    XCTAssertTrue(el(app, "study.back").waitFor(timeout: 5), "a tap 10 pt in from the left edge didn't reveal the card")
    XCTAssertFalse(el(app, "study.rated").exists, "a left-edge tap went back")
    XCTAssertEqual(el(app, "study.front").label, Self.cards[1].front, "a left-edge tap changed the live card")
    snapshot("study-edge-tap-left", appearance: .light)

    // Back pan from 10 pt in → the past card; forward pan from 10 pt inside the right edge → the live card.
    drag(10, window.midY, window.width * 0.7, window.midY)
    assertPast(app, card: 0, rated: "Got it")
    drag(window.width - 10, window.midY, window.width * 0.3, window.midY)
    assertLive(app, front: Self.cards[1].front, counter: "2 new")

    // A tap 10 pt inside the right edge on the (still revealed) live card does nothing: no navigation, the back stays.
    point(window.width - 10, window.midY).tap()
    XCTAssertTrue(el(app, "study.back").waitFor(timeout: 5), "a right-edge tap hid the revealed card")
    XCTAssertFalse(el(app, "study.rated").exists, "a right-edge tap went back")
    XCTAssertEqual(el(app, "study.front").label, Self.cards[1].front, "a right-edge tap changed the live card")

    // A downward drag in the left strip is the card's rating drag (019: down = Forgot), not the back pan.
    drag(10, window.midY - 120, 14, window.midY + 120)
    waitForLabel(el(app, "study.front"), Self.cards[2].front)
    XCTAssertFalse(el(app, "study.rated").exists, "a vertical drag in the left strip went back")

    // A rightward drag from 40 pt in (outside the strip) is the rating drag too, never the back pan.
    drag(40, window.midY, window.width * 0.9, window.midY)
    Thread.sleep(forTimeInterval: 1)
    XCTAssertFalse(el(app, "study.rated").exists, "a drag from 40 pt in (outside the strip) went back")
    app.terminate()
  }

  /// QA 061 R4 (code-review follow-up to R3 bug B): a revealed card keeps its double tap (edit / report), so one tap on
  /// it may hold the touch while it waits for a second tap. A rating drag started right after that tap must still rate.
  /// Each mode runs on the three cards of one launch; the same drag with no tap, and after a tap plus 1 s, are controls
  /// (they prove the drag itself rates). Lost drags are counted per mode. QA 061 R4: "at once" lost 6 of 6 before the
  /// UIKit double tap (a529d7af); it must lose none now.
  @MainActor
  func testRerate_dragRightAfterTapOnRevealedCard() {
    var lost: [String: Int] = [:]
    for (mode, tap, pause) in [("no tap", false, 0.0), ("tap + 1 s", true, 1.0), ("tap, at once", true, 0.0)] {
      lost[mode] = 0
      do {
        XCUIDevice.shared.appearance = .light
        let app = launch(api: .mock)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for card in Self.cards {
          waitForLabel(el(app, "study.front"), card.front)
          revealCard(app, back: card.back)
          Thread.sleep(forTimeInterval: 1)  // the reveal tap's own double-tap window is long over
          let frame = el(app, "study.card").frame
          let start = origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY - 100))
          let t0 = Date()
          if tap { start.tap() }
          if pause > 0 { Thread.sleep(forTimeInterval: pause) }
          start.press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY + 200)))
          let gap = Date().timeIntervalSince(t0)
          let rated = poll(timeout: 3) { !el(app, "study.front").exists || el(app, "study.front").label != card.front }
          print("dragAfterTap [\(mode)]: '\(card.front)' start→drag end \(String(format: "%.2f", gap)) s, rated: \(rated)")
          if !rated {
            lost[mode]! += 1
            snapshot("study-drag-lost-\(mode.filter(\.isLetter))-\(lost[mode]!)", appearance: .light)
            el(app, "study.rate.again").tap()  // move on to the next card
          }
          XCTAssertFalse(el(app, "study.rated").exists, "the drag went back to a past card")
        }
        app.terminate()
      }
    }
    print("dragAfterTap lost of 3: \(lost)")
    XCTAssertEqual(lost["no tap"], 0, "control: the drag alone didn't rate")
    XCTAssertEqual(lost["tap + 1 s"], 0, "control: the drag 1 s after a tap didn't rate")
    XCTAssertEqual(lost["tap, at once"], 0, "rating drags right after a tap on a revealed card were lost (of 3)")
  }

  // MARK: - Backlog 173: a rating tap right after a back then forward swipe (or a back swipe) is never ignored

  /// Backlog 173: after rating a card, a back swipe then a forward swipe, a tap on Forgot could be ignored for good
  /// (its button's accessibility frame was the whole card's after a pop). Per appearance, one launch: rate serendipity,
  /// back + forward (fast), reveal la carte, tap Forgot → ephemeral; back (past la carte), tap Got it → live again; back
  /// + forward (slow), reveal ephemeral, tap Forgot → no card left. Every tap must act within 3 s, with no settle wait.
  @MainActor
  func testRerate_forgotAfterBackForward() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      rateFirstCardGood(app)

      edgeSwipe(app, from: 0, to: 0.7)
      assertPast(app, card: 0, rated: "Got it")
      edgeSwipe(app, from: 1, to: 0.3)
      assertLive(app, front: Self.cards[1].front, counter: "2 new")
      revealCard(app, back: Self.cards[1].back)
      snapshot("study-173-revealed-after-back-forward", appearance: appearance)
      el(app, "study.rate.again").tap()
      XCTAssertTrue(poll(timeout: 3) { self.el(app, "study.front").label == Self.cards[2].front },
                    "Forgot after back + forward ignored: front still '\(el(app, "study.front").label)'")

      edgeSwipe(app, from: 0, to: 0.7)
      assertPast(app, card: 1, rated: "Forgot")
      snapshot("study-173-past-forgot", appearance: appearance)
      el(app, "study.rate.good").tap()
      XCTAssertTrue(poll(timeout: 3) { !self.el(app, "study.rated").exists },
                    "Got it on the past card after a back swipe ignored")
      assertLive(app, front: Self.cards[2].front, counter: nil)

      edgeSwipe(app, from: 0, to: 0.7, velocity: .slow, hold: 0.4)
      assertPast(app, card: 1, rated: "Got it")
      edgeSwipe(app, from: 1, to: 0.3, velocity: .slow, hold: 0.4)
      assertLive(app, front: Self.cards[2].front, counter: nil)
      revealCard(app, back: Self.cards[2].back)
      el(app, "study.rate.again").tap()
      XCTAssertTrue(poll(timeout: 3) { !self.el(app, "study.front").exists
                      || self.el(app, "study.front").label != Self.cards[2].front },
                    "Forgot after a slow back + forward ignored")
      snapshot("study-173-done", appearance: appearance)
      app.terminate()
    }
  }

  /// Backlog 173 / dbc65b8a: a pop the finger doesn't drive (keeping a past rating) onto a revealed live card: the live
  /// rating row is rebuilt when the pop settles. Its buttons, and `study.reveal` after a pop onto an unrevealed card,
  /// must keep their own small frames (not the card's), and a tap on them must act at once. Logs every frame.
  @MainActor
  func testRerate_keepPopToRevealedCard() {
    var staleReveal: [(String, CGRect, Bool)] = []
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      waitForLabel(el(app, "study.front"), Self.cards[0].front)
      Thread.sleep(forTimeInterval: 1)
      let atLaunch = el(app, "study.reveal").frame  // baseline: no pop yet
      print("frames at launch: study.reveal \(atLaunch)")
      rateFirstCardGood(app)
      // Finger-driven back + forward onto the unrevealed live card: study.reveal's frame once settled (checked last).
      edgeSwipe(app, from: 0, to: 0.7)
      assertPast(app, card: 0, rated: "Got it")
      edgeSwipe(app, from: 1, to: 0.3)
      assertLive(app, front: Self.cards[1].front, counter: "2 new")
      Thread.sleep(forTimeInterval: 1)
      let afterSwipes = el(app, "study.reveal").frame
      print("frames after back + forward swipes: study.reveal \(afterSwipes)")
      revealCard(app, back: Self.cards[1].back)
      edgeSwipe(app, from: 0, to: 0.7)
      assertPast(app, card: 0, rated: "Got it")
      el(app, "study.rate.good").tap()  // keep: the app pops forward on its own
      waitForAbsence(el(app, "study.rated"), "still on the past card after keeping its rating")
      waitForLabel(el(app, "study.back"), Self.cards[1].back)
      assertSmallFrames(app, ["study.rate.again", "study.rate.good"], "after a keep pop onto a revealed card")
      snapshot("study-keep-pop-revealed", appearance: appearance)
      el(app, "study.rate.again").tap()
      XCTAssertTrue(poll(timeout: 3) { self.el(app, "study.front").label == Self.cards[2].front },
                    "Forgot right after a keep pop ignored")

      edgeSwipe(app, from: 0, to: 0.7)
      assertPast(app, card: 1, rated: "Forgot")
      el(app, "study.rate.again").tap()  // keep again, onto the unrevealed live card
      waitForAbsence(el(app, "study.rated"), "still on the past card after keeping its rating")
      // Mid-pop (XCUITest already calls the app idle): logged only, the pop is still sliding.
      let reveal = el(app, "study.reveal")
      print("frames mid-pop: study.reveal \(reveal.frame) hittable \(reveal.isHittable)")
      Thread.sleep(forTimeInterval: 1)  // the pop has settled
      let afterKeep = reveal.frame, hittable = reveal.isHittable
      print("frames after a keep pop onto an unrevealed card: study.reveal \(afterKeep) hittable \(hittable)")
      // A real touch where "Show answer" is drawn (bottom centre, 22 pt above the row's bottom): the touch path.
      let card = el(app, "study.card").frame
      app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: card.midX, dy: card.maxY + 38)).tap()
      waitForLabel(el(app, "study.back"), Self.cards[2].back, timeout: 3)
      XCTAssertTrue(atLaunch.height < 120, "study.reveal at launch: \(atLaunch)")
      staleReveal += [("\(appearance) after back + forward swipes", afterSwipes, true),
                      ("\(appearance) after a keep pop", afterKeep, hittable)]
      app.terminate()
    }
    // QA rerate-after-back bug 1 (app bug, also on main): after a pop onto an unrevealed card, study.reveal's
    // accessibility frame is the card + button (16, 122, 370 x 702) instead of the 101 x 44 button. Checked after the
    // loop (an expected failure still stops the test). Remove the XCTExpectFailure once fixed.
    XCTExpectFailure("study.reveal keeps the card's frame after a pop (QA rerate-after-back bug 1)",
                     options: .nonStrict()) {
      for (context, frame, hittable) in staleReveal {
        XCTAssertTrue(frame.height < 120 && hittable, "study.reveal stale \(context): \(frame), hittable \(hittable)")
      }
    }
  }

  @MainActor
  private func assertSmallFrames(_ app: XCUIApplication, _ ids: [String], _ context: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
    let card = el(app, "study.card").frame
    print("frames \(context): study.card \(card)")
    for id in ids {
      let frame = el(app, id).frame
      print("frames \(context): \(id) \(frame)")
      XCTAssertTrue(frame.height < 120 && frame.width < card.width * 0.8,
                    "\(id) has a stale frame \(frame) \(context) (card \(card))", file: file, line: line)
    }
  }

  // MARK: - Accessibility identifiers: "at rest only the visible layer is in the accessibility tree"

  /// Also what keeps the existing Study tests' "no rating buttons before reveal" checks true (AC 21).
  @MainActor
  func testRerate_onlyVisibleLayerInTree() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    rateFirstCardGood(app)
    Thread.sleep(forTimeInterval: 1)
    XCTAssertFalse(el(app, "study.pastCard").exists, "live screen at rest: hidden study.pastCard in the tree")
    XCTAssertFalse(el(app, "study.rate.again").exists, "live, unrevealed: study.rate.again in the tree")
    XCTAssertFalse(el(app, "study.rate.good").exists, "live, unrevealed: study.rate.good in the tree")
    edgeSwipe(app, from: 0, to: 0.7)
    assertPast(app, card: 0, rated: "Got it")
    Thread.sleep(forTimeInterval: 1)
    XCTAssertFalse(el(app, "study.card").exists, "past card at rest: hidden live study.card in the tree")
    XCTAssertFalse(el(app, "study.reveal").exists, "past card at rest: hidden live study.reveal in the tree")
  }

  // MARK: - AC 15 + AC 16 (keep): re-rate from the past card; tapping the given rating keeps it

  @MainActor
  func testRerate_keepThenRerateForgot() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    rateFirstCardGood(app)
    waitForCounter(app, "2 new")

    // Keep: tap the given rating's side → back to live, nothing changed.
    edgeSwipe(app, from: 0, to: 0.7)
    assertPast(app, card: 0, rated: "Got it")
    el(app, "study.rate.good").tap()
    assertLive(app, front: Self.cards[1].front, counter: "2 new")
    edgeSwipe(app, from: 0, to: 0.7)
    assertPast(app, card: 0, rated: "Got it")

    // Re-rate: tap Forgot → back on the live card; swipe back again → "Rated Forgot".
    el(app, "study.rate.again").tap()
    assertLive(app, front: Self.cards[1].front, counter: nil)
    edgeSwipe(app, from: 0, to: 0.7)
    assertPast(app, card: 0, rated: "Forgot")
    snapshot("study-revisit-rerated", appearance: .light)
  }

  // MARK: - AC 17: from "All caught up"

  @MainActor
  func testRerate_fromCaughtUp() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      for card in Self.cards {
        waitForLabel(el(app, "study.front"), card.front)
        revealCard(app, back: card.back)
        el(app, "study.rate.good").tap()
      }
      waitForLabel(el(app, "study.message"), "All caught up")
      let nextDue = el(app, "study.nextDue")
      XCTAssertTrue(nextDue.waitFor(timeout: 5), "study.nextDue missing")
      let before = nextDue.label
      if appearance == .light { snapshot("study-caughtup-before-rerate", appearance: appearance) }

      edgeSwipe(app, from: 0, to: 0.7)
      assertPast(app, card: 2, rated: "Got it")
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("study-revisit-caughtup", appearance: appearance)

      el(app, "study.rate.again").tap()
      waitForLabel(el(app, "study.message"), "All caught up")
      XCTAssertTrue(poll(timeout: 5) { nextDue.exists && nextDue.label != before },
                    "study.nextDue unchanged after re-rating Forgot: '\(before)' → '\(nextDue.label)'")
      XCTContext.runActivity(named: "nextDue '\(before)' → '\(nextDue.label)'") { _ in }
      XCTAssertFalse(el(app, "study.rated").exists, "past card still shown after re-rating")
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("study-caughtup-after-rerate", appearance: appearance)
      edgeSwipe(app, from: 0, to: 0.7)
      assertPast(app, card: 2, rated: "Forgot")
      app.terminate()
    }
  }

  // MARK: - Failure notice (decision 5, `-rerateFails 1`)

  @MainActor
  func testRerate_failureNoticeThenRetry() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock, arguments: ["-rerateFails", "1"])
      rateFirstCardGood(app)
      edgeSwipe(app, from: 0, to: 0.7)
      assertPast(app, card: 0, rated: "Got it")
      el(app, "study.rate.again").tap()
      waitForLabel(el(app, "study.reportNotice"), "Couldn't change the rating", timeout: 5)
      // The notice takes the centre slot; the past card (revealed, front + back) stays.
      XCTAssertEqual(el(app, "study.front").label, Self.cards[0].front, "left the past card after a failed re-rate")
      XCTAssertTrue(el(app, "study.back").exists, "left the past card after a failed re-rate (no answer shown)")
      snapshot("study-rerate-failed", appearance: appearance)
      // Retry by rating again.
      waitForAbsence(el(app, "study.reportNotice"), timeout: 6)
      assertPast(app, card: 0, rated: "Got it")
      el(app, "study.rate.again").tap()
      assertLive(app, front: Self.cards[1].front, counter: nil)
      edgeSwipe(app, from: 0, to: 0.7)
      assertPast(app, card: 0, rated: "Forgot")
      app.terminate()
    }
  }

  // MARK: - Design review state: the pop frozen at 40 % (`-backSwipePreview 0.4`)

  @MainActor
  func testRerate_backSwipeMidway() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock, arguments: ["-backSwipePreview", "0.4"])
      waitForLabel(el(app, "study.front"), Self.cards[0].front)
      revealCard(app, back: Self.cards[0].back)
      el(app, "study.rate.good").tap()  // canGoBack → the pop freezes at 40 %
      Thread.sleep(forTimeInterval: 2)
      snapshot("study-backswipe-midway", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - No regression (also run on the base commit for comparison)

  @MainActor
  func testRerate_noRegressionShots() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      waitForLabel(el(app, "study.front"), Self.cards[0].front)
      waitForCounter(app, "3 new")
      Thread.sleep(forTimeInterval: 1)
      snapshot("study-card", appearance: appearance)
      revealCard(app, back: Self.cards[0].back)
      Thread.sleep(forTimeInterval: 1)
      snapshot("study-card-revealed", appearance: appearance)
      for (i, card) in Self.cards.enumerated() {
        waitForLabel(el(app, "study.front"), card.front)
        revealCard(app, back: card.back)
        el(app, "study.rate.\(i == 1 ? "again" : "good")").tap()
      }
      // Forgot on la carte: it comes back in 10 min (mock) → caught up after the third card.
      waitForLabel(el(app, "study.message"), "All caught up")
      Thread.sleep(forTimeInterval: 1.5)
      snapshot("study-caughtup", appearance: appearance)
      app.terminate()
    }
  }

  // AC 18 (VoiceOver actions): deferred, no VoiceOver tests until release (docs/testing.md).

  // MARK: - AC 19 (live, scripts/e2e.sh): rated then rerated in /activity; MCP review_history shows one `again`

  /// On the unseeded API (like 015b #12): the runner adds one card, the app rates it Got it ("All caught up"),
  /// swipes back and rates Forgot. The card is deleted again so the empty-deck live check still holds.
  @MainActor
  func testRerate_rateBackRerate_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    let created = try XCTUnwrap(
      liveJSON(url + "/cards", method: "POST", body: #"{"front":"lighthouse","back":"a tower that guides ships"}"#)
        as? [String: Any])
    let id = try XCTUnwrap(created["id"] as? String, "POST /cards: \(created)").lowercased()
    addTeardownBlock { _ = self.liveJSON(url + "/cards/\(id)", method: "DELETE") }
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    waitForLabel(el(app, "study.front"), "lighthouse", timeout: 15)
    revealCard(app, back: "a tower that guides ships")
    el(app, "study.rate.good").tap()
    waitForLabel(el(app, "study.message"), "All caught up", timeout: 15)
    edgeSwipe(app, from: 0, to: 0.7)
    waitForLabel(el(app, "study.rated"), "Rated Got it")
    XCTAssertEqual(el(app, "study.front").label, "lighthouse")
    snapshot("study-revisit-live", appearance: .light)
    el(app, "study.rate.again").tap()
    waitForLabel(el(app, "study.message"), "All caught up", timeout: 15)
    XCTAssertFalse(el(app, "study.reportNotice").exists, "a notice after the live re-rate")
    snapshot("study-rerated-live", appearance: .light)

    // Activity: flushed on background (spec 029).
    backgroundAndReactivate(app)
    var events: [[String: Any]] = []
    XCTAssertTrue(poll(timeout: 20) {
      events = ((self.liveJSON(url + "/activity?limit=1000") as? [[String: Any]]) ?? [])
        .filter { ($0["card_id"] as? String)?.lowercased() == id }
      return events.contains { $0["kind"] as? String == "rerated" }
    }, "no rerated event for the card in GET /activity: \(events)")
    attach(events, "ac19-activity")
    // GET /activity is newest first: put it in time order.
    let kinds = events.sorted { ($0["at"] as? String ?? "") < ($1["at"] as? String ?? "") }
      .compactMap { $0["kind"] as? String }.filter { $0 == "rated" || $0 == "rerated" }
    XCTAssertEqual(kinds, ["rated", "rerated"], "rating events in time order: \(events)")
    let rerated = try XCTUnwrap(events.first { $0["kind"] as? String == "rerated" })
    let data = try XCTUnwrap(rerated["data"] as? [String: Any])
    XCTAssertEqual(data["rating"] as? String, "again", "rerated data: \(data)")
    XCTAssertEqual(data["previous_rating"] as? String, "good", "rerated data: \(data)")
    XCTAssertEqual(data["input"] as? String, "button", "rerated data: \(data)")

    // MCP review_history(card_id): one review, again.
    let history = try mcpTool(url, "review_history", ["card_id": id])
    attach(history, "ac19-review-history")
    let entries = try XCTUnwrap(history as? [[String: Any]], "review_history result: \(history)")
    XCTAssertEqual(entries.count, 1, "review_history: \(entries)")
    XCTAssertEqual(entries.first?["rating"] as? String, "again", "review_history: \(entries)")
  }

  // MARK: - Helpers

  @MainActor
  private func rateFirstCardGood(_ app: XCUIApplication) {
    waitForLabel(el(app, "study.front"), Self.cards[0].front)
    revealCard(app, back: Self.cards[0].back)
    el(app, "study.rate.good").tap()
    waitForLabel(el(app, "study.front"), Self.cards[1].front)
  }

  /// A horizontal pan at mid-height from `from` (0 = x 0, 1 = the last point of the screen) to `to`, as fractions of
  /// the window width.
  @MainActor
  private func edgeSwipe(_ app: XCUIApplication, from: Double, to: Double,
                         velocity: XCUIGestureVelocity = .default, hold: TimeInterval = 0) {
    let window = app.windows.firstMatch.frame
    let origin = app.coordinate(withNormalizedOffset: .zero)
    let startX = from == 0 ? 0 : window.width * from - 1
    let start = origin.withOffset(CGVector(dx: startX, dy: window.midY))
    let end = origin.withOffset(CGVector(dx: window.width * to, dy: window.midY))
    start.press(forDuration: 0.05, thenDragTo: end, withVelocity: velocity, thenHoldForDuration: hold)
  }

  @MainActor
  private func assertPast(_ app: XCUIApplication, card index: Int, rated: String,
                          file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(el(app, "study.pastCard").waitFor(timeout: 5), "study.pastCard missing", file: file, line: line)
    waitForLabel(el(app, "study.rated"), "Rated \(rated)", timeout: 5, file: file, line: line)
    waitForLabel(el(app, "study.front"), Self.cards[index].front, timeout: 5, file: file, line: line)
    waitForLabel(el(app, "study.back"), Self.cards[index].back, timeout: 5, file: file, line: line)
  }

  /// Live screen with `front` unrevealed; `counter` nil = don't check its value.
  @MainActor
  private func assertLive(_ app: XCUIApplication, front: String, counter: String?,
                          file: StaticString = #filePath, line: UInt = #line) {
    waitForAbsence(el(app, "study.rated"), "study.rated still shown (past card still on screen)", file: file, line: line)
    waitForLabel(el(app, "study.front"), front, file: file, line: line)
    if let counter { waitForCounter(app, counter, file: file, line: line) }
  }

  private func attach(_ object: Any, _ name: String) {
    let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]))
      ?? Data("\(object)".utf8)
    let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  /// One stateless MCP `tools/call` (the API serves `/mcp` stateless with JSON responses); returns the tool's
  /// structured result (`structuredContent.result`, else the first text content parsed as JSON).
  private func mcpTool(_ url: String, _ name: String, _ arguments: [String: Any]) throws -> Any {
    let body: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call",
                               "params": ["name": name, "arguments": arguments]]
    let response = try XCTUnwrap(
      liveJSON(url + "/mcp", method: "POST", body: String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self),
               headers: ["Accept": "application/json, text/event-stream", "MCP-Protocol-Version": "2025-06-18"])
        as? [String: Any], "MCP \(name): no JSON response")
    let result = try XCTUnwrap(response["result"] as? [String: Any], "MCP \(name): \(response)")
    XCTAssertNotEqual(result["isError"] as? Bool, true, "MCP \(name) error: \(result)")
    if let structured = result["structuredContent"] as? [String: Any], let value = structured["result"] {
      return value
    }
    let text = try XCTUnwrap(((result["content"] as? [[String: Any]])?.first)?["text"] as? String, "MCP \(name): \(result)")
    return try JSONSerialization.jsonObject(with: Data(text.utf8))
  }

  private func liveJSON(_ url: String, method: String = "GET", body: String? = nil,
                        headers: [String: String] = [:]) -> Any? {
    var request = URLRequest(url: URL(string: url)!)
    request.httpMethod = method
    if let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    if let body {
      request.httpBody = Data(body.utf8)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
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
