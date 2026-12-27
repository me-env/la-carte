import XCTest

/// Spec 004: themes (System / Light / Dark / Forest), picked in Settings → Appearance, stored under `theme`,
/// `-theme <value>` launch argument.
///
/// The stored theme survives between test launches. Every test that taps the picker launches with `theme: nil`
/// (so the argument domain doesn't mask the picker), ends on System, and registers `resetThemeOnTeardown()`,
/// which puts the stored value back to System when the test fails. Other suites launch with `-theme system` (see `launch`).
final class ThemeUITests: XCTestCase {
  static let themes = ["system", "light", "dark", "forest"]
  static let mockIDs = (1...3).map { "00000000-0000-0000-0000-00000000000\($0)" }
  static let fixtures: [(front: String, back: String)] = [
    ("serendipity", "finding something good without looking for it"),
    ("la carte", "the menu — and the map"),
    ("ephemeral", "lasting a very short time"),
  ]

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: - #1 picker

  /// #1 / 009b #4: "Appearance" section with a native segmented picker, four equal-width segments in one row
  /// (System, Light, Dark, Forest); System is selected by default (stored value = System, reset by every theme
  /// test). Segment colors are the system's (009b), only the sheet background is checked here.
  @MainActor
  func testSettings_appearancePicker() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock, theme: nil)
    openDeck(app)
    openSettings(app)
    let buttons = Self.themes.map { themeButton(app, $0) }
    for (theme, b) in zip(Self.themes, buttons) {
      XCTAssertTrue(b.waitFor(timeout: 5), "theme segment \(theme) missing")
      XCTAssertTrue(b.isHittable, "theme segment \(theme) not hittable")
      XCTAssertEqual(b.label, theme.capitalized, "theme segment \(theme) label")
    }
    assertSelected(app, "system")
    // One row, equal widths, in order, under the server section.
    let frames = buttons.map(\.frame)
    for f in frames.dropFirst() {
      XCTAssertEqual(f.minY, frames[0].minY, accuracy: 0.5, "options not on one row: \(frames)")
      XCTAssertEqual(f.width, frames[0].width, accuracy: 1, "options not equal width: \(frames)")
    }
    for (a, b) in zip(frames, frames.dropFirst()) {
      XCTAssertLessThanOrEqual(a.maxX, b.minX + 0.5, "options out of order / overlapping: \(frames)")
    }
    XCTAssertGreaterThanOrEqual(frames[0].minY, el(app, "settings.signOut").frame.maxY - 1,
                                "Appearance not below the Account section")
    waitForColors(app, [
      ("sheet background left of the options", CGPoint(x: 3, y: frames[0].midY), Palette.light.background),
    ])
    snapshot("settings-appearance", appearance: .light)
  }

  // MARK: - #2 live switch, #3 forced schemes

  /// #2: tapping an option re-renders at once: the open Settings sheet, the Deck sheet under it, Study once closed.
  /// Forest, then Dark, then Light (device light) and back to System, checked by pixels at every step.
  @MainActor
  func testTheme_switchLiveAcrossSheets() {
    continueAfterFailure = true  // keep going so every stuck sheet/screen is captured
    resetThemeOnTeardown()
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock, theme: nil)
    openDeck(app)
    openSettings(app)

    for (theme, palette) in [("forest", Palette.forest), ("dark", .dark), ("light", .light)] {
      themeButton(app, theme).tap()
      assertSelected(app, theme)
      assertSettingsColors(app, palette, "\(theme) tapped: settings sheet")
      snapshot("settings-switched-\(theme)", appearance: .light)
      // Deck sheet that was under Settings: already themed when Settings closes (no reload needed).
      closeSettings(app)
      assertDeckColors(app, palette, "\(theme) tapped: deck sheet under settings")
      snapshot("deck-switched-\(theme)", appearance: .light)
      closeDeck(app)
      assertStudyColors(app, palette, "\(theme) tapped: study after closing the sheets")
      assertStatusBar(app, darkScheme: theme != "light", "\(theme) tapped")
      snapshot("study-switched-\(theme)", appearance: .light)
      openDeck(app)
      openSettings(app)
    }
    // Back to System with the device light → light palette.
    themeButton(app, "system").tap()
    assertSelected(app, "system")
    assertSettingsColors(app, .light, "back to system (device light)")
    snapshot("settings-switched-system", appearance: .light)
  }

  /// #3: device dark + Light → light palette, dark status bar text, light keyboard; device light + Dark → dark.
  /// Going back to System follows the device again; with System chosen, flipping the device appearance while the
  /// app runs re-themes it; with Light chosen, flipping it changes nothing.
  @MainActor
  func testTheme_forcedSchemesAndBackToSystem() {
    continueAfterFailure = true  // keep going so every stuck sheet/screen is captured
    resetThemeOnTeardown()
    for (device, forced) in [(XCUIDevice.Appearance.dark, "light"), (.light, "dark")] {
      XCUIDevice.shared.appearance = device
      let devicePalette: Palette = device == .dark ? .dark : .light
      let forcedPalette: Palette = forced == "dark" ? .dark : .light
      let app = launch(api: .mock, theme: nil)
      waitForLabel(el(app, "study.front"), Self.fixtures[0].front)
      assertStudyColors(app, devicePalette, "System on a \(device == .dark ? "dark" : "light") device")

      openDeck(app)
      openSettings(app)
      themeButton(app, forced).tap()
      assertSelected(app, forced)
      assertSettingsColors(app, forcedPalette, "\(forced) on the other device appearance")
      // Keyboard follows the forced scheme (#3): Settings has no text field since 030c, so the new-card editor.
      closeSettings(app)
      assertKeyboardInNewCard(app, dark: forced == "dark", "\(forced) forced", shot: "settings-forced-\(forced)-keyboard",
                              appearance: device)
      closeDeck(app)
      assertStudyColors(app, forcedPalette, "study, \(forced) forced")
      assertStatusBar(app, darkScheme: forced == "dark", "\(forced) forced")
      snapshot("study-forced-\(forced)", appearance: device)

      // Flip the device while forced: nothing changes.
      XCUIDevice.shared.appearance = device == .dark ? .light : .dark
      Thread.sleep(forTimeInterval: 1)  // negative check: give a wrong re-theme time to happen
      assertStudyColors(app, forcedPalette, "\(forced) forced after flipping the device")
      XCUIDevice.shared.appearance = device

      // Back to System → follows the device again, immediately.
      openDeck(app)
      openSettings(app)
      themeButton(app, "system").tap()
      assertSelected(app, "system")
      assertSettingsColors(app, devicePalette, "back to system after \(forced)")
      snapshot("settings-reopened-back-to-system-after-\(forced)", appearance: device)  // round 1 bug 1, repro D
      closeSettings(app)
      closeDeck(app)
      assertStudyColors(app, devicePalette, "study back on system after \(forced)")
      assertStatusBar(app, darkScheme: device == .dark, "back to system after \(forced)")
      snapshot("study-back-to-system-after-\(forced)", appearance: device)

      // System follows a live device change.
      let other: XCUIDevice.Appearance = device == .dark ? .light : .dark
      XCUIDevice.shared.appearance = other
      assertStudyColors(app, other == .dark ? .dark : .light, "system after the device switched appearance")
      XCUIDevice.shared.appearance = device
      app.terminate()
    }
  }

  /// #2 + #3, without relaunching: device light → Dark then System; device dark → Light then System. The open
  /// Settings sheet and the Deck sheet behind it (Settings swiped down) must both go back to the device appearance,
  /// not stay stuck on the forced scheme.
  @MainActor
  func testTheme_backToSystemInOpenSheets() {
    continueAfterFailure = true  // keep going so every stuck sheet/screen is captured
    resetThemeOnTeardown()
    for (device, forced) in [(XCUIDevice.Appearance.light, "dark"), (.dark, "light")] {
      XCUIDevice.shared.appearance = device
      let devicePalette: Palette = device == .dark ? .dark : .light
      let forcedPalette: Palette = forced == "dark" ? .dark : .light
      let app = launch(api: .mock, theme: nil)
      openDeck(app)
      openSettings(app)
      themeButton(app, forced).tap()
      assertSelected(app, forced)
      assertSettingsColors(app, forcedPalette, "\(forced) tapped in the open sheet")
      themeButton(app, "system").tap()
      assertSelected(app, "system")
      assertSettingsColors(app, devicePalette, "system after \(forced), settings still open")
      snapshot("settings-back-to-system-after-\(forced)", appearance: device)
      swipeSheetDown(app, from: sheetBar(app, "Settings"))
      waitForAbsence(sheetBar(app, "Settings"), "settings still open after swiping down")
      assertDeckColors(app, devicePalette, "deck behind settings, system after \(forced)")
      snapshot("deck-back-to-system-after-\(forced)", appearance: device)
      closeDeck(app)
      assertStudyColors(app, devicePalette, "study, system after \(forced)")
      app.terminate()
    }
  }

  /// #3 + #4: Forest picked from Settings on a light device forces a dark scheme (status bar, keyboard).
  @MainActor
  func testTheme_forestFromPickerForcesDarkScheme() {
    resetThemeOnTeardown()
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock, theme: nil)
    openDeck(app)
    openSettings(app)
    themeButton(app, "forest").tap()
    assertSelected(app, "forest")
    assertSettingsColors(app, .forest, "forest from the picker")
    closeSettings(app)
    assertKeyboardInNewCard(app, dark: true, "forest from the picker", shot: "settings-forest-keyboard",
                            appearance: .light)
    closeDeck(app)
    assertStudyColors(app, .forest, "study, forest from the picker")
    assertStatusBar(app, darkScheme: true, "forest from the picker")
    openDeck(app)
    openSettings(app)
    themeButton(app, "system").tap()
    assertSelected(app, "system")
  }

  // #5 persistence across a relaunch: SettingsUITests.testSettings_persistAcrossRelaunch (with the Keychain token).

  // MARK: - #4 + #6 forest on every screen via `-theme forest`

  /// #6: `-theme forest` starts in forest. #4: forest palette on Study (front, revealed, caught up), Deck, Editor
  /// (keyboard dark), Settings (Forest selected), on a light device (forest must win over it). The argument doesn't persist.
  @MainActor
  func testTheme_forestEveryScreen() {
    XCUIDevice.shared.appearance = .light
    var app = launch(api: .mock, theme: "forest")
    let p = Palette.forest

    // Study front.
    waitForLabel(el(app, "study.front"), Self.fixtures[0].front)
    assertStudyColors(app, p, "study front")
    assertStatusBar(app, darkScheme: true, "-theme forest")
    // Card text is inside a ScrollView, which unit renders can't draw; `study.remaining`: ScreenColorTests.
    assertTextColor(app, "study.front", p.ink, background: p.background)
    snapshot("study-forest", appearance: .light)

    // Revealed.
    el(app, "study.card").tap()
    XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5), "ratings missing after reveal")
    Thread.sleep(forTimeInterval: 0.5)  // the back fades in over 0.25 s
    // Spec 017 #17 (a): on reveal the question recedes to `recededInk` (forest #83938A, the same value as forest
    // `secondaryInk`) and the answer is `ink`, on every card.
    assertTextColor(app, "study.front", p.secondaryInk, background: p.background)
    assertTextColor(app, "study.back", p.ink, background: p.background)
    snapshot("study-revealed-forest", appearance: .light)

    // Deck.
    openDeck(app)
    assertDeckColors(app, p, "deck")
    snapshot("deck-forest", appearance: .light)

    // Editor (edit), then new card with the keyboard up.
    deckRow(app, Self.mockIDs[2]).tap()
    waitForSheet(app, "Edit card")
    assertEditorColors(app, p, "editor (edit)")
    snapshot("editor-forest", appearance: .light)
    el(app, "editor.close").tap()
    waitForAbsence(editorBar(app))
    el(app, "deck.add").tap()
    waitForSheet(app, "New card")
    assertKeyboard(app, dark: true, "-theme forest, new card")
    snapshot("editor-new-forest", appearance: .light)
    el(app, "editor.close").tap()
    waitForAbsence(editorBar(app))

    // Settings: Forest is the selected option.
    openSettings(app)
    assertSelected(app, "forest")
    assertSettingsColors(app, p, "settings")
    snapshot("settings-forest", appearance: .light)
    closeSettings(app)
    closeDeck(app)

    // Caught up.
    for card in Self.fixtures.dropFirst() {
      if el(app, "study.rate.good").exists { el(app, "study.rate.good").tap() }
      waitForLabel(el(app, "study.front"), card.front)
      el(app, "study.reveal").tap()
      XCTAssertTrue(el(app, "study.rate.good").waitFor(timeout: 5))
    }
    el(app, "study.rate.good").tap()
    waitForLabel(el(app, "study.message"), "All caught up")
    // The label is in the tree as soon as the phase changes; the screen fades in over Theme.Motion.standard (0.25 s).
    Thread.sleep(forTimeInterval: 0.5)
    assertTextColor(app, "study.message", p.ink, background: p.background)
    snapshot("study-caught-up-forest", appearance: .light)
    app.terminate()

    // The argument is not written to the stored value: a plain relaunch is back on System.
    app = launch(api: .mock, theme: nil)
    waitForLabel(el(app, "study.front"), Self.fixtures[0].front)
    assertStudyColors(app, .light, "relaunch without -theme")
  }

  /// #6 + gallery: `LA_CARTE_SCREEN=design-system` with `-theme forest` renders the gallery in forest.
  @MainActor
  func testDesignSystem_forest() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock, screen: "design-system", theme: "forest")
    let button = app.buttons["gallery.button.plus"]
    XCTAssertTrue(button.waitFor(timeout: 5), "gallery missing")
    scrollIntoView(app, button)
    // Gallery colours per theme × scheme: ScreenColorTests.gallery. Here only what needs the device.
    assertStatusBar(app, darkScheme: true, "gallery -theme forest")
    snapshot("design-system-forest", appearance: .light)
  }

  // MARK: - live API (scripts/e2e.sh)

  /// Forest against the real API: study and the seeded deck render on the forest palette. Read-only.
  @MainActor
  func testTheme_forestDeck_liveAPI() throws {
    guard let url = ProcessInfo.processInfo.environment["LA_CARTE_API_URL"], !url.isEmpty else {
      throw XCTSkip("LA_CARTE_API_URL not set — run scripts/e2e.sh")
    }
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url), theme: "forest")
    XCTAssertTrue(el(app, "study.deck").waitFor(timeout: 15))
    assertStudyColors(app, .forest, "live study")
    snapshot("study-live-forest", appearance: .light)
    openDeck(app)
    let anyRow = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'deck.row.'"))
      .firstMatch
    XCTAssertTrue(anyRow.waitFor(timeout: 10), "no seeded rows in the live deck")
    assertDeckColors(app, .forest, "live deck")
    snapshot("deck-live-forest", appearance: .light)
  }

  // MARK: - Helpers

  /// Puts the stored theme back to System if the test failed. A passing test ends on System itself (tapped in its
  /// open Settings sheet), which saves a relaunch per test.
  @MainActor
  private func resetThemeOnTeardown() {
    addTeardownBlock { @MainActor [self] in
      guard testRun?.hasSucceeded == false else { return }
      XCUIDevice.shared.appearance = .light
      let app = launch(api: .mock, theme: nil)
      openDeck(app)
      openSettings(app)
      themeButton(app, "system").tap()
      assertSelected(app, "system")
      app.terminate()
    }
  }

  @MainActor
  private func themeButton(_ app: XCUIApplication, _ theme: String) -> XCUIElement {
    themeSegment(app, theme.capitalized)  // spec 009b: segments picked by label
  }

  @MainActor
  private func deckRow(_ app: XCUIApplication, _ id: String) -> XCUIElement { el(app, "deck.row.\(id.uppercased())") }

  /// Exactly `theme` carries the selected trait.
  @MainActor
  private func assertSelected(_ app: XCUIApplication, _ theme: String, file: StaticString = #filePath, line: UInt = #line) {
    let deadline = Date().addingTimeInterval(3)
    func state() -> [String] { Self.themes.filter { themeButton(app, $0).isSelected } }
    while state() != [theme], Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
    XCTAssertEqual(state(), [theme], "selected theme options", file: file, line: line)
  }

  @MainActor
  private func openDeck(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let button = el(app, "study.deck")
    XCTAssertTrue(button.waitFor(timeout: 10), "study.deck missing", file: file, line: line)
    button.tap()
    waitForDeckTitle(app, file: file, line: line)
  }

  @MainActor
  private func closeDeck(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    swipeSheetDown(app, from: deckTitle(app))
    waitForAbsence(deckTitle(app), "deck still open", file: file, line: line)
  }

  @MainActor
  private func openSettings(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let gear = el(app, "deck.settings")
    XCTAssertTrue(gear.waitFor(timeout: 5), "deck.settings missing", file: file, line: line)
    gear.tap()
    waitForSheet(app, "Settings", file: file, line: line)
  }

  @MainActor
  private func closeSettings(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    el(app, "settings.close").tap()
    waitForAbsence(sheetBar(app, "Settings"), "settings still open", file: file, line: line)
  }

  @MainActor
  /// From the deck: `deck.add` opens the new-card editor with the keyboard up; checks its scheme, then closes it.
  private func assertKeyboardInNewCard(_ app: XCUIApplication, dark: Bool, _ context: String, shot: String,
                                       appearance: XCUIDevice.Appearance) {
    el(app, "deck.add").tap()
    waitForSheet(app, "New card")
    XCTAssertTrue(app.keyboards.firstMatch.waitFor(timeout: 5), "no keyboard in the new-card editor")
    assertKeyboard(app, dark: dark, context)
    snapshot(shot, appearance: appearance)
    el(app, "editor.close").tap()
    waitForAbsence(editorBar(app))
  }

  @MainActor
  private func assertStudyColors(_ app: XCUIApplication, _ p: Palette, _ context: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
    let deck = el(app, "study.deck")
    XCTAssertTrue(deck.waitFor(timeout: 10), "study.deck missing", file: file, line: line)
    let window = app.windows.firstMatch.frame  // study.deck is system glass (not pixel-checked), like the toolbars
    waitForColors(app, [
      ("study background top-left (status bar area)", CGPoint(x: 3, y: 3), p.background),
      ("study background left edge", CGPoint(x: 3, y: window.midY), p.background),
      ("study background right edge", CGPoint(x: window.maxX - 3, y: window.height * 0.35), p.background),
      ("study background bottom-left", CGPoint(x: 8, y: window.maxY - 8), p.background),
    ], context: context, file: file, line: line)
  }

  @MainActor
  private func assertDeckColors(_ app: XCUIApplication, _ p: Palette, _ context: String,
                                file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    // Spec 009a: large navigation title + system search field and glass toolbar buttons (system materials).
    let title = deckTitleText(app).frame
    let firstRow = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'deck.row.'"))
      .firstMatch
    XCTAssertTrue(firstRow.waitFor(timeout: 10), "no deck rows", file: file, line: line)
    let r = firstRow.frame
    waitForColors(app, [
      ("deck background left of the title", CGPoint(x: 4, y: title.midY), p.background),
      ("deck background near the bottom edge", CGPoint(x: window.midX, y: window.maxY - 4), p.background),
      ("deck background left of a row", CGPoint(x: r.minX / 2, y: r.midY), p.background),
      ("deck row fill", CGPoint(x: r.minX + 6, y: r.midY), p.surface),
    ], context: context, file: file, line: line)
  }

  @MainActor
  private func assertEditorColors(_ app: XCUIApplication, _ p: Palette, _ context: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    // 009b #1: native nav bar over Theme.background; toolbar buttons are system glass (not pixel-checked).
    let bar = editorBar(app).frame, close = el(app, "editor.close").frame, front = el(app, "editor.front").frame
    waitForColors(app, [
      ("editor background at the bar's leading edge", CGPoint(x: 4, y: bar.midY), p.background),
      ("editor background between close and title", CGPoint(x: (close.maxX + window.midX) / 2 - 20, y: bar.midY),
       p.background),
      ("editor background left of the front field", CGPoint(x: 4, y: front.midY), p.background),
      ("editor front row fill", CGPoint(x: front.maxX - 4, y: front.midY), p.surface),
    ], context: context, file: file, line: line)
  }

  @MainActor
  private func assertSettingsColors(_ app: XCUIApplication, _ p: Palette, _ context: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    // 009b #4: Form on Theme.background, rows on Theme.surface; close + segments are system controls.
    let row = el(app, "settings.signOut").frame, picker = themeSegment(app, "System").frame
    waitForColors(app, [
      ("settings background left of the Sign Out row", CGPoint(x: 4, y: row.midY), p.background),
      ("settings Sign Out row fill", CGPoint(x: window.maxX - 40, y: row.midY), p.surface),
      ("settings Appearance row fill", CGPoint(x: picker.minX - 6, y: picker.midY), p.surface),
    ], context: context, file: file, line: line)
    assertNotTintedBlue(app, "settings.signOut", file: file, line: line)
  }
}
