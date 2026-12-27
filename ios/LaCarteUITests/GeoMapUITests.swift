import XCTest

/// Spec 056 (iOS, 056b): place a city or landmark on an unlabelled map, or name the one marked, plus 051/056 "Pending:
/// Inhale" on location cards. Deck = `LA_CARTE_API=mock-geo` (`[Card].geoFixtures`, a copy of
/// `api/tests/fixtures/geo/cards.json`): Lyon place (France), Brest name (France), Eiffel Tower place (Paris), Arc de
/// Triomphe name (Paris), Tokyo place (World). Points come from the fixture with the spec's formula on `study.geo`'s
/// frame (Accessibility identifiers): `p = project(lat, lon)`, `z = 1 / start.half_width`, `s = min(w, h) / 2`,
/// point = `(midX + (p.x − start.x)·z·s, midY + (p.y − start.y)·z·s)`. Launched with `-uiTesting`: the held screen is
/// still (breath paused at 0.963), so screenshots and taps are stable. Logic (no request on a pin, the 0.3 s guard, fetch
/// once per version, framing, verdict text) is the engineers' unit tests (`StudyGeoTests`, `GeoMathTests`; AC 21, 22).
/// Dynamic Type and VoiceOver are deferred (docs/testing.md).
final class GeoMapUITests: XCTestCase {
  struct AreaMap {
    let lat0: Double, lon0: Double, degPerUnit: Double
    var kmPerUnit: Double { degPerUnit * 111.195 }

    func project(lat: Double, lon: Double) -> CGPoint {
      CGPoint(x: (lon - lon0) * cos(lat0 * .pi / 180) / degPerUnit, y: (lat0 - lat) / degPerUnit)
    }

    func unproject(_ p: CGPoint) -> (lat: Double, lon: Double) {
      (lat0 - p.y * degPerUnit, lon0 + p.x * degPerUnit / cos(lat0 * .pi / 180))
    }
  }

  /// `api/tests/fixtures/geo/{france,paris,world}.json`.
  static let maps: [String: AreaMap] = [
    "france": AreaMap(lat0: 46.2, lon0: 2.2, degPerUnit: 5.378),
    "paris": AreaMap(lat0: 48.836974999999995, lon0: 2.354525, degPerUnit: 0.11433975000000043),
    "world": AreaMap(lat0: 0, lon0: 0, degPerUnit: 180),
  ]

  struct Place {
    let name: String, map: String, lat: Double, lon: Double, start: CGPoint, halfWidth: Double, note: String
    var startZoom: String { "Zoom \(Int((100 / halfWidth).rounded()))%" }
  }

  static let lyon = Place(name: "Lyon", map: "france", lat: 45.764, lon: 4.8357, start: CGPoint(x: 0.442906, y: -0.053967),
                          halfWidth: 0.334444, note: "00000000-0000-4056-8000-000000000100")
  static let brest = Place(name: "Brest", map: "france", lat: 48.3904, lon: -4.4861,
                           start: CGPoint(x: -0.860494, y: -0.407289), halfWidth: 0.334444,
                           note: "00000000-0000-4056-8000-000000000101")
  static let eiffel = Place(name: "Eiffel Tower", map: "paris", lat: 48.8584, lon: 2.2945,
                            start: CGPoint(x: -0.217779, y: -0.184655), halfWidth: 0.23596,
                            note: "00000000-0000-4056-8000-000000000102")
  static let arc = Place(name: "Arc de Triomphe", map: "paris", lat: 48.8738, lon: 2.295,
                         start: CGPoint(x: -0.342659, y: -0.322066), halfWidth: 0.23596,
                         note: "00000000-0000-4056-8000-000000000103")
  static let tokyo = Place(name: "Tokyo", map: "world", lat: 35.6762, lon: 139.6503, start: CGPoint(x: 0.74764, y: -0.161777),
                           halfWidth: 0.099925, note: "00000000-0000-4056-8000-000000000104")
  static let all = [lyon, brest, eiffel, arc, tokyo]

  /// `placeTint` (051 design notes): light #E8EBE1, dark #252525, forest #16241B.
  static let tint: [String: RGB] = ["light": RGB(232, 235, 225), "dark": RGB(37, 37, 37), "forest": RGB(22, 36, 27)]
  static let appearances: [XCUIDevice.Appearance] = [.light, .dark]

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - AC 11, 17 (no pin), 18, 19, 20, 23, 24, 25 (edge swipe), Inhale cancel

  /// The whole mock deck in order: Lyon front, gave up; Brest hidden (marker, pan, pinch, tap) and revealed; Eiffel Tower
  /// front, pinned, back swipe while held (cancel), forward, Right; Arc de Triomphe front and revealed; Tokyo front,
  /// pinned, Right; the left-edge swipe shows the past card.
  @MainActor
  func testGeo_tour() {
    continueAfterFailure = true  // QA: collect every deviation and still take the later screenshots
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let palette = Palette.of(appearance)
      let app = launch(api: .mockGeo, arguments: ["-uiTesting"], theme: theme(appearance))

      // AC 11: Lyon, hidden: name above the map, the start view, no text, no marker, no pin, Show answer below.
      waitForPlaceCard(app, Self.lyon)
      assertPlaceFront(app, Self.lyon, label: "Map of France")
      assertNotHeld(app, paper: palette.background, "Lyon front")
      snapshot("study-geo-place-front", appearance: appearance)

      // AC 17: Show answer without a pin: the answer named and centred at the start zoom, no result line.
      let lyonFront = stageFrames(app)
      el(app, "study.reveal").tap()
      let answer = el(app, "study.geo.answer")
      XCTAssertTrue(answer.waitFor(timeout: 5), "gave up: no study.geo.answer")
      XCTAssertEqual(answer.label, "Lyon", "gave up: answer label")
      XCTAssertFalse(el(app, "study.geo.pick").exists, "gave up: a pick mark")
      XCTAssertFalse(el(app, "study.geo.result").exists, "gave up: a result line")
      assertRatings(app)
      Thread.sleep(forTimeInterval: 1.0)
      assertNear(answer.frame, centre(app), "gave up: answer not centred")
      assertSameFrames(lyonFront, stageFrames(app), "Lyon reveal (061 AC 5)")
      XCTAssertEqual(el(app, "study.geo").value as? String, Self.lyon.startZoom, "gave up: not at the start zoom")
      snapshot("study-geo-place-gaveup", appearance: appearance)
      el(app, "study.rate.good").tap()

      // AC 18: Brest, a name card: the marker at the frame centre, the start zoom, no name anywhere, no title.
      let marker = el(app, "study.geo.marker")
      XCTAssertTrue(marker.waitFor(timeout: 10), "Brest: no study.geo.marker")
      Thread.sleep(forTimeInterval: 0.6)
      let map = el(app, "study.geo")
      XCTAssertEqual(map.label, "Map of France", "Brest: map label")
      XCTAssertEqual(map.value as? String, Self.brest.startZoom, "Brest: not at the start zoom")
      XCTAssertEqual(marker.label, "Marked place", "Brest: marker label")
      assertNear(marker.frame, centre(app), "Brest: marker not at the frame centre")
      XCTAssertFalse(el(app, "study.geo.name").exists, "Brest: a title above the name card's map")
      XCTAssertEqual(accessibilityTexts(app, containing: "Brest"), [], "Brest: the name is in the accessibility tree")
      assertNoTextOnMap(app, "Brest front")
      assertHidden(app, "Brest front")
      // Spec 061 AC 1, 3a (R1 N3): "?" in the name row, the map on the shared block.
      assertMapCardFrame(app, map.frame, "Brest front")
      let asked = askedName(app)
      XCTAssertTrue(asked.exists, "Brest: no \"?\" in the name row (061 AC 3a)")
      if asked.exists { assertNameRow(app, asked.frame, map: map.frame, badges: false, "Brest: \"?\"") }
      assertStudyFront(app, "Brest front")
      XCTAssertFalse(el(app, "study.back").exists, "Brest: study.back before the reveal (061 N3: it is the revealed name)")
      let brestFront = stageFrames(app)
      snapshot("study-geo-name-front", appearance: appearance)

      // AC 18: a tap changes nothing (no pin, the screen not held); a pan moves the map; a pinch zooms.
      tap(app, at: CGPoint(x: map.frame.midX + 60, y: map.frame.midY - 80))
      Thread.sleep(forTimeInterval: 0.6)
      XCTAssertFalse(el(app, "study.geo.pin").exists, "Brest: a tap dropped a pin on a name card")
      assertHidden(app, "Brest after a tap")
      assertNotHeld(app, paper: palette.background, "Brest after a tap")
      let before = marker.frame
      drag(app, from: CGPoint(x: map.frame.midX + 40, y: map.frame.midY + 60), by: CGVector(dx: 70, dy: 50))
      Thread.sleep(forTimeInterval: 1.0)
      note("Brest pan: marker \(before) → \(marker.frame)")
      XCTAssertGreaterThan(marker.frame.midX - before.midX, 35, "Brest: the pan didn't move the map")
      map.pinch(withScale: 2.5, velocity: 2)
      Thread.sleep(forTimeInterval: 1.2)
      let zoomed = map.value as? String ?? ""
      note("Brest pinch: \(zoomed)")
      XCTAssertNotEqual(zoomed, Self.brest.startZoom, "Brest: the pinch didn't zoom")
      assertHidden(app, "Brest after pan / pinch")

      // AC 19: revealed: "Brest" in the answer row only; the marker becomes the answer (label Brest); frozen; ratings.
      el(app, "study.reveal").tap()
      XCTAssertTrue(answer.waitFor(timeout: 5), "Brest: no study.geo.answer after the reveal")
      XCTAssertEqual(answer.label, "Brest", "Brest: answer label")
      XCTAssertFalse(marker.exists, "Brest: the marker id kept after the reveal")
      waitForAnswerRow(app, "Brest")
      assertSameFrames(brestFront, stageFrames(app), "Brest reveal (061 AC 5)")
      assertNoTextOnMap(app, "Brest revealed")
      assertRatings(app)
      Thread.sleep(forTimeInterval: 0.8)
      assertFrozen(app, "Brest revealed")
      snapshot("study-geo-name-revealed", appearance: appearance)
      el(app, "study.rate.good").tap()

      // AC 23: the Eiffel Tower on the Paris map: base and coloured tracks, no dots or labels (screenshot).
      waitForPlaceCard(app, Self.eiffel)
      assertPlaceFront(app, Self.eiffel, label: "Map of Paris")
      snapshot("study-geo-paris-place-front", appearance: appearance)
      // Pinned on its point (held), then the left-edge swipe to the past card cancels the hold.
      tap(app, at: point(app, Self.eiffel))
      assertPin(app, at: point(app, Self.eiffel), "Eiffel Tower")
      assertHeld(app, "Eiffel Tower pinned")
      snapshot("study-geo-paris-place-pinned", appearance: appearance)
      edgeSwipe(app, from: 0, to: 0.7)
      XCTAssertTrue(el(app, "study.rated").waitFor(timeout: 5), "left-edge swipe while held: no past card")
      Thread.sleep(forTimeInterval: 0.8)
      assertNotHeld(app, paper: palette.background, "past card shown while a pin was pending")
      XCTAssertFalse(el(app, "study.geo.pin").exists, "past card shows the pending pin")
      snapshot("study-geo-inhale-back", appearance: appearance)
      edgeSwipe(app, from: 1, to: 0.3)
      XCTAssertTrue(poll(timeout: 5) { !self.el(app, "study.rated").exists }, "right-edge swipe: still on the past card")
      waitForLabel(el(app, "study.geo.name"), "Eiffel Tower")
      Thread.sleep(forTimeInterval: 0.8)
      let pinBack = el(app, "study.geo.pin").exists
      note("back on the Eiffel Tower: pin \(pinBack ? "kept" : "gone"), corners \(cornerColors(app))")
      if pinBack {
        assertHeld(app, "back on the live card with its pin")
      } else {
        assertNotHeld(app, paper: palette.background, "back on the live card without a pin")
        tap(app, at: point(app, Self.eiffel))
        assertPin(app, at: point(app, Self.eiffel), "Eiffel Tower again")
      }
      Thread.sleep(forTimeInterval: 0.5)
      tap(app, at: el(app, "study.geo.pin").frame.center)
      waitForLabel(el(app, "study.geo.result"), "Right")
      XCTAssertEqual(answer.label, "Eiffel Tower", "Eiffel Tower: answer label")
      Thread.sleep(forTimeInterval: 1.0)
      assertNotHeld(app, paper: palette.background, "Eiffel Tower confirmed")
      snapshot("study-geo-paris-place-right", appearance: appearance)
      el(app, "study.rate.good").tap()

      // AC 23: the Arc de Triomphe name card on the Paris map.
      XCTAssertTrue(marker.waitFor(timeout: 10), "Arc de Triomphe: no study.geo.marker")
      Thread.sleep(forTimeInterval: 0.6)
      XCTAssertEqual(map.label, "Map of Paris", "Arc de Triomphe: map label")
      XCTAssertEqual(map.value as? String, Self.arc.startZoom, "Arc de Triomphe: not at the start zoom")
      assertNear(marker.frame, centre(app), "Arc de Triomphe: marker not at the frame centre")
      XCTAssertEqual(accessibilityTexts(app, containing: "Arc de Triomphe"), [], "Arc: the name in the accessibility tree")
      assertNoTextOnMap(app, "Arc de Triomphe front")
      snapshot("study-geo-paris-name-front", appearance: appearance)
      el(app, "study.reveal").tap()
      waitForAnswerRow(app, "Arc de Triomphe")
      XCTAssertEqual(answer.label, "Arc de Triomphe")
      assertNoTextOnMap(app, "Arc de Triomphe revealed")
      Thread.sleep(forTimeInterval: 0.8)
      snapshot("study-geo-paris-name-revealed", appearance: appearance)
      el(app, "study.rate.good").tap()

      // AC 24: Tokyo on the world map: front, pinned on its point (held), confirmed → Right.
      waitForPlaceCard(app, Self.tokyo)
      assertPlaceFront(app, Self.tokyo, label: "World map")
      snapshot("study-geo-world-front", appearance: appearance)
      tap(app, at: point(app, Self.tokyo))
      assertPin(app, at: point(app, Self.tokyo), "Tokyo")
      assertHeld(app, "Tokyo pinned")
      snapshot("study-geo-world-pinned", appearance: appearance)
      Thread.sleep(forTimeInterval: 0.5)
      tap(app, at: el(app, "study.geo.pin").frame.center)
      waitForLabel(el(app, "study.geo.result"), "Right")
      XCTAssertEqual(answer.label, "Tokyo")
      XCTAssertFalse(el(app, "study.geo.pick").exists, "Tokyo Right: a pick mark")
      Thread.sleep(forTimeInterval: 1.0)
      assertNear(answer.frame, centre(app), "Tokyo Right: answer not centred")
      assertNotHeld(app, paper: palette.background, "Tokyo confirmed")
      snapshot("study-geo-world-right", appearance: appearance)

      // AC 25: the left-edge swipe shows the past card (Arc de Triomphe, revealed).
      edgeSwipe(app, from: 0, to: 0.7)
      XCTAssertTrue(el(app, "study.rated").waitFor(timeout: 5), "left-edge swipe: no past card")
      XCTAssertTrue(answer.waitFor(timeout: 5), "past card: no answer")
      note("past card: \(el(app, "study.rated").label), answer \(answer.label)")
      app.terminate()
    }
  }

  // MARK: - AC 13, 15 (Right), 25 (hidden long press), Inhale hold

  /// Lyon: a long press on the hidden map opens the app-section menu and drops no pin; a tap on Lyon's point drops the
  /// pin there (held, ring); confirmed → Right, no pick, let go, centred at the start zoom, frozen.
  @MainActor
  func testGeo_placeRight() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let palette = Palette.of(appearance)
      let app = launch(api: .mockGeo, arguments: ["-uiTesting"], theme: theme(appearance))
      waitForPlaceCard(app, Self.lyon)

      // AC 25: hidden long press → the app section of the Study menu, no pin.
      tapPoint(app, point(app, Self.lyon)).press(forDuration: 1.0)
      XCTAssertTrue(el(app, "study.menu.settings").waitFor(timeout: 5), "long press on the hidden map: no Study menu")
      XCTAssertFalse(el(app, "study.report.reasons").exists, "hidden card's menu has the card's report rows")
      Thread.sleep(forTimeInterval: 0.6)
      snapshot("study-geo-hidden-menu", appearance: appearance)
      dismissOverlay(app, el(app, "study.menu.settings"))
      XCTAssertFalse(el(app, "study.geo.pin").exists, "a long press dropped a pin")
      assertHidden(app, "after the long press")

      // AC 13 + Inhale: the pin at the tap, the screen held toward it with the ring.
      let mapBefore = el(app, "study.geo").frame, revealBefore = el(app, "study.reveal").frame
      let target = point(app, Self.lyon)
      tap(app, at: target)
      assertPin(app, at: target, "Lyon")
      assertHidden(app, "after the pin")
      assertHeld(app, "Lyon pinned")
      let pin = el(app, "study.geo.pin")
      XCTAssertEqual(pin.label, "Your pin")
      let ring = ringHits(app, around: pin.frame.center, paper: palette.background)
      note("held: map \(mapBefore) → \(el(app, "study.geo").frame), reveal \(revealBefore) → "
           + "\(el(app, "study.reveal").frame), pin \(pin.frame), ring hits \(ring)/8, corners \(cornerColors(app))")
      XCTAssertGreaterThanOrEqual(ring, 6, "no pending ring around the pin (\(ring)/8 points off the paper)")
      snapshot("study-geo-place-pinned", appearance: appearance)

      // AC 15: confirm on the pin → Right, no pick, let go, the answer centred at the start zoom, frozen.
      Thread.sleep(forTimeInterval: 0.5)
      tap(app, at: pin.frame.center)
      let answer = el(app, "study.geo.answer")
      XCTAssertTrue(answer.waitFor(timeout: 5), "Right: no study.geo.answer")
      waitForLabel(el(app, "study.geo.result"), "Right")
      XCTAssertEqual(answer.label, "Lyon", "Right: answer label")
      XCTAssertFalse(el(app, "study.geo.pick").exists, "Right: a pick mark")
      XCTAssertFalse(el(app, "study.geo.pin").exists, "Right: the pin kept")
      assertResultInBack(app)
      assertRatings(app)
      Thread.sleep(forTimeInterval: 1.2)
      assertNotHeld(app, paper: palette.background, "Right")
      assertNear(answer.frame, centre(app), "Right: answer not centred")
      XCTAssertEqual(el(app, "study.geo").value as? String, Self.lyon.startZoom, "Right: not at the start zoom")
      assertFrozen(app, "Right")
      XCTAssertFalse(el(app, "study.geo.pick").exists, "a tap on the revealed map made a pick")
      snapshot("study-geo-place-right", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - AC 14, 16 (Close), 25 (revealed menus), Inhale move / double tap

  /// Lyon: a pin far off, moved by a tap (the pin under the finger while held), a double tap elsewhere moves it and
  /// leaves the card hidden; Show answer with that pin confirms it. Then a fresh launch: one pin ≈ 40 km north of Lyon,
  /// confirmed on the pin → "Close · 40 km away", answer + pick framed, zoom ≤ start; the revealed card's menus.
  @MainActor
  func testGeo_placeClose() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let palette = Palette.of(appearance)
      var app = launch(api: .mockGeo, arguments: ["-uiTesting"], theme: theme(appearance))
      waitForPlaceCard(app, Self.lyon)

      // Move while held: each tap lands where the finger is (the anchor moves with the pin).
      let lyon = point(app, Self.lyon)
      tap(app, at: CGPoint(x: lyon.x + 120, y: lyon.y - 150))
      assertPin(app, at: CGPoint(x: lyon.x + 120, y: lyon.y - 150), "first pin")
      assertHeld(app, "first pin")
      let first = el(app, "study.geo.pin").frame.center
      let second = CGPoint(x: lyon.x + 160, y: lyon.y + 30)
      tap(app, at: second)
      // The tap is hit-tested through the held scale (0.963 around the old pin); then the anchor re-targets to the new
      // pin, which shifts the screen by 3.7 % of the move: the pin ends at old + (tap − old) / 0.963.
      assertPin(app, at: reanchored(first, second), "moved pin (held)")
      assertHeld(app, "moved pin")
      note("moved: pin \(el(app, "study.geo.pin").frame) for a tap at \(second); map \(el(app, "study.geo").frame)")
      // AC 14: a double tap = move, then nothing (< 0.3 s): still hidden.
      let secondPin = el(app, "study.geo.pin").frame.center
      let third = CGPoint(x: lyon.x + 40, y: lyon.y - 60)
      tapPoint(app, third).doubleTap()
      assertPin(app, at: reanchored(secondPin, third), "double-tapped pin")
      note("re-anchor drift: tap \(third) → pin \(el(app, "study.geo.pin").frame.center)")
      Thread.sleep(forTimeInterval: 0.8)
      assertHidden(app, "after a double tap")
      assertHeld(app, "after a double tap")
      snapshot("study-geo-place-moved", appearance: appearance)
      // AC 12 / 13: a pan while held carries the pin with the map.
      let pinBefore = el(app, "study.geo.pin").frame
      // From inside the 061 340 pt band (Lyon + (100, 100) is now its bottom edge), clear of the pin.
      let mapNow = el(app, "study.geo").frame
      drag(app, from: CGPoint(x: mapNow.midX + 60, y: mapNow.midY + 60), by: CGVector(dx: -50, dy: -40))
      Thread.sleep(forTimeInterval: 1.0)
      let pinAfter = el(app, "study.geo.pin").frame
      note("pan while held: pin \(pinBefore) → \(pinAfter)")
      XCTAssertEqual(pinAfter.midX - pinBefore.midX, -50, accuracy: 12, "the pin didn't move with the map (x)")
      XCTAssertEqual(pinAfter.midY - pinBefore.midY, -40, accuracy: 12, "the pin didn't move with the map (y)")
      assertHeld(app, "after a pan")
      // AC 17: Show answer with a pin confirms it.
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.geo.result").waitFor(timeout: 5), "Show answer with a pin: no result line")
      XCTAssertTrue(el(app, "study.geo.pick").exists, "Show answer with a pin: no pick")
      note("Show answer with a pin: \(el(app, "study.geo.result").label)")
      Thread.sleep(forTimeInterval: 1.0)
      assertNotHeld(app, paper: palette.background, "Show answer with a pin")
      app.terminate()

      // AC 16: one pin ≈ 40 km north of Lyon (dropped at rest, so its unit point is exact), confirmed on the pin.
      app = launch(api: .mockGeo, arguments: ["-uiTesting"], theme: theme(appearance))
      waitForPlaceCard(app, Self.lyon)
      let close = offset(app, Self.lyon, northKm: 40)
      tap(app, at: close)
      assertPin(app, at: close, "close pin")
      let expected = expectedKm(app, Self.lyon, pin: el(app, "study.geo.pin").frame.center)
      Thread.sleep(forTimeInterval: 0.5)
      tap(app, at: el(app, "study.geo.pin").frame.center)
      assertVerdict(app, Self.lyon, expected: expected, prefix: "Close · ")
      snapshot("study-geo-place-close", appearance: appearance)

      // AC 25: the revealed card: long press → full Study menu, double tap → quick report.
      let map = el(app, "study.geo").frame
      tapPoint(app, CGPoint(x: map.midX, y: map.minY + 40)).press(forDuration: 1.0)
      XCTAssertTrue(el(app, "study.menu.settings").waitFor(timeout: 5), "long press on the revealed map: no Study menu")
      XCTAssertTrue(el(app, "study.report.reasons").exists, "long press on the revealed card: not the full menu")
      dismissOverlay(app, el(app, "study.menu.settings"))
      tapPoint(app, CGPoint(x: map.midX, y: map.minY + 40)).doubleTap()
      XCTAssertTrue(el(app, "study.report.wrong").waitFor(timeout: 5), "double tap on the revealed card: no quick report")
      dismissOverlay(app, el(app, "study.report.wrong"))
      XCTAssertTrue(el(app, "study.geo.pick").exists, "the menus changed the revealed card")

      // AC 20: Forgot; the next card (Brest) starts at its own start with no pin.
      el(app, "study.rate.again").tap()
      XCTAssertTrue(el(app, "study.geo.marker").waitFor(timeout: 10), "no Brest name card after Forgot")
      Thread.sleep(forTimeInterval: 0.6)
      XCTAssertEqual(el(app, "study.geo").value as? String, Self.brest.startZoom, "next card: not at its start zoom")
      assertNear(el(app, "study.geo.marker").frame, centre(app), "next card: not at its start centre")
      XCTAssertFalse(el(app, "study.geo.pin").exists, "next card: a pin")
      assertNotHeld(app, paper: palette.background, "next card")
      app.terminate()
    }
  }

  // MARK: - AC 16 (far)

  /// Lyon: a pin ≈ 150 km north → "<d> km away", answer and pick framed (zoom ≤ start).
  @MainActor
  func testGeo_placeFar() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockGeo, arguments: ["-uiTesting"], theme: theme(appearance))
      waitForPlaceCard(app, Self.lyon)
      let far = offset(app, Self.lyon, northKm: 150)
      tap(app, at: far)
      assertPin(app, at: far, "far pin")
      let expected = expectedKm(app, Self.lyon, pin: el(app, "study.geo.pin").frame.center)
      Thread.sleep(forTimeInterval: 0.5)
      tap(app, at: el(app, "study.geo.pin").frame.center)
      assertVerdict(app, Self.lyon, expected: expected, prefix: "")
      snapshot("study-geo-place-far", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - AC 11 loading / error (light)

  @MainActor
  func testGeo_loadingAndError() {
    XCUIDevice.shared.appearance = .light
    var app = launch(api: .mockGeo, arguments: ["-uiTesting"], environment: ["LA_CARTE_LATENCY_MS": "4000"])
    XCTAssertTrue(el(app, "study.geo.loading").waitFor(timeout: 20), "no study.geo.loading while the area map loads")
    XCTAssertTrue(el(app, "study.geo.name").exists, "the name isn't shown while the map loads")
    Thread.sleep(forTimeInterval: 0.3)
    snapshot("study-geo-loading", appearance: .light)
    XCTAssertTrue(el(app, "study.geo").waitFor(timeout: 20), "the map never replaced the spinner")
    XCTAssertFalse(el(app, "study.geo.loading").exists, "spinner still shown with the map")
    app.terminate()

    app = launch(api: .mockGeo, arguments: ["-uiTesting", "-mapFails", "1"])
    let retry = el(app, "study.geo.retry")
    XCTAssertTrue(retry.waitFor(timeout: 15), "no study.geo.retry after a failed area map fetch")
    XCTAssertFalse(el(app, "study.geo").exists, "a map shown on failure")
    Thread.sleep(forTimeInterval: 0.5)
    snapshot("study-geo-error", appearance: .light)
    retry.tap()
    XCTAssertTrue(el(app, "study.geo").waitFor(timeout: 15), "Try again didn't load the map")
    XCTAssertEqual(el(app, "study.geo").value as? String, Self.lyon.startZoom)
    app.terminate()
  }

  // MARK: - AC 29 forest + Inhale rim

  @MainActor
  func testGeo_forest() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mockGeo, arguments: ["-uiTesting"], theme: "forest")
    waitForPlaceCard(app, Self.lyon)
    assertNotHeld(app, paper: Palette.forest.background, "forest front")
    snapshot("study-geo-place-front-forest", appearance: .light)
    let close = offset(app, Self.lyon, northKm: 40)
    tap(app, at: close)
    assertPin(app, at: close, "forest pin")
    assertHeld(app, "forest pinned")
    snapshot("study-geo-place-pinned-forest", appearance: .light)
    Thread.sleep(forTimeInterval: 0.5)
    tap(app, at: el(app, "study.geo.pin").frame.center)
    XCTAssertTrue(el(app, "study.geo.result").waitFor(timeout: 5), "forest: no result")
    Thread.sleep(forTimeInterval: 1.2)
    assertNotHeld(app, paper: Palette.forest.background, "forest revealed")
    snapshot("study-geo-place-close-forest", appearance: .light)
    el(app, "study.rate.good").tap()
    XCTAssertTrue(el(app, "study.geo.marker").waitFor(timeout: 10), "forest: no Brest")
    el(app, "study.reveal").tap()
    Thread.sleep(forTimeInterval: 1.0)
    snapshot("study-geo-name-revealed-forest", appearance: .light)
    app.terminate()
  }

  // MARK: - Inhale under Reduce Motion

  /// Reduce Motion: no inhale (no backdrop), the paper takes `placeTint` while the pin waits, the ring stays (static);
  /// back to the paper on the reveal.
  @MainActor
  func testGeo_reduceMotion() {
    XCUIDevice.shared.appearance = .light
    setReduceMotion(true)
    addTeardownBlock { @MainActor in self.setReduceMotion(false) }
    let app = launch(api: .mockGeo, arguments: ["-uiTesting"])
    waitForPlaceCard(app, Self.lyon)
    let pinAt = offset(app, Self.lyon, northKm: 40)
    tap(app, at: pinAt)
    assertPin(app, at: pinAt, "reduce motion pin")
    let map = el(app, "study.geo").frame
    let paper = [("left margin", CGPoint(x: 4, y: map.minY - 30)), ("bottom-left", CGPoint(x: 4, y: app.windows.firstMatch.frame.maxY - 4)),
                 ("top-right", CGPoint(x: app.windows.firstMatch.frame.maxX - 4, y: 4))]
    waitForColors(app, paper.map { ($0.0, $0.1, Self.tint["light"]!) }, context: "reduce motion: tinted", timeout: 3)
    let ring = ringHits(app, around: el(app, "study.geo.pin").frame.center, paper: Self.tint["light"]!)
    note("reduce motion: map \(map), ring hits \(ring)/8, corners \(cornerColors(app))")
    XCTAssertGreaterThanOrEqual(ring, 6, "reduce motion: no ring around the pin")
    Thread.sleep(forTimeInterval: 0.4)
    snapshot("study-geo-place-pinned-reduced", appearance: .light)
    tap(app, at: el(app, "study.geo.pin").frame.center)
    XCTAssertTrue(el(app, "study.geo.result").waitFor(timeout: 5), "reduce motion: no result")
    waitForColors(app, paper.map { ($0.0, $0.1, Palette.light.background) }, context: "reduce motion: revealed", timeout: 3)
    snapshot("study-geo-place-close-reduced", appearance: .light)
    app.terminate()
  }

  // MARK: - AC 26 editor

  @MainActor
  func testGeo_editor() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockGeo, arguments: ["-uiTesting"], theme: theme(appearance))
      openDeck(app)
      for (place, position, map, cards) in [(Self.lyon, "45.7640° N, 4.8357° E", "France", ["Place it"]),
                                            (Self.brest, "48.3904° N, 4.4861° W", "France", ["Name it"]),
                                            (Self.tokyo, "35.6762° N, 139.6503° E", "World", ["Place it"])] {
        let row = el(app, "deck.row.\(place.note.uppercased())")
        XCTAssertTrue(row.waitFor(timeout: 10), "\(place.name): deck row missing")
        row.tap()
        XCTAssertTrue(el(app, "editor.location").waitFor(timeout: 5), "\(place.name): editor.location missing")
        XCTAssertEqual(el(app, "editor.location.map").label, map, "\(place.name): map")
        XCTAssertEqual(el(app, "editor.location.position").label, position, "\(place.name): position")
        var rows: [String] = []
        _ = poll(timeout: 5) {
          rows = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "editor.location.cards.")).allElementsBoundByIndex
            .map(\.label)
          return rows == cards
        }
        XCTAssertEqual(rows, cards, "\(place.name): cards")
        for card in cards {  // AC 26 ids: `editor.location.cards.place` / `.name`
          let id = "editor.location.cards." + (card == "Place it" ? "place" : "name")
          XCTAssertEqual(el(app, id).label, card, "\(place.name): \(id)")
        }
        XCTAssertFalse(el(app, "editor.save").exists, "\(place.name): a Save button on a read-only note")
        XCTAssertEqual(app.textFields.count + app.textViews.count, 0, "\(place.name): editable fields")
        XCTAssertTrue(accessibilityTexts(app, containing: place.name).count >= 1, "\(place.name): name not shown")
        Thread.sleep(forTimeInterval: 0.5)
        if place.name == "Lyon" { snapshot("editor-location", appearance: appearance) }
        if place.name == "Brest" { snapshot("editor-location-name", appearance: appearance) }
        el(app, "editor.close").tap()
        waitForAbsence(el(app, "editor.location"), "editor still open")
      }

      // The Add sheet's type choice is unchanged: Basic and Person only.
      el(app, "deck.add").tap()
      let type = app.segmentedControls.matching(identifier: "editor.type").firstMatch
      let control = type.waitFor(timeout: 5) ? type : el(app, "editor.type")
      XCTAssertTrue(control.exists, "Add sheet: no editor.type")
      let labels = control.buttons.allElementsBoundByIndex.map(\.label)
      note("Add sheet types: \(labels)")
      XCTAssertEqual(labels, ["Basic", "Person"], "Add sheet type choice changed")
      snapshot("editor-add-types", appearance: appearance)
      el(app, "editor.close").tap()
      waitForAbsence(control, "Add sheet still open")

      // Delete (the row's swipe action, as every note on iOS) removes the location note.
      let lyon = el(app, "deck.row.\(Self.lyon.note.uppercased())")
      lyon.swipeLeft()
      let delete = app.descendants(matching: .any)
        .matching(NSPredicate(format: "identifier ==[c] %@", "deck.row.\(Self.lyon.note).delete")).firstMatch
      XCTAssertTrue(delete.waitFor(timeout: 5), "no delete action on the Lyon row")
      delete.tap()
      waitForAbsence(lyon, timeout: 5, "Lyon still listed after Delete")
      app.terminate()
    }
  }

  // MARK: - AC 27 Cards filter

  @MainActor
  func testGeo_deckFilterPlaces() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      var app = launch(api: .mockGeo, arguments: ["-uiTesting"], theme: theme(appearance))
      openDeck(app)
      deckSearch(app).tap()
      let places = segment(app, "Places")
      XCTAssertTrue(places.waitFor(timeout: 5), "no Places segment")
      let order = ["All", "Q&A", "People", "Stations", "Places"].map { segment(app, $0).frame.minX }
      XCTAssertEqual(order, order.sorted(), "segments not in order: \(order)")
      snapshot("deck-filter-menu-places", appearance: appearance)
      places.tap()
      Thread.sleep(forTimeInterval: 0.8)
      let ids = Set(rowIDs(app)), expected = Set(Self.all.map { $0.note.uppercased() })
      XCTAssertEqual(ids, expected, "Places: rows")
      for place in Self.all {
        let row = el(app, "deck.row.\(place.note.uppercased())")
        let mapName = ["france": "France", "paris": "Paris", "world": "World"][place.map]!
        let lines = texts(app, in: row.frame) + [row.label]
        note("row \(place.name): \(lines)")
        XCTAssertTrue(lines.contains { $0.contains(place.name) } && lines.contains { $0.contains(mapName) },
                      "\(place.name) row doesn't read name + \(mapName): \(lines)")
      }
      dismissKeyboardIfShown(app)
      snapshot("deck-filter-places", appearance: appearance)
      segment(app, "Q&A").tap()
      Thread.sleep(forTimeInterval: 0.8)
      XCTAssertEqual(rowIDs(app), [], "Q&A lists location notes")
      app.terminate()

      // A deck with no location notes: Places lists nothing.
      app = launch(api: .mockNotes, theme: theme(appearance))
      openDeck(app)
      deckSearch(app).tap()
      XCTAssertTrue(segment(app, "Places").waitFor(timeout: 5), "no Places segment (mock-notes)")
      segment(app, "Places").tap()
      Thread.sleep(forTimeInterval: 0.8)
      XCTAssertEqual(rowIDs(app), [], "Places lists non-location notes")
      dismissKeyboardIfShown(app)
      snapshot("deck-filter-places-empty", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - live

  /// Live: Lyon (place it, France) added through POST /notes to the empty e2e API; the card's start comes from
  /// GET /cards; the area map from GET /maps/france; a pin on Lyon's point → held → Right; Got it posts the review.
  @MainActor
  func testGeo_placeLyon_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_EMPTY_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_EMPTY_API_URL not set — run scripts/e2e.sh")
    }
    let (status, data) = liveCall("\(url)/notes", method: "POST", body: #"""
      {"type":"location","fields":{"name":"Lyon","position":"45.764,4.8357","map":"france"},"directions":[{"prompt":["name"]}]}
      """#)
    let created = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
    let noteID = try XCTUnwrap(created?["id"] as? String, "POST /notes failed (\(status)): \(String(describing: created))")
    addTeardownBlock { _ = liveCall("\(url)/notes/\(noteID)", method: "DELETE") }
    XCTAssertEqual((created?["fields"] as? [String: Any])?["position"] as? String, "45.7640, 4.8357", "stored position")

    let (_, cardsData) = liveCall("\(url)/cards")
    let cards = (cardsData.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]) ?? []
    let card = try XCTUnwrap(cards.first { $0["note_id"] as? String == noteID }, "Lyon's card not in GET /cards")
    let geo = try XCTUnwrap(card["geo"] as? [String: Any], "no geo on the live card")
    let start = try XCTUnwrap(geo["start"] as? [String: Any])
    let live = Place(name: "Lyon", map: "france", lat: 45.764, lon: 4.8357,
                     start: CGPoint(x: start["x"] as! Double, y: start["y"] as! Double),
                     halfWidth: start["half_width"] as! Double, note: noteID)
    note("live geo: \(geo)")

    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url), arguments: ["-uiTesting"])
    waitForPlaceCard(app, live, timeout: 20)
    assertPlaceFront(app, live, label: "Map of France")
    snapshot("study-geo-live-front", appearance: .light)
    tap(app, at: point(app, live))
    assertPin(app, at: point(app, live), "live pin")
    assertHeld(app, "live pinned")
    Thread.sleep(forTimeInterval: 0.5)
    tap(app, at: el(app, "study.geo.pin").frame.center)
    waitForLabel(el(app, "study.geo.result"), "Right", timeout: 10)
    XCTAssertEqual(el(app, "study.geo.answer").label, "Lyon")
    assertRatings(app)
    Thread.sleep(forTimeInterval: 1.0)
    snapshot("study-geo-live-right", appearance: .light)
    el(app, "study.rate.good").tap()
    XCTAssertTrue(poll(timeout: 10) {
      let (_, d) = liveCall("\(url)/cards")
      let all = (d.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]) ?? []
      return all.contains { $0["note_id"] as? String == noteID && $0["last_review"] is String }
    }, "live: Got it didn't post Lyon's review")
    app.terminate()
  }

  // MARK: - helpers

  @MainActor
  private func waitForPlaceCard(_ app: XCUIApplication, _ place: Place, timeout: TimeInterval = 10,
                                file: StaticString = #filePath, line: UInt = #line) {
    waitForLabel(el(app, "study.geo.name"), place.name, timeout: timeout, file: file, line: line)
    XCTAssertTrue(el(app, "study.geo").waitFor(timeout: timeout), "\(place.name): study.geo missing", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.6)  // the card's fade-in
  }

  /// AC 11: the name above the map, the map at the card's start, labelled by what it shows, no text, marker or pin on it,
  /// Show answer under it, nothing revealed.
  @MainActor
  private func assertPlaceFront(_ app: XCUIApplication, _ place: Place, label: String,
                                file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.geo"), name = el(app, "study.geo.name"), window = app.windows.firstMatch.frame
    note("\(place.name) front: name \(name.frame), map \(map.frame), reveal \(el(app, "study.reveal").frame), window \(window)")
    assertStudyFront(app, place.name, file: file, line: line)
    XCTAssertEqual(map.label, label, "\(place.name): map label", file: file, line: line)
    XCTAssertEqual(map.value as? String, place.startZoom, "\(place.name): not at the start zoom", file: file, line: line)
    XCTAssertLessThan(name.frame.maxY, map.frame.minY + 1, "\(place.name): name not above the map", file: file, line: line)
    XCTAssertGreaterThan(el(app, "study.reveal").frame.minY, map.frame.maxY - 1, "\(place.name): Show answer not under the map",
                         file: file, line: line)
    XCTAssertEqual(map.frame.width, window.width, accuracy: 1, "\(place.name): map not full width", file: file, line: line)
    // Spec 061 AC 1, 3, 9, 11 (N1, N10): the block's map frame; the name row 24 above it (no badge row);
    // map → answer row (`study.back`) 24.
    assertMapCardFrame(app, map.frame, "\(place.name) front", file: file, line: line)
    assertNameRow(app, name.frame, map: map.frame, badges: false, "\(place.name): name", file: file, line: line)
    assertGap(map.frame, el(app, "study.back").frame, MapCardStage.answerGap, "\(place.name): map → answer row",
              file: file, line: line)
    XCTAssertFalse(el(app, "study.geo.marker").exists, "\(place.name): a marker on a place card", file: file, line: line)
    XCTAssertFalse(el(app, "study.geo.pin").exists, "\(place.name): a pin on a new card", file: file, line: line)
    XCTAssertEqual(accessibilityTexts(app, containing: place.name).filter { $0 != "study.geo.name: \(place.name)" }, [],
                   "\(place.name): the name somewhere else than the title", file: file, line: line)
    assertNoTextOnMap(app, "\(place.name) front", file: file, line: line)
    assertHidden(app, "\(place.name) front", file: file, line: line)
    // Decision 7: the target is in the first view, 30–60 % of the half width from the centre (unit test: exact).
    let t = point(app, place), c = centre(app), half = min(map.frame.width, map.frame.height) / 2
    let r = hypot(t.x - c.x, t.y - c.y) / half
    note("\(place.name): target at \(t), \(String(format: "%.2f", r)) of the half width from the centre")
    XCTAssertTrue((0.29...0.61).contains(r), "\(place.name): target \(r) of the half width from the centre",
                  file: file, line: line)
  }

  @MainActor
  private func assertHidden(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(el(app, "study.geo.answer").exists, "\(what): revealed (answer)", file: file, line: line)
    XCTAssertFalse(el(app, "study.geo.result").exists, "\(what): revealed (result)", file: file, line: line)
    XCTAssertFalse(el(app, "study.rate.good").exists, "\(what): rating row before the reveal", file: file, line: line)
    XCTAssertTrue(el(app, "study.reveal").exists, "\(what): Show answer gone", file: file, line: line)
  }

  @MainActor
  private func assertRatings(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    for r in ["again", "good"] {
      XCTAssertTrue(el(app, "study.rate.\(r)").waitFor(timeout: 3), "study.rate.\(r) missing", file: file, line: line)
    }
  }

  /// No static text inside the map's frame.
  @MainActor
  private func assertNoTextOnMap(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.geo").frame
    var inside: [String] = []
    func walk(_ node: XCUIElementSnapshot) {
      if node.elementType == .staticText, !node.frame.isEmpty, map.intersects(node.frame) { inside.append(node.label) }
      node.children.forEach(walk)
    }
    if let root = try? app.snapshot() { walk(root) }
    XCTAssertTrue(inside.isEmpty, "\(what): texts on the map: \(inside)", file: file, line: line)
  }

  /// Spec 061 AC 5: the stage's frames (title when there is one, map, answer row), compared before / after a reveal.
  @MainActor
  private func stageFrames(_ app: XCUIApplication) -> [String: CGRect] {
    // The answer row: its top only (it is as wide as what it shows; its text fills in on reveal).
    let backElement = el(app, "study.back")
    let back = backElement.exists ? backElement.frame : .zero
    var result = ["map": el(app, "study.geo").frame]
    if el(app, "study.geo.name").exists {
      result["name"] = el(app, "study.geo.name").frame
      result["back top"] = CGRect(x: 0, y: back.minY, width: 0, height: 0)
    } else {
      // A name-it card (061 N3): "?", then the name as `study.back`, in the name row.
      // "?" and the name differ in width: the row's centre, top and height.
      let f = backElement.exists ? back : askedName(app).frame
      result["name row"] = CGRect(x: f.midX, y: f.minY, width: 0, height: f.height)
    }
    return result
  }

  private func assertSameFrames(_ before: [String: CGRect], _ after: [String: CGRect], _ what: String,
                                file: StaticString = #filePath, line: UInt = #line) {
    note("\(what): before \(before) after \(after)")
    XCTAssertEqual(Set(before.keys), Set(after.keys), "\(what): elements changed", file: file, line: line)
    for (key, a) in before {
      guard let b = after[key] else { continue }
      let same = abs(a.minX - b.minX) <= 0.5 && abs(a.minY - b.minY) <= 0.5 && abs(a.width - b.width) <= 0.5
        && abs(a.height - b.height) <= 0.5
      XCTAssertTrue(same, "\(what): \(key) moved \(a) → \(b)", file: file, line: line)
    }
  }

  /// Every element whose label, value or identifier holds `text`, as "<identifier>: <label>".
  @MainActor
  private func accessibilityTexts(_ app: XCUIApplication, containing text: String) -> [String] {
    var found: [String] = []
    func walk(_ node: XCUIElementSnapshot) {
      let value = node.value as? String ?? ""
      if node.label.contains(text) || value.contains(text) || node.identifier.contains(text) {
        found.append("\(node.identifier): \(node.label)")
      }
      node.children.forEach(walk)
    }
    if let root = try? app.snapshot() { walk(root) }
    return Array(Set(found)).sorted()
  }

  /// Labels of the elements drawn inside `frame` (non-empty, deduplicated, in tree order).
  @MainActor
  private func texts(_ app: XCUIApplication, in frame: CGRect) -> [String] {
    var found: [String] = []
    func walk(_ node: XCUIElementSnapshot) {
      if !node.label.isEmpty, !node.frame.isEmpty, frame.insetBy(dx: -1, dy: -1).contains(node.frame),
         !found.contains(node.label) { found.append(node.label) }
      node.children.forEach(walk)
    }
    if let root = try? app.snapshot() { walk(root) }
    return found
  }

  /// A name-it card's "?" in the name row (061 N3; it has no id of its own until it is the revealed `study.back`).
  @MainActor
  private func askedName(_ app: XCUIApplication) -> XCUIElement {
    el(app, "study.front").staticTexts.matching(NSPredicate(format: "label == %@", "?")).firstMatch
  }

  /// AC 19 as revised by 061 N3: the name as text in the name row (not on the map), as `study.back`.
  @MainActor
  private func waitForAnswerRow(_ app: XCUIApplication, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.geo").frame
    let text = app.staticTexts.matching(NSPredicate(format: "label == %@", name)).firstMatch
    XCTAssertTrue(text.waitFor(timeout: 5), "\(name): no text after the reveal", file: file, line: line)
    let back = el(app, "study.back")
    note("answer row: text \(text.frame), map \(map), study.back \(back.exists ? "\(back.frame)" : "missing")")
    // Spec 061 AC 3a (R1 N3): the name replaces "?" in the name row above the map.
    XCTAssertLessThan(text.frame.maxY, map.minY, "\(name): the answer text is not in the name row above the map",
                      file: file, line: line)
    assertMapCardFrame(app, map, "\(name) name-it revealed", file: file, line: line)
    assertNameRow(app, text.frame, map: map, badges: false, "\(name): name-it answer", file: file, line: line)
    XCTAssertTrue(back.exists, "AC 19: no study.back element (the answer row's identifier) on the revealed name card",
                  file: file, line: line)
    if back.exists {
      XCTAssertTrue(back.frame.insetBy(dx: -1, dy: -1).contains(text.frame), "\(name) not inside study.back", file: file, line: line)
    }
  }

  /// The place card's result line (`study.geo.result`, spec 056 #15–17) sits in the answer row under the map. AC 19
  /// names `study.back` for the name card only, so here it is logged, not asserted.
  @MainActor
  private func assertResultInBack(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let result = el(app, "study.geo.result"), back = el(app, "study.back"), map = el(app, "study.geo").frame
    note("result row: result \(result.frame), study.back \(back.exists ? "\(back.frame)" : "missing"), map \(map)")
    XCTAssertGreaterThan(result.frame.midY, map.maxY, "the result line is not under the map", file: file, line: line)
    // Spec 061 AC 1, 3: still on the shared stage once revealed; the answer row (`study.back`, AC 3's frame) 24 under
    // the map. The result text is centred in the row's reserved line (≈ 1 pt lower): logged.
    assertMapCardFrame(app, map, "place-it revealed", file: file, line: line)
    assertGap(map, back.frame, MapCardStage.answerGap, "map → answer row (revealed)", file: file, line: line)
    note("061 map → result text: \(result.frame.minY - map.maxY)")
  }

  @MainActor
  private func theme(_ appearance: XCUIDevice.Appearance) -> String {
    // Locally the simulator's appearance switch doesn't always reach a freshly launched app (docs/testing.md): force
    // both, so a pool simulator left in dark can't paint the light pass dark.
    appearance == .dark ? "dark" : "light"
  }

  /// The map frozen after the reveal: a pinch, a pan and a tap change neither the zoom nor the answer's place.
  @MainActor
  private func assertFrozen(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    let map = el(app, "study.geo"), answer = el(app, "study.geo.answer")
    let zoom = map.value as? String, frame = answer.frame
    map.pinch(withScale: 2.5, velocity: 2)
    tap(app, at: CGPoint(x: map.frame.midX + 70, y: map.frame.midY + 90))
    Thread.sleep(forTimeInterval: 0.8)
    XCTAssertEqual(map.value as? String, zoom, "\(what): the pinch zoomed the revealed map", file: file, line: line)
    XCTAssertTrue(abs(answer.frame.midX - frame.midX) <= 0.5 && abs(answer.frame.midY - frame.midY) <= 0.5,
                  "\(what): the revealed map moved: \(frame) → \(answer.frame)", file: file, line: line)
  }

  /// AC 16: the verdict text, the distance against our haversine of the pin, both marks inside the framing margins
  /// (44 pt left / right, 64 pt top / bottom), the zoom ≤ the start zoom, the screen let go.
  @MainActor
  private func assertVerdict(_ app: XCUIApplication, _ place: Place, expected: Double, prefix: String,
                             file: StaticString = #filePath, line: UInt = #line) {
    let result = el(app, "study.geo.result"), answer = el(app, "study.geo.answer"), pick = el(app, "study.geo.pick")
    XCTAssertTrue(result.waitFor(timeout: 5), "no study.geo.result", file: file, line: line)
    XCTAssertTrue(pick.waitFor(timeout: 3), "no study.geo.pick", file: file, line: line)
    XCTAssertEqual(answer.label, place.name, "answer label", file: file, line: line)
    XCTAssertEqual(pick.label, "Your pin", "pick label", file: file, line: line)
    assertResultInBack(app, file: file, line: line)
    assertRatings(app, file: file, line: line)
    Thread.sleep(forTimeInterval: 1.2)
    let text = result.label
    let shown = Double(text.replacingOccurrences(of: prefix, with: "").replacingOccurrences(of: " km away", with: "")
      .replacingOccurrences(of: ",", with: "")) ?? -1
    note("verdict \"\(text)\": shown \(shown) km, haversine of the pin \(String(format: "%.2f", expected)) km")
    XCTAssertTrue(text.hasPrefix(prefix) && text.hasSuffix(" km away"), "result text: \(text)", file: file, line: line)
    if prefix.isEmpty { XCTAssertFalse(text.hasPrefix("Close"), "far pin read Close: \(text)", file: file, line: line) }
    XCTAssertEqual(shown, expected, accuracy: 1.0, "shown distance vs haversine (whole km)", file: file, line: line)
    let map = el(app, "study.geo").frame, zoom = zoomPercent(app)
    let inner = map.insetBy(dx: 44 - 1, dy: 64 - 1)
    note("framed: map \(map), zoom \(zoom), answer \(answer.frame.center), pick \(pick.frame.center)")
    XCTAssertTrue(inner.contains(answer.frame.center), "answer outside the framing margins", file: file, line: line)
    XCTAssertTrue(inner.contains(pick.frame.center), "pick outside the framing margins", file: file, line: line)
    XCTAssertLessThanOrEqual(zoom, 100 / place.halfWidth + 0.5, "reveal zoomed in past the start", file: file, line: line)
    // The two marks are as far apart on screen as the pin was from the answer on the map (same zoom scale).
    let s = min(map.width, map.height) / 2, apart = hypot(answer.frame.midX - pick.frame.midX, answer.frame.midY - pick.frame.midY)
    let kmOnScreen = apart / (zoom / 100 * s) * Self.maps[place.map]!.kmPerUnit
    note("marks \(String(format: "%.1f", apart)) pt apart = \(String(format: "%.1f", kmOnScreen)) km on the map")
    XCTAssertEqual(kmOnScreen, expected, accuracy: max(2, expected * 0.03), "marks not at the pin and the answer",
                   file: file, line: line)
    assertNotHeld(app, paper: currentPaper(app), "revealed", file: file, line: line)
  }

  /// The paper of the current appearance (light / dark).
  @MainActor
  private func currentPaper(_ app: XCUIApplication) -> RGB {
    XCUIDevice.shared.appearance == .dark ? Palette.dark.background : Palette.light.background
  }

  /// AC 13: `study.geo.pin` centred on the tap (2 pt).
  @MainActor
  private func assertPin(_ app: XCUIApplication, at p: CGPoint, _ what: String,
                         file: StaticString = #filePath, line: UInt = #line) {
    let pin = el(app, "study.geo.pin")
    XCTAssertTrue(poll(timeout: 3) { pin.exists && abs(pin.frame.midX - p.x) <= 2 && abs(pin.frame.midY - p.y) <= 2 },
                  "\(what): study.geo.pin \(pin.exists ? "\(pin.frame.center)" : "missing"), tap at \(p)",
                  file: file, line: line)
  }

  /// Where a pin dropped by a tap at `tap` sits once the held screen (scale 0.963) re-anchors from `anchor` to it.
  private func reanchored(_ anchor: CGPoint, _ tap: CGPoint) -> CGPoint {
    CGPoint(x: anchor.x + (tap.x - anchor.x) / 0.963, y: anchor.y + (tap.y - anchor.y) / 0.963)
  }

  /// The haversine (R = 6371.0088 km) between the pin, unprojected from its screen point at the start view, and the place.
  @MainActor
  private func expectedKm(_ app: XCUIApplication, _ place: Place, pin: CGPoint) -> Double {
    let f = el(app, "study.geo").frame, s = min(f.width, f.height) / 2, z = 1 / place.halfWidth, map = Self.maps[place.map]!
    let unit = CGPoint(x: place.start.x + (pin.x - f.midX) / (z * s), y: place.start.y + (pin.y - f.midY) / (z * s))
    let (lat, lon) = map.unproject(unit)
    let r = 6371.0088, rad = Double.pi / 180
    let dLat = (lat - place.lat) * rad, dLon = (lon - place.lon) * rad
    let a = pow(sin(dLat / 2), 2) + cos(place.lat * rad) * cos(lat * rad) * pow(sin(dLon / 2), 2)
    return 2 * r * asin(min(1, sqrt(a)))
  }

  /// The screen point `northKm` north of the place, at the card's start view.
  @MainActor
  private func offset(_ app: XCUIApplication, _ place: Place, northKm: Double) -> CGPoint {
    let p = point(app, place), f = el(app, "study.geo").frame, s = min(f.width, f.height) / 2
    return CGPoint(x: p.x, y: p.y - northKm / Self.maps[place.map]!.kmPerUnit / place.halfWidth * s)
  }

  /// The place's point at the card's start view.
  @MainActor
  private func point(_ app: XCUIApplication, _ place: Place) -> CGPoint {
    let f = el(app, "study.geo").frame, s = min(f.width, f.height) / 2, z = 1 / place.halfWidth
    let p = Self.maps[place.map]!.project(lat: place.lat, lon: place.lon)
    return CGPoint(x: f.midX + (p.x - place.start.x) * z * s, y: f.midY + (p.y - place.start.y) * z * s)
  }

  /// The zoom in percent, from `study.geo`'s value ("Zoom 299%").
  @MainActor
  private func zoomPercent(_ app: XCUIApplication) -> Double {
    let raw = el(app, "study.geo").value as? String ?? ""
    return Double(raw.replacingOccurrences(of: "Zoom ", with: "").replacingOccurrences(of: "%", with: "")) ?? -1
  }

  @MainActor
  private func centre(_ app: XCUIApplication) -> CGPoint { el(app, "study.geo").frame.center }

  @MainActor
  private func cornerColors(_ app: XCUIApplication) -> String {
    let probe = ColorProbe(screenOf: app)
    return screenCorners(app).map { "\($0.0) \(probe.color(at: $0.1))" }.joined(separator: ", ")
  }

  @MainActor
  private func tapPoint(_ app: XCUIApplication, _ p: CGPoint) -> XCUICoordinate {
    app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y))
  }

  @MainActor
  private func tap(_ app: XCUIApplication, at p: CGPoint) { tapPoint(app, p).tap() }

  /// A pan that ends at rest: the 0.5 s hold before the lift leaves the scroll view no velocity, so it doesn't fling
  /// (with 0.1 s a loaded CI runner lifted with velocity left and the map decelerated ~3x the drag).
  @MainActor
  private func drag(_ app: XCUIApplication, from p: CGPoint, by d: CGVector) {
    let start = tapPoint(app, p)
    start.press(forDuration: 0.05, thenDragTo: start.withOffset(d), withVelocity: .slow, thenHoldForDuration: 0.5)
  }

  @MainActor
  private func edgeSwipe(_ app: XCUIApplication, from: Double, to: Double) {
    let window = app.windows.firstMatch.frame
    let origin = app.coordinate(withNormalizedOffset: .zero)
    let start = origin.withOffset(CGVector(dx: from == 0 ? 0 : window.width * from - 1, dy: window.midY))
    start.press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: window.width * to, dy: window.midY)))
  }

  /// Closes a menu or the quick report with a tap above it (the card's top).
  @MainActor
  private func dismissOverlay(_ app: XCUIApplication, _ element: XCUIElement) {
    app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
    waitForAbsence(element, "overlay still shown after a tap above it")
    Thread.sleep(forTimeInterval: 0.6)
  }

  @MainActor
  private func openDeck(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let button = el(app, "study.deck")
    XCTAssertTrue(button.waitFor(timeout: 10), "study.deck missing", file: file, line: line)
    button.tap()
    waitForDeckTitle(app, file: file, line: line)
  }

  /// A scope segment, by label (spec 045: segments expose no identifier).
  @MainActor
  private func segment(_ app: XCUIApplication, _ title: String) -> XCUIElement {
    app.segmentedControls.matching(identifier: "scopeBar").firstMatch.buttons
      .matching(NSPredicate(format: "label == %@", title)).firstMatch
  }

  @MainActor
  private func dismissKeyboardIfShown(_ app: XCUIApplication) {
    let keyboard = app.keyboards.firstMatch
    guard keyboard.exists else { return }
    let window = app.windows.firstMatch, height = window.frame.height
    let startY = keyboard.frame.minY - 120, endY = max(startY - 200, height * 0.25)
    let point = { (y: CGFloat) in window.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: y / height)) }
    point(startY).press(forDuration: 0.05, thenDragTo: point(endY))
    _ = poll(timeout: 3) { !app.keyboards.firstMatch.exists }
  }

  /// Deck row note ids (uppercased), top to bottom.
  @MainActor
  private func rowIDs(_ app: XCUIApplication) -> [String] {
    guard let root = try? app.snapshot() else { return [] }
    var rows: [(String, CGFloat)] = []
    func walk(_ node: XCUIElementSnapshot) {
      let id = node.identifier
      if id.hasPrefix("deck.row."), id.dropFirst("deck.row.".count).count == 36, !node.frame.isEmpty,
         !rows.contains(where: { $0.0 == id }) {
        rows.append((id, node.frame.minY))
      }
      node.children.forEach(walk)
    }
    walk(root)
    return rows.sorted { $0.1 < $1.1 }.map { String($0.0.dropFirst("deck.row.".count)).uppercased() }
  }

  private func assertNear(_ frame: CGRect, _ p: CGPoint, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(abs(frame.midX - p.x) <= 2 && abs(frame.midY - p.y) <= 2,
                  "\(what): \(frame.center) vs \(p)", file: file, line: line)
  }

  private func note(_ line: String) {
    print(line)
    XCTContext.runActivity(named: line) { _ in }
  }
}

private extension CGRect {
  var center: CGPoint { CGPoint(x: midX, y: midY) }
}
