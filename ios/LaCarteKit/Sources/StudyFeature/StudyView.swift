import APIClient
import ComposableArchitecture
import CurvesFeature
import DesignSystem
import SwiftUI

public struct StudyView: View {
  @Bindable var store: StoreOf<StudyFeature>
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var reportMenuHeight: CGFloat = 360
  /// The back or forward swipe in progress, or its release settling (spec 038). Visual only: the reducer hears the commit.
  @State private var pop: PopStep?
  /// The position laid out at rest. It trails the store by one update, so a pop the view starts itself keeps the
  /// screen it leaves in place (and its state) until the pop takes over.
  @State private var shown: Int?
  @State private var layersWidth: CGFloat = 0
  /// VoiceOver moves to the past card a back step shows.
  @AccessibilityFocusState private var focusedPastCard: Card.ID?

  public init(store: StoreOf<StudyFeature>) {
    self.store = store
  }

  public var body: some View {
    // One top bar for every phase; only the content below it changes. An inset, not a stack: the pop's layers run
    // under it to the screen's top edge while it stays put above them.
    layers
      // No pull-to-refresh (spec 018): content that fits doesn't move under a drag.
      .scrollBounceBehavior(.basedOnSize)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .safeAreaInset(edge: .top, spacing: 0) {
        topBar
          .padding(.horizontal, Theme.Spacing.m)
      }
      .background { ScreenFill(Theme.background) }
      // Spec 051/056 "Pending: Inhale": the whole screen draws in toward a pick waiting for its confirming tap.
      .pendingInhale(isOn: store.isPlacePending, isConfirmed: store.isRevealed)
    .sheet(isPresented: $store.isReportMenuShown) { reportMenu }
    .onAppear { store.send(.onAppear) }
    .onChange(of: scenePhase) { _, phase in
      store.send(.scenePhaseChanged(phase))
    }
    .onChange(of: store.editFailed) { _, failed in
      if failed { AccessibilityNotification.Announcement("Couldn't save the edit").post() }
    }
    .sensoryFeedback(.selection, trigger: store.editing) { _, new in new != nil }
    // A pick confirmed: firmer than its drop, as the inhale lets go.
    .sensoryFeedback(.impact(weight: .medium, intensity: 1), trigger: store.isPlacePending) { old, new in
      old && !new && store.isRevealed
    }
    .sensoryFeedback(.error, trigger: store.editFailed) { _, new in new }
    .sensoryFeedback(.success, trigger: store.notice) { _, new in
      new == .reported || new == .feedbackSent || new?.isStepDone == true
    }
    .sensoryFeedback(trigger: store.swipeRating) { _, new in
      switch new {
      case .hard, .good: .selection
      case .again, .easy: .impact(weight: .medium)
      case nil: nil
      }
    }
  }

  private var topBar: some View {
    HStack(spacing: Theme.Spacing.s) {
      CircleIconButton("list.bullet", accessibilityLabel: "Deck") {
        store.send(.deckButtonTapped)
      }
      .accessibilityIdentifier("study.deck")

      ZStack {
        // The notice outlives the session: reporting the last card still shows "Reported" once caught up.
        if store.editing == nil {
          if store.revisiting == nil, store.phase == .studying, store.editFailed {
            counterText("Couldn't save the edit")
              .accessibilityIdentifier("study.editError")
              .transition(.opacity)
          } else if let notice = store.notice {
            counterText(Self.text(notice))
              .accessibilityIdentifier(notice.isStepDone ? "study.milestoneNotice" : "study.reportNotice")
              .transition(.opacity)
          } else if showsCounter {
            counterCapsule
              .transition(.opacity)
          }
        }
      }
      .frame(maxWidth: .infinity)
      .animation(Theme.Motion.standard, value: showsCounter)
      .animation(Theme.Motion.standard, value: store.editFailed)
      .animation(Theme.Motion.standard, value: store.notice)
      .animation(Theme.Motion.standard, value: store.revisited)

      CircleIconButton("plus", accessibilityLabel: "Add card") {
        store.send(.addButtonTapped)
      }
      .accessibilityIdentifier("study.add")
    }
  }

  private var showsCounter: Bool {
    store.revisited != nil || (store.phase == .studying && !store.cards.isEmpty)
  }

  static func text(_ notice: StudyFeature.State.Notice) -> String {
    switch notice {
    case .reported: "Reported"
    case .failed: "Couldn't send the report"
    case .copied: "Copied"
    case let .copiedNotInstalled(app): "Copied · \(app) isn't installed"
    case let .stepDone(step): "\(step) done"
    case .rerateFailed: "Couldn't change the rating"
    case .feedbackSent: "Feedback sent"
    case .feedbackFailed: "Couldn't send the feedback"
    }
  }

  /// "8 at risk", "22 to review", "6 new": the ladder's current step, else the loaded batch (spec 021).
  private var counterValue: (count: Int, unit: String) {
    store.ladder?.counter ?? (store.cards.count, "to review")
  }

  /// A glass capsule, the peer of the two circles: the counter that opens the ladder, or on a past card the rating
  /// it was given (spec 038). The capsule stays; only its text cross-fades.
  private var counterCapsule: some View {
    ZStack {
      if let revisited = store.revisited {
        counterText("Rated \(StudyCardView.title(revisited.rating))")
          .modifier(CapsuleLabel())
          .accessibilityIdentifier("study.rated")
          .transition(.opacity)
      } else {
        counter
          .transition(.opacity)
      }
    }
    .glassEffect(store.revisited == nil ? .regular.interactive() : .regular, in: .capsule)
  }

  /// Opens the ladder.
  private var counter: some View {
    let (count, unit) = counterValue
    return Button {
      store.send(.remainingTapped)
    } label: {
      counterText(Text("\(Text(count, format: .number).foregroundStyle(Theme.accent)) \(unit)"))
        .monospacedDigit()
        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(count)))
        .animation(Theme.Motion.standard, value: count)
        .modifier(CapsuleLabel())
        .contentShape(.capsule)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Milestones")
    .accessibilityValue("\(count) \(unit)")
    .accessibilityIdentifier("study.remaining")
    .popover(isPresented: $store.isMilestonesShown, arrowEdge: .top) {
      MilestonesList(rows: store.ladder?.rows ?? [])
        .presentationCompactAdaptation(.popover)
    }
  }

  private func counterText(_ text: String) -> some View {
    counterText(Text(text))
  }

  /// Secondary ink; an interpolated `Text` keeps its own style (the count's accent, design-system rule 4).
  private func counterText(_ text: Text) -> some View {
    text
      .font(.meta)
      .foregroundStyle(Theme.secondaryInk)
      .multilineTextAlignment(.center)
      .dynamicTypeSize(...DynamicTypeSize.accessibility2)
  }

  /// The live screen and the past cards, drawn as a navigation pop (spec 038). Only the screen shown, or the two a pop
  /// moves between, are laid out: a hidden one stayed in the accessibility tree and under the finger.
  private var layers: some View {
    ZStack {
      ForEach(laidOut.filter(store.history.indices.contains), id: \.self) { position in
        let rated = store.history[position]
        StudyCardView(store: store, card: rated.card, givenRating: rated.rating)
          .accessibilityFocused($focusedPastCard, equals: rated.card.id)
          .modifier(PopLayer(role: role(of: position), width: layersWidth))
      }
      if laidOut.contains(store.history.count) {
        content
          .modifier(PopLayer(role: role(of: store.history.count), width: layersWidth, isTinted: store.isPlacePending && reduceMotion))
      }
    }
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { layersWidth = $0 }
    // Enabled on any past card; the handlers no-op without an older one.
    .gesture(
      EdgePan(
        edge: .left, isEnabled: (store.canGoBack || store.revisiting != nil) && pop == nil,
        onChange: backPanChanged, onEnd: backPanEnded
      )
    )
    .gesture(
      EdgePan(
        edge: .right, isEnabled: store.canGoForward && pop == nil, onChange: forwardPanChanged, onEnd: forwardPanEnded
      )
    )
    // A step the finger didn't drive (VoiceOver, keeping or changing a past rating) runs the same pop on its own; one
    // that changed the history itself (a re-rate refused for good) just cuts.
    .onChange(of: PopStep.Place(position: store.position, count: store.history.count), initial: true) { old, new in
      shown = new.position
      guard pop == nil, old.count == new.count, old.position != new.position else { return }
      let isBack = new.position < old.position
      pop = PopStep(
        older: min(old.position, new.position), newer: max(old.position, new.position), progress: isBack ? 0 : 1
      )
      // Next turn: the pop's first frame has to be drawn before it can animate from it.
      Task { settle(at: isBack ? 1 : 0) }
    }
    .onChange(of: store.revisiting) { focusedPastCard = store.revisited?.card.id }
    #if DEBUG
      .onChange(of: store.canGoBack, initial: true) { _, canGoBack in
        guard canGoBack, pop == nil, let progress = Self.backSwipePreview else { return }
        pop = PopStep(older: store.position - 1, newer: store.position, progress: progress)
      }
    #endif
  }

  /// The positions laid out: the one shown, or the two a pop moves between.
  private var laidOut: [Int] {
    pop.map { [$0.older, $0.newer] } ?? [shown ?? store.position]
  }

  private func role(of position: Int) -> PopLayer.Role {
    switch pop {
    case let pop? where position == pop.newer: .newer(pop.progress)
    case let pop? where position == pop.older: .older(pop.progress)
    default: .shown
    }
  }

  private func backPanChanged(_ translation: CGFloat) {
    guard pop != nil || store.canGoBack else { return }
    if pop == nil { pop = PopStep(older: store.position - 1, newer: store.position, progress: 0) }
    pop?.progress = PopStep.backProgress(translation, width: layersWidth)
  }

  /// Commits past half the width or on a rightward flick; `nil` = the system cancelled the pan.
  private func backPanEnded(velocity: CGFloat?) {
    guard let current = pop else { return }
    if let velocity, current.progress > 0.5 || velocity >= PopStep.flickVelocity { store.send(.backSwiped) }
    settle(at: store.position == current.older ? 1 : 0, velocity: velocity ?? 0)
  }

  /// The mirror of the back swipe: the newer screen comes in from the right edge over the past card.
  private func forwardPanChanged(_ translation: CGFloat) {
    if pop == nil { pop = PopStep(older: store.position, newer: store.position + 1, progress: 1) }
    pop?.progress = PopStep.forwardProgress(translation, width: layersWidth)
  }

  private func forwardPanEnded(velocity: CGFloat?) {
    guard let current = pop else { return }
    if let velocity, current.progress < 0.5 || velocity <= -PopStep.flickVelocity { store.send(.forwardSwiped) }
    settle(at: store.position == current.newer ? 0 : 1, velocity: velocity ?? 0)
  }

  /// Runs the pop to `progress` (1 = the older screen, 0 = the newer one), carrying the finger's speed in points per
  /// second, then leaves the screen at rest. Reduce Motion: the cross-fade eases out at the standard pace.
  private func settle(at progress: CGFloat, velocity: CGFloat = 0) {
    guard let current = pop else { return }
    let remaining = (progress - current.progress) * layersWidth
    let initialVelocity = abs(remaining) > 1 ? velocity / remaining : 0
    withAnimation(reduceMotion ? Theme.Motion.standard : Theme.Pop.animation(initialVelocity: initialVelocity)) {
      pop?.progress = progress
    } completion: {
      pop = nil
    }
  }

  #if DEBUG
    /// `-backSwipePreview <f>` freezes a back swipe at `f` of the width once there is a card to go back to, so design
    /// review can screenshot it (spec 038).
    static let backSwipePreview: CGFloat? = {
      let defaults = UserDefaults.standard
      return defaults.object(forKey: "backSwipePreview") == nil ? nil : defaults.double(forKey: "backSwipePreview")
    }()
  #endif

  /// The live screen. Its screens hand over with one cross-fade (spec 040): the outgoing one fades out as the incoming
  /// one fades in, so no frame is empty in between. A card inserted with its screen fades once, with it.
  private var content: some View {
    ZStack {
      screen
        .transition(.opacity)
    }
    .animation(Theme.Motion.standard, value: store.phase.isCaughtUp ? .caughtUp(nextDue: nil) : store.phase)
  }

  @ViewBuilder private var screen: some View {
    switch store.phase {
    case .loading:
      loading

    case .studying:
      if let card = store.cards.first {
        StudyCardView(store: store, card: card, givenRating: nil)
      } else {
        loading
      }

    case let .caughtUp(nextDue):
      caughtUp(nextDue: nextDue)

    case .empty:
      centeredMessage {
        VStack(spacing: Theme.Spacing.s) {
          message("No cards yet")
          detail("Ask your agent to add some")
        }
      }

    case .offline:
      centeredMessage {
        VStack(spacing: Theme.Spacing.m) {
          LaCarteLogo()
            .frame(width: 64, height: 64)
            .accessibilityIdentifier("study.offlineLogo")
          message(store.isNoConnection ? "No internet connection" : "Can't reach your deck")
          CircleIconButton("arrow.clockwise", accessibilityLabel: "Retry") {
            store.send(.retryButtonTapped)
          }
          .accessibilityIdentifier("study.retry")
        }
      }

    case .notSetUp, .unauthorized:
      centeredMessage { message("Sign in to get your deck.") }
    }
  }

  /// Nothing for 2 s, then a system spinner (spec 067 decision 4).
  private var loading: some View {
    centeredMessage { DelayedProgress().accessibilityIdentifier("study.loading") }
  }

  private func message(_ text: String) -> some View {
    Text(text)
      .font(.body)
      .foregroundStyle(Theme.ink)
      .multilineTextAlignment(.center)
      .balancedLines()
      .accessibilityIdentifier("study.message")
  }

  private func detail(_ text: String) -> some View {
    Text(text)
      .font(.meta)
      .foregroundStyle(Theme.secondaryInk)
      .multilineTextAlignment(.center)
      .balancedLines()
      .accessibilityIdentifier("study.detail")
  }

  /// A scroll view the size of the content area, so a centered message can still scroll at large text sizes.
  /// Width comes from the proposal, not `containerRelativeFrame(.horizontal)`: that one resolved to the full
  /// window width, which the vertical scroll view adopted, pushing the top bar past its margins.
  private func centeredMessage(@ViewBuilder _ message: () -> some View) -> some View {
    ScrollView {
      message()
        .frame(maxWidth: .infinity)
        .containerRelativeFrame(.vertical)
        // The whole area, not just the text, opens the menu on a long press (spec 046); buttons keep theirs.
        .contentShape(.rect)
        .modifier(MenuLongPress(isEnabled: store.canOpenMenu) { store.send(.longPressed) })
    }
  }

  /// A sheet sized to its rows: it dims the screen and leaves the centered card visible above it, where a dialog
  /// anchored to the card would pop over the answer. No destructive role: every report is reversible (spec 015).
  /// The app section is last, so the card's actions stay nearest the card (spec 046).
  private var reportMenu: some View {
    List {
      // A double tap's quick report: Ask, then the reasons as plain rows (specs 015, 050).
      if store.isQuickReport {
        Section {
          menuItem("Ask about this card", id: "study.report.ask") { store.send(.askTapped) }
          ForEach(Self.reportReasons, id: \.reason) { reason, title in
            menuItem(title, id: "study.report.\(reason.rawValue)") { store.send(.reportReasonTapped(reason)) }
          }
        }
      } else {
        fullMenu
      }
    }
    .listSectionSpacing(.compact)
    // 44 pt rows (the minimum tap target), not the taller default, so the sheet stays below the card's answer.
    .environment(\.defaultMinListRowHeight, 44)
    .contentMargins(.top, Theme.Spacing.m, for: .scrollContent)
    .scrollContentBackground(.hidden)
    .scrollBounceBehavior(.basedOnSize)
    .onScrollGeometryChange(for: CGFloat.self, of: \.contentSize.height) { _, height in reportMenuHeight = height }
    .presentationDetents([.height(reportMenuHeight)])
    .presentationBackground(Theme.background)
    .alert("What's wrong?", isPresented: $store.isReportCommentShown) {
      TextField("", text: $store.reportComment)
      Button("Report") { store.send(.reportCommentSubmitted) }
        .disabled(store.reportComment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .accessibilityIdentifier("study.report.send")
      Button("Cancel", role: .cancel) {}
    }
    .task(id: store.isReportCommentShown) {
      if store.isReportCommentShown { await Self.identifyAlertTextField("study.report.comment") }
    }
    .alert("Send Feedback", isPresented: $store.isFeedbackShown) {
      TextField("", text: $store.feedbackMessage)
      Button("Send") { store.send(.feedbackSubmitted) }
        .disabled(store.feedbackMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .accessibilityIdentifier("study.feedback.send")
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("What's wrong or missing? It goes to the developer.")
    }
    .task(id: store.isFeedbackShown) {
      if store.isFeedbackShown { await Self.identifyAlertTextField("study.feedback.message") }
    }
  }

  /// The long press's menu: the card's section (Ask, "Report a problem…"), the map credit, the app section (046).
  @ViewBuilder
  private var fullMenu: some View {
    if store.canReport {
      Section {
        menuItem("Ask about this card", id: "study.report.ask") { store.send(.askTapped) }
        Menu {
          ForEach(Self.reportReasons, id: \.reason) { reason, title in
            Button(title) { store.send(.reportReasonTapped(reason)) }
              .accessibilityIdentifier("study.report.\(reason.rawValue)")
          }
        } label: {
          Text("Report a problem…")
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .menuRowStyle(id: "study.report.reasons")
      }
    }
    // Spec 049: a map card's data notice, linked to OpenStreetMap's copyright page.
    if let attribution = store.mapAttribution {
      Section {
        Button { store.send(.mapCreditTapped) } label: {
          Text(attribution)
            .font(.meta)
            .foregroundStyle(Theme.secondaryInk)
            .padding(.vertical, Theme.Spacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .menuRowStyle(id: "study.menu.mapCredit")
      }
    }
    Section {
      menuItem("Settings", id: "study.menu.settings") { store.send(.settingsTapped) }
      menuItem("Connect an AI App", id: "study.menu.connect") { store.send(.connectTapped) }
      menuItem("Send Feedback", id: "study.menu.feedback") { store.send(.feedbackTapped) }
    }
  }

  private func menuItem(_ title: String, id: String, action: @escaping () -> Void) -> some View {
    Button(title, action: action)
      .menuRowStyle(id: id)
  }

  /// The menu's reasons in order; `brokenPhoto` is filed by the app alone, never offered.
  static let reportReasons: [(reason: ReportReason, title: String)] = [
    (.wrong, "This is wrong"),
    (.drop, "I don't want this card"),
    (.doubt, "I doubt this is correct"),
    (.rephrase, "I want it phrased differently"),
    (.other, "Other…"),
  ]

  private func caughtUp(nextDue: Date?) -> some View {
    centeredMessage {
      CurvesView(store: store.scope(\.curves, action: \.curves)) { isChartShown in
        // Spec 035 amendment: while the chart shows, the texts say what it draws.
        if isChartShown {
          Text("Forgetting curves")
            .font(.cardFace)
            .balancedLines()
            .foregroundStyle(Theme.ink)
            .accessibilityIdentifier("curves.title")
          Text("The chance you recall each card, fading over time.")
            .font(.meta)
            .balancedLines()
            .foregroundStyle(Theme.secondaryInk)
            .accessibilityIdentifier("curves.caption")
        } else {
          Text("All caught up")
            .font(.cardFace)
            .balancedLines()
            .foregroundStyle(Theme.ink)
            .accessibilityIdentifier("study.message")
          if let nextDue {
            nextDueLine(nextDue)
          }
        }
      }
    }
    .accessibilityActions {
      if store.canGoBack {
        Button("Previous Card") { store.send(.backSwiped) }
      }
    }
    .onAppear { store.send(.caughtUpAppeared) }
  }

  /// Counts down every second. Once the time has passed the line keeps its height, blank, so the title and logo
  /// don't move while the next card loads (spec 040).
  private func nextDueLine(_ nextDue: Date) -> some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let text = Self.nextDueText(nextDue, now: context.date)
      Text(text ?? " ")
        .font(.meta)
        .foregroundStyle(Theme.secondaryInk)
        .opacity(text == nil ? 0 : 1)
        .accessibilityHidden(text == nil)
        .accessibilityIdentifier("study.nextDue")
    }
  }

  /// SwiftUI drops `accessibilityIdentifier` on an alert's text field, so it's set on the UIKit field once shown.
  private static func identifyAlertTextField(_ id: String) async {
    for _ in 0..<40 {
      let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
      for window in windows {
        var top = window.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        if let field = (top as? UIAlertController)?.textFields?.first {
          field.accessibilityIdentifier = id
          return
        }
      }
      try? await Task.sleep(for: .milliseconds(50))
    }
  }

  /// Nil once the time has passed: the subtitle never reads "… ago" (spec 040).
  static func nextDueText(_ nextDue: Date, now: Date) -> String? {
    guard nextDue > now else { return nil }
    return "Next card " + nextDue.formatted(.relative(presentation: .numeric))
  }
}

/// The text the card's size and alignment are measured from (spec 017), always the saved fields, never a draft.
extension Card {
  /// The card face: the prompt's first text field (spec 014d). The other prompt fields follow it.
  var firstPromptText: String? {
    shown(prompt).first { $0 != Card.photoField }
  }

  var promptText: String {
    firstPromptText.flatMap { fields[$0] } ?? ""
  }

  /// All the answer's shown text fields, each trimmed, joined by a space.
  var answerText: String {
    shown(answer).filter { $0 != Card.photoField }
      .compactMap { fields[$0]?.trimmingCharacters(in: .whitespacesAndNewlines) }
      .joined(separator: " ")
  }

  /// A person card's fields as revealed (spec 014d): photo, name, description, the empty ones left out.
  var personRows: [String] {
    shown(type.fields).filter { prompt.contains($0) || answer.contains($0) }
  }

  /// The person cards whose question moves on reveal (spec 014d); a photo prompt stays put.
  var isPersonWithTextPrompt: Bool {
    type == .person && !prompt.contains(Card.photoField)
  }

  var promptFont: CardFont { CardText.promptFont(promptText) }
}

/// The milestones popover: the ladder's rows only, no title, no buttons, no sentences (spec 021).
struct MilestonesList: View {
  let rows: [Ladder.Row]

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Spacing.m) {
        ForEach(rows) { row($0) }
      }
      .padding(Theme.Spacing.m)
    }
    .scrollBounceBehavior(.basedOnSize)
    .frame(idealWidth: 220)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityIdentifier("study.milestones")
  }

  @ViewBuilder private func row(_ row: Ladder.Row) -> some View {
    if row.isDone {
      HStack {
        Text(row.label)
        Spacer()
        Image(systemName: "checkmark")
          .fontWeight(.medium)
      }
      .font(.body)
      .foregroundStyle(Theme.secondaryInk)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(row.label), done")
      .accessibilityIdentifier("study.milestone.\(row.kind.rawValue)")
    } else {
      VStack(alignment: .leading, spacing: Theme.Spacing.s) {
        HStack {
          Text(row.label)
            .foregroundStyle(Theme.ink)
          Spacer()
          Text("\(row.done)/\(row.total)")
            .foregroundStyle(Theme.secondaryInk)
            .monospacedDigit()
        }
        .font(.body)
        ProgressView(value: Double(row.done), total: Double(row.total))
          .tint(Theme.ink)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(row.label), \(row.done) of \(row.total)")
      .accessibilityIdentifier("study.milestone.\(row.kind.rawValue)")
    }
  }
}

/// The counter capsule's padding, shared by its two texts so the capsule keeps its shape between them.
private struct CapsuleLabel: ViewModifier {
  func body(content: Content) -> some View {
    content
      .padding(.horizontal, Theme.Spacing.m)
      .frame(minHeight: 44)
  }
}

#Preview("Studying") {
  StudyView(store: Store(initialState: StudyFeature.State()) { StudyFeature() })
}

#Preview("Empty deck") {
  StudyView(store: Store(initialState: StudyFeature.State()) { StudyFeature() } withDependencies: {
    $0.apiClient = .inMemory(cards: [])
  })
}

#Preview("Not set up") {
  StudyView(store: Store(initialState: StudyFeature.State()) { StudyFeature() } withDependencies: {
    $0.apiClient.isConfigured = { false }
  })
}

#Preview("Person photo") {
  StudyView(store: Store(initialState: StudyFeature.State()) { StudyFeature() } withDependencies: {
    $0.apiClient = .inMemory(notes: .fixtures)
  })
}

#Preview("Station maps") {
  StudyView(store: Store(initialState: StudyFeature.State()) { StudyFeature() } withDependencies: {
    $0.apiClient = .inMemory(notes: .stationMapFixtures)
  })
}

#Preview("Place cards") {
  StudyView(store: Store(initialState: StudyFeature.State()) { StudyFeature() } withDependencies: {
    $0.apiClient = .inMemory(notes: .placeFixtures)
  })
}

#Preview("Location cards") {
  StudyView(store: Store(initialState: StudyFeature.State()) { StudyFeature() } withDependencies: {
    $0.apiClient = .inMemory(notes: .geoFixtures)
  })
}

#Preview("Card lengths") {
  StudyView(store: Store(initialState: StudyFeature.State()) { StudyFeature() } withDependencies: {
    $0.apiClient = .inMemory(cards: .lengthFixtures)
  })
}

#Preview("Milestones") {
  let stats = DeckStats(
    total: 120, due: 64, new: 40, reviewedToday: 52, nextDue: nil, newToday: 9, dueNew: 40, atRiskTotal: 14,
    atRiskDone: 14, reviewsTotal: 52, reviewsDone: 52
  )
  var state = StudyFeature.State()
  state.cards = IdentifiedArray(uniqueElements: [Card].fixtures)
  state.phase = .studying
  state.ladder = Ladder(stats: stats)
  state.isMilestonesShown = true
  return StudyView(store: Store(initialState: state) { StudyFeature() })
}

#Preview("Rating drag held") {
  var state = StudyFeature.State()
  state.cards = IdentifiedArray(uniqueElements: [Card].fixtures)
  state.phase = .studying
  state.isRevealed = true
  state.swipeEase = 0.76
  return StudyView(store: Store(initialState: state) { StudyFeature() })
}

#Preview("Editing the back") {
  var state = StudyFeature.State()
  state.cards = IdentifiedArray(uniqueElements: [Card].fixtures)
  state.phase = .studying
  state.isRevealed = true
  state.editing = .back
  state.draft = [Card].fixtures[0].back
  return StudyView(store: Store(initialState: state) { StudyFeature() })
}

private extension View {
  /// One look for every row of the Study menu, buttons and the reasons `Menu` alike.
  func menuRowStyle(id: String) -> some View {
    font(.body)
      .foregroundStyle(Theme.ink)
      .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.m, bottom: 0, trailing: Theme.Spacing.m))
      .listRowBackground(Rectangle().fill(Theme.surface))
      .accessibilityIdentifier(id)
  }
}
