import XCTest

/// Settings (specs 003/009b, 016b; spec 030c Account section). The URL, token and "Test connection" of spec 008 are
/// gone (030c decision 7); the account part on the real live client is `SignInUITests.testSignIn_browserSheetStub`.
final class SettingsUITests: SettingsTestCase {
  // MARK: - #1 open from the deck, #8 close by button and by swipe

  /// #1: `deck.settings` (gear) sits next to `deck.add` in the title row and opens the sheet. #8: close button and
  /// swipe-down both return to the deck.
  @MainActor
  func testSettings_openFromDeckAndClose() {
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .mock)
    openDeck(app)
    assertGearInTitleRow(app)
    snapshot("deck-with-settings", appearance: .light)

    openSettings(app)
    assertSettingsScreen(app)
    snapshot("settings", appearance: .light)

    el(app, "settings.close").tap()
    waitForAbsence(sheetBar(app, "Settings"), "settings still open after settings.close")
    waitForDeckTitle(app)

    openSettings(app)
    swipeSheetDown(app, from: sheetBar(app, "Settings"))
    waitForAbsence(sheetBar(app, "Settings"), "settings still open after swiping down")
    waitForDeckTitle(app)
  }

  // MARK: - 030c AC 10, 12, 17 Account section, delete confirmation

  /// AC 10: Account first (mock email, "Signed in with Google", Sign Out), no token/URL/test. Last section: Privacy
  /// Policy + Delete Account. AC 12: the confirmation's copy, Cancel changes nothing, "Delete Account" → sign-in
  /// screen, idle.
  @MainActor
  func testSettings_accountSectionAndDelete() {
    continueAfterFailure = true
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      openDeck(app)
      openSettings(app)
      assertSettingsScreen(app)
      assertSettingsColors(app, appearance: appearance)
      snapshot("settings-account", appearance: appearance)

      let delete = el(app, "settings.deleteAccount")
      scrollIntoView(app, delete)
      XCTAssertEqual(delete.label, "Delete Account")
      // Design note: `Button(role: .destructive)`, system red.
      let d = delete.frame
      let samples = ColorProbe(screenOf: app).colors(in: CGRect(x: d.minX, y: d.midY, width: d.width / 2, height: 1), step: 1)
      XCTAssertTrue(samples.contains { $0.r - max($0.g, $0.b) > 60 }, "Delete Account is not system red (no red pixel)")
      let privacy = el(app, "settings.privacy")
      XCTAssertTrue(privacy.exists && privacy.isHittable, "settings.privacy missing")
      XCTAssertTrue(privacy.label.hasPrefix("Privacy Policy"), "settings.privacy label '\(privacy.label)'")
      XCTAssertGreaterThan(delete.frame.minY, privacy.frame.minY, "Delete Account not under Privacy Policy")
      XCTAssertGreaterThan(privacy.frame.minY, el(app, "settings.aiApp").frame.maxY, "Privacy section not last")
      XCTAssertTrue(app.staticTexts["Deletes your account and all its data from the server."].exists,
                    "delete footer missing")
      snapshot("settings-account-bottom", appearance: appearance)

      // Confirmation, Cancel.
      delete.tap()
      let alert = app.alerts[Self.deleteTitle]
      XCTAssertTrue(alert.waitFor(timeout: 5), "no '\(Self.deleteTitle)' alert")
      XCTAssertTrue(alert.staticTexts[Self.deleteMessage].exists, "alert message differs")
      XCTAssertTrue(alert.buttons["Cancel"].exists, "no Cancel")
      let (confirm, byID) = deleteConfirmButton(app)
      XCTAssertTrue(confirm.exists, "no Delete Account button")
      note("settings.deleteAccount.confirm on the alert button: \(byID)")
      XCTAssertTrue(byID, "settings.deleteAccount.confirm is not on the alert's Delete Account button")
      snapshot("settings-delete-confirm", appearance: appearance)
      alert.buttons["Cancel"].tap()
      waitForAbsence(alert)
      XCTAssertTrue(sheetBar(app, "Settings").exists, "Settings closed by Cancel")
      waitForLabel(el(app, "settings.account.email"), Self.mockEmail)
      XCTAssertFalse(el(app, "signIn.google").exists, "signed out by Cancel")

      // Delete.
      el(app, "settings.deleteAccount").tap()
      XCTAssertTrue(alert.waitFor(timeout: 5), "no confirmation the second time")
      deleteConfirmButton(app).button.tap()
      assertSignInScreen(app, timeout: 10)
      XCTAssertFalse(sheetBar(app, "Settings").exists, "Settings still open after deleting")
      XCTAssertFalse(deckTitle(app).exists, "deck still open after deleting")
      snapshot("signin-after-delete", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - 030c AC 11 Sign Out

  /// AC 11: Sign Out (no confirmation) → Settings and the deck close, sign-in screen idle; signing in again works.
  @MainActor
  func testSettings_signOut() {
    continueAfterFailure = true
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mock)
      openDeck(app)
      openSettings(app)
      el(app, "settings.signOut").tap()
      XCTAssertFalse(app.alerts.firstMatch.waitFor(timeout: 1), "Sign Out asked for confirmation")
      assertSignInScreen(app, timeout: 10)
      XCTAssertFalse(sheetBar(app, "Settings").exists, "Settings still open after Sign Out")
      snapshot("signin-after-signout", appearance: appearance)
      el(app, "signIn.google").tap()
      waitForLabel(el(app, "study.front"), "serendipity", timeout: 10)
      app.terminate()
    }
  }

  // MARK: - 030f AC 7, 10 provider caption

  /// 030f AC 7: after the mock Apple sign-in, Settings reads "Signed in with Apple" right under
  /// `settings.account.email`; after the mock Google sign-in, "Signed in with Google" (and never the other one).
  /// `null` → "Signed in" has no mock mode: `SettingsFeatureTests` covers it. AC 10: `settings-account-apple`.
  @MainActor
  func testSettings_providerCaption() {
    continueAfterFailure = true
    for t in Self.themes {
      XCUIDevice.shared.appearance = t.appearance
      for (button, provider, other) in [("signIn.apple", "Apple", "Google"), ("signIn.google", "Google", "Apple")] {
        let app = launch(api: .stored, theme: t.theme, environment: ["LA_CARTE_AUTH": "signed-out"])
        assertSignInScreen(app)
        el(app, button).tap()
        if !el(app, "study.front").waitFor(timeout: 5) {
          let f = el(app, button).frame
          app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)).tap()
        }
        guard el(app, "study.front").waitFor(timeout: 5) else {
          XCTFail("\(button) didn't sign in (element and coordinate taps) [\(t.name)]")
          app.terminate()
          continue
        }
        waitForLabel(el(app, "study.front"), "serendipity", timeout: 10)
        openDeck(app)
        openSettings(app)
        let email = el(app, "settings.account.email")
        waitForLabel(email, Self.mockEmail)
        let caption = app.staticTexts["Signed in with \(provider)"]
        XCTAssertTrue(caption.waitFor(timeout: 5), "no 'Signed in with \(provider)' [\(t.name)]")
        XCTAssertFalse(app.staticTexts["Signed in with \(other)"].exists, "'Signed in with \(other)' shown [\(t.name)]")
        let e = email.frame, c = caption.frame
        note("[\(t.name)] \(provider): email \(e) caption \(c) signOut \(el(app, "settings.signOut").frame)")
        XCTAssertGreaterThanOrEqual(c.minY, e.maxY - 1, "caption not under the email [\(t.name)]")
        XCTAssertLessThan(c.minY - e.maxY, 12, "caption not right under the email [\(t.name)]")
        XCTAssertLessThan(c.maxY, el(app, "settings.signOut").frame.minY, "caption not above Sign Out [\(t.name)]")
        Thread.sleep(forTimeInterval: 0.5)
        shot("settings-account-\(provider.lowercased())", t.name)
        app.terminate()
      }
    }
  }

  // MARK: - 016b Ask AI app picker

  /// 016b #1/#2: the picker lists the six apps, defaults to Vibe, and a pick survives a relaunch.
  /// Opening other apps can't be checked on the simulator: left for the user on device (016b #7).
  @MainActor
  func testSettings_aiAppPicker() {
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      var app = launch(api: .mock, theme: nil)
      openDeck(app)
      openSettings(app)
      let picker = el(app, "settings.aiApp")
      scrollIntoView(app, picker)
      XCTAssertTrue(picker.label.contains("Vibe") || (picker.value as? String) == "Vibe",
                    "default isn't Vibe: \(picker.label) / \(String(describing: picker.value))")
      picker.tap()
      for title in ["Vibe", "Claude", "ChatGPT", "Perplexity", "Grok", "Copy only"] {
        XCTAssertTrue(menuOption(app, title).waitFor(timeout: 5), "no \(title) in the picker")
      }
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("settings-ai-app", appearance: appearance)
      menuOption(app, "Grok").tap()
      XCTAssertTrue(poll(timeout: 3) { (el(app, "settings.aiApp").value as? String) == "Grok" || el(app, "settings.aiApp").label.contains("Grok") })
      app.terminate()
      app = launch(api: .mock, theme: nil)
      openDeck(app)
      openSettings(app)
      scrollIntoView(app, el(app, "settings.aiApp"))
      let after = el(app, "settings.aiApp")
      XCTAssertTrue((after.value as? String) == "Grok" || after.label.contains("Grok"), "Grok not kept after relaunch")
      after.tap()
      let vibe = menuOption(app, "Vibe")
      XCTAssertTrue(vibe.waitFor(timeout: 5), "no Vibe in the reopened picker")
      vibe.tap()  // back to the default
      XCTAssertTrue(poll(timeout: 3) { (el(app, "settings.aiApp").value as? String) == "Vibe" || el(app, "settings.aiApp").label.contains("Vibe") })
      app.terminate()
    }
  }

  /// An option of an open menu Picker, matched by label or identifier (iOS 26 and 27 expose the titles differently).
  @MainActor
  private func menuOption(_ app: XCUIApplication, _ title: String) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", title, title)).firstMatch
  }

  // MARK: - Helpers

  /// Spec 009a #2: gear and add are system toolbar buttons on one line in the top-right, gear left of add,
  /// both above the large "Cards" title.
  @MainActor
  private func assertGearInTitleRow(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let title = deckTitleText(app).frame, add = el(app, "deck.add").frame, gear = el(app, "deck.settings").frame
    let window = app.windows.firstMatch.frame
    // System toolbar glass buttons (36pt, hit area extended by iOS; accepted by 009b QA): no 44pt frame check.
    for id in ["deck.settings", "deck.add"] {
      XCTAssertTrue(el(app, id).exists && el(app, id).isHittable, "\(id) missing or not hittable", file: file, line: line)
    }
    XCTAssertEqual(gear.midY, add.midY, accuracy: 0.5, "gear and add not on one line", file: file, line: line)
    XCTAssertLessThan(gear.maxX, add.minX + 1, "gear not left of add", file: file, line: line)
    XCTAssertGreaterThan(add.maxX, window.width - 30, "deck.add not at the right edge: \(add)", file: file, line: line)
    XCTAssertTrue(gear.intersection(title).isNull, "gear overlaps the title", file: file, line: line)
  }

  /// 009b native sheet + 030c: inline title "Settings", close at the leading edge; Account section first (email,
  /// "Signed in with Google", Sign Out), then Appearance; no spec 008 server UI.
  @MainActor
  private func assertSettingsScreen(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    let close = el(app, "settings.close"), email = el(app, "settings.account.email"), signOut = el(app, "settings.signOut")
    for e in [close, email, signOut] {
      XCTAssertTrue(e.waitFor(timeout: 5), "\(e.identifier) missing", file: file, line: line)
    }
    XCTAssertTrue(sheetBar(app, "Settings").exists, "no navigation bar titled Settings", file: file, line: line)
    waitForLabel(email, Self.mockEmail, file: file, line: line)
    XCTAssertTrue(app.staticTexts["Signed in with Google"].exists, "no 'Signed in with Google' line",
                  file: file, line: line)
    XCTAssertEqual(signOut.label, "Sign Out", file: file, line: line)
    XCTAssertTrue(signOut.isHittable, "settings.signOut not hittable", file: file, line: line)
    assertNoServerUI(app, file: file, line: line)
    for label in ["System", "Light", "Dark", "Forest"] {
      XCTAssertTrue(themeSegment(app, label).exists, "theme segment \(label) missing", file: file, line: line)
    }
    let t = sheetTitle(app, "Settings").frame, c = close.frame, e = email.frame, s = signOut.frame
    XCTAssertLessThan(c.minX, window.width / 4, "settings.close not in the leading toolbar slot: \(c)", file: file, line: line)
    XCTAssertEqual(t.midX, window.midX, accuracy: 4, "inline title not centred: \(t)", file: file, line: line)
    XCTAssertGreaterThanOrEqual(e.minY, max(t.maxY, c.maxY) - 1, "email not under the bar", file: file, line: line)
    XCTAssertGreaterThan(s.minY, e.maxY, "Sign Out not under the email", file: file, line: line)
    XCTAssertGreaterThanOrEqual(s.height, 43.5, "Sign Out row under 44 pt: \(s)", file: file, line: line)
    XCTAssertGreaterThan(themeSegment(app, "Forest").frame.minY, s.maxY, "Appearance not under Account",
                         file: file, line: line)
  }

  /// Sheet background is `Theme.background`, rows `surface`; Sign Out is ink, not the default blue.
  @MainActor
  private func assertSettingsColors(_ app: XCUIApplication, appearance: XCUIDevice.Appearance,
                                    file: StaticString = #filePath, line: UInt = #line) {
    let p = Palette.of(appearance)
    let window = app.windows.firstMatch.frame
    let signOut = el(app, "settings.signOut").frame
    waitForColors(app, [
      ("sheet background left of the Sign Out row", CGPoint(x: 4, y: signOut.midY), p.background),
      ("Sign Out row fill", CGPoint(x: window.maxX - 40, y: signOut.midY), p.surface),
    ], timeout: 3, file: file, line: line)
    assertNotTintedBlue(app, "settings.signOut", file: file, line: line)
  }
}
