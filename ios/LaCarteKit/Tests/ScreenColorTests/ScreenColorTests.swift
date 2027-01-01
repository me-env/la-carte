import APIClient
import ComposableArchitecture
import CoreGraphics
import SwiftUI
import Testing
import UIKit

@testable import DeckFeature
@testable import DesignSystem
@testable import NoteEditorFeature
@testable import SettingsFeature
@testable import SignInFeature
@testable import StudyFeature

/// Screens rendered in a window per theme × scheme, checked against the colour tokens. These replace the UI suite's
/// per-appearance colour passes (tooling proposal P8 / P4).
///
/// Checks sample bands of the screen (top bar, centre, bottom) and colour shares rather than fixed points, so a layout
/// change doesn't break them. Anything the device draws (status bar, keyboard, sheets, Liquid Glass, swipe actions)
/// stays checked in the UI tests. `scripts/ios-test.sh --render` also writes each render as a PNG.
@MainActor
@Suite(.serialized)
struct ScreenColorTests {
  /// Light, dark, System on a dark device, Forest.
  nonisolated static let looks: [Look] = [
    Look(theme: .light, scheme: .light, palette: .light),
    Look(theme: .dark, scheme: .dark, palette: .dark),
    Look(theme: .system, scheme: .dark, palette: .dark),
    Look(theme: .forest, scheme: .dark, palette: .forest),
  ]

  @Test(arguments: looks)
  func studyFront(_ look: Look) throws {
    var state = StudyFeature.State()
    state.cards = IdentifiedArray(uniqueElements: [Card].fixtures)
    state.phase = .studying
    let screen = try Screen(StudyView(store: Store(initialState: state) { EmptyReducer() }), look)

    screen.expectBackground()
    // Top bar: "3 to review" between the glass circles (glass is checked in the UI tests); the number is the accent
    // (design-system rule 4), the words secondary ink.
    screen.expectText(in: screen.band(0, 0.2, x: 0.3, 0.7), screen.palette.accent, "study.remaining number")
    screen.expectText(in: screen.band(0, 0.2, x: 0.46, 0.7), screen.palette.secondaryInk, "study.remaining words")
    screen.expectText(in: screen.band(0.4, 0.6), screen.palette.ink, "study.front")
    screen.expectText(in: screen.band(0.85, 1), screen.palette.ink, "study.reveal")
    screen.expectNoBlue()
  }

  /// Spec 056 "Pending: Inhale": a dropped pin draws the whole display in toward it, on black, untinted.
  @Test(arguments: looks)
  func pinnedInhalesTheScreen(_ look: Look) throws {
    let view = StudyView(store: Store(initialState: Self.pinned) { EmptyReducer() })
    let screen = try Screen(view.environment(\.isInhaleStill, true), look)

    #expect(screen.share(of: 0x000000, in: screen.band(0, 0.005)) > 0.9, "black above the drawn-in screen")
    // The whole display drawn in, not its safe area: the paper starts within the status bar's height.
    #expect(screen.share(of: screen.palette.background, in: screen.band(0.04, 0.06, x: 0.4, 0.6)) > 0.9, "paper up top")
    #expect(screen.share(of: 0x000000, in: screen.band(0.3, 0.7, x: 0, 0.005)) > 0.9, "black at the left edge")
    #expect(screen.share(of: screen.palette.placeTint, in: screen.band(0.3, 0.7, x: 0.05, 0.1)) < 0.1, "not tinted")
  }

  /// Under Reduce Motion a dropped pin tints the whole screen's paper instead, not only the map's.
  @Test(arguments: looks)
  func pinnedTintsTheScreenUnderReduceMotion(_ look: Look) throws {
    let view = StudyView(store: Store(initialState: Self.pinned) { EmptyReducer() })
      .environment(\._accessibilityReduceMotion, true)
    let screen = try Screen(view, look)

    #expect(screen.share(of: screen.palette.placeTint, in: screen.band(0.95, 1)) > 0.9, "tinted under the home bar")
    #expect(screen.share(of: screen.palette.placeTint, in: screen.band(0.3, 0.7, x: 0, 0.03)) > 0.9, "tinted at the edge")
  }

  static var pinned: StudyFeature.State {
    StudyRenders.geoCatalogue.first { $0.name == "place-pinned" }!.state
  }

  @Test(arguments: looks)
  func studyRevealed(_ look: Look) throws {
    var state = StudyFeature.State()
    state.cards = IdentifiedArray(uniqueElements: [Card].fixtures)
    state.phase = .studying
    state.isRevealed = true
    let screen = try Screen(StudyView(store: Store(initialState: state) { EmptyReducer() }), look)

    screen.expectBackground()
    // Spec 001: the four ratings are plain ink text, no fill, no blue tint.
    let ratings = screen.band(0.85, 1)
    screen.expectText(in: ratings, screen.palette.ink, "study.rate.*")
    #expect(screen.share(of: screen.palette.background, in: ratings) > 0.9, "ratings on the background (no fill)")
    screen.expectNoBlue()
  }

  /// Spec 017 #17: on reveal every question recedes to `recededInk` and the answer is `ink`, whatever the question's
  /// axis. A person card's text prompt recedes too, and a photo prompt's caption rows are the answer, so both `ink`.
  @Test(arguments: looks)
  func revealedWeightTransfer(_ look: Look) throws {
    func screen(_ card: Card, revealed: Bool, reduceMotion: Bool = false) throws -> Screen {
      var state = StudyFeature.State()
      state.cards = [card]
      state.phase = .studying
      state.isRevealed = revealed
      let view = StudyView(store: Store(initialState: state) { EmptyReducer() })
        .environment(\._accessibilityReduceMotion, reduceMotion)
      return try Screen(view, look, name: "study-weight")
    }
    let longAnswer = CardLines.answers[2].1
    for (question, answer) in [
      ("la mer", "the sea"), (CardLines.questions[3].1, "The Peace of Westphalia"),
      ("mitochondria", longAnswer), (CardLines.questions[4].1, longAnswer),
    ] {
      let card = CardLines.card(question, answer)
      // Under Reduce Motion the front's question already sits where the revealed one does (a 3+-line answer lifts it, #14).
      let front = try screen(card, revealed: false, reduceMotion: true), revealed = try screen(card, revealed: true)
      let ink = try #require(front.inkBounds(in: front.band(0.14, 0.85)), "no question drawn")
      front.expectText(in: ink, front.palette.ink, "\(question): study.front before reveal")
      revealed.expectText(in: ink, revealed.palette.recededInk, "\(question): study.front after reveal")
      let below = CGRect(x: 0, y: ink.maxY + 1, width: revealed.size.width, height: revealed.band(0, 0.85).maxY - ink.maxY - 1)
      revealed.expectText(in: below, revealed.palette.ink, "\(question): study.back")
    }

    let date = Date(timeIntervalSince1970: 1_767_225_600)
    let (ink, receded) = (look.palette.ink, look.palette.recededInk)
    for (prompt, answer, nameColor, descriptionColor) in [
      ("name", ["photo", "description"], receded, ink),
      ("description", ["photo", "name"], ink, receded),
      ("photo", ["name", "description"], ink, ink),
    ] {
      let fields = ["photo": "https://invalid.example/p.jpg", "name": "Ada Example", "description": "runs the bakery"]
      let card = Card(id: UUID(), type: .person, prompt: [prompt], answer: answer, fields: fields,
                      front: "", back: "", due: date, createdAt: date, updatedAt: date)
      let revealed = try screen(card, revealed: true)
      // The caption rows (the name, then a one-line description) are the card's last two lines of ink.
      let lines = revealed.inkLines(in: revealed.band(0.14, 0.85))
      try #require(lines.count >= 2, "\(prompt) prompt: caption rows not found: \(lines)")
      revealed.expectText(in: lines[lines.count - 2], nameColor, "\(prompt) prompt: name")
      revealed.expectText(in: lines[lines.count - 1], descriptionColor, "\(prompt) prompt: description")
    }
  }

  /// A person card's long description (docs/design-system.md, "Line breaking"; user bug, v1.0.4: "Jun 2026." alone
  /// under four full lines). As the prompt: left-aligned lines with an even rag and no stub, the block centred on the
  /// screen. As the caption: centred lines within the caption width, the last neither a stub nor the widest.
  /// One sentence with no " — ": spec 063 leaves it unshaped.
  @Test func personDescriptionWrapsEvenly() throws {
    let date = Date(timeIntervalSince1970: 1_767_225_600)
    let description = "Solutions Engineer, Field Engineering EMEA, Lyon, SE staffed full-time on the "
      + "Harbor Freight Assistant project (Jul 2026–Feb 2027), joined Acme in Jun 2026."
    let fields = ["photo": "https://invalid.example/p.jpg", "name": "Ada Example", "description": description]
    for (prompt, answer, revealed) in [(["description"], ["photo", "name"], false), (["name"], ["photo", "description"], true)] {
      let card = Card(id: UUID(), type: .person, prompt: prompt, answer: answer, fields: fields,
                      front: "", back: "", due: date, createdAt: date, updatedAt: date)
      var state = StudyFeature.State()
      state.cards = [card]
      state.phase = .studying
      state.isRevealed = revealed
      let screen = try Screen(StudyView(store: Store(initialState: state) { EmptyReducer() }), Self.looks[0])
      let lines = screen.inkLines(in: screen.band(0.14, 0.85)).filter { $0.width > 40 }
      // The prompt's description sits over its one-line hint; the caption is the last run of lines.
      let paragraph = Array(revealed ? lines.suffix(6) : lines.dropLast().suffix(5))
      try #require(paragraph.count == (revealed ? 6 : 5), "\(prompt): got \(lines)")
      let widest = try #require(paragraph.max { $0.width < $1.width })
      let last = try #require(paragraph.last)
      if revealed {
        let captionWidth = StudyCardView.captionWidth(isAccessibilitySize: false)
        #expect(paragraph.allSatisfy { $0.width <= captionWidth + 1 }, "\(paragraph)")
        #expect(last.width >= 0.6 * widest.width && last.width < widest.width, "\(paragraph)")
      } else {
        #expect(last.width >= 0.4 * widest.width, "\(paragraph)")
        #expect(paragraph.allSatisfy { abs($0.minX - widest.minX) <= 2 }, "\(paragraph)")  // left-aligned
        #expect(abs(widest.minX - (screen.size.width - widest.maxX)) <= 4, "\(widest)")  // block centred
      }
    }
  }

  /// Spec 063: a description with a role line is drawn centred, one line per part, as the prompt and as the caption.
  @Test func shapedPersonDescriptionIsCentred() throws {
    let date = Date(timeIntervalSince1970: 1_767_225_600)
    let description = "Solutions Engineer, Field Engineering EMEA, Lyon. — SE staffed full-time on the "
      + "Harbor Freight Assistant project (Jul 2026–Feb 2027); joined Acme in Jun 2026."
    let fields = ["photo": "https://invalid.example/p.jpg", "name": "Ada Example", "description": description]
    for (prompt, answer, revealed) in [(["description"], ["photo", "name"], false), (["name"], ["photo", "description"], true)] {
      let card = Card(id: UUID(), type: .person, prompt: prompt, answer: answer, fields: fields,
                      front: "", back: "", due: date, createdAt: date, updatedAt: date)
      var state = StudyFeature.State()
      state.cards = [card]
      state.phase = .studying
      state.isRevealed = revealed
      let screen = try Screen(StudyView(store: Store(initialState: state) { EmptyReducer() }), Self.looks[0])
      let lines = screen.inkLines(in: screen.band(0.14, 0.85)).filter { $0.width > 40 }
      try #require(lines.count >= 4, "\(prompt): got \(lines)")
      for line in lines.suffix(4) {
        #expect(abs(line.minX - (screen.size.width - line.maxX)) <= 4, "\(prompt): \(line) not centred")
      }
    }
  }

  /// Spec 017: the question depends only on itself, in every candidate layout. Revealing the answer doesn't change a
  /// pixel of it, and short, 2-line and 4-line answers leave it at the same horizontal place (the stack's vertical
  /// centring may differ). In layout D, a leading answer under a wide question (widest line ≥ 85 % of the column)
  /// stays within its width, and under any other question starts at the column's edge.
  /// Amended by #14 (reveal lift): with a 4-line answer the question sits > 40 pt high, so it starts centred in the
  /// card and rises on reveal into the place it has under Reduce Motion (no lift), which is today's revealed place.
  /// Amended by #16: a leading (3+-line) question starts at the column's 16 pt edge, keeps its shape on reveal while it
  /// recedes to `recededInk`, and its answer, whatever its length, starts at the same edge.
  /// Amended by #17: every question, centred too, recedes on reveal without changing shape.
  @Test(arguments: StudyCardView.TextLayout.allCases, CardLines.questions.map(\.1) + CardLines.singleLines.map(\.1))
  func questionStaysPut(_ layout: StudyCardView.TextLayout, _ question: String) throws {
    let defaultLayout = StudyCardView.textLayout
    StudyCardView.textLayout = layout
    defer { StudyCardView.textLayout = defaultLayout }
    var columns: [ClosedRange<CGFloat>] = []
    var cardCentre: CGFloat?
    let leadingQuestion = CardLines.questions.contains { $0.0 >= 3 && $0.1 == question }
    for (answerLines, answer) in CardLines.answers {
      let card = CardLines.card(question, answer)
      func screen(revealed: Bool, reduceMotion: Bool = false) throws -> Screen {
        var state = StudyFeature.State()
        state.cards = [card]
        state.phase = .studying
        state.isRevealed = revealed
        let view = StudyView(store: Store(initialState: state) { EmptyReducer() })
          .environment(\._accessibilityReduceMotion, reduceMotion)
        return try Screen(view, Self.looks[0], name: "study-reveal-check")
      }
      let front = try screen(revealed: false), revealed = try screen(revealed: true)
      let still = try screen(revealed: false, reduceMotion: true)
      let ink = try #require(still.inkBounds(in: still.band(0.14, 0.85)), "no question drawn")
      // Its colour changes, not its shape (#17: on every card).
      #expect(revealed.changedPixels(from: still, in: ink) > 0, "question didn't recede on reveal (answer: \(answer))")
      // The lighter colour leaves a glyph's faintest anti-aliased edge pixels under the ink threshold, so each edge may
      // shrink inward by up to half a point; none may grow (the receded ink stays inside the original), so a real move
      // can't hide in that tolerance. Rounded to whole pixels: `maxX` is `minX + width`, off by float noise.
      let receded = try #require(revealed.inkBounds(in: ink.insetBy(dx: -2, dy: -2)), "question gone on reveal")
      let shrinks = [receded.minX - ink.minX, ink.maxX - receded.maxX, receded.minY - ink.minY, ink.maxY - receded.maxY]
        .map { ($0 * Screen.scale).rounded() / Screen.scale }
      let staysInside = shrinks.allSatisfy { (0...0.5).contains($0) }
      #expect(staysInside, "question moved on reveal: inward shrinks \(shrinks) (answer: \(answer))")
      if leadingQuestion {
        #expect(abs(ink.minX - 16) <= 1.5, "leading question off the column's edge: \(ink)")
      }
      let lifted = try #require(front.inkBounds(in: front.band(0.14, 0.85)), "no question drawn")
      #expect(lifted.minX == ink.minX && lifted.maxX == ink.maxX, "lift moved the question sideways: \(lifted) vs \(ink)")
      if answerLines <= 2 {
        #expect(front.changedPixels(from: still, in: ink.union(lifted)) == 0, "question lifted (answer: \(answer))")
        if answerLines == 1 {
          // The 1-line pair is centred in the card: its centre is midway between the question's top and the answer's
          // bottom (ink, so within a few points of the frames).
          let below = CGRect(x: 0, y: ink.maxY + 1, width: revealed.size.width, height: revealed.band(0, 0.85).maxY - ink.maxY - 1)
          cardCentre = try #require(revealed.inkBounds(in: below)).maxY / 2 + ink.minY / 2
        }
      } else {
        #expect(lifted.midY - ink.midY > 40, "question not lifted: \(lifted) vs \(ink) (answer: \(answer))")
        let centre = try #require(cardCentre)
        #expect(abs(lifted.midY - centre) <= 4, "lifted question off the card's centre: \(lifted.midY) vs \(centre)")
      }
      columns.append(ink.minX...ink.maxX)
      guard layout == .questionWidth else { continue }
      let bottom = revealed.band(0, 0.85).maxY
      let below = CGRect(x: 0, y: ink.maxY + 1, width: revealed.size.width, height: bottom - ink.maxY - 1)
      let answerInk = try #require(revealed.inkBounds(in: below), "no answer drawn")
      let leading = answerLines >= 3
      if leadingQuestion {
        #expect(abs(answerInk.minX - ink.minX) <= 3, "answer off the question's edge: \(answerInk) vs \(ink) (answer: \(answer))")
      } else if leading, !CardLines.wide.contains(question) {
        // Amended 2026-11-22 (user): a question under 85 % of the column, even wrapped, leaves the answer the column;
        // spec 042: its block is centred in it, on its widest line, and nearly fills it (the 16 pt margins aside).
        #expect(abs(answerInk.midX - revealed.size.width / 2) <= 4 && answerInk.width > ink.width
                  && answerInk.width > 0.85 * (revealed.size.width - 32),
                "answer held to a narrow question or off centre: \(answerInk) vs \(ink) (answer: \(answer))")
      } else if leading {
        // Ink, not frames: a glyph's ink starts a little inside its advance (side bearings differ by letter). Measured
        // with the space a wrapped line breaks at, the answer overhung a centred question by ~3.5 pt; laid out in the
        // full column, by 10+ pt.
        #expect(answerInk.minX >= ink.minX - 1 && answerInk.maxX <= ink.maxX + 1,
                "answer wider than the question: \(answerInk) vs \(ink) (answer: \(answer))")
      } else {
        // A centred answer (amended 2026-11-22) keeps the full column: it's centred in the column (a leading question's
        // ragged ink has no meaningful centre), and one that the question's width would wrap stays on its own lines.
        let columnCentre = revealed.size.width / 2
        #expect(abs(answerInk.midX - columnCentre) <= 3, "centred answer off the column's centre: \(answerInk) (answer: \(answer))")
      }
    }
    #expect(Set(columns.map { "\($0)" }).count == 1, "question's columns depend on the answer: \(columns)")
  }

  /// Spec 017 D, amended 2026-11-22 (user): a centred answer isn't constrained by a wide question's width. "Wolfgang
  /// Amadeus Mozart" fits one line of the column but not the 2-line question's width, so it's wider than the question.
  @Test func centredAnswerIgnoresTheQuestionWidth() throws {
    var state = StudyFeature.State()
    state.cards = [CardLines.card(CardLines.narrowWrapping, "Wolfgang Amadeus Mozart")]
    state.phase = .studying
    let front = try Screen(StudyView(store: Store(initialState: state) { EmptyReducer() }), Self.looks[0])
    state.isRevealed = true
    let revealed = try Screen(StudyView(store: Store(initialState: state) { EmptyReducer() }), Self.looks[0])
    let ink = try #require(front.inkBounds(in: front.band(0.14, 0.85)), "no question drawn")
    let below = CGRect(x: 0, y: ink.maxY + 1, width: revealed.size.width, height: revealed.band(0, 0.85).maxY - ink.maxY - 1)
    let answerInk = try #require(revealed.inkBounds(in: below), "no answer drawn")
    #expect(answerInk.width > ink.width, "answer kept inside the question: \(answerInk) vs \(ink)")
    #expect(answerInk.height < 30, "answer wrapped: \(answerInk)")  // one 22 pt line
    #expect(abs(answerInk.midX - ink.midX) <= 3, "answer off the question's centre: \(answerInk) vs \(ink)")
  }

  /// "All caught up" shows the logo centred above the message. With Reduce Motion it's the finished mark from the
  /// first frame (pink line, ink card), no tilt or draw-in. The animated path is in `RenderTests/launchMark`: this
  /// window render drops 3D transforms, so it can't draw the tilt.
  @Test(arguments: looks)
  func caughtUpReduceMotion(_ look: Look) throws {
    var state = StudyFeature.State()
    state.phase = .caughtUp(nextDue: nil)
    let view = StudyView(store: Store(initialState: state) { EmptyReducer() })
      .environment(\._accessibilityReduceMotion, true)
    let screen = try Screen(view, look)

    screen.expectBackground()
    // The logo (64 pt) is the top of the centred content, the message under it.
    let content = try #require(screen.inkBounds(in: screen.band(0.3, 0.7, x: 0.1, 0.9)), "no content")
    let logo = try #require(
      screen.inkBounds(in: CGRect(x: 0, y: content.minY, width: screen.size.width, height: 70)), "no logo"
    )
    #expect(abs(logo.midX - screen.size.width / 2) < 8, "logo off centre: \(logo)")
    #expect(logo.height > 50, "logo not full size: \(logo)")
    #expect(screen.share(of: screen.palette.accent, in: logo) > 0.02, "logo line not drawn")
    #expect(screen.share(of: screen.palette.ink, in: logo) > 0.1, "logo card missing")
    screen.expectNoBlue()
  }

  /// Native screens (spec 009a/b): system navigation title and glass buttons, so only our fills are checked.
  @Test(arguments: looks)
  func deck(_ look: Look) throws {
    var state = DeckFeature.State()
    state.notes = IdentifiedArray(uniqueElements: [Note].fixtures)
    state.phase = .loaded
    let screen = try Screen(DeckView(store: Store(initialState: state) { EmptyReducer() }), look)

    screen.expectBackground()
    #expect(screen.share(of: screen.palette.surface) > 0.05, "deck rows on \(Screen.hex(screen.palette.surface))")
    screen.expectNoBlue()
  }

  @Test(arguments: looks)
  func settings(_ look: Look) throws {
    let screen = try Screen(SettingsView(store: Store(initialState: SettingsFeature.State()) { EmptyReducer() }), look)

    // Its rows fill nearly half the screen since the card font rows (spec 041); the edges still show the background.
    screen.expectBackground(share: 0.4)
    #expect(screen.share(of: screen.palette.surface) > 0.05, "settings rows on \(Screen.hex(screen.palette.surface))")
    screen.expectNoBlue()
  }

  @Test(arguments: looks)
  func editor(_ look: Look) throws {
    let state = NoteEditorFeature.State(note: [Note].fixtures.first { $0.type == .basic })
    let screen = try Screen(NoteEditorView(store: Store(initialState: state) { EmptyReducer() }), look)

    screen.expectBackground()
    #expect(screen.share(of: screen.palette.surface) > 0.02, "editor fields on \(Screen.hex(screen.palette.surface))")
    screen.expectNoBlue()
  }

  /// The brand name, "Alfred la Carte" (2026-11-30), stays on one line under the logo on the narrowest iPhone (SE,
  /// 375 × 667 pt): the header shows exactly three lines of ink, logo, name and "Sign in to get your deck."
  @Test(arguments: looks)
  func signInOnTheSmallestIPhone(_ look: Look) throws {
    let view = SignInView(store: Store(initialState: SignInFeature.State()) { EmptyReducer() })
      .environment(\._accessibilityReduceMotion, true)
    let screen = try Screen(view, look, width: 375, pointHeight: 667)

    screen.expectBackground()
    let header = screen.inkLines(in: screen.band(0, 0.62))
    #expect(header.count == 3, "header lines: \(header)")
    if header.count == 3 {
      #expect(header[1].width < 375 - 2 * Theme.Spacing.l, "name wider than the column: \(header[1])")
      screen.expectText(in: header[1], screen.palette.ink, "brand name")
    }
  }

  /// Spec 000 #4: the gallery on the theme's background, with its circle buttons on `surface`.
  @Test(arguments: looks)
  func gallery(_ look: Look) throws {
    let gallery = DesignSystemGalleryContent(showsGoogleButtons: false)  // the G's blue: `googleButton`
    // Its inhale tiles held still, as in the other renders.
    let screen = try Screen(
      gallery.background(Theme.background).environment(\.isInhaleStill, true), look, pointHeight: nil
    )

    screen.expect(at: CGPoint(x: 3, y: 3), screen.palette.background, "gallery background top-left")
    screen.expect(at: CGPoint(x: 3, y: screen.size.height - 3), screen.palette.background, "gallery background bottom")
    #expect(screen.share(of: screen.palette.background) > 0.5, "gallery mostly \(Screen.hex(screen.palette.background))")
    screen.expectNoBlue()
  }

  /// Spec 030c: Google's branding requires its multicolour G unaltered, so it's the one blue allowed on screen. Every
  /// saturated pixel stays within the 20 pt G, which shows Google's colours; the rest of the button has no blue.
  @Test(arguments: looks)
  func googleButton(_ look: Look) throws {
    let variants: [(String, AnyView)] = [
      ("idle", AnyView(ContinueWithGoogleButton {})),
      ("loading", AnyView(ContinueWithGoogleButton(isLoading: true) {})),
      ("disabled", AnyView(ContinueWithGoogleButton {}.disabled(true))),
    ]
    for (name, button) in variants {
      let view = button.padding(Theme.Spacing.l).background(Theme.background)
      let screen = try Screen(view, look, pointHeight: nil, name: "googleButton-\(name)")

      let g = try #require(screen.saturatedBounds(), "\(name): no G drawn")
      #expect(g.width <= 21 && g.height <= 21, "\(name): colour outside the 20 pt G: \(g)")
      if name != "disabled" {  // disabled fades the whole pill to 38 %, so its G isn't Google's colours
        // The 2025 gradient G in Google's iOS asset bundle (`GoogleG`): its solid stops, not the classic flat G's.
        for (colour, hex) in [("blue", 0x3186FF), ("red", 0xFD4641), ("yellow", 0xFFD10F), ("green", 0x0EBC5F)] {
          #expect(screen.share(of: UInt32(hex), in: g, tolerance: 10) > 0.02, "\(name): G has no Google \(colour)")
        }
      }
      screen.expectNoBlue(outside: g)
    }
  }
}

// MARK: - Helpers

/// A theme as the app applies it: `\.appTheme` plus the color scheme it resolves to, and the palette it must show.
struct Look: CustomTestStringConvertible, Sendable {
  let theme: AppTheme
  let scheme: ColorScheme
  let palette: Palette

  var testDescription: String { "\(theme.rawValue)/\(scheme == .dark ? "dark" : "light")" }
}

/// Token values (spec 004 #4, docs/design-system.md), as 0xRRGGBB. Same values as `Palette` in the UI tests.
/// `recededInk == secondaryInk` in dark and forest, so only light tells them apart.
struct Palette: Sendable {
  let background: UInt32, surface: UInt32, ink: UInt32, secondaryInk: UInt32, recededInk: UInt32, accent: UInt32
  var placeTint: UInt32 { self.background == Palette.light.background ? 0xE8EBE1 : surface }
  static let light = Palette(
    background: 0xF9FAF5, surface: 0xFFFFFF, ink: 0x1C1C1C, secondaryInk: 0x9D9D9B, recededInk: 0x8A8A88, accent: 0xB8325A)
  static let dark = Palette(
    background: 0x1A1A1A, surface: 0x252525, ink: 0xF2F2F0, secondaryInk: 0x8A8A88, recededInk: 0x8A8A88, accent: 0xED6E8C)
  static let forest = Palette(
    background: 0x0E1913, surface: 0x16241B, ink: 0xEEF2EC, secondaryInk: 0x83938A, recededInk: 0x83938A, accent: 0xED6E8C)
}

/// A view hosted in a window, by default at iPhone 17 Pro size (402 × 874 pt), and drawn with `CALayer.render` at 3×,
/// sampled in points. A window, not `ImageRenderer`: the native screens are UIKit-backed (NavigationStack, Form, toolbar,
/// searchable), which `ImageRenderer` can't draw and which crashed the test process when it tried.
@MainActor
struct Screen {
  nonisolated static let scale: CGFloat = 3
  let size: CGSize
  /// What the screen must show.
  let palette: Palette
  private let pixels: [UInt8]
  private let width: Int, height: Int

  /// `pointHeight: nil` lets the content pick its height (the gallery).
  init(_ view: some View, _ look: Look, width pointWidth: CGFloat = 402, pointHeight: CGFloat? = 874,
       name: String = #function) throws {
    let host = UIHostingController(rootView: view.environment(\.appTheme, look.theme))
    let pointHeight = pointHeight ?? host.sizeThatFits(in: CGSize(width: pointWidth, height: CGFloat.infinity)).height
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: pointWidth, height: pointHeight))
    window.overrideUserInterfaceStyle = look.scheme == .dark ? .dark : .light
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer { window.isHidden = true }
    RunLoop.main.run(until: .now + 0.05)
    host.view.layoutIfNeeded()
    // Liquid Glass shapes (`CASDFLayer`, e.g. behind a `.confirm` toolbar button) blank the whole `render(in:)`.
    for layer in Self.layers(in: window.layer) where NSStringFromClass(type(of: layer)) == "CASDFLayer" {
      layer.isHidden = true
    }
    let format = UIGraphicsImageRendererFormat()
    format.scale = Self.scale
    format.preferredRange = .standard
    let rendered = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image {
      window.layer.render(in: $0.cgContext)
    }
    if let dir = ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"] {
      let file = "screen-\(name.prefix { $0 != "(" })-\(look.testDescription.replacingOccurrences(of: "/", with: "-")).png"
      try rendered.pngData()?.write(to: URL(fileURLWithPath: dir).appending(path: file))
    }

    palette = look.palette
    let image = try #require(rendered.cgImage)
    width = image.width
    height = image.height
    size = CGSize(width: CGFloat(width) / Self.scale, height: CGFloat(height) / Self.scale)
    var buffer = [UInt8](repeating: 0, count: width * height * 4)
    let context = try #require(CGContext(
      data: &buffer, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    pixels = buffer
  }

  private static func layers(in layer: CALayer) -> [CALayer] {
    [layer] + (layer.sublayers ?? []).flatMap(layers(in:))
  }

  /// The part of the screen between fractions `top` and `bottom` of its height (and `left`, `right` of its width).
  func band(_ top: CGFloat, _ bottom: CGFloat, x left: CGFloat = 0, _ right: CGFloat = 1) -> CGRect {
    CGRect(x: size.width * left, y: size.height * top,
           width: size.width * (right - left), height: size.height * (bottom - top))
  }

  func color(at point: CGPoint) -> UInt32 {
    let x = min(max(Int(point.x * Self.scale), 0), width - 1)
    let y = min(max(Int(point.y * Self.scale), 0), height - 1)
    let i = (y * width + x) * 4
    return UInt32(pixels[i]) << 16 | UInt32(pixels[i + 1]) << 8 | UInt32(pixels[i + 2])
  }

  /// The pixel columns and rows covered by `rect` (default: the whole screen).
  private func pixelRanges(_ rect: CGRect?) -> (xs: Range<Int>, ys: Range<Int>) {
    let r = rect ?? CGRect(origin: .zero, size: size)
    return (max(Int(r.minX * Self.scale), 0)..<min(Int(r.maxX * Self.scale), width),
            max(Int(r.minY * Self.scale), 0)..<min(Int(r.maxY * Self.scale), height))
  }

  /// Pixels in `rect` (as r, g, b) that match `predicate`, and how many pixels `rect` has.
  private func count(in rect: CGRect? = nil, where predicate: (Int, Int, Int) -> Bool) -> (matching: Int, total: Int) {
    let (xs, ys) = pixelRanges(rect)
    var n = 0
    pixels.withUnsafeBufferPointer { p in
      for y in ys {
        for x in xs {
          let i = (y * width + x) * 4
          if predicate(Int(p[i]), Int(p[i + 1]), Int(p[i + 2])) { n += 1 }
        }
      }
    }
    return (n, xs.count * ys.count)
  }

  /// Fraction of pixels in `rect` (default: the whole screen) within ±`tolerance` per channel of `color`.
  func share(of color: UInt32, in rect: CGRect? = nil, tolerance: Int = 4) -> Double {
    let (r, g, b) = (Int(color >> 16), Int(color >> 8 & 0xFF), Int(color & 0xFF))
    let n = count(in: rect) { abs($0 - r) <= tolerance && abs($1 - g) <= tolerance && abs($2 - b) <= tolerance }
    return n.total == 0 ? 0 : Double(n.matching) / Double(n.total)
  }

  func expect(at point: CGPoint, _ expected: UInt32, _ what: String, sourceLocation: SourceLocation = #_sourceLocation) {
    let c = color(at: point)
    #expect(Self.isClose(c, expected), "\(what) at \(point) is \(Self.hex(c)), expected \(Self.hex(expected))",
            sourceLocation: sourceLocation)
  }

  /// Mostly the background, and the four edges (top-left, left middle, right at 35 %, bottom-left) too, like the UI
  /// tests sample.
  func expectBackground(share minimum: Double = 0.5, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(share(of: palette.background) > minimum, "screen mostly \(Self.hex(palette.background))",
            sourceLocation: sourceLocation)
    for (name, point) in [
      ("top-left", CGPoint(x: 3, y: 3)), ("left edge", CGPoint(x: 3, y: size.height / 2)),
      ("right edge", CGPoint(x: size.width - 3, y: size.height * 0.35)), ("bottom-left", CGPoint(x: 8, y: size.height - 8)),
    ] {
      expect(at: point, palette.background, "background \(name)", sourceLocation: sourceLocation)
    }
  }
  /// Text is anti-aliased, and light-on-dark glyphs overshoot a little at their edges: the commonest colour among the
  /// pixels furthest from the background in `rect` (within 90 % of the furthest) should be the token (± 10).
  func expectText(in rect: CGRect, _ expected: UInt32, _ what: String, sourceLocation: SourceLocation = #_sourceLocation) {
    let (xs, ys) = pixelRanges(rect)
    let colors = ys.flatMap { y in
      xs.map { x in
        let i = (y * width + x) * 4
        let color = UInt32(pixels[i]) << 16 | UInt32(pixels[i + 1]) << 8 | UInt32(pixels[i + 2])
        return (color: color, distance: Self.distance(color, palette.background))
      }
    }
    let furthest = colors.map(\.distance).max() ?? 0
    let core = Dictionary(colors.filter { $0.distance * 10 >= furthest * 9 }.map { ($0.color, 1) }, uniquingKeysWith: +)
    let text = core.max { $0.value < $1.value }?.key ?? palette.background
    #expect(Self.isClose(text, expected, tolerance: 10), "\(what) text is \(Self.hex(text)), expected \(Self.hex(expected))",
            sourceLocation: sourceLocation)
  }

  // The pixel loops below read raw buffers with per-channel comparisons and no per-pixel arrays or closures: in Debug
  // the allocating versions made this bundle run 14 min on CI.

  /// The bounding box, in points, of the pixels in `rect` more than 24 per channel away from the background.
  func inkBounds(in rect: CGRect) -> CGRect? {
    let (xs, ys) = pixelRanges(rect)
    let (r, g, b) = (Int(palette.background >> 16), Int(palette.background >> 8 & 0xFF), Int(palette.background & 0xFF))
    var box = PixelBox()
    pixels.withUnsafeBufferPointer { p in
      for y in ys {
        for x in xs {
          let i = (y * width + x) * 4
          if abs(Int(p[i]) - r) > 24 || abs(Int(p[i + 1]) - g) > 24 || abs(Int(p[i + 2]) - b) > 24 {
            box.add(x, y)
          }
        }
      }
    }
    return box.points
  }

  /// The lines of ink in `rect`, top to bottom: its ink bounds split where a full point of pixel rows has none.
  func inkLines(in rect: CGRect) -> [CGRect] {
    let (_, ys) = pixelRanges(rect)
    var lines: [CGRect] = [], line: CGRect?, blankRows = 0
    for y in ys {
      let row = CGRect(x: rect.minX, y: CGFloat(y) / Self.scale, width: rect.width, height: 1 / Self.scale)
      if let ink = inkBounds(in: row) {
        line = line.map { $0.union(ink) } ?? ink
        blankRows = 0
      } else if let done = line, (blankRows + 1) >= Int(Self.scale) {
        lines.append(done)
        line = nil
        blankRows = 0
      } else {
        blankRows += 1
      }
    }
    return lines + (line.map { [$0] } ?? [])
  }

  /// How many pixels in `rect` differ (in RGB) between the two screens.
  func changedPixels(from other: Screen, in rect: CGRect) -> Int {
    let (xs, ys) = pixelRanges(rect)
    var n = 0
    pixels.withUnsafeBufferPointer { p in
      other.pixels.withUnsafeBufferPointer { q in
        for y in ys {
          for x in xs {
            let i = (y * width + x) * 4
            if p[i] != q[i] || p[i + 1] != q[i + 1] || p[i + 2] != q[i + 2] { n += 1 }
          }
        }
      }
    }
    return n
  }

  /// Design system "no default blue tint": no saturated blue pixel anywhere (same rule as the UI tests).
  /// `outside` is only for Google's G (`googleButton`).
  func expectNoBlue(outside allowed: CGRect? = nil, sourceLocation: SourceLocation = #_sourceLocation) {
    let isBlue = { (r: Int, g: Int, b: Int) in b > r + 60 && b > g + 30 }
    let blue = count(where: isBlue).matching - (allowed.map { count(in: $0, where: isBlue).matching } ?? 0)
    #expect(blue == 0, "\(blue) blue pixels", sourceLocation: sourceLocation)
  }

  /// The bounding box, in points, of the saturated pixels (channels more than 60 apart): no palette token is.
  func saturatedBounds() -> CGRect? {
    var box = PixelBox()
    pixels.withUnsafeBufferPointer { p in
      for y in 0..<height {
        for x in 0..<width {
          let i = (y * width + x) * 4
          let (r, g, b) = (p[i], p[i + 1], p[i + 2])
          if max(r, g, b) - min(r, g, b) > 60 { box.add(x, y) }
        }
      }
    }
    return box.points
  }

  /// A growing bounding box of pixel coordinates, converted to points at the end.
  private struct PixelBox {
    var x0 = Int.max, y0 = Int.max, x1 = Int.min, y1 = Int.min

    mutating func add(_ x: Int, _ y: Int) {
      x0 = min(x0, x); y0 = min(y0, y); x1 = max(x1, x); y1 = max(y1, y)
    }

    var points: CGRect? {
      x0 > x1 ? nil : CGRect(x: CGFloat(x0) / Screen.scale, y: CGFloat(y0) / Screen.scale,
                             width: CGFloat(x1 - x0 + 1) / Screen.scale, height: CGFloat(y1 - y0 + 1) / Screen.scale)
    }
  }

  static func isClose(_ a: UInt32, _ b: UInt32, tolerance: Int = 4) -> Bool {
    abs(Int(a >> 16 & 0xFF) - Int(b >> 16 & 0xFF)) <= tolerance && abs(Int(a >> 8 & 0xFF) - Int(b >> 8 & 0xFF)) <= tolerance
      && abs(Int(a & 0xFF) - Int(b & 0xFF)) <= tolerance
  }

  static func distance(_ a: UInt32, _ b: UInt32) -> Int {
    abs(Int(a >> 16 & 0xFF) - Int(b >> 16 & 0xFF)) + abs(Int(a >> 8 & 0xFF) - Int(b >> 8 & 0xFF))
      + abs(Int(a & 0xFF) - Int(b & 0xFF))
  }

  static func hex(_ c: UInt32) -> String { String(format: "#%06X", c) }
}
