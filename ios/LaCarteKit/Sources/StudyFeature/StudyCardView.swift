import APIClient
import ComposableArchitecture
import DesignSystem
import SwiftUI

/// One card as Study draws it: the live card, or a card rated earlier this session, revealed and echoing the rating it
/// was given (spec 038). Each one keeps its own layout measures, so two can be on screen during a back swipe.
struct StudyCardView: View {
  @Bindable var store: StoreOf<StudyFeature>
  let card: Card
  /// The rating a past card was given; nil for the live card.
  let givenRating: Rating?
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.cardStyle) private var cardStyle
  @Environment(\.isPopLayerShown) private var isPopLayerShown
  @FocusState private var focusedField: StudyFeature.State.Field?
  /// Where the rating drag came down, in the card's coordinates: the dial's center. Visual only.
  @State private var touchDown: CGPoint?
  /// A positive release's reward, playing over the next card (spec 019 §6). The rating is already sent: this never
  /// delays the next card, takes no touches, and a new drag cancels it. Visual only.
  @State private var reward: Reward?
  @State private var cardSize = CGSize.zero
  /// A long card scrolls, so a vertical first movement is left to the scroll view (spec 019).
  @State private var isCardScrollable = false
  /// The card's visible height: a person card centres itself in it, see `studying`.
  @State private var cardHeight: CGFloat = 0
  /// A basic card's question and question + answer heights: a question that would sit high starts centred (017 lift).
  @State private var questionHeight: CGFloat = 0
  @State private var pairHeight: CGFloat = 0
  /// Flashes the scroll indicators on each reveal, never as a card leaves.
  @State private var revealCount = 0
  /// Each side's saved text as laid out in the card's column (spec 017): its line count picks the alignment.
  @State private var frontMeasure = TextMeasure()
  @State private var backMeasure = TextMeasure()

  /// Spec 017's candidate layouts for a leading answer under a centred question, until the user picks one: the
  /// full-width column (A), a block as wide as its widest line, centred (B), B moved to the question's left edge when
  /// nearly as wide (C), or kept inside a wide question's width (D). A leading question always uses the column's edge.
  enum TextLayout: CaseIterable { case column, blocks, snappedBlocks, questionWidth }
  static var textLayout = TextLayout.questionWidth

  /// The back and a hidden copy of the rating row are always laid out, so the front never moves on reveal (except a
  /// person card's text prompt, spec 014d, and a basic question that would sit high: it starts centred, spec 017).
  /// The rating row shares the card text's `.accessibility2` cap so it never outgrows the card.
  var body: some View {
    let lift = card.type != .basic || reduceMotion
      ? 0 : Self.revealLift(card: cardHeight, question: questionHeight, pair: pairHeight)
    return VStack(spacing: Theme.Spacing.m) {
      cardContent(lift: lift)
      .contentShape(.rect)
      // The menu's only trigger; editable text claims its own long press.
      .modifier(MenuLongPress(isEnabled: store.canOpenMenu) { store.send(.longPressed) })
      // Off on a hidden card, so the reveal tap never waits for a second tap; editable text's own double tap wins
      // over it.
      .gesture(DoubleTap(isEnabled: canReport) { store.send(.cardDoubleTapped) })
      // Only on a hidden card: a revealed card's tap does nothing, and while it waited out the double tap's window it
      // ended on the next touch and took that touch from the rating drag (a drag right after a tap was lost).
      .gesture(
        TapGesture().onEnded { sendAnimated(.cardTapped) },
        isEnabled: !isRevealed && editing == nil
      )
      // Off unless `canRate` (so never while editing); a pan needs movement, so taps pass through.
      .gesture(
        RatingPan(
          isEnabled: canRate, isScrollable: isCardScrollable && !isMapCard
        ) { start, translation in
          touchDown = start
          reward = nil
          store.send(.swipeChanged(fraction: swipeFraction(translation)))
        } onEnd: { translation in
          let fraction = swipeFraction(translation)
          let ease = StudyFeature.ease(forSwipe: fraction)
          // On a past card, only a release that changes the rating earns the reward.
          let rates = canRate && (!isPast || StudyFeature.rating(forEase: ease) != givenRating)
          reward = rates ? RatingDial.Release(value: ease).map { Reward(ease: ease, release: $0) } : nil
          store.send(.swipeEnded(fraction: fraction))
        }
      )
      .onGeometryChange(for: CGSize.self, of: \.size) { cardSize = $0 }
      .accessibilityActions {
        if canReport {
          Button("Report") { store.send(.reportActionTapped) }
        }
        cardActions
      }
      .modifier(PastCardEscape(isPast: isPast) { store.send(.pastCardDismissed) })
      .accessibilityIdentifier(isPast ? "study.pastCard" : "study.card")
      // Above the faded card text; after the card's identifier, so the dial keeps its own.
      .overlay { swipeRing }
      #if DEBUG
        .onChange(of: canRate, initial: true) { _, canRate in
          guard canRate, !isPast, let translation = Self.swipePreview else { return }
          touchDown = nil
          // The preview's translation is already in card widths.
          store.send(.swipeChanged(fraction: StudyFeature.swipeFraction(translation: translation, cardWidth: 1)))
        }
      #endif

      ZStack {
        ratingRow(ratingLabel).hidden().accessibilityHidden(true)
        if editing == nil {
          if isRevealed {
            ratingRow(ratingButton)
              .disabled(isSending)
              // New buttons when a pop starts and settles: a button shown to accessibility again could keep the whole
              // card's frame, so a UI test's tap landed on the card instead (backlog 173).
              .id(isPopLayerShown)
              .transition(.opacity)
          } else {
            Button { sendAnimated(.revealTapped) } label: { textButtonLabel("Show answer") }
              .buttonStyle(.plain)
              .accessibilityIdentifier("study.reveal")
          }
        }
      }
      .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
    .contentShape(.rect)
    // While editing, a tap or a downward swipe that starts off the field drops focus, which ends the edit.
    .gesture(TapAway(isEnabled: editing != nil) { focusedField = nil })
    .onChange(of: scenePhase) { _, phase in
      if phase == .background { focusedField = nil }
    }
  }

  /// A map card on its stage (spec 061: place, station map, location), else the card in its scroll view.
  @ViewBuilder
  private func cardContent(lift: CGFloat) -> some View {
    if isMapCard {
      // `study.card` names the element it is set on: a container of its own keeps the stage's `study.front` (spec 061
      // N9).
      mapCard.ownContainer()
    } else {
      ScrollViewReader { proxy in
        ScrollView {
          // Without a container, the card's id change as the scroll view's direct content never runs its
          // transition, so the next card popped in.
          ZStack {
            Group {
              if card.type == .station {
                // A place card with its payload never gets here (`cardContent`): without one it is text only.
                if drawsStation, let transit = card.transit {
                  station(transit)
                } else {
                  stationWithoutStrip
                }
              } else if card.type == .person {
                person(card)
              } else {
                VStack(spacing: Theme.Spacing.m) {
                  // A leading question starts at the column's edge, so every paragraph shares one left edge (#16).
                  prompt(card).placed(promptAlignment, asBlock: false, balance: Self.balances(card.text(.front)))
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { questionHeight = $0 }
                  answer(card)
                    .animation(Theme.Motion.standard) { $0.opacity(isRevealed ? 1 : 0) }
                    .accessibilityHidden(!isRevealed)
                    .placed(answerAlignment, asBlock: answerIsBlock, width: answerWidth, balance: Self.balances(card.text(.back)))
                    // Layout D: a leading answer's column is the question's widest line as drawn, at that line's place.
                    .frame(
                      width: answerWidth == nil ? nil : frontMeasure.width,
                      alignment: Alignment(horizontal: promptAlignment.horizontal, vertical: .center)
                    )
                    .offset(x: answerSnap)
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { pairHeight = $0 }
                .offset(y: isRevealed ? 0 : lift)
              }
            }
            .frame(maxWidth: .infinity)
            .background(alignment: .top) {
              VStack {
                probe(card.promptText, font: card.promptFont, into: $frontMeasure)
                // A person card measures its description as revealed, in body, whichever row is the prompt.
                if card.type == .person {
                  probe(card.fields[Card.descriptionField] ?? "", font: .body, into: $backMeasure)
                } else {
                  probe(card.answerText, font: answerFont(card), into: $backMeasure)
                }
              }
            }
            // A person card centres itself, not through the scroll view's alignment (kept for basic cards): that one
            // shifted the whole content at once on reveal, so whatever faded out was drawn away from what moved (014d).
            .frame(minHeight: card.type == .person ? cardHeight : nil)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            // Fades under the dial while a drag is held; animated only as the drag starts and ends.
            .opacity(cardTextOpacity)
            .animation(Theme.Motion.standard, value: swipeEase == nil)
            .onAppear {
              if !isPast { store.send(.cardAppeared(card.id)) }
            }
            // The next card fades in from the top; the outgoing one leaves at once so its answer never lingers.
            // The animation rides on the transition alone, so the scroll view's size and offset don't glide.
            .id(card.id)
            .transition(
              .asymmetric(insertion: AnyTransition.opacity.animation(Theme.Motion.standard), removal: .identity)
            )
          }
        }
        .onChange(of: card.id) { _, id in proxy.scrollTo(id, anchor: .top) }
        // Every path that reveals a person card's text prompt or lifts a basic card's question moves it in one
        // transaction (Reduce Motion: none, the cross-fade animates its own opacity).
        .transaction(value: isRevealed) { transaction in
          guard isRevealed, card.isPersonWithTextPrompt || lift > 0 else { return }
          transaction.animation = reduceMotion ? nil : Theme.Motion.reveal
        }
        .onScrollGeometryChange(for: Bool.self, of: { $0.contentSize.height > $0.containerSize.height }) {
          isCardScrollable = $1
        }
        .onScrollGeometryChange(for: CGFloat.self, of: \.containerSize.height) { cardHeight = $1 }
        .defaultScrollAnchor(.center, for: .alignment)
        // On reveal only: flashing on `isRevealed` also fired as the next card came in, where the hidden answer laid
        // out below a short question often overflows, so a card that visibly fits showed a scroll bar.
        .scrollIndicatorsFlash(trigger: revealCount)
        .onChange(of: isRevealed) { _, revealed in
          if revealed { revealCount += 1 }
        }
        // Not `.interactively`: on a card that fits, the keyboard never followed the drag and stayed up.
        .scrollDismissesKeyboard(.immediately)
        // Focus is the one source of truth for ending an edit: Done, a tap outside, a keyboard swipe, leaving
        // the app all just drop focus, and the drop sends a single `editEnded`.
        .onChange(of: focusedField) { _, field in
          if let field {
            // Not animated: an animated scroll can read as a drag and dismiss the keyboard (interactively).
            proxy.scrollTo(field, anchor: .center)
          } else if editing != nil {
            store.send(.editEnded)
          }
        }
        .onChange(of: editing) { _, editing in
          if editing == nil { focusedField = nil }
        }
      }
    }
  }

  /// The map card on its stage: place, station map or location (`isMapCard`).
  @ViewBuilder
  private var mapCard: some View {
    if let geo = card.geo {
      locationCard(geo)
    } else if let transit = card.transit, let place = transit.place {
      placeCard(transit, place)
    } else if let transit = card.transit, let map = stationMap {
      stationMapCard(transit, map)
    }
  }

  private var isPast: Bool { givenRating != nil }

  /// Laid out on the map card stage, out of the card's scroll view (`cardContent`).
  private var isMapCard: Bool { card.geo != nil || card.transit?.place != nil || stationMap != nil }

  /// A station map card's map (spec 049): nil unless the card asks on a map and has its payload.
  private var stationMap: TransitMap? {
    guard card.type == .station, let transit = card.transit, transit.angle == .map else { return nil }
    return transit.map
  }

  /// A station card draws its strip, roundels or map only with that angle's payload; a place or map card never gets
  /// here.
  private var drawsStation: Bool {
    guard let transit = card.transit else { return false }
    return transit.angle == .map ? transit.map != nil : transit.angle != .place
  }

  /// The store's drag, echo and request in flight are this card's: the past card shown, or the live card while no
  /// past card is.
  private var isCurrent: Bool { isPast ? store.revisited?.card.id == card.id : store.revisiting == nil }
  private var isRevealed: Bool { isPast || store.isRevealed }
  private var editing: StudyFeature.State.Field? { isPast ? nil : store.editing }
  /// A past card's row and drag keep or change its rating (spec 038 decision 4).
  private var canRate: Bool { isPast ? isCurrent && store.canRerate : store.canRate }
  private var canReport: Bool { !isPast && store.canReport }
  private var isSending: Bool { isPast ? store.isRerating : store.isReviewing }
  private var swipeEase: Double? { isCurrent ? store.swipeEase : nil }
  private var swipeRating: Rating? { isCurrent ? store.swipeRating : nil }
  private var cardTextOpacity: Double { isCurrent ? store.cardTextOpacity : 1 }

  private var rowEcho: StudyFeature.State.RowEcho? {
    isCurrent ? store.rowEcho : givenRating.map { StudyFeature.State.RowEcho(rating: $0, isArmed: true) }
  }

  /// One side of the card: its text, or in its place a field that looks the same while that side is edited.
  @ViewBuilder
  private func side(_ field: StudyFeature.State.Field, text: String, font: CardFont, color: ThemeColor) -> some View {
    let lineSpacing = font.lineSpacing(cardStyle)
    let name = field == .front ? "front" : "back"
    // Person and station texts aren't editable: they keep the card's double tap (quick report) and long press (menu).
    let canEdit = !isPast && isRevealed && editing == nil && store.canEditInline
    if editing == field {
      // The draft as text sizes the slot and the field draws over it from the same first baseline: a multi-line
      // field is ~2 pt taller than its text (TextKit pads below the last line), which moved the answer below.
      // No accent while editing: a field can't hold per-letter weights (spec 041 decision 7).
      Text(store.draft.isEmpty ? " " : store.draft)
        .font(font.font(cardStyle))
        .lineSpacing(lineSpacing)
        // A leading block keeps the saved text's width, so it doesn't move as the user types.
        .frame(minWidth: editWidth(field), maxWidth: editWidth(field) ?? .infinity)
        .hidden()
        .overlay(alignment: .top) {
          TextField("", text: $store.draft.sending(\.draftChanged), axis: .vertical)
            .font(font.font(cardStyle))
            .lineSpacing(lineSpacing)
            .foregroundStyle(color)
            .textFieldStyle(.plain)
            .submitLabel(.done)
            .tint(Theme.accent)
            .focused($focusedField, equals: field)
            .onSubmit { focusedField = nil }
            .onAppear { focusedField = field }
            .id(field)
            .accessibilityLabel(field == .front ? "Front" : "Back")
            .accessibilityIdentifier("study.\(name)Field")
        }
    } else {
      Group {
        // A 3+-line answer under a centred question: an even rag, its block centred in its width (spec 042).
        if field == .back, Self.answerUsesEvenText(question: promptAlignment, answer: answerAlignment) {
          EvenText(text, font: font, alignment: .leading)
        } else {
          font.text(text, style: cardStyle).lineSpacing(lineSpacing)
        }
      }
      .animation(Theme.Motion.standard) { $0.foregroundStyle(color) }
      .id(field)
      .allowsHitTesting(editing == nil)
      // A double tap or a long press edits; a single tap does nothing (spec 050).
      .gesture(DoubleTap(isEnabled: canEdit, isOnText: true) { store.send(.editRequested(field)) })
      // Claimed, so the card's long press (the menu) never begins on editable text (spec 046 decision 3).
      .gesture(LongPressClaim(isEnabled: canEdit) { store.send(.editRequested(field)) })
      .accessibilityActions {
        if canEdit {
          Button("Edit") { store.send(.editRequested(field)) }
        }
        cardActions
      }
      .accessibilityIdentifier("study.\(name)")
    }
  }

  /// VoiceOver's ratings, and its way through the session's past cards (spec 038).
  @ViewBuilder private var cardActions: some View {
    if canRate {
      ForEach(Rating.allCases, id: \.self) { rating in
        Button(Self.title(rating)) { store.send(.ratingTapped(rating)) }
      }
    }
    if isCurrent, store.canGoBack {
      Button("Previous Card") { store.send(.backSwiped) }
    }
    if isPast, isCurrent, store.canGoForward {
      Button("Next Card") { store.send(.forwardSwiped) }
    }
  }

  /// A basic card's sides: one text field each, editable in place (spec 010). On reveal the question recedes and the
  /// answer takes the ink, on every card (#17).
  private func prompt(_ card: Card) -> some View {
    side(.front, text: card.text(.front), font: card.promptFont, color: isRevealed ? Theme.recededInk : Theme.ink)
  }

  private func answer(_ card: Card) -> some View {
    side(.back, text: card.text(.back), font: answerFont(card), color: Theme.ink)
  }

  private func answerFont(_ card: Card) -> CardFont {
    CardText.answerFont(card.answerText, questionLeads: promptAlignment == .leading)
  }

  /// The question depends only on itself, so it never moves on reveal.
  private var promptAlignment: TextAlignment { Self.alignment(of: frontMeasure) }

  private var answerAlignment: TextAlignment { Self.answerAlignment(question: promptAlignment, answer: backMeasure) }

  /// One axis per card (#16): a leading question's answer shares its edge whatever its length; under a centred
  /// question the answer aligns on its own lines.
  static func answerAlignment(question: TextAlignment, answer: TextMeasure) -> TextAlignment {
    question == .leading ? .leading : alignment(of: answer)
  }

  /// A leading answer under a centred question is drawn by `EvenText` (spec 042); under a leading question it keeps
  /// the column's left edge (#16).
  static func answerUsesEvenText(question: TextAlignment, answer: TextAlignment) -> Bool {
    question == .center && answer == .leading
  }

  static func alignment(of side: TextMeasure) -> TextAlignment {
    side.isMultiline ? .leading : .center
  }

  private var answerIsBlock: Bool {
    switch Self.textLayout {
    case .column: false
    case .blocks, .snappedBlocks: true
    case .questionWidth: answerWidth != nil
    }
  }

  /// Layout D: the width the answer is laid out in, or nil for the column (always under a leading question, #16).
  private var answerWidth: CGFloat? {
    guard Self.textLayout == .questionWidth, promptAlignment == .center else { return nil }
    return Self.referenceWidth(question: frontMeasure, answer: answerAlignment)
  }

  /// Layout D: a question whose widest line as drawn fills at least 85 % of the column reads as a full-width block,
  /// so that line becomes a leading answer's column: a leading answer wider than it would overhang its left edge.
  /// Below 85 %, wrapped or not, the question is display text with wide margins, and a centred answer (1-2 lines in
  /// the full column) is never constrained: both keep the full column (user, 2026-11-22).
  static func referenceWidth(question: TextMeasure, answer: TextAlignment) -> CGFloat? {
    guard answer == .leading, question.drawnWidth > 0, question.drawnWidth >= 0.85 * question.column
    else { return nil }
    return question.drawnWidth
  }

  private var answerSnap: CGFloat {
    guard Self.textLayout == .snappedBlocks, promptAlignment == .leading, answerAlignment == .leading else { return 0 }
    return Self.snap(answer: backMeasure.width, toQuestion: frontMeasure.width, column: cardSize.width)
  }

  /// How far a basic card's question, centred in the card, moves up to its place in the centred pair (or the top, when
  /// the pair overflows). Up to `Spacing.xl` it still reads as centred, so it starts in place: 0 (spec 017 lift).
  static func revealLift(card: CGFloat, question: CGFloat, pair: CGFloat) -> CGFloat {
    let lift = max(0, (card - question) / 2 - max(0, (card - pair) / 2))
    return lift > Theme.Spacing.xl ? lift : 0
  }

  /// Layout C: how far to move a leading answer block so its left edge meets the question's, when the two widths are
  /// within 15 % (an "almost aligned" pair looks like a mistake) and the answer still fits the column.
  static func snap(answer: CGFloat, toQuestion question: CGFloat, column: CGFloat) -> CGFloat {
    let wider = max(answer, question)
    guard wider > 0, abs(answer - question) < 0.15 * wider, 2 * answer - question <= column else { return 0 }
    return (answer - question) / 2
  }

  /// A hidden copy of a side's saved text in the column, cut to two lines, with the full text over it: a full text
  /// taller than the cut one has more lines. Laid out with the card, so it follows the width and text size. One
  /// callback per side: two writes to the same state in one layout pass lost one of them. Balanced like the side
  /// (balancing keeps the line count), so a centred side's widths are the ones drawn. A side of 3+ lines is measured
  /// balanced but drawn leading and unbalanced; only layouts B and C read its width, never the default D.
  private func probe(
    _ text: String, font cardFont: CardFont, into measure: Binding<TextMeasure>
  ) -> some View {
    let shown = cardFont.text(text, style: cardStyle).lineSpacing(cardFont.lineSpacing(cardStyle))
    let balance = Self.balances(text)
    let textSize = min(dynamicTypeSize, .accessibility2)  // the card text's `dynamicTypeSize` cap
    return shown.lineLimit(2).fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity)
      .overlay(alignment: .top) {
        shown.fixedSize(horizontal: false, vertical: true)
          .balancedLines(balance)
          .onGeometryChange(for: TextMeasure.self) { proxy in
            let twoLines = proxy.bounds(of: .named(Self.twoLines))
            return TextMeasure(
              width: proxy.size.width, height: proxy.size.height,
              twoLines: twoLines?.height ?? proxy.size.height,
              column: twoLines?.width ?? proxy.size.width
            )
          } action: { measured in
            var measured = measured
            // A balanced text is laid out in its own widest line, with a point to spare: TextKit and SwiftUI round
            // differently, and at the exact width TextKit could wrap a word early.
            let width = balance ? measured.width.rounded(.up) + 1 : measured.column
            // TextKit measures the plain font, without the heavier first letters: a hair narrow with the accent on,
            // and capped by SwiftUI's own width below.
            let drawn = Self.drawnWidth(of: text, font: cardFont.uiFont(textSize, style: cardStyle), in: width)
            measured.drawnWidth = min(drawn, measured.width)
            measure.wrappedValue = measured
          }
      }
      // After the overlay, which doesn't change the size: the space is the cut text's, the full text inside it.
      .coordinateSpace(.named(Self.twoLines))
      .hidden()
      .accessibilityHidden(true)
  }

  nonisolated private static let twoLines = "study.twoLines"

  /// Whether a card side's text gets balanced lines: a space check, so one word (a long compound) keeps its own
  /// breaks. A non-breaking space rightly stays unbreakable; CJK text is never balanced, fine while the app is English.
  static func balances(_ text: String) -> Bool {
    text.trimmingCharacters(in: .whitespacesAndNewlines).contains(" ")
  }

  /// The width a side's edit field keeps (the shown block's): a leading answer block's in B and C, a leading D answer's
  /// column; nil spans the column, as the question always does.
  private func editWidth(_ field: StudyFeature.State.Field) -> CGFloat? {
    guard field == .back else { return nil }
    if Self.textLayout == .questionWidth { return answerWidth }
    guard answerAlignment == .leading, Self.textLayout != .column else { return nil }
    return backMeasure.width
  }

  struct TextMeasure: Equatable {
    /// The widest line's width as SwiftUI measures it: with the space a wrapped line breaks at.
    var width: CGFloat = 0
    /// The widest line's width as drawn, without that space.
    var drawnWidth: CGFloat = 0
    var height: CGFloat = 0
    /// The text's height cut to two lines.
    var twoLines: CGFloat = 0
    /// The width the text was laid out in.
    var column: CGFloat = 0

    /// 3+ lines: the side is leading-aligned.
    var isMultiline: Bool { height > twoLines + 1 }
  }

  /// A station card (spec 039): its strip or its lines, revealed in place; no inline edit (AC 23). `study.front` wraps
  /// the whole prompt; `study.back` is the revealed name (strip) or the roundel row (lines), as on the web.
  private func station(_ transit: Transit) -> some View {
    // Its own container around the strip's or the lines' one. A container whose only child is another container
    // merges into it (one element, the outer id wins), so a hidden, empty sibling keeps the two apart.
    VStack(spacing: 0) {
      switch transit.angle {
      case .neighbours:
        TransitStrip(transit: transit, revealed: isRevealed)
      case .lines:
        VStack(spacing: Theme.Station.linesGap) {
          promptName(card.fields["name"] ?? "", id: "study.lines.station")
          linesRow(transit)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("study.lines")
      case .map, .place:
        // On the map card stage (`cardContent`).
        EmptyView()
      }
      Color.clear.frame(width: 0, height: 0).accessibilityElement().accessibilityHidden(true)
    }
    .accessibilityElement(children: .contain)
    .accessibilityActions { cardActions }
    .accessibilityIdentifier("study.front")
  }

  /// A station map card (spec 049) on the map card stage (spec 061): a hidden station's "?" → its name in the name row
  /// over its map, or a lines ask's name and "?" roundels over its map, filled in place. Read-only, as every station
  /// card; `study.front` wraps the whole card.
  private func stationMapCard(_ transit: Transit, _ map: TransitMap) -> some View {
    MapCardStage(pinsMapTop: map.ask == .station) {
      switch map.ask {
      case .station:
        mapTitle {
          askedName(card.fields["name"] ?? "")
            .ownContainer()
            .accessibilityIdentifier("study.map.answer")
        } badges: {
          EmptyView()
        }
      case .lines:
        mapTitle {
          promptName(card.fields["name"] ?? "", id: "study.lines.station")
        } badges: {
          linesRow(transit)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("study.lines")
      }
      stationMap(map)
      emptyResultLine
    }
    .accessibilityElement(children: .contain)
    .accessibilityActions { cardActions }
    .accessibilityIdentifier("study.front")
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    // Fades under the dial while a drag is held, as in the card's scroll view.
    .opacity(cardTextOpacity)
    .animation(Theme.Motion.standard, value: swipeEase == nil)
    .onAppear {
      if !isPast { store.send(.cardAppeared(card.id)) }
    }
    .id(card.id)
    .transition(.asymmetric(insertion: AnyTransition.opacity.animation(Theme.Motion.standard), removal: .identity))
  }

  /// A "where is it" map card on its network's map once that is here (spec 052): the screen's width, pan and pinch
  /// while hidden, a tap reveals, frozen once revealed. Else (a lines ask, no network map yet, or one without the asked
  /// station), 049's static map: the largest square the band holds, screen-wide at most (061 N14).
  @ViewBuilder
  private func stationMap(_ map: TransitMap) -> some View {
    if map.ask == .station, let zoom = map.zoom, let network = store.networkMaps[zoom.version],
      network.stations.contains(where: { $0.name == map.stations.first?.name })
    {
      PlaceMap(map: network, card: map, frozen: isRevealed) { sendAnimated(.cardTapped) }
        .clipped()
        .padding(.horizontal, -Theme.Spacing.m)
        .id(card.id)
    } else {
      Color.clear
        .aspectRatio(1, contentMode: .fit)
        .overlay {
          GeometryReader { proxy in
            if proxy.size.width > 0 {
              StationMap(map: map, revealed: isRevealed, side: proxy.size.width)
            }
          }
        }
        .padding(.horizontal, -Theme.Spacing.m)
    }
  }

  /// A place card (spec 051) on the map card stage (spec 061): the station's name and filled roundels, the network's
  /// map, then the result line, reserved on both faces so nothing moves on reveal. The map pans. `study.front` wraps the
  /// card; `study.back` is the result line.
  private func placeCard(_ transit: Transit, _ place: TransitPlace) -> some View {
    MapCardStage {
      mapTitle {
        promptName(place.station, id: "study.place.station")
      } badges: {
        placeLines(transit.lines)
          .frame(maxWidth: Theme.Station.maxWidth)
      }
      placeMap(place)
      placeResult(place)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("study.front")
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    // The answering tap: picking a dot reveals the card at once.
    .sensoryFeedback(.impact(weight: .medium, intensity: 1), trigger: isPast ? nil : store.placePick) { _, new in
      new != nil
    }
    .onAppear {
      if !isPast { store.send(.cardAppeared(card.id)) }
    }
    // A new card starts from the fitted view, and fades in as every card does.
    .id(card.id)
    .transition(.asymmetric(insertion: AnyTransition.opacity.animation(Theme.Motion.standard), removal: .identity))
  }

  /// The place card's roundels (spec 064): the hidden row and the revealed one cross-fade in place, so the first
  /// roundel fades from one spot into the other and nothing slides; a single line is one row that never changes. Only
  /// the face's own row is in the view (the other one fades out as it leaves): a row kept at opacity 0, even
  /// `accessibilityHidden`, still showed its roundels and "+" to accessibility and the UI tests.
  private func placeLines(_ lines: [TransitLine]) -> some View {
    let hidden = PlaceLines(lines, revealed: false)
    let revealed = PlaceLines(lines, revealed: true)
    return ZStack {
      if hidden == revealed {
        placeLinesRow(revealed)
      } else if isRevealed {
        placeLinesRow(revealed).transition(.opacity)
      } else {
        placeLinesRow(hidden).transition(.opacity)
      }
    }
    .animation(Theme.Motion.standard, value: isRevealed)
  }

  private func placeLinesRow(_ content: PlaceLines) -> some View {
    HStack(spacing: Theme.Spacing.s) {
      TransitLinesRow(lines: content.shown, revealed: true, roundelIdentifier: "study.lines.roundel")
      if content.more {
        Image(systemName: "plus")
          .font(.title3.weight(.semibold))
          .foregroundStyle(Theme.recededInk)
          .frame(width: Theme.Station.roundelSmall, height: Theme.Station.roundelSmall)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("and other lines")
          .accessibilityIdentifier("study.lines.more")
      }
    }
  }

  /// The map once its network's map is here; a spinner until then, or the error and a retry, in the same slot
  /// (spec 057: the screen's width, fading into the card).
  private func placeMap(_ place: TransitPlace) -> some View {
    PlaceMapSlot { insets in
      mapSlot(isFailed: store.networkMapFailed, retry: .networkMapRetryTapped, idPrefix: "study.place") {
        if let map = store.networkMaps[place.version] {
          PlaceMap(
            map: map,
            pick: isRevealed && !isPast && store.placePick != place.station ? store.placePick : nil,
            answer: isRevealed ? place.station : nil,
            hiddenPlaces: place.hiddenPlaces,
            insets: insets
          ) { sendAnimated(.placeStationTapped($0)) }
        }
      }
    }
  }

  /// A map's slot: `content` once it has its map, else the error and a retry when it failed, else a spinner.
  private func mapSlot<Map: View>(
    isFailed: Bool, retry: StudyFeature.Action, idPrefix: String, @ViewBuilder content: () -> Map?
  ) -> some View {
    ZStack {
      if let map = content() {
        map
      } else if isFailed {
        VStack(spacing: Theme.Spacing.s) {
          Text("Couldn't load the map.")
            .font(.footnote)
            .foregroundStyle(Theme.secondaryInk)
          Button("Try again") { store.send(retry) }
            .buttonStyle(.bordered)
            .tint(Theme.ink)
            .accessibilityIdentifier("\(idPrefix).retry")
        }
      } else {
        ProgressView()
          .accessibilityIdentifier("\(idPrefix).loading")
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  /// A location card (spec 056) on the map card stage (spec 061): a place-it card's name, or a name-it card's "?" → its
  /// name, in the name row over the map; under it the result line, reserved on both faces, so nothing moves on reveal.
  /// The map pans. `study.front` wraps the card; `study.back` is the result line (place it) or the name (name it).
  private func locationCard(_ geo: Geo) -> some View {
    MapCardStage {
      mapTitle {
        switch geo.angle {
        case .place: promptName(card.fields["name"] ?? "", id: "study.geo.name")
        case .name: askedName(card.fields["name"] ?? "")
        }
      } badges: {
        EmptyView()
      }
      geoMap(geo)
      geoResult(geo)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("study.front")
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    // Dropping and moving the pin; confirming is felt with the inhale's release (`StudyView`).
    .sensoryFeedback(.impact(weight: .light), trigger: isPast ? nil : store.geoPin) { _, new in new != nil }
    .onAppear {
      if !isPast { store.send(.cardAppeared(card.id)) }
    }
    // A new card starts from its own start view, and fades in as every card does.
    .id(card.id)
    .transition(.asymmetric(insertion: AnyTransition.opacity.animation(Theme.Motion.standard), removal: .identity))
  }

  /// The map once its area map is here; a spinner until then, or the error and a retry, in the same slot.
  private func geoMap(_ geo: Geo) -> some View {
    let canPin = geo.angle == .place && !isPast
    return mapSlot(isFailed: store.areaMapFailed, retry: .areaMapRetryTapped, idPrefix: "study.geo") {
      if let map = store.areaMaps[geo.version] {
        GeoMap(
          map: map, start: geo.start, target: GeoMath.project(map, lat: geo.lat, lon: geo.lon), pin: geoPin(on: map, geo),
          answer: isRevealed ? card.fields["name"] ?? "" : nil, labelsAnswer: geo.angle == .place,
          showsMarker: geo.angle == .name,
          onTap: canPin ? { store.send(.geoMapTapped($0)) } : nil,
          onPinTap: { if canPin { sendAnimated(.geoPinTapped) } }
        )
      }
    }
    .mapCardFrame()
  }

  /// The pin to draw: the user's while hidden; once revealed, the confirmed pick unless it was right (it fades out as
  /// the answer comes in). A past card shows the answer alone (spec 038).
  private func geoPin(on map: AreaMap, _ geo: Geo) -> CGPoint? {
    guard !isPast, let pin = store.geoPin else { return nil }
    return isRevealed && GeoMath.verdict(map: map, target: geo, pick: pin) == "Right" ? nil : pin
  }

  /// A place-it card's result line, once revealed ("Right", "Close · 34 km away", "340 km away"; nothing after a
  /// give-up); a name-it card's stays empty (its name is in the name row).
  @ViewBuilder
  private func geoResult(_ geo: Geo) -> some View {
    switch geo.angle {
    case .place:
      let verdict =
        isRevealed && !isPast
        ? store.areaMaps[geo.version].flatMap { GeoMath.verdict(map: $0, target: geo, pick: store.geoPin) } : nil
      resultLine {
        if let verdict {
          Self.verdictText(verdict)
            .transition(.opacity)
            .accessibilityIdentifier("study.geo.result")
        }
      }
    case .name:
      emptyResultLine
    }
  }

  /// The verdict word in ink, its distance in secondary ink: "Close · 34 km away" reads as a result and its detail.
  static func verdictText(_ verdict: String) -> Text {
    if verdict == "Right" { return Text(verdict).foregroundStyle(Theme.ink) }
    let close = "Close"
    guard verdict.hasPrefix(close) else { return Text(verdict).foregroundStyle(Theme.secondaryInk) }
    return Text("\(Text(close).foregroundStyle(Theme.ink))\(Text(verdict.dropFirst(close.count)).foregroundStyle(Theme.secondaryInk))")
  }

  /// "Right" in ink, "You picked … · … km away" in secondary ink, or nothing after a give-up or before the reveal.
  private func placeResult(_ place: TransitPlace) -> some View {
    let result =
      isRevealed && !isPast
      ? store.networkMaps[place.version].flatMap { PlaceMap.result($0, answer: place.station, pick: store.placePick) }
      : nil
    return resultLine {
      if let result {
        Text(result)
          .foregroundStyle(store.placePick == place.station ? Theme.ink : Theme.secondaryInk)
          .transition(.opacity)
          .accessibilityIdentifier("study.place.result")
      }
    }
  }

  /// A map card's answer box (spec 061 N3): one result line, reserved on both faces. `study.back` holds the result.
  private func resultLine<Result: View>(@ViewBuilder _ result: () -> Result) -> some View {
    ZStack {
      Text("Right").hidden().accessibilityHidden(true)
      result()
    }
    .font(Theme.Station.placeResultFont)
    .lineLimit(1)
    .ownContainer()
    .accessibilityIdentifier("study.back")
  }

  /// The answer box of a card whose answer is in its name row or its badges: one empty result line.
  private var emptyResultLine: some View {
    Text("Right").font(Theme.Station.placeResultFont).hidden().accessibilityHidden(true)
  }

  /// A map card's title box (spec 061 N2, N10): its reserved height (name row, `mapTitleGap`, one roundel row) keeps the
  /// map at the same y on every map card; inside it the name row, and the badges when the card has them, hug the map.
  /// The name is bottom-aligned in its row, so a wrapped name grows upward.
  private func mapTitle<Name: View, Badges: View>(
    @ViewBuilder name: () -> Name, @ViewBuilder badges: () -> Badges
  ) -> some View {
    ZStack(alignment: .bottom) {
      VStack(spacing: Theme.Station.mapTitleGap) {
        Self.nameRow
        Self.badgeRow
      }
      VStack(spacing: Theme.Station.mapTitleGap) {
        Self.nameRow.overlay(alignment: .bottom) { name().fixedSize(horizontal: false, vertical: true) }
        if Self.mapCardHasBadges(card) {
          Self.badgeRow.overlay(alignment: .top) { badges() }
        }
      }
    }
  }

  /// Place and lines-map cards have badges, on both faces; a hidden station's and a location's have none (spec 061 N10).
  static func mapCardHasBadges(_ card: Card) -> Bool {
    guard card.geo == nil, let transit = card.transit else { return false }
    return transit.place != nil || transit.map?.ask == .lines
  }

  /// One `.cardFace` line.
  private static var nameRow: some View {
    Text("Ag").font(.cardFace).hidden().accessibilityHidden(true).frame(maxWidth: .infinity)
  }

  /// One roundel, so the row follows Dynamic Type.
  private static var badgeRow: some View {
    TransitLinesRow(lines: [TransitLine(line: "1", color: "#000000", textColor: "#FFFFFF")], revealed: true, roundelIdentifier: "")
      .hidden()
      .accessibilityHidden(true)
      .frame(maxWidth: .infinity)
  }

  /// A map card's prompt in its name row; it recedes on reveal, as every card's question (spec 017 #17).
  private func promptName(_ name: String, id: String) -> some View {
    Text(name)
      .font(.cardFace)
      .animation(Theme.Motion.standard) { $0.foregroundStyle(isRevealed ? Theme.recededInk : Theme.ink) }
      .multilineTextAlignment(.center)
      .balancedLines()
      .accessibilityIdentifier(id)
  }

  /// A hidden name in the name row (spec 061 N3): "?", then the name in its place, both in ink (it is the answer),
  /// cross-faded, a plain swap under Reduce Motion. `study.back` once revealed.
  private func askedName(_ name: String) -> some View {
    Text(isRevealed ? name : "?")
      .font(.cardFace)
      .foregroundStyle(Theme.ink)
      .multilineTextAlignment(.center)
      .balancedLines()
      .contentTransition(reduceMotion ? .identity : .opacity)
      .animation(reduceMotion ? nil : Theme.Motion.standard, value: isRevealed)
      .accessibilityIdentifier("study.back", isEnabled: isRevealed)
  }

  /// A lines card's roundels: "?" each, filled on reveal (spec 039). `study.back`.
  private func linesRow(_ transit: Transit) -> some View {
    TransitLinesRow(lines: transit.lines, revealed: isRevealed, roundelIdentifier: "study.lines.roundel")
      .frame(maxWidth: Theme.Station.maxWidth)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("study.back")
  }

  /// A station card the server sent no strip for: its plain-text sides, read-only. A station card has no answer
  /// fields, so the basic card's text path would have none to show.
  private var stationWithoutStrip: some View {
    VStack(spacing: Theme.Spacing.m) {
      Text(card.front)
        .font(CardText.promptFont(card.front).font)
        .foregroundStyle(isRevealed ? Theme.recededInk : Theme.ink)
        .accessibilityIdentifier("study.front")
      Text(card.back)
        .font(CardText.answerFont(card.back, questionLeads: false).font)
        .foregroundStyle(Theme.ink)
        .opacity(isRevealed ? 1 : 0)
        .accessibilityHidden(!isRevealed)
        .accessibilityIdentifier("study.back")
    }
    .multilineTextAlignment(.center)
    .accessibilityActions { cardActions }
  }

  /// A person card (spec 014d): photo, name and description end centred as one composition under the photo.
  /// A photo prompt keeps its photo still and cross-fades the hint into the caption below it; a text prompt is
  /// centred with its hint, then moves into its row as the other rows open around it.
  @ViewBuilder private func person(_ card: Card) -> some View {
    let rows = card.personRows
    if card.prompt.contains(Card.photoField) {
      VStack(spacing: Theme.Spacing.m) {
        photo(of: card, side: .front)
          .accessibilityElement(children: .contain)
          .accessibilityActions { cardActions }
          .accessibilityIdentifier("study.front")
        ZStack(alignment: .top) {
          if let hint = card.answerHint {
            answerHint(hint)
              .opacity(isRevealed ? 0 : 1)
              .accessibilityHidden(isRevealed)
          }
          VStack(spacing: 0) {
            let captionRows = rows.filter { $0 != Card.photoField }
            ForEach(captionRows, id: \.self) { name in
              personText(name, of: card, revealed: true)
                .padding(.top, Self.gap(before: name, in: captionRows))
            }
          }
          .frame(maxWidth: .infinity)
          .accessibilityElement(children: .contain)
          .accessibilityActions { cardActions }
          .accessibilityIdentifier("study.back")
          .opacity(isRevealed ? 1 : 0)
          .accessibilityHidden(!isRevealed)
        }
      }
    } else if reduceMotion {
      // No move, no morph: both are laid out in place and only their opacity changes.
      CrossFadeStack(showsSecond: isRevealed) {
        personQuestion(card, rows: rows, revealed: false, hidden: isRevealed)
          .animation(Theme.Motion.standard) { $0.opacity(isRevealed ? 0 : 1) }
          .allowsHitTesting(!isRevealed)
        personQuestion(card, rows: rows, revealed: true, hidden: !isRevealed)
          .animation(Theme.Motion.standard) { $0.opacity(isRevealed ? 1 : 0) }
          .allowsHitTesting(isRevealed)
      }
    } else {
      personQuestion(card, rows: rows, revealed: isRevealed)
    }
  }

  /// A text prompt and its hint before reveal; after it, the prompt in its row among the inserted ones. One `ForEach`
  /// keyed by field name, so the prompt keeps its identity and moves. `hidden` (a Reduce Motion layer not shown) is
  /// applied to each element, never to the layer: an outer `accessibilityHidden(false)` un-hid the hidden style and hint.
  private func personQuestion(_ card: Card, rows: [String], revealed: Bool, hidden: Bool = false) -> some View {
    let shown = revealed ? rows : rows.filter(card.prompt.contains)
    let promptIsName = card.prompt.contains(Card.nameField)
    return VStack(spacing: 0) {
      ForEach(shown, id: \.self) { name in
        let isPrompt = card.prompt.contains(name)
        Group {
          if name == Card.photoField {
            photo(of: card, side: .back)
              .accessibilityActions { cardActions }
              .accessibilityHidden(hidden)
          } else if isPrompt {
            personPrompt(name, of: card, revealed: revealed, hidden: hidden)
          } else {
            personText(name, of: card, revealed: revealed)
              .accessibilityActions { cardActions }
              .accessibilityIdentifier("study.back")
              .accessibilityHidden(hidden)
          }
        }
        .padding(.top, Self.gap(before: name, in: shown))
        // Not tokens: new rows fade in once the prompt has moved past them, so nothing overlaps it. A description
        // travels further, under the name's row.
        .transition(isPrompt ? .identity : .opacity.animation(.easeOut(duration: 0.2).delay(promptIsName ? 0.2 : 0.3)))
      }
    }
  }

  /// A text prompt's row, its hint under it before reveal. The hint stays in the row and folds to no height as it
  /// fades: removed, it faded where it was while the prompt moved across it.
  private func personPrompt(_ name: String, of card: Card, revealed: Bool, hidden: Bool) -> some View {
    VStack(spacing: 0) {
      Group {
        if name == Card.nameField {
          personText(name, of: card, revealed: revealed)
            .accessibilityHidden(hidden)
        } else {
          // A description re-wraps and changes colour: its two styles cross-fade on one moving frame. A `Text` with
          // `.contentTransition(.opacity)` drew the old style at its old place, a copy left behind.
          CrossFadeStack(showsSecond: revealed) {
            // In sequence, never two legible copies: the caption starts once the prompt style is almost gone. Both
            // done before the rows above fade in (0.3 s delay): the larger prompt style reaches into the name's row.
            personText(name, of: card, revealed: false)
              .animation(.easeOut(duration: 0.1)) { $0.opacity(revealed ? 0 : 1) }
              .accessibilityHidden(revealed || hidden)
            personText(name, of: card, revealed: true)
              .animation(.easeIn(duration: 0.15).delay(0.08)) { $0.opacity(revealed ? 1 : 0) }
              .accessibilityHidden(!revealed || hidden)
          }
        }
      }
      .accessibilityActions { cardActions }
      .accessibilityIdentifier("study.front")
      if let hint = card.answerHint {
        // Under a shaped description the hint sits `xl` below, twice the gap between its lines, so it doesn't read as
        // one more line (spec 063).
        let isShaped = name == Card.descriptionField && PersonDescription(card.fields[name] ?? "").headline != nil
        answerHint(hint)
          .padding(.top, isShaped ? Theme.Spacing.xl : Theme.Spacing.m)
          // Gone before the prompt reaches it (0.15 s ease-in still showed under the moving name).
          .animation(.easeOut(duration: 0.1)) { $0.opacity(revealed ? 0 : 1) }
          .frame(height: revealed ? 0 : nil, alignment: .top)
          .allowsHitTesting(!revealed)
          .accessibilityHidden(revealed || hidden)
      }
    }
  }

  /// One text row: a prompt's style before reveal, the composition's after it. The name morphs its font (one line).
  /// After reveal the prompt row recedes and the recalled rows take the ink (#17).
  private func personText(_ name: String, of card: Card, revealed: Bool) -> some View {
    let isPrompt = card.prompt.contains(name)
    let isQuestion = !revealed && isPrompt
    let isName = name == Card.nameField
    // A photo prompt draws its photo row even without a URL (the placeholder).
    let hasPhoto = card.prompt.contains(Card.photoField) || card.personRows.contains(Card.photoField)
    let fillsColumn = !isName && Self.descriptionFillsColumn(isPrompt: isPrompt, revealed: revealed, hasPhoto: hasPhoto)
    // A revealed description on a card with no photo takes the alignment of its own body-font measure (spec 042).
    let alignment: TextAlignment = isQuestion ? promptAlignment : fillsColumn ? Self.alignment(of: backMeasure) : .center
    let fills = !isQuestion || promptAlignment == .center || Self.textLayout == .column
    let font: CardFont = isQuestion ? card.promptFont : isName ? .cardFaceSmall : .body
    let text = card.fields[name] ?? ""
    return Group {
      if isName {
        font.text(text, style: cardStyle)
          .lineSpacing(font.lineSpacing(cardStyle))
          .contentTransition(.interpolate)
          .multilineTextAlignment(alignment)
          .frame(maxWidth: fills ? .infinity : nil, alignment: Alignment(horizontal: alignment.horizontal, vertical: .center))
      } else {
        // A 3+-line description is left-aligned like a basic card's, with an even rag and no stub last line, its block
        // centred on the hint and buttons (design-critic, 2026-12-03); revealed without a photo too, prompt or not
        // (spec 042). One view for both alignments: the measure that picks it arrives after the first layout. A
        // description with a role line and details is shaped from its punctuation instead, centred (spec 063).
        PersonDescriptionText(text, isQuestion: isQuestion, font: font, alignment: alignment)
          .contentTransition(.identity)
      }
    }
    .foregroundStyle(revealed && isPrompt ? Theme.recededInk : Theme.ink)
    .frame(maxWidth: isQuestion || fillsColumn ? nil : captionWidth)
  }

  /// A description is a caption under a photo; as the asked prompt, or on a card with no photo row, it takes the
  /// column (spec 042, as the web's PersonCard).
  static func descriptionFillsColumn(isPrompt: Bool, revealed: Bool, hasPhoto: Bool) -> Bool {
    (isPrompt && !revealed) || !hasPhoto
  }

  /// What a person card asks to recall, centred under the prompt.
  private func answerHint(_ hint: String) -> some View {
    Text(hint)
      .font(.subheadline)
      .foregroundStyle(Theme.secondaryInk)
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
      .accessibilityIdentifier("study.answerHint")
  }

  /// A row's space above it in a person card: none first, `m` under the photo, `s` between name and description.
  static func gap(before name: String, in rows: [String]) -> CGFloat {
    guard let index = rows.firstIndex(of: name), index > 0 else { return 0 }
    return rows[index - 1] == Card.photoField ? Theme.Spacing.m : Theme.Spacing.s
  }

  /// Name and description share one centred measure under the photo, not a full-width paragraph.
  private var captionWidth: CGFloat {
    Self.captionWidth(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize)
  }

  /// The photo's width plus `l` on each side; the frame keeps it within the column.
  static func captionWidth(isAccessibilitySize: Bool) -> CGFloat {
    (isAccessibilitySize ? Theme.Photo.cardCompact : Theme.Photo.card) + 2 * Theme.Spacing.l
  }

  /// The photo at its public URL, centred; a failed load is reported for its side (spec 014d).
  private func photo(of card: Card, side: StudyFeature.State.Field) -> some View {
    let url = card.fields[Card.photoField] ?? ""
    return CardPhoto(url: URL(string: url), style: .card) { error in
      // Only the live card reports a broken photo (spec 015).
      guard !isPast else { return }
      let isNoConnection = (error as? URLError)?.code.isNoConnection == true
      store.send(.photoLoadFailed(cardID: card.id, url: url, side: side, isNoConnection: isNoConnection))
    }
    .accessibilityIdentifier("study.photo")
  }

  /// Forgot and Got it; Hard and Easy are reached by dragging (spec 011).
  private func ratingRow<Item: View>(_ item: @escaping (Rating) -> Item) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: Theme.Spacing.xl) { item(.again); item(.good) }
      VStack(spacing: Theme.Spacing.s) { item(.again); item(.good) }
    }
  }

  /// A tap still sends `again` / `good`; only the label follows the drag (spec 019).
  private func ratingButton(_ rating: Rating) -> some View {
    // A past card's button sends what it reads: on the given rating's side, that rating, which keeps it.
    Button { store.send(.ratingTapped(isPast ? shownRating(rating) : rating)) } label: { ratingLabel(rating) }
      .buttonStyle(.plain)
      .accessibilityLabel(Self.title(shownRating(rating)))
      .accessibilityIdentifier("study.rate.\(rating.rawValue)")
  }

  /// The button on the drag's side echoes its grade (semibold once armed); the other side turns secondary.
  /// Every title a side can show is laid out hidden, so the buttons never move as the label changes.
  private func ratingLabel(_ rating: Rating) -> some View {
    let echo = rowEcho
    let isEchoed = echo.map { Self.isLeft($0.rating) == Self.isLeft(rating) } ?? false
    return ZStack {
      ForEach(Self.isLeft(rating) ? [Rating.again, .hard] : [.good, .easy], id: \.self) { title in
        Text(Self.title(title)).font(.body).fontWeight(.semibold).hidden()
      }
      Text(Self.title(shownRating(rating)))
        .font(.body)
        .fontWeight(isEchoed && echo?.isArmed == true ? .semibold : .regular)
        .foregroundStyle(echo == nil || isEchoed ? Theme.ink : Theme.secondaryInk)
        .contentTransition(.opacity)
    }
    .frame(minHeight: 44)
    .contentShape(.rect)
    // A card that isn't current is leaving (a re-rate pops back to live): its row switches at once, as a cross-fade
    // would draw its new label where the slide ends.
    .animation(isCurrent ? Theme.Motion.standard : nil, value: echo)
  }

  /// What the `again` or `good` button reads now: the echoed grade on the drag's side, else its own title.
  private func shownRating(_ rating: Rating) -> Rating {
    guard let echo = rowEcho, Self.isLeft(echo.rating) == Self.isLeft(rating) else { return rating }
    return echo.rating
  }

  private static func isLeft(_ rating: Rating) -> Bool {
    rating == .again || rating == .hard
  }

  static func title(_ rating: Rating) -> String {
    switch rating {
    case .again: "Forgot"
    case .hard: "Hard"
    case .good: "Got it"
    case .easy: "Easy"
    }
  }

  struct Reward: Equatable {
    var ease: Double
    var release: RatingDial.Release
  }

  /// The dial around the touch-down point while a drag is held, 16 pt outside the drag's full length so the finger
  /// stays inside it. Released on Got it / Easy it stays for its reward (`RatingDial`), then goes at once; on
  /// Hard / Forgot it fades shrinking a little (0.94), neutral; cancelled it shrinks to 0.6 toward the touch point.
  /// The transition is the one set in the last frame it was shown. Reduce Motion: fades.
  private var swipeRing: some View {
    let center = touchDown ?? CGPoint(x: cardSize.width / 2, y: cardSize.height / 2)
    let anchor = UnitPoint(
      x: cardSize.width > 0 ? center.x / cardSize.width : 0.5,
      y: cardSize.height > 0 ? center.y / cardSize.height : 0.5
    )
    return ZStack {
      if let ease = swipeEase ?? reward?.ease {
        let rewarding = swipeEase == nil
        RatingDial(
          value: ease, radius: StudyFeature.ringRadius * cardSize.width + 16, release: rewarding ? reward?.release : nil
        )
        .accessibilityHidden(true)
        // A separate element, inserted only while held: toggling `accessibilityHidden` on a live element left the
        // reward in the tree.
        .overlay {
          if !rewarding {
            Color.clear
              .accessibilityElement()
              .accessibilityLabel("Rating")
              .accessibilityValue(swipeRating.map(Self.title) ?? "None")
              .accessibilityIdentifier("study.swipeRing")
              .transition(.identity)
          }
        }
        .position(center)
        .transition(
          rewarding
            ? .identity
            : reduceMotion
              ? .opacity
              : .opacity.combined(with: .scale(scale: swipeRating == nil ? 0.6 : 0.94, anchor: anchor))
        )
      }
    }
    .task(id: reward) {
      guard let reward else { return }
      try? await Task.sleep(for: .seconds(reward.release.duration(reduceMotion: reduceMotion)))
      self.reward = nil
    }
    .allowsHitTesting(false)
    .animation(Theme.Motion.standard, value: swipeEase == nil)
  }

  private func swipeFraction(_ translation: CGSize) -> Double {
    StudyFeature.swipeFraction(translation: translation, cardWidth: cardSize.width)
  }

  #if DEBUG
    /// `-studySwipePreview <f>` holds a drag of `(f, 0)` card widths, `-studySwipePreviewUp <f>` one of `(0, −f)`,
    /// so QA can screenshot the dial (specs 011, 019). A negative value must be written `"<real>-0.13</real>"`
    /// (or `" -0.13"`): a bare `-0.13` reads as a flag.
    static let swipePreview: CGSize? = {
      let defaults = UserDefaults.standard
      if defaults.object(forKey: "studySwipePreviewUp") != nil {
        return CGSize(width: 0, height: -defaults.double(forKey: "studySwipePreviewUp"))
      }
      if defaults.object(forKey: "studySwipePreview") != nil {
        return CGSize(width: defaults.double(forKey: "studySwipePreview"), height: 0)
      }
      return nil
    }()
  #endif

  /// A plain button only hit-tests what it draws: the 44pt band must be in the label's shape, not outside the button.
  private func textButtonLabel(_ title: String) -> some View {
    Text(title)
      .font(.body)
      .foregroundStyle(Theme.ink)
      .frame(minHeight: 44)
      .contentShape(.rect)
  }

  /// Only the reveal fades; moving to the next card is instant so its back never flashes.
  private func sendAnimated(_ action: StudyFeature.Action) {
    withAnimation(Theme.Motion.standard) {
      _ = store.send(action)
    }
  }
}

extension TextAlignment {
  fileprivate var horizontal: HorizontalAlignment {
    switch self {
    case .leading: .leading
    case .center: .center
    case .trailing: .trailing
    }
  }
}

extension View {
  /// Centred text fills the column; leading text fills it too, or is a block centred on its widest line. A given
  /// `width` is the side's own column (layout D's answer), centred. Centred text is balanced unless `balance` is off
  /// (one word: it only wraps or hyphenates).
  fileprivate func placed(_ alignment: TextAlignment, asBlock: Bool, width: CGFloat? = nil, balance: Bool = true) -> some View {
    let isBlock = alignment == .leading && asBlock
    let frameAlignment = Alignment(horizontal: alignment.horizontal, vertical: .center)
    return multilineTextAlignment(alignment)
      .balancedLines(alignment == .center && balance)
      .frame(width: width, alignment: frameAlignment)
      .frame(maxWidth: isBlock ? nil : .infinity, alignment: frameAlignment)
  }

  /// An accessibility container of its own, so an identifier set after it names it, not its content. A container
  /// whose only child is another container merges into it: a hidden, empty sibling keeps the two apart.
  fileprivate func ownContainer() -> some View {
    ZStack {
      self
      Color.clear.frame(width: 0, height: 0).accessibilityElement().accessibilityHidden(true)
    }
    .accessibilityElement(children: .contain)
  }
}

/// VoiceOver's escape leaves a past card; on the live card it stays the system's.
private struct PastCardEscape: ViewModifier {
  var isPast: Bool
  var dismiss: () -> Void

  func body(content: Content) -> some View {
    if isPast {
      content.accessibilityAction(.escape, dismiss)
    } else {
      content
    }
  }
}

/// Lays its two subviews over each other, centred, sized by the one shown: a cross-fade between two layouts where
/// neither is re-laid out or left behind (spec 014d).
private struct CrossFadeStack: Layout {
  var showsSecond: Bool

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    subviews[showsSecond ? 1 : 0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
  }

  /// Each at the width offered to the stack, not the shown one's: a fading prompt style keeps its wrapping.
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for subview in subviews {
      subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(width: proposal.width, height: nil))
    }
  }
}
