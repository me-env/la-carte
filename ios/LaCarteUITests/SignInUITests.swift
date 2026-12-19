import XCTest

/// Spec 030c: the sign-in screen (full-screen cover) and the signed-out app. Mock tests use the mock `AuthClient`
/// (`LA_CARTE_AUTH=signed-out|not-allowed`, no browser) in light and dark; `testSignIn_browserSheetStub` drives the
/// real `ASWebAuthenticationSession` against a stub OAuth server (`StubAccountServer`).
/// Replaces spec 008's SetupUITests ("Connect your deck", "Token rejected", `study.openSettings`: all removed).
final class SignInUITests: SettingsTestCase {
  static let firstFront = "serendipity"  // `[Card].fixtures[0]`

  // MARK: - AC 1, 2, 17 signed-out launch → sign in

  /// AC 1: signed-out launch shows the cover (`signIn.google`, `signIn.privacy`, no server UI, Study unreachable,
  /// a downward swipe doesn't dismiss it). AC 2: the tap shows progress in the button, then Study shows the mock deck.
  @MainActor
  func testSignIn_signedOutLaunchThenSignIn() {
    continueAfterFailure = true  // keep going so every state gets its screenshot
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      var app = launchSignedOut()
      assertSignInScreen(app)
      assertNoInviteText(app)
      Thread.sleep(forTimeInterval: 1.5)  // let the launch mark finish drawing
      snapshot("signin-idle", appearance: appearance)

      // Not dismissible: a full-height downward swipe leaves it in place.
      let window = app.windows.firstMatch
      window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
        .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)),
               withVelocity: .fast, thenHoldForDuration: 0)
      Thread.sleep(forTimeInterval: 1)
      assertSignInScreen(app)
      snapshot("signin-after-swipe-down", appearance: appearance)

      // The mock signs in after 0.3 s: the spinner is in the button meanwhile. One element-tree snapshot (not separate
      // queries, which take ~0.4 s each on CI and read the cover as it slides off) with the button on screen.
      // On a slow runner the tap's own idle wait can outlast the 0.3 s (CI 47555815078): relaunch signed out and
      // tap again, as in testSignIn_googleSigningInDisablesApple.
      let theme = appearance == .dark ? "dark" : "light"
      var busy: BusyState?
      var frameBefore = CGRect.null
      for attempt in 1...3 {
        if attempt > 1 {
          note("[\(theme)] busy state missed (attempt \(attempt - 1)): relaunching")
          app.terminate()
          app = launchSignedOut()
          assertSignInScreen(app)
        }
        let google = el(app, "signIn.google")
        frameBefore = google.frame
        google.tap()
        busy = captureBusy(app, tapped: "signIn.google", shot: "signin-signing-in", theme)
        if busy != nil { break }
      }
      assertBusy(busy, tapped: "signIn.google", other: "signIn.apple", idleFrame: frameBefore, theme)
      waitForLabel(el(app, "study.front"), Self.firstFront, timeout: 10)
      waitForAbsence(el(app, "signIn.google"), "sign-in screen still shown after signing in")
      snapshot("signin-signed-in-study", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - AC 3 not allowed

  /// AC 3: `LA_CARTE_AUTH=not-allowed` → "This account can't be used yet.", still on the screen, no invite text; a new
  /// tap clears the line, then the refusal comes back.
  @MainActor
  func testSignIn_notAllowed() {
    continueAfterFailure = true
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launchSignedOut("not-allowed")
      assertSignInScreen(app)
      let google = el(app, "signIn.google")
      let idleFrame = google.frame
      google.tap()
      assertSignInScreen(app, message: Self.notAllowed)
      assertSameRect(google.frame, idleFrame, "signIn.google moved when the message appeared")
      assertNoInviteText(app)
      snapshot("signin-not-allowed", appearance: appearance)

      google.tap()  // a new tap clears the line first: SignInFeatureTests.aNewTapClearsTheMessage
      assertSignInScreen(app, message: Self.notAllowed)
      XCTAssertFalse(el(app, "study.front").exists, "Study shown after a refused sign-in")
      app.terminate()
    }
  }

  // MARK: - decision 8 no server in the build

  /// No `LA_CARTE_API_URL` and an empty `LaCarteDefaultAPIURL` (the repo's build): button disabled, "This build has
  /// no server set.", no Privacy.
  @MainActor
  func testSignIn_noServer() {
    continueAfterFailure = true
    for appearance in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .stored)
      assertSignInScreen(app, message: Self.noServer, hasServer: false)
      el(app, "signIn.google").tap()  // disabled: nothing happens
      Thread.sleep(forTimeInterval: 1)
      assertSignInScreen(app, message: Self.noServer, hasServer: false)
      snapshot("signin-no-server", appearance: appearance)
      app.terminate()
    }
  }

  // MARK: - signed-out Study and Deck line (manager decision: one line, no Settings button)

  /// Under the cover, Study reads "Sign in to get your deck." with no Settings button.
  @MainActor
  func testSignIn_signedOutStudyLine() {
    XCUIDevice.shared.appearance = .light
    let app = launchSignedOut()
    assertSignInScreen(app)
    let message = el(app, "study.message")
    if message.waitFor(timeout: 3) {
      XCTAssertEqual(message.label, "Sign in to get your deck.")
    } else {
      note("study.message not in the accessibility tree under the full-screen cover")
    }
    XCTAssertFalse(el(app, "study.openSettings").exists, "study.openSettings still exists")
    XCTAssertFalse(el(app, "study.detail").exists && !el(app, "study.detail").label.isEmpty,
                   "study.detail shown signed out: \(el(app, "study.detail").label)")
  }

  // MARK: - real browser sheet against a stub OAuth server (AC 4, 3, 2, 11, 12 on the live client)

  /// The live `AuthClient` with `ASWebAuthenticationSession` on a stub server (no launch token):
  /// cancel the sheet → idle, no message (AC 4); `not_allowed` callback → refusal (AC 3); a code → `/token` →
  /// Study with the stub's card, widget token minted (AC 2/13); Settings shows the `/me` email (AC 10); a failing
  /// `DELETE /me` → error alert, still signed in (AC 12); Sign Out → `/revoke` + widget token revoked, cover (AC 11);
  /// sign in again, delete (204) → cover, idle; relaunch → still signed out.
  @MainActor
  func testSignIn_browserSheetStub() throws {
    continueAfterFailure = true
    XCUIDevice.shared.appearance = .light
    let stub = try StubAccountServer(deck: StubDeck([card("a1", "stub card", "from the stub")]))
    defer { stub.stop() }
    var app = launch(api: .stored, environment: ["LA_CARTE_API_URL": stub.url])
    // A leftover legacy `api-token` (old spec 008 runs on this simulator) is rejected → "You were signed out."
    let google = el(app, "signIn.google")
    XCTAssertTrue(google.waitFor(timeout: 15), "no sign-in screen on a stub server without a session")
    note("first sign-in message: '\(el(app, "signIn.error").label)'")
    snapshot("signin-stub-start", appearance: .light)

    // Cancel the browser sheet.
    stub.authorize = .page
    google.tap()
    let cancel = browserCancelButton(app)
    XCTAssertTrue(cancel != nil, "browser sheet (Cancel) never appeared")
    waitUntil("an /authorize request reached the stub") { !stub.requests("GET", "/authorize").isEmpty }
    if let query = stub.requests("GET", "/authorize").last.flatMap({ URLComponents(string: "http://s" + $0.path) }) {
      let items = Dictionary(uniqueKeysWithValues: (query.queryItems ?? []).map { ($0.name, $0.value ?? "") })
      note("authorize query: \(items.keys.sorted())")
      XCTAssertEqual(items["client_id"], "la-carte-ios")
      XCTAssertEqual(items["redirect_uri"], "lacarte://oauth")
      XCTAssertEqual(items["code_challenge_method"], "S256")
      XCTAssertEqual(items["scope"], "deck")
      XCTAssertEqual(items["resource"], stub.url + "/mcp")
    }
    snapshot("signin-browser-sheet", appearance: .light)
    cancel?.tap()
    assertSignInScreen(app, timeout: 10)
    snapshot("signin-cancelled", appearance: .light)

    // Refused by the server.
    stub.authorize = .notAllowed
    google.tap()
    assertSignInScreen(app, message: Self.notAllowed, timeout: 15)
    snapshot("signin-not-allowed-stub", appearance: .light)

    // Signed in.
    stub.authorize = .grant
    google.tap()
    if !el(app, "study.front").waitFor(timeout: 20) {
      let service = XCUIApplication(bundleIdentifier: "com.apple.SafariViewService")
      note("grant: no Study after 20 s; stub requests: "
           + stub.server.requests.suffix(4).map { "\($0.method) \(StubDeck.route($0.path))" }.joined(separator: ", ")
           + "; browser sheet up: \(service.buttons["Cancel"].exists || app.buttons["Cancel"].exists)")
    }
    waitForLabel(el(app, "study.front"), "stub card", timeout: 1)
    waitForAbsence(el(app, "signIn.google"))
    let token = stub.requests("POST", "/token").last
    XCTAssertTrue(token?.body.contains("grant_type=authorization_code") == true, "no code exchange at /token")
    XCTAssertTrue(token?.body.contains("code_verifier=") == true, "no code_verifier sent to /token")
    waitUntil("widget token minted (POST /me/tokens)") { !stub.requests("POST", "/me/tokens").isEmpty }
    snapshot("study-after-signin-stub", appearance: .light)

    // Settings: the server's email; failing delete.
    openDeck(app)
    openSettings(app)
    waitForLabel(el(app, "settings.account.email"), StubAccountServer.email)
    snapshot("settings-account-stub", appearance: .light)
    stub.deleteStatus = 500
    scrollIntoView(app, el(app, "settings.deleteAccount"))
    el(app, "settings.deleteAccount").tap()
    XCTAssertTrue(app.alerts.firstMatch.waitFor(timeout: 5), "no delete confirmation")
    stub.holdDelete()  // answered below, once the in-progress row is checked (a fixed delay ran out on slow CI)
    deleteConfirmButton(app).button.tap()
    // In progress: spinner in the row, row disabled and dimmed (no longer the full system red).
    let deleting = el(app, "settings.deleteAccount")
    let spinner = app.activityIndicators.firstMatch
    XCTAssertTrue(spinner.waitFor(timeout: 10), "no spinner while deleting")
    XCTAssertTrue(deleting.frame.insetBy(dx: 0, dy: -4).contains(CGPoint(x: spinner.frame.midX, y: spinner.frame.midY)),
                  "spinner not in the Delete Account row (\(spinner.frame) vs \(deleting.frame))")
    XCTAssertFalse(deleting.isEnabled, "Delete Account still enabled while deleting")
    let d = deleting.frame
    // The row dims with an animation: sample until it settles (the request is held, so the row stays in progress).
    var reds: [RGB] = []
    _ = poll(timeout: 5) {
      reds = ColorProbe(screenOf: app).colors(in: CGRect(x: d.minX, y: d.midY, width: d.width / 2, height: 1), step: 1)
        .filter { $0.r - max($0.g, $0.b) > 30 }
      return !reds.contains { $0.r - max($0.g, $0.b) > 150 }
    }
    note("deleting row reddish pixels: \(reds.count), strongest \(reds.max { $0.r - max($0.g, $0.b) < $1.r - max($1.g, $1.b) }.map(\.description) ?? "none")")
    XCTAssertFalse(reds.contains { $0.r - max($0.g, $0.b) > 150 }, "deleting row still full red (looks tappable)")
    snapshot("settings-deleting", appearance: .light)
    stub.releaseDelete()
    let failed = app.alerts[Self.deleteFailed]
    XCTAssertTrue(failed.waitFor(timeout: 10), "no '\(Self.deleteFailed)' alert after a 500")
    XCTAssertEqual(stub.requests("DELETE", "/me").count, 1, "DELETE /me not sent once")
    snapshot("settings-delete-failed", appearance: .light)
    failed.buttons["OK"].tap()
    waitForAbsence(failed)
    XCTAssertTrue(sheetBar(app, "Settings").exists, "Settings gone after a failed delete")
    // Since 055's Reminder section the form is long enough that the Account rows leave the hierarchy down here.
    scrollBackIntoView(app, el(app, "settings.account.email"))
    waitForLabel(el(app, "settings.account.email"), StubAccountServer.email)
    XCTAssertFalse(el(app, "signIn.google").exists, "signed out after a failed delete")

    // Privacy policy opens <base>/privacy in Safari.
    let privacyBefore = stub.requests("GET", "/privacy").count
    scrollIntoView(app, el(app, "settings.privacy"))
    el(app, "settings.privacy").tap()
    let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
    XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 15), "Safari not opened by settings.privacy")
    // The first Safari launch on a fresh CI simulator shows its Start Page for 13-20+ s before the request leaves
    // (CI run 46737257204), hence the long budget here only; the elapsed time is logged to keep an eye on it.
    let opened = Date()
    let loaded = poll(timeout: 60) { stub.requests("GET", "/privacy").count > privacyBefore }
    note(String(format: "Safari: GET /privacy after %.1f s", Date().timeIntervalSince(opened)))
    snapshot("settings-privacy-safari", appearance: .light)
    // Safari left loading in the background holds up the next web-auth sheet: close it before going on.
    safari.terminate()
    guard loaded else { return XCTFail("timed out waiting for: Safari loaded <base>/privacy") }
    app.activate()
    guard sheetBar(app, "Settings").waitFor(timeout: 10) else { return XCTFail("Settings not back after Safari") }

    // Sign Out.
    scrollIntoView(app, el(app, "settings.signOut"))
    el(app, "settings.signOut").tap()
    assertSignInScreen(app, timeout: 10)
    XCTAssertFalse(sheetBar(app, "Settings").exists, "Settings still open after Sign Out")
    waitUntil("refresh token revoked (POST /revoke)") { !stub.requests("POST", "/revoke").isEmpty }
    XCTAssertTrue(stub.server.requests.contains {
      $0.method == "DELETE" && $0.path.lowercased().contains(StubAccountServer.widgetTokenID)
    }, "widget token not revoked on sign out (DELETE /me/tokens/{id})")
    snapshot("signin-after-signout-stub", appearance: .light)

    // Sign in again, delete for real. (Study keeps the old card under the cover, so wait for the cover to go.)
    google.tap()
    guard poll(timeout: 20, { !el(app, "signIn.google").exists }) else {
      return XCTFail("sign-in screen still up after the second sign-in")
    }
    waitForLabel(el(app, "study.front"), "stub card", timeout: 20)
    openDeck(app)
    openSettings(app)
    stub.deleteStatus = 204
    scrollIntoView(app, el(app, "settings.deleteAccount"))
    el(app, "settings.deleteAccount").tap()
    XCTAssertTrue(app.alerts.firstMatch.waitFor(timeout: 5), "no delete confirmation")
    deleteConfirmButton(app).button.tap()
    assertSignInScreen(app, timeout: 15)
    XCTAssertEqual(stub.requests("DELETE", "/me").count, 2, "second DELETE /me not sent")
    snapshot("signin-after-delete-stub", appearance: .light)

    // Nothing left: a relaunch is signed out, with no message.
    app.terminate()
    app = launch(api: .stored, environment: ["LA_CARTE_API_URL": stub.url])
    assertSignInScreen(app, timeout: 15)
    app.terminate()
  }

  // MARK: - 030f Sign in with Apple (AC 1, 2, 3, 10)

  /// 030f AC 1: `signIn.apple` above `signIn.google`, same width and 50 pt height, centred, 12 pt apart; decision 4:
  /// black (light) / white (dark, forest) Apple button. AC 2: the tap shows a spinner in the Apple button only, both
  /// buttons disabled, Apple doesn't move; then the cover goes and Study shows the mock deck. AC 10: `signin-idle`.
  @MainActor
  func testSignIn_appleButtonAndSignIn() {
    continueAfterFailure = true
    for t in Self.themes {
      XCUIDevice.shared.appearance = t.appearance
      let app = launch(api: .stored, theme: t.theme, environment: ["LA_CARTE_AUTH": "signed-out"])
      assertSignInScreen(app)
      let apple = el(app, "signIn.apple"), google = el(app, "signIn.google")
      XCTAssertTrue(apple.waitFor(timeout: 5), "signIn.apple missing [\(t.name)]")
      assertAppleAboveGoogle(app, t.name)
      assertAppleColors(app, dark: t.name != "light", t.name)
      Thread.sleep(forTimeInterval: 1.5)  // let the launch mark finish drawing
      shot("signin-idle", t.name)

      let idle = apple.frame
      note("[\(t.name)] signIn.apple isHittable \(apple.isHittable) isEnabled \(apple.isEnabled)")
      apple.tap()
      var busy = captureBusy(app, tapped: "signIn.apple", shot: "signin-apple-signing-in", t.name)
      if busy == nil {
        // Rule out XCUITest's element resolution: a plain coordinate tap at the button's centre, then its leading end.
        for dx in [0.5, 0.1] {
          app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: idle.minX + idle.width * dx, dy: idle.midY)).tap()
          busy = captureBusy(app, tapped: "signIn.apple", shot: "signin-apple-coordinate-tap-\(Int(dx * 100))", t.name)
          note("[\(t.name)] coordinate tap at \(Int(dx * 100)) % of signIn.apple: progress \(busy != nil)")
          if busy != nil { break }
        }
      }
      assertBusy(busy, tapped: "signIn.apple", other: "signIn.google", idleFrame: idle, t.name)
      if busy == nil {
        Thread.sleep(forTimeInterval: 2)
        note("[\(t.name)] 2 s after the taps: study.front exists \(el(app, "study.front").exists), signIn.error '\(el(app, "signIn.error").label)'")
        app.terminate()
        continue
      }
      waitForLabel(el(app, "study.front"), Self.firstFront, timeout: 10)
      waitForAbsence(el(app, "signIn.apple"), "sign-in screen still shown after Apple sign-in [\(t.name)]")
      shot("signin-apple-signed-in-study", t.name)
      app.terminate()
    }
  }

  /// 030f decision 4 (mirror of AC 2): while Google signs in, the spinner is in Google's button only and
  /// `signIn.apple` is disabled.
  @MainActor
  func testSignIn_googleSigningInDisablesApple() {
    continueAfterFailure = true
    for t in Self.themes {
      XCUIDevice.shared.appearance = t.appearance
      // The mock sign-in is busy for 0.3 s; on a slow runner the tap's own idle wait can outlast it (CI 47089806541:
      // the first tree, 1 s after the tap, already had the cover sliding off). Relaunch signed out and tap again.
      var app: XCUIApplication!
      var busy: BusyState?
      var idle = CGRect.null
      for attempt in 1...3 {
        app = launch(api: .stored, theme: t.theme, environment: ["LA_CARTE_AUTH": "signed-out"])
        assertSignInScreen(app)
        let google = el(app, "signIn.google")
        idle = google.frame
        google.tap()
        busy = captureBusy(app, tapped: "signIn.google", shot: "signin-google-signing-in", t.name)
        if busy != nil || attempt == 3 { break }
        note("[\(t.name)] busy state missed (attempt \(attempt)): relaunching")
        app.terminate()
      }
      assertBusy(busy, tapped: "signIn.google", other: "signIn.apple", idleFrame: idle, t.name)
      waitForLabel(el(app, "study.front"), Self.firstFront, timeout: 10)
      app.terminate()
    }
  }

  /// 030f AC 3: `LA_CARTE_AUTH=use-google`: Apple → "This email already has an account. Use Continue with Google.",
  /// the screen stays, the buttons don't move; Google still signs in. AC 10: `signin-use-google`.
  @MainActor
  func testSignIn_appleUseGoogle() {
    continueAfterFailure = true
    for t in Self.themes {
      XCUIDevice.shared.appearance = t.appearance
      let app = launch(api: .stored, theme: t.theme, environment: ["LA_CARTE_AUTH": "use-google"])
      assertSignInScreen(app)
      let apple = el(app, "signIn.apple"), google = el(app, "signIn.google")
      XCTAssertTrue(apple.waitFor(timeout: 5), "signIn.apple missing [\(t.name)]")
      let appleIdle = apple.frame, googleIdle = google.frame
      apple.tap()
      if !poll(timeout: 3, { el(app, "signIn.error").label.contains("Google") }) {
        note("[\(t.name)] no message after apple.tap(); coordinate tap at the centre")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: appleIdle.midX, dy: appleIdle.midY)).tap()
      }
      assertSignInScreen(app, message: Self.useGoogle)
      assertSameRect(apple.frame, appleIdle, "signIn.apple moved when the message appeared [\(t.name)]")
      assertSameRect(google.frame, googleIdle, "signIn.google moved when the message appeared [\(t.name)]")
      XCTAssertTrue(apple.isEnabled && google.isEnabled, "a button stayed disabled after the refusal [\(t.name)]")
      let error = el(app, "signIn.error").frame
      note("[\(t.name)] apple \(apple.frame) google \(google.frame) error \(error)")
      XCTAssertGreaterThan(error.minY, google.frame.maxY - 1, "signIn.error not under the buttons [\(t.name)]")
      Thread.sleep(forTimeInterval: 1)
      XCTAssertFalse(el(app, "study.front").exists && el(app, "study.front").isHittable, "Study shown after a refusal")
      assertSignInScreen(app, message: Self.useGoogle)  // stays
      shot("signin-use-google", t.name)

      google.tap()
      waitForLabel(el(app, "study.front"), Self.firstFront, timeout: 10)
      waitForAbsence(el(app, "signIn.google"), "Google didn't sign in under use-google [\(t.name)]")
      app.terminate()
    }
  }

  // MARK: - 030f helpers

  @MainActor
  private func assertAppleAboveGoogle(_ app: XCUIApplication, _ theme: String) {
    let a = el(app, "signIn.apple").frame, g = el(app, "signIn.google").frame
    let window = app.windows.firstMatch.frame
    note("[\(theme)] signIn.apple \(a) label '\(el(app, "signIn.apple").label)'; signIn.google \(g); gap \(g.minY - a.maxY)")
    XCTAssertTrue(el(app, "signIn.apple").isHittable && el(app, "signIn.apple").isEnabled, "signIn.apple not usable [\(theme)]")
    XCTAssertLessThanOrEqual(a.maxY, g.minY, "signIn.apple not above signIn.google [\(theme)]")
    XCTAssertEqual(a.width, g.width, accuracy: 0.5, "widths differ [\(theme)]")
    XCTAssertEqual(a.height, g.height, accuracy: 0.5, "heights differ [\(theme)]")
    XCTAssertEqual(a.height, 50, accuracy: 0.5, "signIn.apple not 50 pt tall [\(theme)]")
    XCTAssertEqual(a.midX, window.midX, accuracy: 1, "signIn.apple not centred [\(theme)]")
    XCTAssertEqual(a.minX, g.minX, accuracy: 0.5, "leading edges differ [\(theme)]")
    XCTAssertEqual(g.minY - a.maxY, 12, accuracy: 0.5, "Apple–Google gap not 12 pt [\(theme)]")
    let named = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Continue with Apple"))
      .allElementsBoundByIndex
    note("[\(theme)] elements labelled 'Continue with Apple': \(named.map { "\($0.elementType.rawValue) '\($0.identifier)' \($0.frame)" })")
    XCTAssertEqual(named.count, 1, "expected exactly one accessible 'Continue with Apple' element [\(theme)]")
    XCTAssertEqual(named.first?.identifier, "signIn.apple", "the 'Continue with Apple' element isn't signIn.apple [\(theme)]")
  }

  /// Frames compared to within 0.5 pt (XCUITest frames carry float noise, e.g. 1e-13 pt).
  private func assertSameRect(_ a: CGRect, _ b: CGRect, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
    let same = abs(a.minX - b.minX) <= 0.5 && abs(a.minY - b.minY) <= 0.5
      && abs(a.width - b.width) <= 0.5 && abs(a.height - b.height) <= 0.5
    XCTAssertTrue(same, "\(message): \(a) vs \(b)", file: file, line: line)
  }

  /// Decision 4: `.black` in light, `.white` in dark and forest: the fill at both ends of the pill (clear of the label).
  @MainActor
  private func assertAppleColors(_ app: XCUIApplication, dark: Bool, _ theme: String) {
    let a = el(app, "signIn.apple").frame
    let probe = ColorProbe(screenOf: app)
    let left = probe.color(at: CGPoint(x: a.minX + 26, y: a.midY))
    let right = probe.color(at: CGPoint(x: a.maxX - 26, y: a.midY))
    let corner = probe.color(at: CGPoint(x: a.minX + 1.5, y: a.minY + 1.5))  // outside the capsule
    note("[\(theme)] Apple fill left \(left) right \(right); outside-corner \(corner)")
    for c in [left, right] {
      if dark {
        XCTAssertTrue(c.r > 245 && c.g > 245 && c.b > 245, "Apple button not white in \(theme): \(c)")
      } else {
        XCTAssertTrue(c.r < 10 && c.g < 10 && c.b < 10, "Apple button not black in light: \(c)")
      }
    }
    // Capsule: the corner of the frame shows the screen background, not the button fill.
    XCTAssertGreaterThan(abs(corner.luminance - left.luminance), 40, "square corners? corner \(corner) vs fill \(left) [\(theme)]")
  }

  struct BusyState {
    var indicators: [CGRect] = []
    var enabled: [String: Bool] = [:]
    var frames: [String: CGRect] = [:]
  }

  /// One element-tree snapshot as soon as an activity indicator shows inside the on-screen `tapped` button (the mock
  /// signs in after 0.3 s), then a screenshot.
  @MainActor
  private func captureBusy(_ app: XCUIApplication, tapped: String, shot name: String, _ theme: String) -> BusyState? {
    var found: BusyState?
    _ = poll(timeout: 1.5) {
      guard let root = try? app.snapshot() else { return false }
      var s = BusyState()
      func walk(_ e: XCUIElementSnapshot) {
        if e.elementType == .activityIndicator { s.indicators.append(e.frame) }
        if e.identifier.hasPrefix("signIn."), s.enabled[e.identifier] == nil {
          s.enabled[e.identifier] = e.isEnabled
          s.frames[e.identifier] = e.frame
        }
        e.children.forEach(walk)
      }
      walk(root)
      // Only a tree where the tapped button is on screen with its spinner counts. CI (iOS 26) also returns trees with
      // the cover shifted down by exactly the screen height (sliding off once signed in, while the screenshot can
      // still show it in place) or already gone with Study's own spinner: not a move, so wait for an on-screen tree.
      let onScreen = { (r: CGRect) in root.frame.contains(CGPoint(x: r.midX, y: r.midY)) }
      guard let button = s.frames[tapped], onScreen(button),
            s.indicators.contains(where: { button.contains(CGPoint(x: $0.midX, y: $0.midY)) }) else {
        if !s.indicators.isEmpty { note("[\(theme)] busy tree without an on-screen \(tapped) spinner, retrying: \(s.frames)") }
        return false
      }
      if s.frames.values.contains(where: { !onScreen($0) }) {
        note("[\(theme)] off-screen busy tree, retrying: \(s.frames)")
        return false
      }
      found = s
      return true
    }
    shot(name, theme)
    note("[\(theme)] busy: indicators \(found?.indicators ?? []) enabled \(found?.enabled ?? [:])")
    return found
  }

  @MainActor
  private func assertBusy(_ captured: BusyState?, tapped: String, other: String, idleFrame: CGRect, _ theme: String) {
    guard let raw = captured else { return XCTFail("no progress indicator after tapping \(tapped) [\(theme)]") }
    let t = raw.frames[tapped] ?? .null, o = raw.frames[other] ?? .null
    assertSameRect(t, idleFrame, "\(tapped) moved while signing in [\(theme)]")
    var unique: [CGRect] = []
    for r in raw.indicators where !unique.contains(r) { unique.append(r) }  // a ProgressView can appear twice in the tree
    let busy = BusyState(indicators: unique, enabled: raw.enabled, frames: raw.frames)
    let inTapped = busy.indicators.filter { t.contains(CGPoint(x: $0.midX, y: $0.midY)) }
    let inOther = busy.indicators.filter { o.contains(CGPoint(x: $0.midX, y: $0.midY)) }
    XCTAssertEqual(inTapped.count, 1, "spinner not in \(tapped): \(busy.indicators) vs \(t) [\(theme)]")
    XCTAssertTrue(inOther.isEmpty, "spinner in \(other) too [\(theme)]")
    if let s = inTapped.first {
      XCTAssertGreaterThan(s.midX, t.midX, "spinner not at the trailing side of \(tapped) [\(theme)]")
    }
    XCTAssertEqual(busy.enabled[other], false, "\(other) still enabled while \(tapped) signs in [\(theme)]")
    // The tapped button keeps its look (030c: label stays, spinner trailing); its taps are ignored (unit AC 4).
  }

  // MARK: - Helpers

  /// The Cancel button of the system's web-authentication sheet (in the app, or the Safari view service), once
  /// the sheet is up; taps the "wants to use … to sign in" alert's Continue if iOS still shows it.
  @MainActor
  private func browserCancelButton(_ app: XCUIApplication) -> XCUIElement? {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let service = XCUIApplication(bundleIdentifier: "com.apple.SafariViewService")
    var found: XCUIElement?
    var sawAlert = false
    _ = poll(timeout: 15) {
      for owner in [app, springboard] where owner.alerts.buttons["Continue"].exists {
        sawAlert = true
        owner.alerts.buttons["Continue"].tap()
      }
      for owner in [app, service] {
        let cancel = owner.buttons["Cancel"].firstMatch
        // While the sheet slides in, its button has no on-screen frame yet and `isHittable` fails the test
        // ("Activation point invalid"): only ask once the button sits on screen.
        guard cancel.exists else { continue }
        let f = cancel.frame
        if !f.isEmpty, app.frame.contains(CGPoint(x: f.midX, y: f.midY)), cancel.isHittable { found = cancel; return true }
      }
      return false
    }
    note("web-auth sheet: \(found == nil ? "not found" : "Cancel found"); system sign-in alert shown: \(sawAlert)")
    return found
  }
}
