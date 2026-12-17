import XCTest

/// Specs 007 and 024: the Home Screen widget, validated through its debug gallery (`LA_CARTE_SCREEN=widget`, 007 #23,
/// 024 #17). Widgets aren't reachable from XCUITest; the gallery renders `DeckWidgetView` from the spec 024 scenario
/// fixtures, in small (170 × 170) and medium (364 × 170) tiles. Each tile has its own id; the snapshots are the review
/// (no VoiceOver checks for now, docs/testing.md).
final class WidgetUITests: XCTestCase {
  /// Spec 004 #4 tokens (Support.swift `Palette`): tile = `background`, gallery wallpaper = `surface`.
  static let palettes: [String: Palette] = ["light": .light, "dark": .dark, "forest": .forest]
  static let appearances: [XCUIDevice.Appearance] = [.light, .dark]

  /// Spec 024 Scenarios table ids, then spec 047's ladder scenarios (gallery order).
  static let scenarios = ["zero", "three", "nine", "freezes", "broken", "lone", "sixty", "sixtyFrozen", "twoHundred",
                          "eightHundred", "atRisk", "report", "newStep"]

  /// Spec 047 #2, #9: each scenario's status line = Study's counter (decision 2 rows a–c). The tile is one element
  /// whose label ends with the status line, lowercased (spec 024), so the label is the probe for the drawn words.
  static let statusLines: [(id: String, status: String)] = [
    ("zero", "no cards yet"), ("three", "all caught up"), ("nine", "8 to review"), ("sixty", "3 to review"),
    ("twoHundred", "12 to review"), ("eightHundred", "4 to review"), ("atRisk", "8 at risk"),
    ("report", "8 to review"), ("newStep", "6 new"),
  ]

  /// Tile id suffix, snapshot name, width (spec 024 "Accessibility identifiers" and "Screenshots"): small tiles in a
  /// 2-column grid, then `unavailable` and `signedOut` (spec 030c), then the medium tiles.
  static let tiles: [(id: String, shot: String, width: CGFloat)] =
    scenarios.map { ("small.\($0)", "widget-small-\($0)", 170) }
      + [("unavailable", "widget-unavailable", 170), ("signedOut", "widget-signed-out", 170)]
      + scenarios.map { ("medium.\($0)", "widget-medium-\($0)", 364) }

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - 024 #17 (007 #23) gallery in light and dark (system theme follows the device)

  @MainActor
  func testWidget_galleryAllStates() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock, screen: "widget")
      assertGallery(app, palette: appearance == .dark ? "dark" : "light", context: "\(appearance)")
      snapshot("widget-gallery", appearance: appearance)
      snapshotTiles(app, suffix: appearance == .dark ? "dark" : "light")
      app.terminate()
    }
  }

  // MARK: - 047 #9/#10 the status line is Study's counter, small and medium

  @MainActor
  func testWidget_galleryLadderStatus() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock, screen: "widget")
    waitForLabel(el(app, "widgetGallery.title"), "Widget")
    for family in ["small", "medium"] {
      for (id, status) in Self.statusLines {
        let tile = el(app, "widgetGallery.tile.\(family).\(id)")
        scrollFullyIntoView(app, tile)
        XCTAssertTrue(tile.waitFor(timeout: 5), "tile \(family).\(id) missing")
        XCTAssertTrue(tile.label.hasSuffix(", \(status)") || tile.label == status,
                      "\(family).\(id): label \"\(tile.label)\", expected status \"\(status)\"")
      }
    }
    app.terminate()
  }

  // MARK: - #22/#23 forest via `-theme forest` (one test per device appearance: both in one took 502 s on a fast
  // CI runner and went over the 600 s allowance on a slower one, run 49973067050)

  @MainActor
  func testWidget_galleryForest() {
    galleryForest(device: .light)
  }

  @MainActor
  func testWidget_galleryForestDarkDevice() {
    galleryForest(device: .dark)
  }

  @MainActor
  private func galleryForest(device appearance: XCUIDevice.Appearance) {
    XCUIDevice.shared.appearance = appearance
    let app = launch(api: .mock, screen: "widget", theme: "forest")
    assertGallery(app, palette: "forest", context: "-theme forest, device \(appearance)")
    snapshot("widget-gallery-forest", appearance: appearance)
    if appearance == .light { snapshotTiles(app, suffix: "forest") }
    app.terminate()
  }

  // MARK: - #22/#23 forced light/dark win over the device (split from the forest test: one test was > 10 min on CI)

  @MainActor
  func testWidget_galleryForcedThemes() {
    // Forced themes against the opposite device appearance.
    for (theme, device) in [("light", XCUIDevice.Appearance.dark), ("dark", .light)] {
      XCUIDevice.shared.appearance = device
      let app = launch(api: .mock, screen: "widget", theme: theme)
      assertGallery(app, palette: theme, context: "-theme \(theme), device \(device)")
      snapshot("widget-gallery-forced-\(theme)", appearance: device)
      // Spec 024 dark tiles from the forced theme too, so they don't depend on the device appearance.
      if theme == "dark" { snapshotTiles(app, suffix: "forced-dark") }
      app.terminate()
    }
  }

  // MARK: - #22 theme picked in Settings (stored in the App Group suite) reaches the widget view

  /// The theme picked in Settings is what the widget reads (App Group `theme` key, #11/#22): pick Forest, relaunch
  /// on the gallery with no `-theme` argument → forest tiles; then back to System.
  @MainActor
  func testWidget_storedThemeFromSettings() {
    addTeardownBlock { @MainActor [self] in pickTheme("system") }
    XCUIDevice.shared.appearance = .light
    pickTheme("forest")
    let app = launch(api: .mock, screen: "widget", theme: nil)
    assertGallery(app, palette: "forest", context: "stored forest, no launch argument")
    snapshot("widget-gallery-stored-forest", appearance: .light)
    app.terminate()
  }

  // MARK: - Helpers

  /// Title, every tile (small 170 × 170, medium 364 × 170), tile background = `background`, wallpaper = `surface`
  /// for the palette.
  @MainActor
  private func assertGallery(_ app: XCUIApplication, palette name: String, context: String,
                             file: StaticString = #filePath, line: UInt = #line) {
    let title = el(app, "widgetGallery.title")
    waitForLabel(title, "Widget", file: file, line: line)
    let palette = Self.palettes[name]!
    for tile in Self.tiles {
      let e = el(app, "widgetGallery.tile.\(tile.id)")
      scrollFullyIntoView(app, e)
      XCTAssertTrue(e.waitFor(timeout: 5), "[\(context)] tile \(tile.id) missing", file: file, line: line)
      let f = e.frame  // one query: each one is an accessibility snapshot (≈ 1 s on CI)
      XCTAssertEqual(f.width, tile.width, accuracy: 0.5, "[\(context)] \(tile.id) width", file: file, line: line)
      XCTAssertEqual(f.height, 170, accuracy: 0.5, "[\(context)] \(tile.id) height", file: file, line: line)
      // The top-right corner (inside the 22 pt radius) and the right content margin are empty background in every
      // state (the status line and the grid are leading / trailing on the 16 pt margin); just outside is wallpaper.
      waitForColors(app, [
        ("\(tile.id) tile top-right", CGPoint(x: f.maxX - 10, y: f.minY + 10), palette.background),
        ("\(tile.id) tile right margin", CGPoint(x: f.maxX - 6, y: f.midY), palette.background),
        ("wallpaper right of \(tile.id)", CGPoint(x: f.maxX + 3, y: f.midY), palette.surface),
      ], context: context, file: file, line: line)
    }
    // Return to the top for the full-gallery screenshot.
    scrollBackIntoView(app, title, maxSwipes: 20)
  }

  /// Scrolls until the whole tile is on screen (a hittable tile can still be cut by the bottom edge). Tiles are
  /// visited in gallery order, so the next one is on screen or below; but on CI an accessibility snapshot can time
  /// out (≈ 30 s, the app on screen and idle), which reads as "not hittable": the downward drags then push an
  /// on-screen tile out of the lazy grid for good (run 47685182373). So a tile still missing is searched back up.
  @MainActor
  private func scrollFullyIntoView(_ app: XCUIApplication, _ tile: XCUIElement) {
    scrollIntoView(app, tile)
    if !tile.exists { scrollBackIntoView(app, tile, maxSwipes: 10) }
    let window = app.windows.firstMatch
    let bottom = window.frame.maxY - 40
    var drags = 0
    while tile.exists, tile.frame.maxY > bottom, drags < 6 {
      window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
      drags += 1
    }
  }

  /// One cropped screenshot per tile: `<shot>-<suffix>` (e.g. `widget-small-nine-light`, `widget-medium-zero-forest`).
  @MainActor
  private func snapshotTiles(_ app: XCUIApplication, suffix: String) {
    for tile in Self.tiles {
      let e = el(app, "widgetGallery.tile.\(tile.id)")
      scrollFullyIntoView(app, e)
      attach(e.screenshot(), "\(tile.shot)-\(suffix)")
    }
  }

  @MainActor
  private func attach(_ shot: XCUIScreenshot, _ name: String) {
    let attachment = XCTAttachment(screenshot: shot)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  /// Picks `theme` in Settings → Appearance (stored value, no launch argument) and quits.
  @MainActor
  private func pickTheme(_ theme: String) {
    let app = launch(api: .mock, theme: nil)
    let deck = el(app, "study.deck")
    XCTAssertTrue(deck.waitFor(timeout: 10), "study.deck missing")
    deck.tap()
    let gear = el(app, "deck.settings")
    XCTAssertTrue(gear.waitFor(timeout: 5), "deck.settings missing")
    gear.tap()
    waitForSheet(app, "Settings")
    let button = themeSegment(app, theme.capitalized)
    XCTAssertTrue(button.waitFor(timeout: 5), "theme segment \(theme.capitalized) missing")
    button.tap()
    XCTAssertTrue(poll(timeout: 3) { button.isSelected }, "\(theme) not selected")
    app.terminate()
  }
}
