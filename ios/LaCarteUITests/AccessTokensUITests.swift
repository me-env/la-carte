import XCTest

/// Spec 030d: Settings → Account → Access Tokens against the mock deck (`LA_CARTE_API=mock`, signed in through the
/// mock `AuthClient`). Mock tokens (decision 5): Widget (51, `stats`, never listed), "laptop script" (52, never
/// used, expires), "CI" (53, expiring in 5 days), "Claude Desktop" (54, no expiry). Logic (request bodies, pasteboard
/// content, revoke failure, 422 mapping) is `AccessTokensFeatureTests`; these check the screens and navigation.
final class AccessTokensUITests: SettingsTestCase {
  static let widgetRow = "tokens.row.00000000-0000-0000-0000-000000000051"
  static let laptopRow = "tokens.row.00000000-0000-0000-0000-000000000052"
  static let ciRow = "tokens.row.00000000-0000-0000-0000-000000000053"
  static let claudeRow = "tokens.row.00000000-0000-0000-0000-000000000054"
  static let capMessage = "You have 20 tokens. Revoke one first."

  // MARK: - AC 1, 2, 4, 5, 8: list, create with expiry, copy once, Done, reopen, revoke

  @MainActor
  func testAccessTokens_listCreateCopyDoneRevoke() {
    continueAfterFailure = true
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      openTokens(app)

      // AC 1: three rows with name, Created, Last used / Never used, Expires / none; no Widget row.
      waitUntil("three token rows") { rows(app).count == 3 }
      XCTAssertFalse(el(app, Self.widgetRow).exists, "the Widget (stats) token is listed")
      let laptop = el(app, Self.laptopRow).label, ci = el(app, Self.ciRow).label, claude = el(app, Self.claudeRow).label
      note("rows: [\(laptop)] [\(ci)] [\(claude)]")
      for (label, name) in [(laptop, "laptop script"), (ci, "CI"), (claude, "Claude Desktop")] {
        XCTAssertTrue(label.hasPrefix(name), "row '\(label)' doesn't start with \(name)")
        XCTAssertTrue(label.contains("Created "), "row '\(label)' has no 'Created …'")
      }
      XCTAssertTrue(laptop.contains("Never used"), "laptop script: no 'Never used'")
      XCTAssertTrue(laptop.contains("Expires "), "laptop script: no 'Expires …'")
      XCTAssertTrue(ci.contains("Last used "), "CI: no 'Last used …'")
      XCTAssertTrue(ci.contains("Expires "), "CI: no 'Expires …'")
      XCTAssertTrue(claude.contains("Last used "), "Claude Desktop: no 'Last used …'")
      XCTAssertFalse(claude.contains("Expires"), "Claude Desktop never expires but shows 'Expires'")
      snapshot("tokens-list", appearance: appearance)

      // AC 2 / 6: the form; Create disabled while the name is empty; Cancel adds nothing.
      el(app, "tokens.add").tap()
      waitForSheet(app, "New Token")
      // The Button itself: on iOS 26 the id also lands on an "Other" toolbar wrapper that is always enabled.
      let create = app.buttons.matching(identifier: "tokens.create").firstMatch
      if !create.waitFor(timeout: 5) { note("no tokens.create Button: \(el(app, "tokens.create").debugDescription)") }
      XCTAssertTrue(create.exists, "tokens.create Button missing")
      XCTAssertFalse(create.isEnabled, "Create enabled with an empty name")
      // Backlog #82 (amends 030d decision 2): the form opens on Never.
      XCTAssertTrue(el(app, "tokens.expiry").label.contains("Never"),
                    "expiry default is not Never: '\(el(app, "tokens.expiry").label)'")
      snapshot("tokens-new", appearance: appearance)
      el(app, "tokens.cancel").tap()
      waitForAbsence(sheetBar(app, "New Token"), "New Token still open after Cancel")
      XCTAssertEqual(rows(app).count, 3, "Cancel changed the list")

      // Create "deploy bot", 30 days.
      el(app, "tokens.add").tap()
      waitForSheet(app, "New Token")
      replaceText(el(app, "tokens.name"), with: "deploy bot")
      el(app, "tokens.expiry").tap()
      let thirty = app.buttons["30 days"].firstMatch
      XCTAssertTrue(thirty.waitFor(timeout: 5), "no '30 days' in the expiry menu")
      snapshot("tokens-expiry-menu", appearance: appearance)
      thirty.tap()
      waitUntil("expiry shows 30 days") { el(app, "tokens.expiry").label.contains("30 days") }
      XCTAssertTrue(create.isEnabled, "Create disabled with a name")
      create.tap()

      // Created: the value once, monospaced, Copy → Copied, the warning line, Done.
      waitForSheet(app, "Token Created")
      let value = el(app, "tokens.value")
      XCTAssertTrue(value.waitFor(timeout: 5), "tokens.value missing")
      let secret = value.label
      note("created token value: \(secret)")
      XCTAssertTrue(secret.hasPrefix("lc_pat_mock"), "value '\(secret)' isn't the mock's lc_pat_mock…")
      XCTAssertTrue(app.staticTexts["You won't see this token again."].exists, "no 'You won't see this token again.'")
      XCTAssertFalse(el(app, "tokens.create").exists, "Create still shown after creating")
      XCTAssertFalse(el(app, "tokens.cancel").exists, "Cancel still shown after creating")
      let copy = el(app, "tokens.copy")
      XCTAssertEqual(copy.label, "Copy")
      snapshot("tokens-created", appearance: appearance)
      copy.tap()
      waitForLabel(copy, "Copied", timeout: 5)
      snapshot("tokens-copied", appearance: appearance)
      el(app, "tokens.done").tap()
      waitForAbsence(sheetBar(app, "Token Created"), "Token Created still open after Done")

      // AC 4: the list has the new token, without its value, newest first.
      waitUntil("four token rows") { rows(app).count == 4 }
      let newRow = rows(app).element(boundBy: 0)
      note("new row: [\(newRow.identifier)] \(newRow.label)")
      XCTAssertTrue(newRow.label.hasPrefix("deploy bot"), "first row is '\(newRow.label)', not the new token")
      XCTAssertTrue(newRow.label.contains("Never used"), "new token: no 'Never used'")
      XCTAssertTrue(newRow.label.contains("Expires "), "new 30-day token: no 'Expires …'")
      assertNoSecret(app, secret)
      snapshot("tokens-list-after-create", appearance: appearance)

      // Reopen: still no value anywhere.
      back(app)
      el(app, "settings.tokens").tap()
      XCTAssertTrue(sheetBar(app, "Access Tokens").waitFor(timeout: 5), "Access Tokens not reopened")
      waitUntil("four token rows after reopening") { rows(app).count == 4 }
      assertNoSecret(app, secret)

      // AC 5: revoke by swipe (laptop script) and by context menu (CI).
      let revoke = revealSwipeAction(app, row: el(app, Self.laptopRow), action: "tokens.revoke")
      XCTAssertTrue(revoke.exists, "no Revoke swipe action")
      snapshot("tokens-revoke-swipe", appearance: appearance)
      revoke.tap()
      waitForAbsence(el(app, Self.laptopRow), "laptop script still listed after Revoke")
      el(app, Self.ciRow).press(forDuration: 1.2)
      let menuRevoke = el(app, "tokens.revoke")
      XCTAssertTrue(menuRevoke.waitFor(timeout: 5), "no Revoke in the context menu")
      snapshot("tokens-revoke-menu", appearance: appearance)
      menuRevoke.tap()
      waitForAbsence(el(app, Self.ciRow), "CI still listed after Revoke")
      waitUntil("two token rows") { rows(app).count == 2 }
      XCTAssertTrue(el(app, Self.claudeRow).exists, "Claude Desktop gone too")
      snapshot("tokens-list-after-revoke", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - AC 6: the 20-token cap

  /// The mock holds 4 tokens (Widget included) and refuses the 21st with a 422: 16 creations, then one more.
  @MainActor
  func testAccessTokens_capMessage() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    openTokens(app)
    waitUntil("three token rows") { rows(app).count == 3 }
    for i in 1...16 {
      createToken(app, "t\(i)")
      el(app, "tokens.done").tap()
      waitForAbsence(sheetBar(app, "Token Created"), "Token Created still open after Done (\(i))")
    }
    // The List is lazy: rows below the fold aren't in the tree, so check the newest row instead of counting 19.
    waitUntil("t16 listed first") { rows(app).firstMatch.label.hasPrefix("t16") }
    el(app, "tokens.add").tap()
    waitForSheet(app, "New Token")
    replaceText(el(app, "tokens.name"), with: "one too many")
    el(app, "tokens.create").tap()
    let message = app.staticTexts[Self.capMessage]
    XCTAssertTrue(message.waitFor(timeout: 5), "no '\(Self.capMessage)'")
    XCTAssertFalse(el(app, "tokens.value").exists, "a value was shown past the cap")
    XCTAssertTrue(sheetBar(app, "New Token").exists, "the form closed on a 422")
    snapshot("tokens-cap", appearance: .light)
    el(app, "tokens.cancel").tap()
    waitForAbsence(sheetBar(app, "New Token"))
    XCTAssertTrue(rows(app).firstMatch.label.hasPrefix("t16"), "first row is '\(rows(app).firstMatch.label)', not t16")
    XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'one too many'")).count, 0,
                   "the refused token was listed")
  }

  // MARK: - Helpers

  @MainActor
  private func openTokens(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    openDeck(app, file: file, line: line)
    openSettings(app, file: file, line: line)
    let row = el(app, "settings.tokens")
    XCTAssertTrue(row.waitFor(timeout: 5), "settings.tokens missing", file: file, line: line)
    XCTAssertTrue(row.label.contains("Access Tokens"), "settings.tokens label '\(row.label)'", file: file, line: line)
    XCTAssertGreaterThan(row.frame.minY, el(app, "settings.account.email").frame.maxY,
                         "Access Tokens not in the Account section, under the email", file: file, line: line)
    XCTAssertLessThan(row.frame.maxY, el(app, "settings.signOut").frame.minY + 1,
                      "Access Tokens not above Sign Out", file: file, line: line)
    row.tap()
    XCTAssertTrue(sheetBar(app, "Access Tokens").waitFor(timeout: 5), "Access Tokens not pushed", file: file, line: line)
  }

  @MainActor
  private func rows(_ app: XCUIApplication) -> XCUIElementQuery {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tokens.row.'"))
  }

  @MainActor
  private func createToken(_ app: XCUIApplication, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
    el(app, "tokens.add").tap()
    waitForSheet(app, "New Token", file: file, line: line)
    replaceText(el(app, "tokens.name"), with: name, file: file, line: line)
    el(app, "tokens.create").tap()
    XCTAssertTrue(el(app, "tokens.value").waitFor(timeout: 5), "no value for \(name)", file: file, line: line)
  }

  /// Reveals a row's trailing swipe action: a slow, held drag (a quick `swipeLeft()` can land as a tap or a
  /// half swipe on a loaded CI runner), retried until the action button exists.
  @MainActor
  private func revealSwipeAction(_ app: XCUIApplication, row: XCUIElement, action: String,
                                 file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
    XCTAssertTrue(row.waitFor(timeout: 5), "\(row.identifier) missing", file: file, line: line)
    let button = el(app, action)
    for _ in 0..<3 {
      row.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        .press(forDuration: 0.1, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)),
               withVelocity: .slow, thenHoldForDuration: 0.3)
      if button.waitFor(timeout: 5) { break }
    }
    return button
  }

  /// The navigation bar's back button (system, no identifier of ours).
  @MainActor
  private func back(_ app: XCUIApplication) {
    sheetBar(app, "Access Tokens").buttons.element(boundBy: 0).tap()
    XCTAssertTrue(el(app, "settings.tokens").waitFor(timeout: 5), "not back in Settings")
  }

  @MainActor
  private func assertNoSecret(_ app: XCUIApplication, _ secret: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(el(app, "tokens.value").exists, "tokens.value still on screen", file: file, line: line)
    let leaks = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'lc_pat'"))
    XCTAssertEqual(leaks.count, 0, "token value on screen: \(leaks.allElementsBoundByIndex.map(\.label))",
                   file: file, line: line)
    XCTAssertFalse(secret.isEmpty, file: file, line: line)
  }
}
