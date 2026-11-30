import XCTest

/// Spec 033: Settings → "Connect an AI App" against the mock deck (`LA_CARTE_API=mock`, signed in, base URL
/// `https://la-carte.example`). Pasteboard contents, the exact `openURL` argument and "no API request" are
/// `ConnectAIFeatureTests` (AC 2, 3, 6, 7, 9 unit); these check the screens, navigation, labels and timings.
final class ConnectAIUITests: SettingsTestCase {
  static let mcpURL = "https://la-carte.example/mcp"
  static let settingsFooter = "Let Claude, ChatGPT or Vibe read and add cards in your deck."
  static let urlFooter = "Paste it into any app that supports MCP connectors."
  static let appsFooter =
    "Each app asks you to sign in to La Carte. If an app asks for a token instead, create one in Access Tokens."
  static let command = "claude mcp add --transport http la-carte https://la-carte.example/mcp"

  /// Decision 3 rows and decision 4 guides, word for word.
  struct Guide {
    let id: String, title: String, detail: String, button: String, steps: [String], note: String
  }

  static let guides: [Guide] = [
    Guide(id: "claude", title: "Claude", detail: "Web, desktop and iPhone", button: "Copy URL and Open Claude",
          steps: ["Tap Copy URL and Open Claude.",
                  "In Connectors, tap + and choose Add custom connector.",
                  "Name it La Carte, paste the URL and tap Add.",
                  "Tap Connect and sign in to La Carte."],
          note: "Add it once: it works in Claude on the web, desktop and iPhone, and in Claude Code. The free plan "
            + "allows one custom connector. On Team and Enterprise plans, an owner adds it."),
    Guide(id: "chatgpt", title: "ChatGPT", detail: "Web", button: "Copy URL and Open ChatGPT",
          steps: ["Tap Copy URL and Open ChatGPT.",
                  "Tap + and choose Add custom MCP server.",
                  "Name it La Carte, paste the URL, choose OAuth and tap Create.",
                  "Install the plugin and sign in to La Carte."],
          note: "ChatGPT adds MCP servers on the web, and not on every plan. On Business and Enterprise plans, an "
            + "admin may need to allow it."),
    Guide(id: "vibe", title: "Vibe", detail: "Web and app", button: "Copy URL and Open Vibe",
          steps: ["Tap Copy URL and Open Vibe.",
                  "Open the side panel, then Intelligence › Connectors.",
                  "Tap Add Connector, choose Custom MCP Connector, name it LaCarte and paste the URL.",
                  "Tap Connect, sign in to La Carte, then turn La Carte on in a chat's tools."],
          note: "If Vibe on your phone has no Connectors, do it at chat.mistral.ai on a computer."),
    Guide(id: "claudeCode", title: "Claude Code", detail: "Terminal", button: "Copy Command",
          steps: ["Run this command in a terminal.",
                  "In Claude Code, type /mcp, choose la-carte and sign in."],
          note: "Already added the Claude connector? Claude Code has it too."),
  ]

  // MARK: - AC 1–5, 7, 8, 10: row, push, URL, Copy URL, Apps list, guides, Copy Command, close / swipe

  @MainActor
  func testConnectAI_listGuidesCopyAndClose() {
    continueAfterFailure = true
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      openDeck(app)
      openSettings(app)

      // AC 1: own section after Account (under Sign Out), with the footer; pushes "Connect an AI App".
      let row = el(app, "settings.connect")
      XCTAssertTrue(row.waitFor(timeout: 5), "settings.connect missing")
      scrollIntoView(app, row)
      XCTAssertTrue(row.label.contains("Connect an AI App"), "settings.connect label '\(row.label)'")
      let signOut = el(app, "settings.signOut")
      XCTAssertGreaterThan(row.frame.minY, signOut.frame.maxY, "Connect row not after the Account section")
      let footer = app.staticTexts[Self.settingsFooter]
      XCTAssertTrue(footer.exists, "no Settings footer '\(Self.settingsFooter)'")
      XCTAssertGreaterThanOrEqual(footer.frame.minY, row.frame.maxY - 1, "footer not under the row")
      let privacy = el(app, "settings.privacy")
      if privacy.exists {
        XCTAssertGreaterThanOrEqual(privacy.frame.minY, row.frame.maxY - 1, "Connect row not before Privacy")
      }
      snapshot("settings-connect", appearance: appearance)
      row.tap()
      XCTAssertTrue(sheetBar(app, "Connect an AI App").waitFor(timeout: 5), "Connect an AI App not pushed")

      // AC 2: the URL exactly.
      let url = el(app, "settings.connect.url")
      XCTAssertTrue(url.waitFor(timeout: 5), "settings.connect.url missing")
      XCTAssertEqual(url.label, Self.mcpURL, "connector URL")
      XCTAssertTrue(app.staticTexts[Self.urlFooter].exists, "no URL footer '\(Self.urlFooter)'")

      // AC 4: four rows in order, with their secondary lines, and the footer.
      var lastY = url.frame.maxY
      for guide in Self.guides {
        let appRow = el(app, "settings.connect.app.\(guide.id)")
        XCTAssertTrue(appRow.waitFor(timeout: 5), "settings.connect.app.\(guide.id) missing")
        note("row \(guide.id): '\(appRow.label)'")
        XCTAssertTrue(appRow.label.hasPrefix(guide.title), "row \(guide.id) '\(appRow.label)' isn't '\(guide.title)…'")
        XCTAssertTrue(appRow.label.contains(guide.detail), "row \(guide.id) '\(appRow.label)' lacks '\(guide.detail)'")
        XCTAssertGreaterThanOrEqual(appRow.frame.minY, lastY - 1, "row \(guide.id) out of order")
        lastY = appRow.frame.maxY
      }
      XCTAssertTrue(app.staticTexts[Self.appsFooter].exists, "no Apps footer '\(Self.appsFooter)'")
      snapshot("connect-list", appearance: appearance)

      // AC 3: Copy URL → "Copied" → "Copy URL" after 2 s.
      let copy = el(app, "settings.connect.copyURL")
      XCTAssertEqual(copy.label, "Copy URL")
      // Timed from before the tap: the 2 s can't look shorter than it is; the runner's query latency (~0.5–1 s on
      // CI) only makes it look longer. The exact 2 s is the unit test's TestClock.
      let copyTappedAt = Date()
      copy.tap()
      waitForLabel(copy, "Copied", timeout: 3)
      snapshot("connect-url-copied", appearance: appearance)
      waitForLabel(copy, "Copy URL", timeout: 10)
      assertHeld(since: copyTappedAt, "Copy URL")

      // AC 5: every guide's title, steps, button and note (screenshots: Claude and Claude Code).
      for guide in Self.guides {
        openGuide(app, guide)
        assertGuide(app, guide)
        if guide.id == "claude" { snapshot("connect-guide-claude", appearance: appearance) }
        if guide.id == "claudeCode" {
          // AC 7: the command, then Copy Command → Copied, sheet stays, back after 2 s.
          let command = el(app, "settings.connect.guide.command")
          XCTAssertTrue(command.waitFor(timeout: 5), "settings.connect.guide.command missing")
          XCTAssertEqual(command.label, Self.command, "Claude Code command")
          snapshot("connect-guide-claudecode", appearance: appearance)
          let open = el(app, "settings.connect.guide.open")
          let commandTappedAt = Date()
          open.tap()
          waitForLabel(open, "Copied", timeout: 3)
          XCTAssertTrue(sheetBar(app, guide.title).exists, "Copy Command closed the sheet")
          XCTAssertTrue(el(app, "settings.connect.guide").exists, "guide gone after Copy Command")
          XCTAssertEqual(app.state, .runningForeground, "Copy Command left the app")
          snapshot("connect-guide-claudecode-copied", appearance: appearance)
          waitForLabel(open, "Copy Command", timeout: 10)
          assertHeld(since: commandTappedAt, "Copy Command")

          // Closing the guide while it reads "Copied" clears it: reopened, it reads "Copy Command".
          open.tap()
          waitForLabel(open, "Copied", timeout: 3)
          closeGuide(app, guide)
          openGuide(app, guide)
          XCTAssertEqual(el(app, "settings.connect.guide.open").label, "Copy Command",
                         "Copied survived closing the guide")
        }
        // AC 8: the close button dismisses; nothing opens.
        closeGuide(app, guide)
        XCTAssertEqual(app.state, .runningForeground, "closing \(guide.id) left the app")
      }

      // AC 8: a swipe down dismisses too.
      openGuide(app, Self.guides[0])
      swipeSheetDown(app, from: sheetTitle(app, "Claude"))
      waitForAbsence(el(app, "settings.connect.guide"), "guide still up after a swipe down")
      XCTAssertEqual(app.state, .runningForeground, "the swipe left the app")
      XCTAssertTrue(sheetBar(app, "Connect an AI App").exists, "not back on Connect an AI App after the swipe")
      XCTAssertEqual(el(app, "settings.connect.copyURL").label, "Copy URL", "a dismissal copied the URL")
      app.terminate()
    }
  }

  // MARK: - AC 6 (UI side): Open dismisses the sheet and leaves for the app's page (Safari in the simulator)

  @MainActor
  func testConnectAI_openLeavesForPage() {
    continueAfterFailure = true
    XCUIDevice.shared.appearance = .light
    let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
    let app = launch(api: .mock)
    openDeck(app)
    openSettings(app)
    let row = el(app, "settings.connect")
    XCTAssertTrue(row.waitFor(timeout: 5), "settings.connect missing")
    scrollIntoView(app, row)
    row.tap()
    XCTAssertTrue(sheetBar(app, "Connect an AI App").waitFor(timeout: 5), "Connect an AI App not pushed")

    for (guide, host) in zip(Self.guides.prefix(3), ["claude.ai", "chatgpt.com", "chat.mistral.ai"]) {
      openGuide(app, guide)
      el(app, "settings.connect.guide.open").tap()
      let left = safari.wait(for: .runningForeground, timeout: 20)
      XCTAssertTrue(left, "\(guide.id): Open didn't bring Safari (or the app) to the front")
      if left {
        // Safari's address bar shows the host once the new page's navigation starts.
        let address = safari.descendants(matching: .any).matching(
          NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", host, host)).firstMatch
        XCTAssertTrue(address.waitFor(timeout: 15), "\(guide.id): Safari never shows \(host)")
        note("\(guide.id): Safari shows '\(address.exists ? address.label : "<none>")' (expected host \(host))")
        snapshot("connect-open-\(guide.id)", appearance: .light)
      }
      app.activate()
      XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "La Carte not back in front")
      XCTAssertFalse(el(app, "settings.connect.guide").exists, "\(guide.id): guide still up after Open")
      XCTAssertTrue(sheetBar(app, "Connect an AI App").waitFor(timeout: 5),
                    "\(guide.id): not on Connect an AI App after Open")
    }
    safari.terminate()
  }

  // MARK: - Helpers

  /// "Copied" reverted 2 s after the tap: never sooner (1.9 s floor for clock skew), and it does revert. The upper
  /// bound is loose: a loaded CI runner observed the revert up to 6.2 s after the tap (run 46446310669); the exact 2 s
  /// is `ConnectAIFeatureTests` (TestClock).
  @MainActor
  private func assertHeld(since tappedAt: Date, _ button: String, file: StaticString = #filePath, line: UInt = #line) {
    let held = Date().timeIntervalSince(tappedAt)
    note("\(button): back \(String(format: "%.1f", held)) s after the tap (2 s + runner latency)")
    XCTAssertGreaterThanOrEqual(held, 1.9, "\(button): Copied reverted after \(held) s, before 2 s", file: file, line: line)
    XCTAssertLessThan(held, 10, "\(button): Copied held \(held) s, expected 2 s", file: file, line: line)
  }

  @MainActor
  private func openGuide(_ app: XCUIApplication, _ guide: Guide, file: StaticString = #filePath, line: UInt = #line) {
    let row = el(app, "settings.connect.app.\(guide.id)")
    XCTAssertTrue(row.waitFor(timeout: 5), "settings.connect.app.\(guide.id) missing", file: file, line: line)
    row.tap()
    XCTAssertTrue(el(app, "settings.connect.guide").waitFor(timeout: 5), "settings.connect.guide missing for \(guide.id)",
                  file: file, line: line)
    waitForSheet(app, guide.title, file: file, line: line)
  }

  @MainActor
  private func closeGuide(_ app: XCUIApplication, _ guide: Guide, file: StaticString = #filePath, line: UInt = #line) {
    let close = el(app, "settings.connect.guide.close")
    XCTAssertTrue(close.waitFor(timeout: 5), "settings.connect.guide.close missing", file: file, line: line)
    close.tap()
    waitForAbsence(el(app, "settings.connect.guide"), "\(guide.id) guide still up after close", file: file, line: line)
    XCTAssertTrue(sheetBar(app, "Connect an AI App").waitFor(timeout: 5), "not back on Connect an AI App",
                  file: file, line: line)
  }

  @MainActor
  private func assertGuide(_ app: XCUIApplication, _ guide: Guide, file: StaticString = #filePath, line: UInt = #line) {
    let steps = el(app, "settings.connect.guide.steps")
    XCTAssertTrue(steps.waitFor(timeout: 5), "settings.connect.guide.steps missing", file: file, line: line)
    let texts = steps.staticTexts.allElementsBoundByIndex.map(\.label)
    note("\(guide.id) steps: \(texts)")
    let numbers = texts.filter { $0.range(of: #"^\d+\.$"#, options: .regularExpression) != nil }
    let lines = texts.filter { $0.range(of: #"^\d+\.$"#, options: .regularExpression) == nil }
    XCTAssertEqual(lines, guide.steps, "\(guide.id) steps", file: file, line: line)
    XCTAssertEqual(numbers, (1...guide.steps.count).map { "\($0)." }, "\(guide.id) step numbers", file: file, line: line)
    XCTAssertEqual(el(app, "settings.connect.guide.open").label, guide.button, "\(guide.id) button",
                   file: file, line: line)
    // A query string over 128 characters throws: match the label with a predicate.
    let note = app.staticTexts.matching(NSPredicate(format: "label == %@", guide.note)).firstMatch
    XCTAssertTrue(note.exists, "\(guide.id) note missing: '\(guide.note)'", file: file, line: line)
    XCTAssertEqual(el(app, "settings.connect.guide.command").exists, guide.id == "claudeCode",
                   "\(guide.id): command shown = \(el(app, "settings.connect.guide.command").exists)",
                   file: file, line: line)
  }
}
