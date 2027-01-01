import XCTest

enum APIMode {
  case mock
  /// `LA_CARTE_API=mock-notes`: the in-memory deck seeded with notes (spec 014b: basics + a made-up person).
  case mockNotes
  /// `LA_CARTE_API=mock-lengths`: short, long-question, short-question-long-answer and very long cards first (spec 017).
  case mockLengths
  /// `LA_CARTE_API=mock-labels`: one one-card note per deck row label, relative to launch (spec 028).
  case mockLabels
  /// `LA_CARTE_API=mock-transit`: Paris metro station cards (spec 039: Châtelet, La Défense, Les Agnettes, Pelleport,
  /// République).
  case mockTransit
  /// `LA_CARTE_API=mock-station-map`: Paris map cards (spec 049: Châtelet map, Châtelet lines map, La Défense,
  /// Grands Boulevards, République, Sentier).
  case mockStationMap
  /// `LA_CARTE_API=mock-geo`: location cards (spec 056: Lyon place, Brest name, Eiffel Tower place, Arc de Triomphe
  /// name, Tokyo place), one note each.
  case mockGeo
  case live(String)
  /// No API env at all (neither `LA_CARTE_API` nor `LA_CARTE_API_URL`/`_TOKEN`): the app uses the URL and token
  /// stored by Settings (spec 003 #6, #9).
  case stored
}

/// Port nothing listens on: used to exercise the "API unreachable" state.
let unreachableAPIURL = "http://127.0.0.1:9"

/// Checks `condition` right away, then every 0.1 s until `timeout`. XCTWaiter (behind `waitForExistence` and
/// predicate expectations) polls once per second, so an element already on screen still cost about 1 s.
/// A single check that stalls for `stall` s or more (an element query normally takes 0.05-0.5 s) is the accessibility
/// service hanging, not the app being slow: CI saw one query block 50-60 s (kAXErrorIPCTimeout on the web-auth
/// sheet's remote view, run 46380869391), which used up a 20 s wait the app had met seconds later. Such a stall
/// doesn't count against `timeout`: the deadline moves by its length (logged), so the condition is checked again.
@MainActor
func poll(timeout: TimeInterval, stall: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
  var deadline = Date().addingTimeInterval(timeout)
  while true {
    let checked = Date()
    if condition() { return true }
    let took = Date().timeIntervalSince(checked)
    if took >= stall {
      deadline += took
      print(String(format: "poll: one check stalled %.1f s (accessibility), not counted against the %.0f s timeout", took, timeout))
    }
    if Date() >= deadline { return false }
    Thread.sleep(forTimeInterval: 0.1)
  }
}

extension XCUIElement {
  /// Fast `waitForExistence`: true as soon as the element exists (checked now, then every 0.1 s).
  @MainActor
  func waitFor(timeout: TimeInterval) -> Bool {
    poll(timeout: timeout) { exists }
  }
}

extension XCTestCase {
  @MainActor
  /// `theme`: value passed as `-theme <value>` (UserDefaults argument domain, spec 004 #6). Defaults to `system`
  /// so a theme left stored by a failed run can't change other suites' colors; pass `nil` to use the stored theme
  /// (required whenever the test taps the Settings picker: the argument domain wins over what it writes).
  /// `environment`: extra launch environment (e.g. spec 021's `LA_CARTE_STARTED` for the mock ladder).
  func launch(api: APIMode, screen: String? = nil, arguments: [String] = [],
              theme: String? = "system", environment: [String: String] = [:]) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment.merge(environment) { _, new in new }
    switch api {
    case .mock:
      app.launchEnvironment["LA_CARTE_API"] = "mock"
    case .mockNotes:
      app.launchEnvironment["LA_CARTE_API"] = "mock-notes"
    case .mockLengths:
      app.launchEnvironment["LA_CARTE_API"] = "mock-lengths"
    case .mockLabels:
      app.launchEnvironment["LA_CARTE_API"] = "mock-labels"
    case .mockTransit:
      app.launchEnvironment["LA_CARTE_API"] = "mock-transit"
    case .mockStationMap:
      app.launchEnvironment["LA_CARTE_API"] = "mock-station-map"
    case .mockGeo:
      app.launchEnvironment["LA_CARTE_API"] = "mock-geo"
    case let .live(url):
      app.launchEnvironment["LA_CARTE_API_URL"] = url
      // Spec 008 #14: the app needs URL + token to be "set up"; unguarded stubs ignore the header.
      let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] ?? ""
      app.launchEnvironment["LA_CARTE_API_TOKEN"] = token.isEmpty ? "ui-test-token" : token
    case .stored:
      break
    }
    if let screen {
      app.launchEnvironment["LA_CARTE_SCREEN"] = screen
    }
    // English-only language list, suite-wide: iOS raises the line height (~47 pt vs ~40 pt pitch) when the preferred
    // languages include tall scripts (th, vi, ar, he…), which a local simulator's default list does and CI's doesn't,
    // so line-count fixtures (fit / overflow / scroll) behaved differently locally and on CI.
    app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launchArguments += arguments
    if let theme { app.launchArguments += ["-theme", theme] }
    launchRetryingTimeout(app)
    return app
  }

  /// Infrastructure retry, not a test retry: the first launch on a cold CI simulator can fail with "Timed out while
  /// launching application via Xcode" or "Failed to get background assertion for target app with pid 0" (CI run
  /// 45075410831), or "Application … does not have a process ID" (CI run 47570263474). Only those launch errors
  /// are caught (as expected failures); logged, the app is terminated and launched once more.
  @MainActor
  private func launchRetryingTimeout(_ app: XCUIApplication) {
    final class Flag: @unchecked Sendable { var raised = false }
    let timedOut = Flag()
    let options = XCTExpectedFailure.Options()
    options.isStrict = false
    options.issueMatcher = { issue in
      let match = ["Timed out while launching", "Failed to get background assertion", "does not have a process ID"]
        .contains { issue.compactDescription.contains($0) }
      if match { timedOut.raised = true }
      return match
    }
    let stopOnFailure = continueAfterFailure
    continueAfterFailure = true  // or the recorded launch issue would end the test before the retry
    XCTExpectFailure("cold-simulator launch failure, retried once", options: options) { app.launch() }
    continueAfterFailure = stopOnFailure
    guard timedOut.raised else { return }
    print("launch(): launch failed (cold simulator); terminating and retrying once")
    if app.state != .notRunning { app.terminate() }
    Thread.sleep(forTimeInterval: 3)
    app.launch()
  }

  /// Waits until `element.label == expected`; fails with the actual label otherwise.
  @MainActor
  func waitForLabel(_ element: XCUIElement, _ expected: String, timeout: TimeInterval = 10,
                    file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(element.waitFor(timeout: timeout), "\(element) missing", file: file, line: line)
    let matched = poll(timeout: timeout) { element.label == expected }
    XCTAssertTrue(matched, "Expected label '\(expected)', got '\(element.label)'", file: file, line: line)
  }

  /// Reveals the current card by tapping `study.card` and waits for `study.back == back` (no tap when it already
  /// shows `back`, e.g. after a cancelled drag). A synthesized tap the runner lost (seen on CI: a tap during the
  /// system dark-mode crossfade; `study.back` still missing 5 s later, `study.reveal` still shown) is tapped once
  /// more and logged. Tests that check tap-to-reveal itself (testRatings_tapAndDoubleTapUnchanged, StudyUITests)
  /// tap directly instead.
  @MainActor
  func revealCard(_ app: XCUIApplication, back: String, file: StaticString = #filePath, line: UInt = #line) {
    let shownBack = el(app, "study.back")
    if shownBack.exists, shownBack.label == back { return }
    XCTAssertTrue(el(app, "study.reveal").waitFor(timeout: 10), "study.reveal missing before reveal", file: file, line: line)
    el(app, "study.card").tap()
    if !shownBack.waitFor(timeout: 5), el(app, "study.reveal").exists {
      print("revealCard: tap lost (study.back missing 5 s after the tap, card still unrevealed); tapping once more")
      el(app, "study.card").tap()
    }
    waitForLabel(shownBack, back, file: file, line: line)
  }

  /// Spec 021 #23: `study.remaining` is a button labelled "Milestones" whose value is the counter text
  /// ("3 new", "1 at risk", "2 to review"). Waits until the value is `expected`.
  @MainActor
  func waitForCounter(_ app: XCUIApplication, _ expected: String, timeout: TimeInterval = 10,
                      file: StaticString = #filePath, line: UInt = #line) {
    let counter = el(app, "study.remaining")
    XCTAssertTrue(counter.waitFor(timeout: timeout), "study.remaining missing", file: file, line: line)
    let matched = poll(timeout: timeout) { counter.value as? String == expected }
    XCTAssertTrue(matched, "Expected counter '\(expected)', got '\(counter.value as? String ?? "nil")'",
                  file: file, line: line)
  }

  /// Asserts the on-screen static texts don't overlap each other and stay inside the window width.
  @MainActor
  /// `ignoring`: identifier prefixes to skip (e.g. "study." for the screen under a sheet).
  func assertTextsReadable(in app: XCUIApplication, ignoring: [String] = [],
                           file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    let texts = app.staticTexts.allElementsBoundByIndex
      .filter { $0.exists && !$0.frame.isEmpty && $0.frame.intersects(window) }
      .filter { t in !ignoring.contains { t.identifier.hasPrefix($0) } }
    for t in texts {
      XCTAssertGreaterThanOrEqual(t.frame.minX, window.minX - 0.5, "'\(t.label)' clipped on the left", file: file, line: line)
      XCTAssertLessThanOrEqual(t.frame.maxX, window.maxX + 0.5, "'\(t.label)' clipped on the right", file: file, line: line)
    }
    for (i, a) in texts.enumerated() {
      for b in texts[(i + 1)...] {
        let overlap = a.frame.intersection(b.frame)
        XCTAssertTrue(overlap.isNull || overlap.width < 1 || overlap.height < 1,
                      "'\(a.label)' \(a.frame) overlaps '\(b.label)' \(b.frame)", file: file, line: line)
      }
    }
  }

  /// Attaches a full-screen screenshot named `<name>-<light|dark>`, kept even when the test passes.
  @MainActor
  func snapshot(_ name: String, appearance: XCUIDevice.Appearance) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = "\(name)-\(appearance == .dark ? "dark" : "light")"
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  /// First element (any type) with this accessibility identifier.
  @MainActor
  func el(_ app: XCUIApplication, _ id: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: id).firstMatch
  }

  @MainActor
  func hasFocus(_ element: XCUIElement) -> Bool {
    (element.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
  }

  /// Replaces a field's text one checked step at a time, so a slow runner (CI) can't type before the focus or the
  /// deletes land: tap at `caret` (the end of the text), wait for focus, delete until empty, type, wait for the text.
  /// `placeholders`: values the field reports when empty. `secure`: only the length can be read back.
  @MainActor
  func replaceText(_ field: XCUIElement, with text: String, placeholders: [String] = [],
                   caret: CGVector = CGVector(dx: 0.97, dy: 0.5), secure: Bool = false,
                   file: StaticString = #filePath, line: UInt = #line) {
    func current() -> String {
      let value = field.value as? String ?? ""
      return value == field.placeholderValue || placeholders.contains(value) ? "" : value
    }
    XCTAssertTrue(field.waitFor(timeout: 5), "\(field.identifier) missing", file: file, line: line)
    for _ in 0..<3 {
      field.coordinate(withNormalizedOffset: caret).tap()
      XCTAssertTrue(poll(timeout: 5) { hasFocus(field) }, "\(field.identifier) not focused", file: file, line: line)
      let old = current()
      if old.isEmpty { break }
      field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2))
      if poll(timeout: 2, { current().isEmpty }) { break }
    }
    XCTAssertEqual(current(), "", "\(field.identifier) not cleared", file: file, line: line)
    field.typeText(text)
    // 15 s: on a loaded CI runner the keystrokes land late, not lost (recording: "fe" for ~10 s, then "feline").
    let typed = poll(timeout: 15) { secure ? current().count == text.count : current() == text }
    XCTAssertTrue(typed, "\(field.identifier) is '\(current())' after typing '\(text)'", file: file, line: line)
  }

  /// Taps the keyboard's Done key until `field` is gone. The keyboard can drop a tap: in CI run 50265530634 the key
  /// never highlighted and the keyboard stayed up for 10 s (recording, CardFontUITests), so one more tap is allowed.
  @MainActor
  func tapKeyboardDone(_ app: XCUIApplication, closing field: XCUIElement,
                       file: StaticString = #filePath, line: UInt = #line) {
    let done = app.keyboards.buttons.matching(NSPredicate(format: "label ==[c] 'done'")).firstMatch
    for attempt in 1...2 {
      XCTAssertTrue(done.waitFor(timeout: 3), "keyboard has no Done key", file: file, line: line)
      done.tap()
      if poll(timeout: 4, { !field.exists }) { return }
      if attempt == 1 { print("QA: keyboard Done tap dropped (\(field.identifier) still shown), tapping again") }
    }
    XCTFail("\(field.identifier) still shown after Done", file: file, line: line)
  }

  /// Waits until `element` no longer exists.
  @MainActor
  func waitForAbsence(_ element: XCUIElement, timeout: TimeInterval = 5, _ message: String = "",
                      file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(poll(timeout: timeout) { !element.exists },
                  message.isEmpty ? "\(element) still exists" : message, file: file, line: line)
  }

  /// Dismisses the frontmost sheet with a downward drag starting on `handle` (e.g. its title).
  @MainActor
  func swipeSheetDown(_ app: XCUIApplication, from handle: XCUIElement) {
    let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    let end = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))
    start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
  }

  /// A downward drag starting on `element` (press, then drag ~40% of the window lower, then release). Spec 018: with
  /// no pull-to-refresh this must do nothing unless the content is long enough to scroll.
  @MainActor
  func dragDown(_ app: XCUIApplication, from element: XCUIElement) {
    let window = app.windows.firstMatch.frame
    let startY = element.frame.midY
    let endY = min(startY + window.height * 0.4, window.height * 0.92)
    let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY / window.height))
    let end = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: endY / window.height))
    start.press(forDuration: 0.05, thenDragTo: end)
  }

  /// Spec 006: Home, then bring the app back (scene `.background` → `.active`).
  @MainActor
  func backgroundAndReactivate(_ app: XCUIApplication) {
    XCUIDevice.shared.press(.home)
    _ = poll(timeout: 3) { app.state != .runningForeground }
    app.activate()
  }

  /// Spec 018 #2/#3: a slow downward drag of `distance` points from `element`, held at the end, with a screenshot taken
  /// from a background thread while the finger is still down (XCUITest only returns once the gesture is over, so a
  /// bounce or rubber-band offset can only be seen concurrently). Attached as `<name>-<light|dark>`; returns the image.
  @MainActor
  @discardableResult
  func dragDownHoldingCapture(_ app: XCUIApplication, from element: XCUIElement, distance: CGFloat = 250,
                              name: String, appearance: XCUIDevice.Appearance) -> CGImage? {
    let window = app.windows.firstMatch
    let h = window.frame.height
    let startY = element.frame.midY, endY = min(element.frame.midY + distance, h * 0.92)
    let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY / h))
    let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: endY / h))
    let box = PNGBox()
    let thread = Thread {
      Thread.sleep(forTimeInterval: 1.8)  // press 0.05 s + drag ≤ 0.6 s at 400 pt/s, then held for 3 s
      box.set(screenshotPNGOffMain())
    }
    thread.start()
    start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity(rawValue: 400),
                thenHoldForDuration: 3)
    let deadline = Date().addingTimeInterval(5)
    while box.get() == nil, Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
    guard let png = box.get() else {
      XCTFail("\(name): no mid-drag screenshot captured")
      return nil
    }
    let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
    attachment.name = "\(name)-\(appearance == .dark ? "dark" : "light")"
    attachment.lifetime = .keepAlways
    add(attachment)
    guard let provider = CGDataProvider(data: png as CFData) else { return nil }
    return CGImage(pngDataProviderSource: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  /// Number of sample points (every 0.5 pt) in `rect` whose colour differs noticeably between two @3x screenshots:
  /// 0 when nothing inside `rect` moved.
  func changedPoints(_ a: CGImage?, _ b: CGImage?, in rect: CGRect) -> Int {
    guard let a, let b else { return .max }
    let pa = ColorProbe(at3x: a), pb = ColorProbe(at3x: b)
    return zip(pa.colors(in: rect, step: 0.5), pb.colors(in: rect, step: 0.5)).filter { $0.distance(to: $1) > 60 }.count
  }
}

final class PNGBox: @unchecked Sendable {
  private let lock = NSLock()
  private var data: Data?
  nonisolated func set(_ d: Data?) { lock.withLock { data = d } }
  nonisolated func get() -> Data? { lock.withLock { data } }
}

/// `XCUIScreen.main.screenshot().pngRepresentation` through the ObjC runtime, callable off the main actor.
nonisolated func screenshotPNGOffMain() -> Data? {
  guard let cls = NSClassFromString("XCUIScreen") as? NSObject.Type,
        let screen = cls.perform(NSSelectorFromString("mainScreen"))?.takeUnretainedValue() as? NSObject,
        let shot = screen.perform(NSSelectorFromString("screenshot"))?.takeUnretainedValue() as? NSObject
  else { return nil }
  return shot.value(forKey: "PNGRepresentation") as? Data
}

extension XCTestCase {
  /// Scrolls the frontmost scroll view up until `element` is hittable (e.g. gallery buttons below the logo).
  @MainActor
  func scrollIntoView(_ app: XCUIApplication, _ element: XCUIElement, maxSwipes: Int = 6) {
    var swipes = 0
    while !element.isHittable, swipes < maxSwipes {
      let window = app.windows.firstMatch
      window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
      swipes += 1
    }
  }

  /// Scrolls the frontmost scroll view back down until `element` is hittable. Never drags when it already is: on a
  /// sheet whose content is at the top, a downward drag (`app.swipeDown()`) dismisses the sheet instead (CI, 014c).
  @MainActor
  func scrollBackIntoView(_ app: XCUIApplication, _ element: XCUIElement, maxSwipes: Int = 6) {
    var swipes = 0
    while !element.isHittable, swipes < maxSwipes {
      let window = app.windows.firstMatch
      window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
      swipes += 1
    }
  }
}

// MARK: - Colours (one helper for every pixel check)

/// An 8-bit sRGB colour sampled from a screenshot.
struct RGB: Equatable, CustomStringConvertible {
  let r: Int, g: Int, b: Int

  init(_ r: Int, _ g: Int, _ b: Int) {
    self.r = r; self.g = g; self.b = b
  }

  /// Rec. 601 luma, 0…255.
  var luminance: Double { 0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b) }

  /// Every channel within `tolerance` of `other`.
  func isClose(to other: RGB, tolerance: Int = 4) -> Bool {
    abs(r - other.r) <= tolerance && abs(g - other.g) <= tolerance && abs(b - other.b) <= tolerance
  }

  /// Sum of channel differences.
  func distance(to other: RGB) -> Int { abs(r - other.r) + abs(g - other.g) + abs(b - other.b) }

  /// A saturated blue pixel: the default system tint leaking in (design system "no default blue tint").
  var isSaturatedBlue: Bool { b > r + 60 && b > g + 30 }

  var description: String { "(\(r), \(g), \(b))" }
}

/// The app's colour tokens (`Theme` in LaCarteKit) per palette. LaCarteKit's `ScreenColorTests` assert the same
/// values on rendered screens; UI tests only use them for what needs the device (theme switching, sheets, chrome).
struct Palette {
  let background: RGB, surface: RGB, ink: RGB, secondaryInk: RGB
  static let light = Palette(background: RGB(249, 250, 245), surface: RGB(255, 255, 255), ink: RGB(28, 28, 28),
                             secondaryInk: RGB(157, 157, 155))
  static let dark = Palette(background: RGB(26, 26, 26), surface: RGB(37, 37, 37), ink: RGB(242, 242, 240),
                            secondaryInk: RGB(138, 138, 136))
  /// Spec 004 #4: background #0E1913, surface #16241B, ink #EEF2EC, secondaryInk #83938A.
  static let forest = Palette(background: RGB(14, 25, 19), surface: RGB(22, 36, 27), ink: RGB(238, 242, 236),
                              secondaryInk: RGB(131, 147, 138))

  static func of(_ appearance: XCUIDevice.Appearance) -> Palette { appearance == .dark ? .dark : .light }
}

/// RGB sampling of a screenshot at point coordinates.
struct ColorProbe {
  private let data: [UInt8]
  private let width: Int
  private let height: Int
  private let scale: CGFloat
  /// Size of the screenshot in points.
  let size: CGSize

  /// `pointWidth`: the window width in points (the image is @2x/@3x).
  init(_ cg: CGImage, pointWidth: CGFloat) {
    width = cg.width
    height = cg.height
    scale = CGFloat(cg.width) / pointWidth
    size = CGSize(width: pointWidth, height: CGFloat(cg.height) / scale)
    var buffer = [UInt8](repeating: 0, count: width * height * 4)
    let context = CGContext(data: &buffer, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    data = buffer
  }

  /// A fresh screenshot of the screen.
  @MainActor
  init(screenOf app: XCUIApplication) {
    self.init(XCUIScreen.main.screenshot().image.cgImage!, pointWidth: app.windows.firstMatch.frame.width)
  }

  /// An @3x screenshot (iPhone 17 Pro) taken without the app, e.g. by `dragDownHoldingCapture`.
  init(at3x cg: CGImage) {
    self.init(cg, pointWidth: CGFloat(cg.width) / 3)
  }

  func color(at point: CGPoint) -> RGB {
    let x = min(max(Int(point.x * scale), 0), width - 1), y = min(max(Int(point.y * scale), 0), height - 1)
    let i = (y * width + x) * 4
    return RGB(Int(data[i]), Int(data[i + 1]), Int(data[i + 2]))
  }

  /// Every sample in `rect`, `step` points apart.
  func colors(in rect: CGRect, step: CGFloat) -> [RGB] {
    stride(from: rect.minY, to: rect.maxY, by: step).flatMap { y in
      stride(from: rect.minX, to: rect.maxX, by: step).map { x in color(at: CGPoint(x: x, y: y)) }
    }
  }
}

extension XCTestCase {
  /// Polls screenshots for up to `timeout` until every point has its expected colour (re-render, sheet animations).
  @MainActor
  func waitForColors(_ app: XCUIApplication, _ checks: [(String, CGPoint, RGB)], context: String = "",
                     timeout: TimeInterval = 3, file: StaticString = #filePath, line: UInt = #line) {
    let deadline = Date().addingTimeInterval(timeout)
    var failures: [String] = []
    repeat {
      let probe = ColorProbe(screenOf: app)
      failures = checks.compactMap { name, p, expected in
        let c = probe.color(at: p)
        return c.isClose(to: expected) ? nil : "\(name) at \(p) is \(c), expected \(expected)"
      }
      if failures.isEmpty { return }
      Thread.sleep(forTimeInterval: 0.2)
    } while Date() < deadline
    for f in failures { XCTFail(context.isEmpty ? f : "[\(context)] \(f)", file: file, line: line) }
  }

  /// Status bar glyphs (time, top-left): light text on a dark scheme, dark text on a light one. Scans above
  /// `study.deck` when it's on screen, so the circle button isn't taken for status bar glyphs.
  @MainActor
  func assertStatusBar(_ app: XCUIApplication, darkScheme: Bool, _ context: String,
                       file: StaticString = #filePath, line: UInt = #line) {
    let deck = el(app, "study.deck")
    let bottom = min(50, deck.exists ? deck.frame.minY - 2 : 50)
    let deadline = Date().addingTimeInterval(3)
    var minL = 255.0, maxL = 0.0
    repeat {
      let lums = ColorProbe(screenOf: app).colors(in: CGRect(x: 16, y: 8, width: 124, height: bottom - 8), step: 0.5)
        .map(\.luminance)
      minL = lums.min() ?? 255; maxL = lums.max() ?? 0
      if darkScheme ? maxL > 200 : minL < 80 { return }
      Thread.sleep(forTimeInterval: 0.2)
    } while Date() < deadline
    XCTFail("[\(context)] status bar text not \(darkScheme ? "light (dark scheme)" : "dark (light scheme)"): "
      + "luminance \(Int(minL))…\(Int(maxL))", file: file, line: line)
  }

  /// A fresh simulator shows iOS's one-time "slide to type" tip over the keyboard on first use; tap its Continue so
  /// the real keys (Done, Return) are reachable. No-op when the tip isn't there.
  @MainActor
  func dismissKeyboardTip(_ app: XCUIApplication) {
    let tip = app.buttons["Continue"].firstMatch
    if tip.waitFor(timeout: 1.5) { tip.tap() }
  }

  /// Average luminance of the keyboard: dark keyboard < 110, light keyboard > 150.
  @MainActor
  func assertKeyboard(_ app: XCUIApplication, dark: Bool, _ context: String,
                      file: StaticString = #filePath, line: UInt = #line) {
    let keyboard = app.keyboards.firstMatch
    XCTAssertTrue(keyboard.waitFor(timeout: 15), "[\(context)] no keyboard after 15 s", file: file, line: line)
    Thread.sleep(forTimeInterval: 0.8)  // keyboard slide-in
    let lums = ColorProbe(screenOf: app).colors(in: keyboard.frame.insetBy(dx: 4, dy: 4), step: 4).map(\.luminance)
    let avg = lums.isEmpty ? 0 : lums.reduce(0, +) / Double(lums.count)
    XCTAssertTrue(dark ? avg < 110 : avg > 150, "[\(context)] keyboard average luminance \(Int(avg)), expected a "
      + (dark ? "dark" : "light") + " keyboard", file: file, line: line)
  }

  /// Spec 006 #11 / design system "no default blue tint": no saturated blue pixel anywhere on an @3x screenshot.
  func assertNoBlue(_ image: CGImage?, _ context: String, file: StaticString = #filePath, line: UInt = #line) {
    guard let image else { return XCTFail("\(context): no screenshot", file: file, line: line) }
    let probe = ColorProbe(at3x: image)
    let blue = probe.colors(in: CGRect(origin: .zero, size: probe.size), step: 1).filter(\.isSaturatedBlue)
    XCTAssertTrue(blue.isEmpty, "\(context): \(blue.count) blue pixels, e.g. \(blue.prefix(3))", file: file, line: line)
  }

  /// Text in `ink` is drawn somewhere in the content area (y 130–760 pt) of an @3x screenshot: the screen isn't blank.
  func assertInkVisible(_ image: CGImage?, ink: RGB, _ context: String,
                        file: StaticString = #filePath, line: UInt = #line) {
    guard let image else { return XCTFail("\(context): no screenshot", file: file, line: line) }
    let probe = ColorProbe(at3x: image)
    let count = probe.colors(in: CGRect(x: 0, y: 130, width: probe.size.width, height: 630), step: 1)
      .filter { $0.isClose(to: ink, tolerance: 19) }.count
    XCTAssertGreaterThan(count, 30, "\(context): no ink-coloured text in the content area", file: file, line: line)
  }
}

extension XCTestCase {
  /// No pixel across the middle line of the element is tinted blue (a text button picking up the default tint).
  @MainActor
  func assertNotTintedBlue(_ app: XCUIApplication, _ id: String, file: StaticString = #filePath, line: UInt = #line) {
    let f = el(app, id).frame
    let samples = ColorProbe(screenOf: app).colors(in: CGRect(x: f.minX, y: f.midY, width: f.width, height: 1), step: 1)
    XCTAssertFalse(samples.contains { $0.b - max($0.r, $0.g) > 40 }, "\(id) is tinted blue", file: file, line: line)
  }

  /// The glyph pixel furthest from `background` across the middle of the element should be `expected` (± 8).
  @MainActor
  func assertTextColor(_ app: XCUIApplication, _ id: String, _ expected: RGB, background: RGB,
                       file: StaticString = #filePath, line: UInt = #line) {
    let element = el(app, id)
    XCTAssertTrue(element.waitFor(timeout: 5), "\(id) missing", file: file, line: line)
    let f = element.frame
    let probe = ColorProbe(screenOf: app)
    var best = background, bestDistance = -1
    for y in stride(from: f.minY + f.height * 0.3, through: f.minY + f.height * 0.7, by: 0.5) {
      for x in stride(from: f.minX, to: f.maxX, by: 0.34) {
        let c = probe.color(at: CGPoint(x: x, y: y))
        if c.distance(to: background) > bestDistance { bestDistance = c.distance(to: background); best = c }
      }
    }
    XCTAssertTrue(best.isClose(to: expected, tolerance: 8), "\(id) text color \(best), expected \(expected)",
                  file: file, line: line)
  }
}

/// Spec 009a: the deck is a `NavigationStack` titled "Cards" with a system `.searchable` field (no ids of its own).
extension XCTestCase {
  /// The deck's navigation bar (`app.navigationBars["Cards"]`): present while the deck sheet is shown.
  @MainActor
  func deckTitle(_ app: XCUIApplication) -> XCUIElement { app.navigationBars["Cards"] }

  /// The large/inline "Cards" title text inside the deck's navigation bar.
  @MainActor
  func deckTitleText(_ app: XCUIApplication) -> XCUIElement { deckTitle(app).staticTexts["Cards"].firstMatch }

  /// The deck's system search field.
  @MainActor
  func deckSearch(_ app: XCUIApplication) -> XCUIElement { app.searchFields.firstMatch }

  /// The system scope bar under the deck's search field (spec 045; UIKit's own identifier).
  @MainActor
  func deckScopeBar(_ app: XCUIApplication) -> XCUIElement {
    app.segmentedControls.matching(identifier: "scopeBar").firstMatch
  }

  /// A scope segment, by label (spec 045: segments expose no identifier).
  @MainActor
  func deckScope(_ app: XCUIApplication, _ title: String) -> XCUIElement {
    deckScopeBar(app).buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
  }

  /// An upward drag on the list drops the keyboard (`.scrollDismissesKeyboard(.immediately)`; search stays active). It
  /// starts 120 pt above the `keyboards` frame, clear of the suggestion strip drawn above it. Upward, because a downward
  /// swipe can hand over to the sheet and dismiss it (CI 47555815078: `app.swipeDown()` closed the Cards sheet).
  @MainActor
  func dismissDeckKeyboard(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let keyboard = app.keyboards.firstMatch
    guard keyboard.exists else { return }
    let window = app.windows.firstMatch
    let height = window.frame.height
    let startY = keyboard.frame.minY - 120, endY = max(startY - 200, height * 0.25)
    let point = { (y: CGFloat) in window.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: y / height)) }
    // Under load the drag can be dropped (058 QA: keyboard still up after 3 s), so one more drag is allowed, as in
    // tapKeyboardDone.
    var down = false
    for attempt in 1...2 where !down {
      point(startY).press(forDuration: 0.05, thenDragTo: point(endY))
      down = poll(timeout: 5) { !app.keyboards.firstMatch.exists }
      if !down && attempt == 1 { print("QA: keyboard-dismiss drag dropped, dragging again") }
    }
    XCTAssertTrue(down, "keyboard still up", file: file, line: line)
    XCTAssertTrue(deckTitle(app).exists, "deck sheet closed while dismissing the keyboard", file: file, line: line)
  }

  /// The iOS 26 search bar's Close (x) button, beside the field.
  @MainActor
  func closeDeckSearch(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let close = deckTitle(app).buttons["Close"]
    XCTAssertTrue(close.waitFor(timeout: 5), "search Close button missing", file: file, line: line)
    close.tap()
  }

  /// Waits for the deck sheet ("Cards" navigation bar) to be on screen.
  @MainActor
  func waitForDeckTitle(_ app: XCUIApplication, timeout: TimeInterval = 10,
                        file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(deckTitle(app).waitFor(timeout: timeout), "deck navigation bar \"Cards\" missing",
                  file: file, line: line)
  }
}

// MARK: - Native sheets (spec 009b): the title is the navigation bar's, not an element with an id.

extension XCTestCase {
  /// Navigation bar of the sheet titled `title` ("Settings", "New card", "Edit card").
  @MainActor
  func sheetBar(_ app: XCUIApplication, _ title: String) -> XCUIElement {
    app.navigationBars.matching(identifier: title).firstMatch
  }

  /// Navigation bar of the card editor, whichever its title ("New card" / "Edit card").
  @MainActor
  func editorBar(_ app: XCUIApplication) -> XCUIElement {
    app.navigationBars.matching(NSPredicate(format: "identifier IN %@", ["New card", "Edit card", "New person", "Edit person"])).firstMatch
  }

  /// The title text inside the sheet's navigation bar (for frame checks).
  @MainActor
  func sheetTitle(_ app: XCUIApplication, _ title: String) -> XCUIElement {
    sheetBar(app, title).staticTexts.matching(identifier: title).firstMatch
  }

  /// Waits for the sheet titled `title` to be on screen.
  @MainActor
  func waitForSheet(_ app: XCUIApplication, _ title: String, timeout: TimeInterval = 10,
                    file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(sheetBar(app, title).waitFor(timeout: timeout), "sheet '\(title)' missing",
                  file: file, line: line)
  }

  /// Settings' theme segment labelled `label` ("System", "Light", "Dark", "Forest"); `settings.theme.<name>` ids
  /// are gone (spec 009b).
  @MainActor
  func themeSegment(_ app: XCUIApplication, _ label: String) -> XCUIElement {
    let control = app.segmentedControls.matching(identifier: "settings.theme").firstMatch
    return control.exists ? control.buttons[label] : app.buttons.matching(identifier: label).firstMatch
  }
}

extension XCTestCase {
  /// Toggles Settings › Accessibility › Motion › Reduce Motion (a simulator setting: always set back off).
  @MainActor
  func setReduceMotion(_ on: Bool) {
    let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
    settings.terminate()
    settings.launch()
    let accessibility = settings.staticTexts["Accessibility"].firstMatch
    for _ in 0..<6 where !(accessibility.exists && accessibility.isHittable) { settings.swipeUp() }
    accessibility.tap()
    let motion = settings.staticTexts["Motion"].firstMatch
    for _ in 0..<6 where !(motion.exists && motion.isHittable) { settings.swipeUp() }
    motion.tap()
    let toggle = settings.switches["Reduce Motion"].firstMatch
    XCTAssertTrue(toggle.waitFor(timeout: 5), "Reduce Motion switch not found")
    let isOn = { (toggle.value as? String) == "1" }
    if isOn() != on { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
    XCTAssertTrue(poll(timeout: 3) { isOn() == on }, "Reduce Motion not set to \(on)")
    settings.terminate()
  }
}

// MARK: - Text lines read from pixels (line-breaking checks)

/// One line of rendered text, from its ink.
struct Line: CustomStringConvertible {
  var minY: CGFloat, maxY: CGFloat, minX: CGFloat, maxX: CGFloat
  var width: CGFloat { maxX - minX }
  var midX: CGFloat { (minX + maxX) / 2 }
  var description: String { String(format: "y %.1f–%.1f x %.1f–%.1f", minY, maxY, minX, maxX) }
}

extension XCTestCase {
  /// Ink lines in the rows of `rect`, scanned across the whole card column (± 8 pt), 1/3 pt steps.
  @MainActor
  func inkLines(_ app: XCUIApplication, _ rect: CGRect, _ card: CGRect) -> [Line] {
    let probe = ColorProbe(screenOf: app)
    let bg = probe.color(at: CGPoint(x: card.minX - 8, y: card.midY))
    var result: [Line] = []
    var inLine = false
    for y in stride(from: rect.minY, to: rect.maxY, by: 1.0 / 3) {
      let xs = stride(from: card.minX - 8, to: card.maxX + 8, by: 1.0 / 3)
        .filter { probe.color(at: CGPoint(x: $0, y: y)).distance(to: bg) > 60 }
      if let lo = xs.first, let hi = xs.last {
        if inLine, var last = result.popLast() {
          last.maxY = y; last.minX = min(last.minX, lo); last.maxX = max(last.maxX, hi)
          result.append(last)
        } else {
          result.append(Line(minY: y, maxY: y, minX: lo, maxX: hi))
        }
        inLine = true
      } else {
        inLine = false
      }
    }
    // Drop specks (e.g. an umlaut's dots or a hyphen alone in a row band are joined to their line by y overlap).
    return result.filter { $0.maxY - $0.minY > 4 }
  }

  /// Spec 042: a 3+ line answer under a centred question is an even block. Every line on one left edge (±4 pt), the
  /// last ≥ 50 % of the widest, the block (left edge + widest / 2) centred on `centreX` (±4 pt): the column's centre,
  /// or under layout D the question's widest line's centre, in which case the block also stays inside `within` (±2).
  func assertEvenAnswerBlock(_ lines: [Line], centreX: CGFloat, within: ClosedRange<CGFloat>? = nil, _ ctx: String,
                             file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertGreaterThanOrEqual(lines.count, 3, "\(ctx): answer not 3+ lines \(lines)", file: file, line: line)
    guard let edge = lines.map(\.minX).min(), let right = lines.map(\.maxX).max(),
          let widest = lines.map(\.width).max(), let last = lines.last else { return }
    for l in lines {
      XCTAssertEqual(l.minX, edge, accuracy: 4, "\(ctx): line off the left edge \(l) vs \(edge)", file: file, line: line)
    }
    XCTAssertGreaterThanOrEqual(last.width, widest * 0.5, "\(ctx): last line \(last.width) < 50 % of \(widest)",
                                file: file, line: line)
    XCTAssertEqual(edge + widest / 2, centreX, accuracy: 4,
                   "\(ctx): block centre \(edge + widest / 2) vs \(centreX)", file: file, line: line)
    if let within {
      XCTAssertGreaterThanOrEqual(edge, within.lowerBound - 2, "\(ctx): answer starts left of \(within)", file: file, line: line)
      XCTAssertLessThanOrEqual(right, within.upperBound + 2, "\(ctx): answer ends right of \(within)", file: file, line: line)
    }
  }
}

// MARK: - Live API (scripts/e2e.sh)

/// How long a test waits for one REST call to the live API. CI runners are slow when the simulator is busy: run
/// 47547091973 saw `POST /notes` take 16 s on the empty API, so a 10 s wait gave up on a note the API still created
/// (it leaked into every later empty-deck test). 60 s is URLSession's own request timeout.
let liveRequestTimeout: TimeInterval = 60

/// One authenticated REST call to the live API (`LA_CARTE_API_TOKEN`): (status, body), status 0 when no response.
/// Each call opens its own session, so its own connection: `URLSession.shared` reuses keep-alive connections the API
/// (uvicorn, 5 s idle timeout) may have closed meanwhile, and URLSession doesn't retry a POST that hits one: run
/// 49908381223's `POST /cards` failed with -1005 "network connection lost" and never reached the API.
nonisolated func liveCall(_ url: String, method: String = "GET", body: String? = nil) -> (Int, Data?) {
  var request = URLRequest(url: URL(string: url)!, timeoutInterval: liveRequestTimeout)
  request.httpMethod = method
  if let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
  }
  if let body {
    request.httpBody = Data(body.utf8)
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
  }
  nonisolated(unsafe) var result: (Int, Data?) = (0, nil)
  let done = DispatchSemaphore(value: 0)
  let session = URLSession(configuration: .ephemeral)
  session.dataTask(with: request) { data, response, _ in
    result = ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    done.signal()
  }.resume()
  _ = done.wait(timeout: .now() + liveRequestTimeout + 5)
  session.finishTasksAndInvalidate()
  return result
}

/// Deletes every note of the live deck at `url` (scripts/e2e.sh's empty API). Tests that need the empty deck call it
/// first and in teardown: a note whose `POST` answered too late for the test to learn its id is gone too.
nonisolated func clearLiveDeck(_ url: String) {
  let (_, data) = liveCall(url + "/notes?limit=500")
  let notes = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]) ?? []
  for case let id as String in notes.map({ $0["id"] }) { _ = liveCall(url + "/notes/\(id)", method: "DELETE") }
}

// MARK: - Pending: Inhale (specs 051 / 056)

extension XCTestCase {
  /// The four screen corners: paper at rest, the black backdrop while a pick holds the screen drawn in.
  @MainActor
  func screenCorners(_ app: XCUIApplication) -> [(String, CGPoint)] {
    let w = app.windows.firstMatch.frame
    return [("top-left", CGPoint(x: 2, y: 2)), ("top-right", CGPoint(x: w.maxX - 2, y: 2)),
            ("bottom-left", CGPoint(x: 2, y: w.maxY - 2)), ("bottom-right", CGPoint(x: w.maxX - 2, y: w.maxY - 2))]
  }

  /// Held ("Pending: Inhale"): the screen is drawn in on black, so every corner shows the backdrop (#000 in every theme).
  @MainActor
  func assertHeld(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    waitForColors(app, screenCorners(app).map { ($0.0, $0.1, RGB(0, 0, 0)) }, context: "held: \(what)", timeout: 3,
                  file: file, line: line)
  }

  /// Let go (or never held): the corners show the screen's own paper again.
  @MainActor
  func assertNotHeld(_ app: XCUIApplication, paper: RGB, _ what: String,
                     file: StaticString = #filePath, line: UInt = #line) {
    waitForColors(app, screenCorners(app).map { ($0.0, $0.1, paper) }, context: "not held: \(what)", timeout: 3,
                  file: file, line: line)
  }

  /// The pending ring (34 pt, ink at 40–55 %) around the pick: of 8 points on a 16–17.5 pt radius around `centre`, how
  /// many differ from `paper` by more than 60 (sum of channel deltas). The 16 pt pin and its 3 pt halo end at 11 pt.
  @MainActor
  func ringHits(_ app: XCUIApplication, around centre: CGPoint, paper: RGB) -> Int {
    let probe = ColorProbe(screenOf: app)
    return (0..<8).filter { k in
      let a = Double(k) * .pi / 4
      return [16.0, 16.5, 17.0, 17.5].contains { r in
        probe.color(at: CGPoint(x: centre.x + r * cos(a), y: centre.y + r * sin(a))).distance(to: paper) > 60
      }
    }.count
  }
}

/// Spec 061 Revision 1 (N1-N3) + Revision 2 (N10): one fixed block on every map card (place, station map, lines map,
/// location): the title box (reserved: name row, 16, one roundel row, 24), the map `height` tall, 24, the result line.
/// N10: the title box content is bottom-aligned to the map; cards without badges draw no badge row, so their name row
/// sits 24 above the map. On the iPhone 17 Pro (402 × 874 pt, the UI pool's model) the map sits at the same y on all
/// four cards, both faces.
enum MapCardStage {
  /// Spec 061 Revision 3 (N12, AC 14 amended 2027-01-01): the map takes the stage below a 20 pt headroom over the
  /// title box, `H` = 455.3 on the iPhone 17 Pro (frame 266.7–722, ± 2).
  static let height: CGFloat = 455.3
  static let heightTolerance: CGFloat = 2
  /// The band's bottom on the iPhone 17 Pro (amended AC 14: frame 266.7–722): every
  /// map card's band ends here, front and revealed (AC 14 "its top the same": the height is checked on its own).
  static let bandBottom: CGFloat = 722
  /// The name row's top (amended AC 14: title box 142–242.67): 142 with badges (16 + 44 + 24 above the map), 202
  /// without (24; N10).
  static func nameTop(badges: Bool) -> CGFloat { badges ? 142 : 202 }
  static let titleGap: CGFloat = 16, mapGap: CGFloat = 24, answerGap: CGFloat = 24
  /// The badge row is one roundel row: 44 pt on iOS (`roundelLarge`, the map cards' roundels).
  static let badgeRow: CGFloat = 44
  /// A one-line name row's bottom → the map's top: 16 + 44 + 24 = 84 with badges, 24 without (N10).
  static func nameToMap(badges: Bool) -> CGFloat { badges ? titleGap + badgeRow + mapGap : mapGap }
}

/// Spec 061 N14: the 049 static square (lines map, fallback) is min(width, H) on a side, in the band: bottom-aligned on
/// the lines card (N10, the title hugs it), at the band's top on the fallback (the "?" doesn't move when the map loads).
enum SquareAlign { case bottom, top }

extension XCTestCase {
  /// Spec 061 AC 14 (N12, amended): the map band is 455.3 ± 2 tall (soft: the layout checks after it still run) and, on the
  /// iPhone 17 Pro, ends at `MapCardStage.bandBottom` ± 1 on every card. `square`: the frame is 049's static square in
  /// that band (side min(width, H)), aligned as given.
  @MainActor
  func assertMapCardFrame(_ app: XCUIApplication, _ map: CGRect, _ what: String, square: SquareAlign? = nil,
                          file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    XCTContext.runActivity(named: "061 \(what): map \(map), centre y \(map.midY), window \(window.size)") { _ in }
    guard window.width == 402, window.height == 874 else { return }
    let bottom = MapCardStage.bandBottom
    var band = map
    if let square {
      XCTAssertEqual(map.width, window.width, accuracy: 1, "\(what): square not the screen's width (061 N14)",
                     file: file, line: line)
      XCTAssertEqual(map.height, map.width, accuracy: 0.5, "\(what): static map not square (061 N14)",
                     file: file, line: line)
      switch square {
      case .bottom:
        XCTAssertEqual(map.maxY, bottom, accuracy: 1, "\(what): square not bottom-aligned in the band (061 N14)",
                       file: file, line: line)
        return
      case .top:
        band = CGRect(x: map.minX, y: map.minY, width: map.width, height: bottom - map.minY)
      }
    }
    let stop = continueAfterFailure
    continueAfterFailure = true
    XCTAssertEqual(band.height, MapCardStage.height, accuracy: MapCardStage.heightTolerance,
                   "\(what): map band \(band.height) pt tall, spec 455.3 ± 2 (061 AC 14 amended)", file: file, line: line)
    continueAfterFailure = stop
    if square == nil {
      XCTAssertEqual(map.maxY, bottom, accuracy: 1, "\(what): map bottom not the band's (061 AC 14)",
                     file: file, line: line)
    }
  }

  /// Spec 061 AC 10 / 11 (N10): the name row (a one-line name, or N3's "?") is bottom-aligned above the map: 84 with
  /// badges (16 + the 44 pt badge row + 24), 24 without (no badge row); on the iPhone 17 Pro its top is
  /// `MapCardStage.nameTop(badges:)` ± 1.
  @MainActor
  func assertNameRow(_ app: XCUIApplication, _ name: CGRect, map: CGRect, badges: Bool, _ what: String,
                     file: StaticString = #filePath, line: UInt = #line) {
    let window = app.windows.firstMatch.frame
    XCTContext.runActivity(named: "061 \(what): name row \(name), map \(map), badges \(badges)") { _ in }
    assertGap(name, map, MapCardStage.nameToMap(badges: badges),
              "\(what): name row → map (\(badges ? "16 + badge row + 24" : "24, no badge row"))", file: file, line: line)
    // The lines card's square is bottom-aligned (061 N14): its title hugs the square, lower than on the band cards.
    let bottomSquare = abs(map.width - map.height) <= 0.5 && abs(map.maxY - MapCardStage.bandBottom) <= 1
    if window.width == 402, window.height == 874, !bottomSquare {
      XCTAssertEqual(name.minY, MapCardStage.nameTop(badges: badges), accuracy: 1,
                     "\(what): name row top not the block's (061 AC 10 / 11)", file: file, line: line)
    }
  }

  /// Spec 061 AC 2 / 3: `lower.minY − upper.maxY` is `expected` ± 1.
  func assertGap(_ upper: CGRect, _ lower: CGRect, _ expected: CGFloat, _ what: String,
                 file: StaticString = #filePath, line: UInt = #line) {
    let gap = lower.minY - upper.maxY
    XCTContext.runActivity(named: "061 \(what): gap \(gap) (\(upper.maxY) → \(lower.minY))") { _ in }
    XCTAssertEqual(gap, expected, accuracy: 1, "\(what): gap \(gap), expected \(expected) (061)", file: file, line: line)
  }
}

extension XCTestCase {
  /// Spec 061 design note: every map card keeps its `study.front` container. Recorded without stopping the test, so
  /// the layout checks after it still run.
  @MainActor
  func assertStudyFront(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    let stopOnFailure = continueAfterFailure
    continueAfterFailure = true
    XCTAssertTrue(el(app, "study.front").exists, "\(what): study.front missing (061 keeps the card ids)",
                  file: file, line: line)
    XCTAssertTrue(el(app, "study.card").exists, "\(what): study.card missing (061 keeps the card ids)",
                  file: file, line: line)
    continueAfterFailure = stopOnFailure
  }
}
