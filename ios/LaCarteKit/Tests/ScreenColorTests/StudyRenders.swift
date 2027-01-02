import APIClient
import ComposableArchitecture
import Foundation
import SwiftUI
import Testing

@testable import CurvesFeature
@testable import DesignSystem
@testable import SettingsFeature
@testable import StudyFeature

/// The real `StudyView` drawn to PNGs in known states, for design reviews: no simulator UI, no hand-built mocks.
/// Off by default; `scripts/ios-test.sh --render -only-testing:ScreenColorTests/StudyRenders` turns it on and writes
/// `screen-study-<state>-<theme>-<scheme>.png` (docs/testing.md). To add a state, add a line to `catalogue`.
///
/// Uses only `cards`, `phase`, `isRevealed`, `swipeEase`, `editing`, `draft`, `ladder`, `notice`, `history` and
/// `revisiting` (and `placePick`, `networkMaps` for spec 051), so feature branches merge cheaply.
/// Not here: the next card's fade-in (spec 017) is view animation, not store state, so it has no state to render.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"] != nil), .serialized)
struct StudyRenders {
  /// Light, dark, forest; System (on a dark device) only for the empty and done screens.
  static let looks = [
    Look(theme: .light, scheme: .light, palette: .light),
    Look(theme: .dark, scheme: .dark, palette: .dark),
    Look(theme: .forest, scheme: .dark, palette: .forest),
  ]
  static let system = Look(theme: .system, scheme: .dark, palette: .dark)

  /// One state per render: its file name part, and the store state.
  static var catalogue: [(name: String, state: StudyFeature.State, system: Bool)] {
    var shots: [(String, StudyFeature.State, Bool)] = []
    for (tier, card) in Fixture.fronts {
      shots.append(("front-\(tier)", studying(card), false))
    }
    shots.append(("revealed-short", studying(Fixture.short, revealed: true), false))
    shots.append(("revealed-long", studying(Fixture.longAnswer, revealed: true), false))
    // Spec 039: each mock-transit card (`screen-study-station-<name>-<q|rev>-…png`).
    let stations = ["chatelet", "chatelet-lines", "defense", "agnettes", "pelleport", "republique"]
    for (name, card) in zip(stations, [Card].transitFixtures) {
      shots.append(("station-\(name)-q", studying(card), false))
      shots.append(("station-\(name)-rev", studying(card, revealed: true), false))
    }
    // Spec 051: Châtelet's place card on the Paris map: question, right, wrong, gave up (a dot tap reveals at once).
    let place = [Card].placeFixtures[1]
    for (name, pick, revealed) in [
      ("q", nil, false), ("right", "Châtelet", true), ("wrong", "Les Halles", true),
      ("gaveup", nil, true),
    ] as [(String, String?, Bool)] {
      var state = studying(place, revealed: revealed)
      state.placePick = pick
      state.networkMaps = [NetworkMap.parisFixture.version: .parisFixture]
      shots.append(("place-\(name)", state, false))
    }
    // Spec 064: La Défense, a single-line station: one roundel and no mark on both faces.
    for (name, revealed) in [("single-q", false), ("single-gaveup", true)] {
      var state = studying([Card].placeFixtures[0], revealed: revealed)
      state.networkMaps = [NetworkMap.parisFixture.version: .parisFixture]
      shots.append(("place-\(name)", state, false))
    }
    // Spec 052: the "where is it" map cards, 049's static map (no network map yet) and the zoomable one, front; the
    // zoomable Châtelet revealed (`screen-study-map<049|052>-<name>-…png`).
    let maps = [Card].stationMapFixtures
    for (name, card) in [("chatelet", maps[0]), ("grandsboulevards", maps[3]), ("defense", maps[2])] {
      shots.append(("map049-\(name)", studying(card), false))
      var zoomable = studying(card)
      zoomable.networkMaps = [NetworkMap.parisFixture.version: .parisFixture]
      shots.append(("map052-\(name)", zoomable, false))
    }
    var revealedMap = studying(maps[0], revealed: true)
    revealedMap.networkMaps = [NetworkMap.parisFixture.version: .parisFixture]
    shots.append(("map052-chatelet-rev", revealedMap, false))
    // Spec 061 N14: the lines-map card's square, front and revealed (`screen-study-map049-lines-<q|rev>-…png`).
    shots.append(("map049-lines-q", studying(maps[1]), false))
    shots.append(("map049-lines-rev", studying(maps[1], revealed: true), false))
    // A held rating drag (spec 019): the dial is centred, since the touch point is view state. The store holds the
    // projected value only, so an "up" drag renders as the "right" one of the same length (UI tests hold it with
    // `-studySwipePreviewUp`). Forgot, Hard, dead zone left, touch-down, dead zone right, Got it, Easy.
    for ease in [0.0, 0.25, 0.42, 0.5, 0.58, 0.76, 1.0] {
      var state = studying(Fixture.short, revealed: true)
      state.swipeEase = ease
      shots.append(("drag-\(String(format: "%03d", Int((ease * 100).rounded())))", state, false))
    }
    var editing = studying(Fixture.medium, revealed: true)
    editing.editing = .back
    editing.draft = Fixture.medium.back
    shots.append(("editing-back", editing, false))
    var empty = StudyFeature.State()
    empty.phase = .empty
    shots.append(("empty", empty, true))
    var done = StudyFeature.State()
    done.phase = .caughtUp(nextDue: .now + 3.5 * 3600)  // "Next card in 3 hours"
    shots.append(("done", done, true))
    // Spec 035: the memory chart in the mark's place (Reduce Motion: the chart as it lands).
    // Decision 4's main case for curves-firstDay: every card first reviewed minutes ago, so now sits on the plot's left
    // edge. curves-allOnly: nothing reviewed today, so the chart shows every reviewed card.
    for (name, curves) in [
      ("curves-today", Curves.renderState(.preview)), ("curves-allOnly", Curves.renderState(.renderAll, history: [])),
      ("curves-firstDay", Curves.renderState(.firstDay)),
    ] {
      var state = done
      state.curves = curves
      shots.append((name, state, false))
    }
    // Spec 021's milestone ladder: the mockup's five counters and the three step notices.
    for (name, stats) in Ladders.states {
      var state = studying(Fixture.short)
      state.ladder = Ladder(stats: stats)
      shots.append(("ladder-\(name)", state, false))
    }
    for (name, step) in [("atrisk", "At risk"), ("reviews", "Reviews"), ("new", "15 new")] {
      var state = studying(Fixture.short)
      state.notice = .stepDone(step)
      shots.append(("notice-\(name)", state, false))
    }
    // Spec 038: a past card after a back swipe, from Study and from "All caught up".
    var past = Fixture.medium
    past.lastReview = .now
    var revisit = studying(Fixture.short)
    revisit.history = [.init(card: past, rating: .good)]
    revisit.revisiting = 0
    shots.append(("revisit", revisit, false))
    var revisitDone = done
    revisitDone.history = revisit.history
    revisitDone.revisiting = 0
    shots.append(("revisit-caughtup", revisitDone, false))
    return shots
  }

  /// Spec 056: the location cards (`screen-study-geo-<name>-…png`): Lyon's place card front, pinned 39 km off, then
  /// revealed close, far, right and given up; Brest's name card hidden and revealed; the Eiffel Tower (Paris) front;
  /// the Arc de Triomphe revealed; Tokyo (world) front and right; the map loading and failed.
  static var geoCatalogue: [(name: String, state: StudyFeature.State)] {
    let cards = [Card].geoFixtures
    let maps = [AreaMap.franceFixture, .parisFixture, .worldFixture]
    func geo(_ card: Card, pin: CGPoint? = nil, revealed: Bool = false) -> StudyFeature.State {
      var state = studying(card, revealed: revealed)
      state.geoPin = pin
      state.areaMaps = Dictionary(uniqueKeysWithValues: maps.map { ($0.version, $0) })
      return state
    }
    // taps.json: 39 km, 149 km and 0 km from Lyon.
    let close = CGPoint(x: 0.389379, y: 0.122876)
    let far = CGPoint(x: 0.523157, y: -0.086152)
    let lyon = CGPoint(x: 0.339213, y: 0.08107)
    var loading = geo(cards[0])
    loading.areaMaps = [:]
    var failed = loading
    failed.areaMapFailed = true
    return [
      ("place-front", geo(cards[0])), ("place-pinned", geo(cards[0], pin: close)),
      ("place-close", geo(cards[0], pin: close, revealed: true)),
      ("place-far", geo(cards[0], pin: far, revealed: true)),
      ("place-right", geo(cards[0], pin: lyon, revealed: true)), ("place-gaveup", geo(cards[0], revealed: true)),
      ("name-front", geo(cards[1])), ("name-revealed", geo(cards[1], revealed: true)),
      ("paris-place-front", geo(cards[2])), ("paris-name-revealed", geo(cards[3], revealed: true)),
      ("world-front", geo(cards[4])),
      ("world-right", geo(cards[4], pin: GeoMath.project(.worldFixture, lat: 35.6762, lon: 139.6503), revealed: true)),
      ("loading", loading), ("error", failed),
    ]
  }

  /// Spec 056's location cards alone: `-only-testing:ScreenColorTests/StudyRenders/geo()`.
  @Test func geo() throws {
    let dir = try #require(ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"])
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (name, state) in Self.geoCatalogue {
      for look in Self.looks {
        let view = StudyView(store: Store(initialState: state) { EmptyReducer() })
          .environment(\._accessibilityReduceMotion, true)
        _ = try Screen(view, look, name: "study-geo-\(name)")
      }
    }
    try Self.renderInhale(Self.geoCatalogue.first { $0.name == "place-pinned" }!.state, name: "study-geo-place-pinned")
  }

  /// Spec 056 "Pending: Inhale": Lyon's card with a pin dropped, held still at the breath's deepest point
  /// (`screen-study-geo-place-pinned-inhale-…png`), and the Reduce Motion tint (`…-reducemotion-…png`):
  /// `-only-testing:ScreenColorTests/StudyRenders/placePending()`.
  @Test func placePending() throws {
    let state = Self.geoCatalogue.first { $0.name == "place-pinned" }!.state
    try Self.renderInhale(state, name: "study-geo-place-pinned")
    for look in Self.looks {
      let view = StudyView(store: Store(initialState: state) { EmptyReducer() })
        .environment(\._accessibilityReduceMotion, true)
        .environment(\.isInhaleStill, true)
      _ = try Screen(view, look, name: "study-geo-place-pinned-reducemotion")
    }
  }

  /// A pending state with motion on, the inhale settled.
  static func renderInhale(_ state: StudyFeature.State, name: String) throws {
    let dir = try #require(ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"])
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for look in Self.looks {
      let view = StudyView(store: Store(initialState: state) { EmptyReducer() }).environment(\.isInhaleStill, true)
      _ = try Screen(view, look, name: "\(name)-inhale")
    }
  }

  static func studying(_ card: Card, revealed: Bool = false) -> StudyFeature.State {
    var state = StudyFeature.State()
    state.cards = IdentifiedArray(uniqueElements: [card] + [Card].fixtures)
    state.phase = .studying
    state.isRevealed = revealed
    return state
  }

  /// Drawn by `Screen` (`layer.render`, Liquid Glass hidden). `drawHierarchy(in:afterScreenUpdates: true)` would keep
  /// the glass, but in this test process it returns a blank white image (tried 2026-11-22, with and without a scene).
  @Test func study() throws {
    let dir = try #require(ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"])
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    var count = 0
    for (name, state, withSystem) in Self.catalogue {
      for look in Self.looks + (withSystem ? [Self.system] : []) {
        // Writes screen-study-<name>-<theme>-<scheme>.png.
        // Reduce Motion: the logo as it lands (this render drops 3D transforms, so it can't draw the tilt).
        let view = StudyView(store: Store(initialState: state) { EmptyReducer() })
          .environment(\._accessibilityReduceMotion, true)
        _ = try Screen(view, look, name: "study-\(name)")
        count += 1
      }
    }
    print("StudyRenders: \(count) PNGs in \(dir)")
    print("StudyRenders: Liquid Glass hidden in these renders; judge glass on UI-test screenshots")
  }

  /// Spec 035's morph, one frame per progress, normal and Reduce Motion: `screen-study-curvesMorph-<motion>-<p>-…png`.
  @Test func curvesMorph() throws {
    let state = Curves.renderState(.preview)
    for reduceMotion in [false, true] {
      for progress in [0, 0.25, 0.5, 0.75, 1] {
        let morph = CurvesMorph(
          progress: progress, plot: state.plot, canOpen: true, reduceMotion: reduceMotion,
          message: { isChartShown in
            VStack(spacing: Theme.Spacing.s) {
              Text(isChartShown ? "Forgetting curves" : "All caught up").font(.cardFace).foregroundStyle(Theme.ink)
              Text(isChartShown ? "The chance you recall each card, fading over time." : "Next card in 3 hours")
                .font(.meta).foregroundStyle(Theme.secondaryInk)
            }
          }
        )
        let view = morph
          .padding(.horizontal, Theme.Spacing.m)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Theme.background)
          // The launch mark as it lands: this render can't run its draw-in.
          .environment(\._accessibilityReduceMotion, true)
        let motion = reduceMotion ? "reduced" : "normal"
        for look in Self.looks {
          _ = try Screen(view, look, name: "study-curvesMorph-\(motion)-\(Int(progress * 100))")
        }
      }
    }
  }

  /// AC 14: the all-cards chart with 2,000 cards (10 reviews each, all in the window): the plot and its first frame in
  /// under 500 ms, PNG export included (fastest of 3 runs). A small chart is drawn first, so the timing leaves out the
  /// renderer's warm-up. Writes `screen-study-curves-2000-…png`.
  @Test func curvesAtScale() throws {
    let now = Date.now
    var chart = CurvesFeature.State()
    chart.isChartShown = true
    func screen(_ name: String) throws {
      var state = StudyFeature.State()
      state.phase = .caughtUp(nextDue: now + 3.5 * 3600)
      state.curves = chart
      let view = StudyView(store: Store(initialState: state) { EmptyReducer() })
        .environment(\._accessibilityReduceMotion, true)
      _ = try Screen(view, Self.looks[0], name: name)
    }
    let curves = Curves.large(2_000, now: now)
    let few = Array(curves.cards.prefix(3))
    chart.plot = MemoryPlot(Curves(decay: curves.decay, cards: few), history: Set(few.map(\.id)), now: now)
    try screen("study-curves-2000-warmup")

    let clock = ContinuousClock()
    let runs = try (0..<3).map { _ in
      try clock.measure {
        chart.plot = MemoryPlot(curves, history: [], now: now)
        try screen("study-curves-2000")
      }
    }
    print("StudyRenders: 2,000 cards x 10 reviews, plot + first frame in \(runs)")
    #expect(runs.min()! < .milliseconds(500))
  }

  /// Spec 052's gallery: the zoomable station map at its start, zoomed out to 1×, panned at 3× (no roundels), and La
  /// Défense at its start, each in the card's 340 pt square: `screen-study-mapzoom-<state>-…png`.
  @Test func stationMapZoom() throws {
    let map = NetworkMap.parisFixture
    let cards = [Card].stationMapFixtures.compactMap(\.transit?.map)
    let states = [
      ("chatelet-start", PlaceMap(map: map, card: cards[0], frozen: false)),
      ("chatelet-zoomedout", PlaceMap(map: map, card: cards[0], frozen: false, zoom: 1)),
      ("chatelet-panned", PlaceMap(map: map, card: cards[0], frozen: false, zoom: 3, center: CGPoint(x: 0.1, y: -0.1))),
      ("defense-start", PlaceMap(map: map, card: cards[2], frozen: false)),
    ]
    for (name, placeMap) in states {
      for look in Self.looks {
        let view = placeMap
          .frame(width: Theme.Station.maxWidth, height: Theme.Station.maxWidth)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Theme.background)
          .environment(\._accessibilityReduceMotion, true)
        _ = try Screen(view, look, name: "study-mapzoom-\(name)")
      }
    }
  }

  /// Spec 066's landmarks on the hidden Châtelet place card's map at ≈ 3.8×, ≈ 6× and ≈ 6.8× (AC 9), centred on
  /// Châtelet, in the phone's 402 × 468 map slot on a full screen: `screen-study-place-landmarks-<zoom>x-…png`.
  @Test func placeLandmarks() throws {
    let map = NetworkMap.parisFixture
    let chatelet = try #require(map.stations.first { $0.name == "Châtelet" })
    for (zoom, name) in [(3.8, "3.8"), (6, "6"), (6.8, "6.8")] {
      for look in Self.looks {
        let view = PlaceMapSlot { insets in
          PlaceMap(map: map, insets: insets, zoom: zoom, center: CGPoint(x: chatelet.x, y: chatelet.y))
        }
        .frame(width: 402, height: 468)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .environment(\._accessibilityReduceMotion, true)
        _ = try Screen(view, look, name: "study-place-landmarks-\(name)x")
      }
    }
  }

  /// Spec 021's popover rows, on a surface stand-in for the system glass: `screen-study-milestones-<state>-…png`.
  @Test func milestones() throws {
    for (name, stats) in Ladders.states {
      for look in Self.looks {
        let list = MilestonesList(rows: Ladder(stats: stats).rows)
          .frame(width: 220)
          .background(Theme.surface, in: .rect(cornerRadius: 20))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Theme.background)
        _ = try Screen(list, look, pointHeight: 300, name: "study-milestones-\(name)")
      }
    }
  }

  /// Spec 017's candidate layouts side by side, revealed, light: `screen-study-layout-<A-D>-q<question>-a<lines>.png`
  /// (question: its line count, or `w<percent>` for a single line filling that share of the column). Only cards
  /// where the layouts differ: a side of 3+ lines, or a 2+ line answer under a question D lays it inside.
  @Test func layouts() throws {
    let defaultLayout = StudyCardView.textLayout
    defer { StudyCardView.textLayout = defaultLayout }
    let questions = CardLines.questions.map { ("\($0.0)", $0.1, $0.0) } + CardLines.singleLines.map { ("w\($0.0)", $0.1, 1) }
    for (layout, letter) in zip(StudyCardView.TextLayout.allCases, ["A", "B", "C", "D"]) {
      StudyCardView.textLayout = layout
      for (q, question, lines) in questions {
        for (a, answer) in CardLines.answers where lines >= 3 || a >= 3 || (a >= 2 && CardLines.wide.contains(question)) {
          let state = Self.studying(CardLines.card(question, answer), revealed: true)
          _ = try Screen(StudyView(store: Store(initialState: state) { EmptyReducer() }), Self.looks[0],
                         name: "study-layout-\(letter)-q\(q)-a\(a)")
        }
      }
    }
  }

  /// Layout D under a 2-line question that fills ~68 % of the column, revealed, light: a short answer, centred, and a
  /// long one, leading; both in the full column (`screen-study-d-wrapped-<short|long>.png`, amended 2026-11-22).
  @Test func layoutDNarrowWrappingQuestion() throws {
    let dir = try #require(ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"])
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (name, answer) in [("short", "Wolfgang Amadeus Mozart"), ("long", CardLines.answers[2].1)] {
      let state = Self.studying(CardLines.card(CardLines.narrowWrapping, answer), revealed: true)
      _ = try Screen(StudyView(store: Store(initialState: state) { EmptyReducer() }), Self.looks[0],
                     name: "study-d-wrapped-\(name)")
    }
  }

  /// Line breaking (docs/design-system.md), revealed, light and dark: a short phrase, a wrapping question, and a long
  /// one-word card that must hyphenate, not balance, and a question just over one line whose balanced widest line still
  /// fills 85 % of the column (`screen-study-wrap-<phrase|question|compound|wide>-<theme>-<scheme>.png`).
  @Test func lineBreaking() throws {
    let dir = try #require(ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"])
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let cards = [
      ("phrase", CardLines.card("to run, ran, run", "courir, couru, courant (v., irregular)")),
      ("question", CardLines.card("What is the largest planet in the Solar System?", "Jupiter, a gas giant mostly made of hydrogen and helium")),
      ("compound", CardLines.card("Donaudampfschifffahrtsgesellschaftskapitän", "Danube steamship company captain")),
      // Just over one line: balanced, its widest line is still over 85 % of the column, so the long leading answer
      // takes that line's width (layout D).
      ("wide", CardLines.card(
        "Which river flows through Vienna, Budapest, Belgrade and Bratislava?",
        "The Danube, Europe's second-longest river: it rises in the Black Forest and runs through ten countries to the Black Sea"
      )),
    ]
    for (name, card) in cards {
      for look in Self.looks.prefix(2) {
        _ = try Screen(StudyView(store: Store(initialState: Self.studying(card, revealed: true)) { EmptyReducer() }),
                       look, name: "study-wrap-\(name)")
      }
    }
  }

  /// Spec 042's long answers, revealed, light and dark: back B under a centred question (column and layout D), and
  /// description P (long) or a short one revealed on a name card, without and with a photo, and P as the revealed
  /// prompt of a card with no photo (`screen-study-042-<case>-<theme>-<scheme>.png`). Synthetic texts only.
  @Test func longAnswers() throws {
    let dir = try #require(ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"])
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let back = "The shared configuration repository and build system that owns service routes, releases, and cluster "
      + "settings."
    let long = "PRX (radio side). Head of audio/video distribution projects, North Radio group. Main scoping contact: "
      + "ingest workflow, SFTP drop to the partner portal; entry point for the named radio tech contact (compliance "
      + "referent still TBD)."
    func person(_ description: String, photo: Bool, asking prompt: String = "name") -> Card {
      let fields = ["photo": photo ? "https://invalid.example/p.jpg" : "", "name": "Lise Moreau", "description": description]
      let answer = ["photo", "name", "description"].filter { $0 != prompt }
      return Card(id: UUID(), type: .person, prompt: [prompt], answer: answer, fields: fields,
                  front: "", back: "", due: Fixture.date, createdAt: Fixture.date, updatedAt: Fixture.date)
    }
    let cards = [
      ("basic-long-answer", CardLines.card("Platform repo?", back)),
      ("basic-long-answer-layoutD", CardLines.card("Which internal tool owns the service routes and the release settings?", back)),
      ("person-nophoto-description-long", person(long, photo: false)),
      ("person-nophoto-description-short", person("Audio lead, North Radio.", photo: false)),
      ("person-photo-description", person(long, photo: true)),
      ("person-nophoto-description-prompt", person(long, photo: false, asking: "description")),
    ]
    for (name, card) in cards {
      for look in Self.looks.prefix(2) {
        _ = try Screen(StudyView(store: Store(initialState: Self.studying(card, revealed: true)) { EmptyReducer() }),
                       look, name: "study-042-\(name)")
      }
    }
  }

  /// Person cards (spec 014d), light and dark: every direction with a short, a long and no description, before and
  /// after reveal, with and without a photo (`screen-study-person-<photo|name|desc|nophoto-name|nophoto-desc>-<short|long|none>-<q|rev>-<theme>-<scheme>.png`). The photo
  /// URL never loads, so the placeholder stands in for it.
  @Test func personCards() throws {
    let dir = try #require(ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"])
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let date = Date(timeIntervalSince1970: 1_767_225_600)
    let descriptions = [
      ("short", "runs the bakery"),
      ("long", "runs the bakery on the corner of Elm Street and sings in the choir every Sunday morning with her two sisters"),
      ("none", ""),
    ]
    let directions = [
      ("photo", ["photo"], ["name", "description"]),
      ("name", ["name"], ["photo", "description"]),
      ("desc", ["description"], ["photo", "name"]),
      ("nophoto-name", ["name"], ["description"]),
      ("nophoto-desc", ["description"], ["name"]),
    ]
    for (length, description) in descriptions {
      for (direction, prompt, answer) in directions where !(description.isEmpty && direction.hasSuffix("desc")) {
        let photo = direction.hasPrefix("nophoto") ? "" : "https://invalid.example/p.jpg"
        let fields = ["photo": photo, "name": "Ada Example", "description": description]
        let card = Card(id: UUID(), type: .person, prompt: prompt, answer: answer, fields: fields,
                        front: "", back: "", due: date, createdAt: date, updatedAt: date)
        for revealed in [false, true] {
          for look in Self.looks.prefix(2) {
            _ = try Screen(StudyView(store: Store(initialState: Self.studying(card, revealed: revealed)) { EmptyReducer() }),
                           look, name: "study-person-\(direction)-\(length)-\(revealed ? "rev" : "q")")
          }
        }
      }
    }
  }

  /// Spec 063's description shapes, light and dark, on the prompt side (description asked) and the answer side (name
  /// asked, with and without a photo): `screen-study-063-<short|dash|list>-<desc-q|name-rev|nophoto-rev>-<theme>-<scheme>.png`.
  /// Synthetic people only.
  @Test func personDescriptionShapes() throws {
    let dir = try #require(ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"])
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let descriptions = [
      ("short", "Pastry chef, Lyon."),
      ("dash", "Head of Platform Partnerships, Northern Europe, Copenhagen. — Previously ran developer relations at "
        + "Contoso (2019–2024) and co-founded a small analytics studio; joined Fabrikam in Sep 2025."),
      ("list", "Staff Engineer, Payments, Oslo. — Works on the ledger: refunds, payouts and reconciliation; runs the "
        + "on-call rota; also mentors two new hires."),
    ]
    let sides = [("desc-q", ["description"], ["photo", "name"], false, true),
                 ("name-rev", ["name"], ["photo", "description"], true, true),
                 ("nophoto-rev", ["name"], ["description"], true, false)]
    for (shape, description) in descriptions {
      for (side, prompt, answer, revealed, photo) in sides {
        let fields = ["photo": photo ? "https://invalid.example/p.jpg" : "", "name": "Ada Example",
                      "description": description]
        let card = Card(id: UUID(), type: .person, prompt: prompt, answer: answer, fields: fields,
                        front: "", back: "", due: Fixture.date, createdAt: Fixture.date, updatedAt: Fixture.date)
        for look in Self.looks.prefix(2) {
          _ = try Screen(StudyView(store: Store(initialState: Self.studying(card, revealed: revealed)) { EmptyReducer() }),
                         look, name: "study-063-\(shape)-\(side)")
        }
      }
    }
  }

  /// A person card's description, short / medium / long, as the prompt and as the caption, with System and with
  /// spec 041's typewriter and heavier first letter, light
  /// (`screen-study-wrap-<short|medium|long>-<desc-q|name-rev>-<default|both>-light-light.png`).
  @Test func personWrap() throws {
    let dir = try #require(ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"])
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let descriptions = [
      ("short", "Product designer at Northwind, Lisbon; leads the onboarding redesign since March 2025."),
      ("medium", Fixture.dashedDescription),
      ("long", "Head of Platform Partnerships, Northern Europe, based in Copenhagen. — Previously ran developer "
        + "relations at Contoso (2019–2024) and co-founded a small analytics studio; speaks at the yearly "
        + "Nordic Cloud Summit; joined Fabrikam in Sep 2025."),
    ]
    let directions = [("desc-q", ["description"], ["photo", "name"], false),
                      ("name-rev", ["name"], ["photo", "description"], true)]
    let styles = [("default", CardStyle.standard), ("both", CardStyle(typeface: .americanTypewriter, firstLetter: true))]
    for (length, description) in descriptions {
      let fields = ["photo": "https://invalid.example/p.jpg", "name": "Ada Example", "description": description]
      for (direction, prompt, answer, revealed) in directions {
        let card = Card(id: UUID(), type: .person, prompt: prompt, answer: answer, fields: fields,
                        front: "", back: "", due: Fixture.date, createdAt: Fixture.date, updatedAt: Fixture.date)
        for (styleName, style) in styles {
          _ = try Screen(
            StudyView(store: Store(initialState: Self.studying(card, revealed: revealed)) { EmptyReducer() })
              .environment(\.cardStyle, style),
            Self.looks[0], name: "study-wrap-\(length)-\(direction)-\(styleName)"
          )
        }
      }
    }
  }

  /// Spec 041's card styles, light and dark: a question and the long answer, revealed
  /// (`screen-study-style-<default|typewriter|firstLetter|both>-<question|longAnswer>-<theme>-<scheme>.png`).
  @Test func cardStyles() throws {
    let dir = try #require(ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"])
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let styles = [
      ("default", CardStyle.standard),
      ("typewriter", CardStyle(typeface: .americanTypewriter, firstLetter: false)),
      ("firstLetter", CardStyle(typeface: .system, firstLetter: true)),
      ("both", CardStyle(typeface: .americanTypewriter, firstLetter: true)),
    ]
    let cards = [("question", Self.studying(Fixture.medium)), ("longAnswer", Self.studying(Fixture.longAnswer, revealed: true))]
    for (styleName, style) in styles {
      for (cardName, state) in cards {
        for look in Self.looks.prefix(2) {
          _ = try Screen(StudyView(store: Store(initialState: state) { EmptyReducer() }).environment(\.cardStyle, style),
                         look, name: "study-style-\(styleName)-\(cardName)")
        }
      }
    }
  }

  /// Settings with "Heavier first letter" on, light and dark, to judge the switch (spec 041, "Switch colour"):
  /// `screen-settings-firstLetterOn-<theme>-<scheme>.png`.
  @Test func settingsFirstLetterOn() throws {
    let dir = try #require(ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"])
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let state = SettingsFeature.State()
    state.$cardFirstLetter.withLock { $0 = true }
    for look in Self.looks.prefix(2) {
      _ = try Screen(SettingsView(store: Store(initialState: state) { EmptyReducer() }), look,
                     name: "settings-firstLetterOn")
    }
  }
}

/// Spec 021's mockup states (`docs/design/renders/021/milestone-ladder.png`).
private enum Ladders {
  static func stats(atRisk: (Int, Int), reviews: (Int, Int), newToday: Int, dueNew: Int) -> DeckStats {
    DeckStats(
      total: 120, due: 64, new: 40, reviewedToday: 0, nextDue: nil, newToday: newToday, dueNew: dueNew,
      atRiskTotal: atRisk.1, atRiskDone: atRisk.0, reviewsTotal: reviews.1, reviewsDone: reviews.0
    )
  }

  static let states = [
    ("1-backlog", stats(atRisk: (6, 14), reviews: (6, 52), newToday: 0, dueNew: 40)),
    ("2-reviews", stats(atRisk: (14, 14), reviews: (30, 52), newToday: 0, dueNew: 40)),
    ("3-first-new", stats(atRisk: (14, 14), reviews: (52, 52), newToday: 9, dueNew: 40)),
    ("4-many-new", stats(atRisk: (14, 14), reviews: (52, 52), newToday: 49, dueNew: 30)),
    ("5-normal", stats(atRisk: (0, 0), reviews: (12, 20), newToday: 0, dueNew: 0)),
  ]
}

/// Questions and answers of known rendered line counts on an iPhone 17 Pro at the default text size (spec 017).
enum CardLines {
  static let questions = [
    (1, "la mer"),
    (2, "What is the largest planet in the Solar System?"),
    (2, "Who composed The Magic Flute?"),
    (3, "Which treaty, signed in 1648 in Osnabrück and Münster, ended the Thirty Years' War in Europe?"),
    (5, "Which treaty, signed in 1648 in the cities of Osnabrück and Münster, ended the Thirty Years' War and is "
      + "often cited as the origin of the modern state system?"),
  ]
  /// Single-line questions and the share of the column they fill (percent): layout D's 85 % threshold edges.
  static let singleLines = [
    (74, "the Mediterranean"),
    (89, "Who discovered penicillin?"),
    (92, "the Mediterranean Sea"),
    (98, "What does ephemeral mean?"),
  ]
  /// Wraps, but its widest drawn line fills only ~68 % of the column.
  static let narrowWrapping = "Who composed The Magic Flute?"
  /// The questions layout D lays a leading answer inside: their widest drawn line fills at least 85 % of the column
  /// (the other 2+ line questions: 91-93 %).
  static let wide = questions.filter { $0.0 >= 2 && $0.1 != narrowWrapping }.map(\.1)
    + singleLines.filter { $0.0 >= 85 }.map(\.1)
  static let answers = [
    (1, "the sea"),
    (2, "Jupiter, a gas giant mostly made of hydrogen and helium"),
    (4, "The Peace of Westphalia: two treaties signed in Osnabrück and Münster that ended the war in the Holy Roman "
      + "Empire and the Eighty Years' War between Spain and the Dutch Republic."),
  ]

  static func card(_ front: String, _ back: String) -> Card {
    let date = Date(timeIntervalSince1970: 1_767_225_600)
    return Card(id: UUID(), front: front, back: back, due: date, createdAt: date, updatedAt: date)
  }
}

/// Demo-safe English cards, one per length tier. Spec 017 measures the shown text after trimming: short ≤ 24
/// characters, medium 25–60, long > 60 (or a line break); overflowing is long enough (> 500) that the card scrolls.
private enum Fixture {
  static let date = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01
  /// A long person description with a spaced em dash, parentheses, an en-dash range and a semicolon.
  static let dashedDescription = "Solutions Engineer, Field Engineering EMEA, Lyon. — SE staffed full-time on the "
    + "Harbor Freight Assistant project (Jul 2026–Feb 2027); joined Acme in Jun 2026."

  static func card(_ n: Int, _ front: String, _ back: String) -> Card {
    Card(id: UUID(uuidString: "00000000-0000-0000-0000-0000000001\(n)0")!, front: front, back: back,
         due: date, createdAt: date, updatedAt: date)
  }

  static let short = card(1, "la mer", "the sea")
  static let medium = card(2, "What is the largest planet in the Solar System?", "Jupiter")
  static let long = card(3,
    "Which treaty, signed in 1648, ended the Thirty Years' War and is often cited as the origin of the modern state system?",
    "The Peace of Westphalia")
  static let overflowing = card(4, """
    Read the passage and name the process it describes. Green plants, algae and some bacteria take in light, \
    usually from the sun, and use its energy to turn water and carbon dioxide from the air into sugars. The \
    sugars feed the plant and are stored as starch for later. Oxygen is released as a by-product, through small \
    pores in the leaves. The reaction happens mostly in the leaves, inside small green bodies in each cell that \
    hold a pigment which absorbs red and blue light and reflects green, which is why most plants look green. \
    Almost all life on land depends on it, directly or through the food chain. What is it called?
    """,
    "Photosynthesis: light energy turns water and carbon dioxide into sugar and oxygen, in the chloroplasts of plant cells.")
  static let longAnswer = card(5, "mitochondria",
    "The organelle that produces most of the cell's energy (ATP) through cellular respiration, often called the powerhouse of the cell.")

  static let fronts = [("short", short), ("medium", medium), ("long", long), ("overflowing", overflowing)]
}

extension Curves {
  /// The preview's today plus 150 older cards as a real caught-up deck has them: last reviews mostly over the past
  /// three weeks, a few before the window (they enter at the left edge below 100 %), each with a stability past its
  /// age (it isn't due yet), from barely to far past it.
  static var renderAll: Curves {
    let now = Date.now
    let older = (0..<150).map { index in
      let age = olderAge(index)
      let reviewed = now - age * 86_400
      return CardCurve(
        id: UUID(), stability: olderStability(index, age: age), lastReview: reviewed,
        reviews: [CurveReview(reviewedAt: reviewed, rating: .good)]
      )
    }
    return Curves(decay: preview.decay, cards: preview.cards + older)
  }

  /// A new user's first day: three cards first reviewed minutes ago, nothing earlier.
  static var firstDay: Curves {
    let now = Date.now
    let cards = [(4.0, 300.0), (2.3, 900.0), (0.4, 1_500.0)].map { stability, ago in
      CardCurve(
        id: UUID(), stability: stability, lastReview: now - ago,
        reviews: [CurveReview(reviewedAt: now - ago, rating: stability < 1 ? .again : .good)]
      )
    }
    return Curves(decay: preview.decay, cards: cards)
  }

  /// AC 14's scale: `count` cards with 10 reviews each, all in the window (from 29 days back to the last review), the
  /// newest first; last reviews and stabilities spread as in `renderAll`, ages squeezed into the last 25 days.
  static func large(_ count: Int, now: Date) -> Curves {
    let day: TimeInterval = 86_400
    let cards = (0..<count).map { index in
      let age = olderAge(index) * 25 / 42
      let first = now - 29 * day
      let last = now - age * day
      let times = (0..<10).map { first + last.timeIntervalSince(first) * Double($0) / 9 }
      let reviews = times.enumerated().map { step, time in
        step == 0
          ? CurveReview(reviewedAt: time, rating: .good)
          : CurveReview(
            reviewedAt: time, rating: index % 4 == 0 ? .again : .good, stabilityBefore: Double(step) * 1.5,
            lastReviewBefore: times[step - 1]
          )
      }
      return CardCurve(id: UUID(), stability: olderStability(index, age: age), lastReview: last, reviews: reviews)
    }
    .sorted { $0.lastReview > $1.lastReview }
    return Curves(decay: preview.decay, cards: cards)
  }

  /// Days since an older card's last review: most within three weeks (more of them recent), one in eight 3–6 weeks.
  private static func olderAge(_ index: Int) -> Double {
    let spread = Double(index * 7_919 % 1_000) / 999
    return index % 8 == 7 ? 21 + 21 * spread : 0.3 + 20 * pow(spread, 1.4)
  }

  /// A stability past the card's age: from just due later (×1.05) to well known (×12), plus half a day.
  private static func olderStability(_ index: Int, age: Double) -> Double {
    max(0.5, age) * 1.05 * pow(12 / 1.05, Double(index * 31 % 97) / 96) + 0.5
  }

  /// The chart open on `curves`, drawing the history of the cards in `history` (default: all of them, as for today).
  static func renderState(_ curves: Curves, history: Set<Card.ID>? = nil) -> CurvesFeature.State {
    var state = CurvesFeature.State()
    state.plot = MemoryPlot(curves, history: history ?? Set(curves.cards.map(\.id)), now: .now)
    state.isChartShown = true
    return state
  }
}
