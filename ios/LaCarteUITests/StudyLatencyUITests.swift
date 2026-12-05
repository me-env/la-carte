import XCTest

/// Spec 037 #12, live end to end: a dedicated API (scripts/e2e.sh `LA_CARTE_LATENCY_API_URL`, 2 one-direction cards,
/// `LA_CARTE_POSTHOG_KEY=phc_test` pointed at a local capture server, `LA_CARTE_POSTHOG_CAPTURE_URL`). Rating the
/// first card (drag) must log `study_latency` `next_card`, rating the last (button) `caught_up` with `refill_ms`;
/// both with `server_ms` parsed from the real `Server-Timing` header, each forwarded to PostHog once, anonymized.
/// No visible change (spec: no new screenshots); the snapshots here are only evidence of the live run.
final class StudyLatencyUITests: XCTestCase {
  private static let cards: [(front: String, back: String)] = [("anchor", "holds a ship in place"),
                                                                ("compass", "points north")]
  private static let dataKeys: Set<String> = ["outcome", "total_ms", "request_ms", "review_ms", "refill_ms",
                                              "server_ms", "render_ms"]

  override func setUp() {
    continueAfterFailure = false
  }

  @MainActor
  func testStudyLatency_loggedAndForwarded_liveAPI() throws {
    let env = ProcessInfo.processInfo.environment
    guard let url = env["LA_CARTE_LATENCY_API_URL"], !url.isEmpty,
          let capture = env["LA_CARTE_POSTHOG_CAPTURE_URL"], !capture.isEmpty else {
      throw XCTSkip("LA_CARTE_LATENCY_API_URL / LA_CARTE_POSTHOG_CAPTURE_URL not set — run scripts/e2e.sh")
    }
    XCUIDevice.shared.appearance = .light

    // Server-Timing on the wire (#1 spot-check against the live server): health, due, a 404, a 401.
    let pattern = try NSRegularExpression(pattern: #"^app;dur=\d+(\.\d)?$"#)
    for (path, auth) in [("/health", true), ("/cards/due", true), ("/no-such-route", true), ("/cards/due", false)] {
      let (status, header) = fetch(url + path, auth: auth)
      let value = header ?? ""
      XCTAssertNotNil(pattern.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
                      "\(path) (\(status)): Server-Timing \(String(describing: header))")
      print("SERVER-TIMING \(path) auth=\(auth) \(status): \(value)")
    }

    let app = launch(api: .live(url))
    let start = Date().addingTimeInterval(-1)
    waitForLabel(el(app, "study.front"), Self.cards[0].front, timeout: 15)
    el(app, "study.card").tap()
    waitForLabel(el(app, "study.back"), Self.cards[0].back, timeout: 5)
    snapshot("latency-live-revealed", appearance: .light)
    // Drag up (good): `swipeEnded` starts the measure like a tap (#9). Slow and held: see StudyUITests.
    let card = el(app, "study.card")
    let from = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -0.13 * card.frame.width)),
               withVelocity: .slow, thenHoldForDuration: 0.3)
    waitForLabel(el(app, "study.front"), Self.cards[1].front, timeout: 15)
    snapshot("latency-live-next-card", appearance: .light)
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.back"), Self.cards[1].back, timeout: 5)
    el(app, "study.rate.good").tap()
    waitForLabel(el(app, "study.message"), "All caught up", timeout: 15)
    XCTAssertTrue(el(app, "study.nextDue").waitFor(timeout: 5), "study.nextDue missing")
    snapshot("latency-live-caught-up", appearance: .light)
    XCTAssertEqual(app.alerts.count, 0, "an alert is shown")

    // The background flush sends the buffer (spec 029); nothing pending is dropped since both measures ended.
    backgroundAndReactivate(app)
    var latency: [[String: Any]] = []
    XCTAssertTrue(poll(timeout: 20) {
      latency = ((try? self.json(url + "/activity?limit=1000") as? [[String: Any]]) ?? [])
        .filter { $0["kind"] as? String == "study_latency" }
      return latency.count >= 2
    }, "study_latency events in GET /activity: \(latency.count)")
    Thread.sleep(forTimeInterval: 2)  // a third event, if any, would arrive now
    latency = try XCTUnwrap(json(url + "/activity?limit=1000") as? [[String: Any]])
      .filter { $0["kind"] as? String == "study_latency" && (isoDate($0["at"]) ?? .distantPast) >= start }
    attach(latency, "study-latency-activity")
    XCTAssertEqual(latency.count, 2, "one study_latency per rating")

    let byOutcome = Dictionary(latency.map { (($0["data"] as? [String: Any])?["outcome"] as? String ?? "?", $0) }) {
      a, _ in a
    }
    for outcome in ["next_card", "caught_up"] {
      let event = try XCTUnwrap(byOutcome[outcome], "no \(outcome) study_latency: \(latency)")
      XCTAssertTrue(event["card_id"] is NSNull || event["card_id"] == nil, "\(outcome): card_id \(event["card_id"]!)")
      let data = try XCTUnwrap(event["data"] as? [String: Any])
      XCTAssertEqual(Set(data.keys), Self.dataKeys, "\(outcome): data keys")
      func ms(_ key: String) -> Int? { data[key] as? Int }
      let server = try XCTUnwrap(ms("server_ms"), "\(outcome): server_ms is null (Server-Timing not parsed)")
      let review = try XCTUnwrap(ms("review_ms")), request = try XCTUnwrap(ms("request_ms"))
      let render = try XCTUnwrap(ms("render_ms")), total = try XCTUnwrap(ms("total_ms"))
      let refill = ms("refill_ms")
      if outcome == "next_card" {
        XCTAssertTrue(data["refill_ms"] is NSNull, "next_card: refill_ms \(data["refill_ms"]!)")
      } else {
        XCTAssertNotNil(refill, "caught_up: refill_ms is null")
      }
      XCTAssertEqual(request, review + (refill ?? 0), "\(outcome): request_ms")
      XCTAssertTrue(server >= 0 && server <= review, "\(outcome): server_ms \(server) vs review_ms \(review)")
      XCTAssertTrue(render >= 0 && total >= request && total <= 60_000, "\(outcome): \(data)")
      XCTAssertLessThanOrEqual(abs(total - (request + render)), 2, "\(outcome): total ≈ request + render: \(data)")
      print("STUDY-LATENCY \(outcome): total \(total) request \(request) review \(review) refill \(String(describing: refill)) "
            + "server \(server) render \(render)")
    }

    // PostHog: one anonymized `study_latency` capture per stored event (decision 6).
    var captured: [[String: Any]] = []
    XCTAssertTrue(poll(timeout: 15) {
      captured = ((try? self.json(capture + "/captured") as? [[String: Any]]) ?? [])
        .filter { $0["event"] as? String == "study_latency" }
      return captured.count >= 2
    }, "PostHog study_latency captures: \(captured.count)")
    Thread.sleep(forTimeInterval: 2)
    captured = try XCTUnwrap(json(capture + "/captured") as? [[String: Any]])
      .filter { $0["event"] as? String == "study_latency" }
    attach(captured, "study-latency-posthog")
    XCTAssertEqual(captured.count, 2, "one PostHog study_latency per rating")
    let me = try XCTUnwrap(json(url + "/me") as? [String: Any])
    let forbidden = ["session", "card_id", "tz", "id", "email"]
    for event in latency {
      let data = event["data"] as! [String: Any]
      let outcome = data["outcome"] as! String
      let match = try XCTUnwrap(captured.first { ($0["properties"] as? [String: Any])?["outcome"] as? String == outcome })
      let props = match["properties"] as! [String: Any]
      for key in Self.dataKeys {
        XCTAssertEqual("\(props[key] ?? "missing")", "\(data[key] ?? "missing")", "PostHog \(outcome).\(key)")
      }
      XCTAssertEqual(props["refill"] as? Bool, !(data["refill_ms"] is NSNull), "PostHog \(outcome).refill")
      XCTAssertEqual(props["app"] as? String, "la-carte")
      XCTAssertEqual(props["source"] as? String, "ios")
      for key in ["app_version", "build", "os"] {
        XCTAssertEqual(props[key] as? String, event[key] as? String, "PostHog \(outcome).\(key)")
      }
      for key in forbidden { XCTAssertNil(props[key], "PostHog \(outcome) carries \(key)") }
      let options = match["options"] as? [String: Any]
      XCTAssertEqual(options?["process_person_profile"] as? Bool, false, "process_person_profile")
      let distinct = match["distinct_id"] as? String ?? ""
      XCTAssertFalse(distinct.isEmpty, "distinct_id")
      for value in me.values.compactMap({ $0 as? String }) {
        XCTAssertNotEqual(distinct, value, "distinct_id is an account value")
      }
      let at = try XCTUnwrap(isoDate(event["at"])), ts = try XCTUnwrap(isoDate(match["timestamp"]))
      XCTAssertLessThan(abs(at.timeIntervalSince(ts)), 0.002, "PostHog timestamp \(ts) != at \(at)")
    }
    XCTAssertEqual(Set(captured.compactMap { $0["distinct_id"] as? String }).count, 1, "one daily id")
  }

  // MARK: - Helpers

  private func isoDate(_ value: Any?) -> Date? {
    guard let string = value as? String else { return nil }
    for options: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds],
                                                  [.withInternetDateTime]] {
      let formatter = ISO8601DateFormatter()
      formatter.formatOptions = options
      if let date = formatter.date(from: string) { return date }
    }
    return nil
  }

  private func attach(_ object: Any, _ name: String) {
    let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
    print("\(name.uppercased()) " + String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\n", with: " "))
  }

  /// Status and `Server-Timing` header of a GET.
  private func fetch(_ url: String, auth: Bool) -> (Int, String?) {
    var request = URLRequest(url: URL(string: url)!)
    if auth, let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    nonisolated(unsafe) var response: HTTPURLResponse?
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: request) { _, r, _ in
      response = r as? HTTPURLResponse
      done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + liveRequestTimeout)
    return (response?.statusCode ?? -1, response?.value(forHTTPHeaderField: "Server-Timing"))
  }

  private func json(_ url: String) throws -> Any {
    var request = URLRequest(url: URL(string: url)!)
    if let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    nonisolated(unsafe) var result: Data?
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: request) { data, _, _ in
      result = data
      done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + liveRequestTimeout)
    let data = try XCTUnwrap(result, "no response from \(url)")
    return try JSONSerialization.jsonObject(with: data)
  }
}
