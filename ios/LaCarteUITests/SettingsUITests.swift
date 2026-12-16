import XCTest

/// Settings (specs 003/009b, 016b; spec 030c Account section; spec 055 Reminder section). The URL, token and "Test connection" of spec 008 are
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
      // Since 055's Reminder section the form is long enough that the Account rows leave the hierarchy down here.
      scrollBackIntoView(app, el(app, "settings.account.email"))
      waitForLabel(el(app, "settings.account.email"), Self.mockEmail)
      XCTAssertFalse(el(app, "signIn.google").exists, "signed out by Cancel")

      // Delete.
      scrollIntoView(app, el(app, "settings.deleteAccount"))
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

  // MARK: - 055 Streak reminder

  static let reminderFooter = "A notification at this time when you have a streak and haven't reviewed today. "
    + "You can miss one day a week without losing your streak; two missed days in a row end it."
  static let reminderDeniedText = "Notifications are off for La Carte."

  /// 055 AC 1: fresh install → Reminder section between Appearance and Ask AI, switch off, no time row, exact footer.
  /// AC 3 (allow): on → time row shows 20:00 (8:00 PM in en_US). AC 8: on and the time survive a relaunch.
  /// AC 7: off hides the time row and stays off after a relaunch. Screenshots `settings-reminder-off`/`-on`.
  @MainActor
  func testSettings_reminderOnOff() {
    continueAfterFailure = true
    resetReminderOnTeardown()
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      var app = openReminder(.allow)
      let toggle = el(app, "settings.reminder")
      XCTAssertTrue(toggle.label.contains("Streak reminder"), "settings.reminder label '\(toggle.label)'")
      XCTAssertEqual(switchValue(toggle), "0", "reminder not off by default [\(appearance)]")
      XCTAssertTrue(toggle.isEnabled, "settings.reminder disabled with permission not determined")
      XCTAssertFalse(el(app, "settings.reminderTime").exists, "time row shown while off")
      XCTAssertFalse(el(app, "settings.reminderDenied").exists, "denied row shown while not determined")
      snapshot("settings-reminder-off", appearance: appearance)
      assertReminderSection(app)
      scrollBackIntoView(app, toggle)

      setSwitch(app, toggle, on: true)
      let time = el(app, "settings.reminderTime")
      XCTAssertTrue(time.waitFor(timeout: 5), "settings.reminderTime missing after turning on")
      assertTime(app, "8:00 PM", "20:00")
      XCTAssertFalse(el(app, "settings.reminderDenied").exists, "denied row shown after allowing")
      XCTAssertGreaterThan(time.frame.minY, toggle.frame.maxY - 1, "time row not under the switch")
      scrollIntoView(app, reminderFooter(app))
      Thread.sleep(forTimeInterval: 0.5)
      snapshot("settings-reminder-on", appearance: appearance)
      assertReminderSection(app)
      if appearance == .dark {  // relaunches once, in light (CI shard time)
        scrollBackIntoView(app, el(app, "settings.reminder"))
        setSwitch(app, el(app, "settings.reminder"), on: false)
        waitForAbsence(el(app, "settings.reminderTime"), "settings.reminderTime still shown after turning off")
        app.terminate()
        continue
      }
      app.terminate()

      app = openReminder(.allow)
      XCTAssertEqual(switchValue(el(app, "settings.reminder")), "1", "reminder not kept on after relaunch")
      XCTAssertTrue(el(app, "settings.reminderTime").waitFor(timeout: 5), "time row missing after relaunch")
      assertTime(app, "8:00 PM", "20:00")

      setSwitch(app, el(app, "settings.reminder"), on: false)
      waitForAbsence(el(app, "settings.reminderTime"), "settings.reminderTime still shown after turning off")
      app.terminate()

      app = openReminder(.allow)
      XCTAssertEqual(switchValue(el(app, "settings.reminder")), "0", "reminder not kept off after relaunch")
      XCTAssertFalse(el(app, "settings.reminderTime").exists, "time row shown after relaunch while off")
      app.terminate()
    }
  }

  /// 055 AC 8: picking 9:30 PM in the compact picker is kept after closing Settings and after a relaunch.
  @MainActor
  func testSettings_reminderPickTime() {
    continueAfterFailure = true
    resetReminderOnTeardown()
    XCUIDevice.shared.appearance = .light
    var app = openReminder(.allow)
    setSwitch(app, el(app, "settings.reminder"), on: true)
    XCTAssertTrue(el(app, "settings.reminderTime").waitFor(timeout: 5), "settings.reminderTime missing")
    pickTime(app, hour: "9", minute: "30", period: "PM")
    assertTime(app, "9:30 PM", "21:30")

    el(app, "settings.close").tap()
    waitForAbsence(sheetBar(app, "Settings"), "settings still open after settings.close")
    openSettings(app)
    scrollIntoView(app, el(app, "settings.reminderTime"))
    assertTime(app, "9:30 PM", "21:30")
    app.terminate()

    app = openReminder(.allow)
    XCTAssertEqual(switchValue(el(app, "settings.reminder")), "1", "reminder not kept on after relaunch")
    assertTime(app, "9:30 PM", "21:30")
    scrollIntoView(app, reminderFooter(app))
    shot("settings-reminder-picked", "light")
    pickTime(app, hour: "8", minute: "00", period: "PM")  // back to the default
    assertTime(app, "8:00 PM", "20:00")
    app.terminate()
  }

  /// 055 AC 4 (deny): turning on and refusing leaves the switch off, no time row, and the denied row with
  /// Open Settings.
  @MainActor
  func testSettings_reminderPromptRefused() {
    continueAfterFailure = true
    resetReminderOnTeardown()
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = openReminder(.deny)
      let toggle = el(app, "settings.reminder")
      XCTAssertEqual(switchValue(toggle), "0", "reminder not off before the prompt")
      tapSwitch(toggle)
      XCTAssertTrue(el(app, "settings.reminderDenied").waitFor(timeout: 10), "no denied row after refusing")
      XCTAssertEqual(switchValue(toggle), "0", "switch on after refusing")
      XCTAssertFalse(el(app, "settings.reminderTime").exists, "time row shown after refusing")
      assertDeniedRow(app)
      shot("settings-reminder-refused", appearance == .dark ? "dark" : "light")
      app.terminate()
      guard appearance == .light else { continue }  // relaunch check once (CI shard time)
      let again = openReminder(.allow)
      XCTAssertEqual(switchValue(el(again, "settings.reminder")), "0", "refusal stored reminderEnabled = true")
      again.terminate()
    }
  }

  /// 055 AC 5 (denied): with `reminderEnabled` true from a previous run, the switch is off and disabled, the denied
  /// row shows, a tap on the switch changes nothing, and Open Settings leaves the app for the Settings app.
  /// Screenshot `settings-reminder-denied`.
  @MainActor
  func testSettings_reminderDenied() {
    continueAfterFailure = true
    resetReminderOnTeardown()
    var app = openReminder(.allow)
    setSwitch(app, el(app, "settings.reminder"), on: true)
    app.terminate()
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      app = openReminder(.denied)
      let toggle = el(app, "settings.reminder")
      XCTAssertTrue(el(app, "settings.reminderDenied").waitFor(timeout: 5), "no denied row when denied")
      XCTAssertEqual(switchValue(toggle), "0", "switch shown on while denied (reminderEnabled is true)")
      XCTAssertFalse(toggle.isEnabled, "settings.reminder enabled while denied")
      XCTAssertFalse(el(app, "settings.reminderTime").exists, "time row shown while denied")
      assertDeniedRow(app)
      snapshot("settings-reminder-denied", appearance: appearance)
      assertReminderSection(app)
      scrollBackIntoView(app, toggle)
      tapSwitch(toggle)
      Thread.sleep(forTimeInterval: 1)
      XCTAssertEqual(switchValue(toggle), "0", "disabled switch changed on tap")

      el(app, "settings.reminderOpenSettings").tap()
      let prefs = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
      XCTAssertTrue(prefs.wait(for: .runningForeground, timeout: 10), "Open Settings didn't open the Settings app")
      note("after Open Settings: app state \(app.state.rawValue), Settings app state \(prefs.state.rawValue)")
      app.activate()
      app.terminate()
    }
  }

  /// The footer text (a query string over 128 characters must go through a predicate).
  @MainActor
  private func reminderFooter(_ app: XCUIApplication) -> XCUIElement {
    app.staticTexts.matching(NSPredicate(format: "label == %@", Self.reminderFooter)).firstMatch
  }

  enum Notifications: String { case allow, deny, denied }

  /// Launches with the fake reminder client (`LA_CARTE_NOTIFICATIONS`), opens Settings and scrolls the Reminder
  /// section in (footer visible).
  @MainActor
  private func openReminder(_ mode: Notifications) -> XCUIApplication {
    let app = launch(api: .mock, environment: ["LA_CARTE_NOTIFICATIONS": mode.rawValue])
    openDeck(app)
    openSettings(app)
    let toggle = el(app, "settings.reminder")
    XCTAssertTrue(toggle.waitFor(timeout: 5), "settings.reminder missing")
    scrollIntoView(app, reminderFooter(app))
    scrollIntoView(app, toggle)
    Thread.sleep(forTimeInterval: 0.5)
    return app
  }

  /// AC 1: header, exact footer, order Appearance → Reminder → Ask AI.
  @MainActor
  private func assertReminderSection(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let toggle = el(app, "settings.reminder")
    let header = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Reminder")).firstMatch
    XCTAssertTrue(header.exists, "no 'Reminder' header", file: file, line: line)
    let footer = reminderFooter(app)
    XCTAssertTrue(footer.exists, "footer copy differs or missing", file: file, line: line)
    XCTAssertLessThan(header.frame.maxY, toggle.frame.minY + 1, "header not above the switch", file: file, line: line)
    let lastRow = [el(app, "settings.reminderTime"), el(app, "settings.reminderOpenSettings")]
      .first { $0.exists } ?? toggle
    XCTAssertGreaterThan(footer.frame.minY, lastRow.frame.maxY - 1, "footer not under the rows", file: file, line: line)
    let appearanceRow = el(app, "settings.firstLetter")
    XCTAssertTrue(appearanceRow.exists && appearanceRow.frame.maxY < header.frame.minY,
                  "Reminder not after Appearance (settings.firstLetter \(appearanceRow.frame))", file: file, line: line)
    let window = app.windows.firstMatch.frame
    for e in [header, footer, toggle, el(app, "settings.reminderDenied"), el(app, "settings.reminderTime")] where e.exists {
      XCTAssertTrue(e.frame.minX >= window.minX && e.frame.maxX <= window.maxX,
                    "\(e.identifier.isEmpty ? e.label : e.identifier) clipped: \(e.frame)", file: file, line: line)
    }
    // Ask AI is below: the Form may not have loaded it yet, so scroll it in (the footer stays in the hierarchy).
    let aiApp = el(app, "settings.aiApp")
    scrollIntoView(app, aiApp, maxSwipes: 2)
    XCTAssertTrue(aiApp.exists && footer.exists && aiApp.frame.minY > footer.frame.maxY,
                  "Ask AI not after Reminder (settings.aiApp \(aiApp.frame), footer \(footer.frame))",
                  file: file, line: line)
  }

  @MainActor
  private func assertDeniedRow(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let denied = el(app, "settings.reminderDenied"), open = el(app, "settings.reminderOpenSettings")
    XCTAssertEqual(denied.label, Self.reminderDeniedText, file: file, line: line)
    XCTAssertTrue(open.exists && open.isHittable, "settings.reminderOpenSettings missing", file: file, line: line)
    XCTAssertEqual(open.label, "Open Settings", file: file, line: line)
    XCTAssertGreaterThan(open.frame.minY, denied.frame.maxY - 1, "Open Settings not under the text",
                         file: file, line: line)
    XCTAssertGreaterThan(denied.frame.minY, el(app, "settings.reminder").frame.maxY - 1, "denied row not under the switch",
                         file: file, line: line)
  }

  /// The time row shows `twelve` (en_US) or `twentyFour`, in its label, value or a child's label.
  @MainActor
  private func assertTime(_ app: XCUIApplication, _ twelve: String, _ twentyFour: String,
                          file: StaticString = #filePath, line: UInt = #line) {
    let time = el(app, "settings.reminderTime")
    XCTAssertTrue(time.waitFor(timeout: 5), "settings.reminderTime missing", file: file, line: line)
    func shown() -> String {
      ([time.label, (time.value as? String) ?? ""]
        + time.descendants(matching: .any).allElementsBoundByIndex.map { "\($0.label)|\(($0.value as? String) ?? "")" })
        .joined(separator: " / ")
        .replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }
    let ok = poll(timeout: 5) { let s = shown(); return s.contains(twelve) || s.contains(twentyFour) }
    XCTAssertTrue(ok, "time row doesn't show \(twelve): \(shown())", file: file, line: line)
  }

  /// Opens the compact picker, sets the wheels, closes it.
  @MainActor
  private func pickTime(_ app: XCUIApplication, hour: String, minute: String, period: String) {
    let time = el(app, "settings.reminderTime")
    let button = time.buttons.firstMatch
    (button.exists ? button : time).tap()
    let wheels = app.pickerWheels
    guard poll(timeout: 5, { wheels.count >= 2 }) else {
      XCTFail("no picker wheels after tapping the time: \(app.debugDescription.prefix(4000))")
      return
    }
    note("picker wheels: \(wheels.allElementsBoundByIndex.map { ($0.value as? String) ?? "?" })")
    wheels.element(boundBy: 0).adjust(toPickerWheelValue: hour)
    wheels.element(boundBy: 1).adjust(toPickerWheelValue: minute)
    if wheels.count > 2 { wheels.element(boundBy: 2).adjust(toPickerWheelValue: period) }
    Thread.sleep(forTimeInterval: 0.5)
    // Dismiss the popover: tap the sheet's title bar.
    sheetTitle(app, "Settings").tap()
    _ = poll(timeout: 5) { app.pickerWheels.count == 0 }
  }

  private func switchValue(_ toggle: XCUIElement) -> String {
    (toggle.value as? String) ?? "\(String(describing: toggle.value))"
  }

  /// Taps the switch itself (a tap on the row centre lands on the label).
  @MainActor
  private func tapSwitch(_ toggle: XCUIElement) {
    let inner = toggle.switches.firstMatch
    if inner.exists && inner.isHittable { inner.tap() } else {
      toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }
  }

  @MainActor
  private func setSwitch(_ app: XCUIApplication, _ toggle: XCUIElement, on: Bool,
                         file: StaticString = #filePath, line: UInt = #line) {
    let want = on ? "1" : "0"
    for _ in 0..<2 where switchValue(toggle) != want {
      tapSwitch(toggle)
      _ = poll(timeout: 10) { self.switchValue(toggle) == want }
    }
    XCTAssertEqual(switchValue(toggle), want, "settings.reminder not \(want)", file: file, line: line)
  }

  /// Puts `reminderEnabled` back to false even when the test fails (stored on the simulator across tests).
  @MainActor
  private func resetReminderOnTeardown() {
    addTeardownBlock { @MainActor in
      guard self.testRun?.hasSucceeded == false else { return }  // a passing test ends with the switch off
      XCUIDevice.shared.appearance = .light
      let app = self.openReminder(.allow)
      self.setSwitch(app, self.el(app, "settings.reminder"), on: false)
      app.terminate()
    }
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
