import APIClient
import ActivityClient
import AskAIClient
import ComposableArchitecture
import CurvesFeature
import DesignSystem
import Foundation
import SwiftUI

/// The home screen: reviews due cards one at a time, then says when the next one is due (spec 001).
@Reducer
public struct StudyFeature {
  @ObservableState
  public struct State: Equatable {
    var cards: IdentifiedArrayOf<Card> = []
    var isRevealed = false
    /// When the answer was shown: a double tap or a long press within 0.5 s is still the reveal, not an edit or a
    /// quick report (specs 044, 050).
    var revealedAt: Date?
    var isReviewing = false
    var phase: Phase = .loading
    /// The last failure was the phone's missing network, not the server (spec 067): read only while `.offline`.
    var isNoConnection = false
    var editing: Field?
    var draft = ""
    var isSavingEdit = false
    var editFailed = false
    /// The continuous ease value 0...1 while a rating drag is held; nil = no dial (spec 011).
    var swipeEase: Double?
    /// The grade a drag released: the rating row keeps echoing it until the next card (spec 019).
    var releasedRating: Rating?
    var isReportMenuShown = false
    /// The menu sheet shows the quick report (Ask + the reasons, a double tap) rather than the full menu (spec 050).
    var isQuickReport = false
    /// The day's steps from the last `/stats` (spec 021); nil until the first load answers.
    var ladder: Ladder?
    var isMilestonesShown = false
    var isReportCommentShown = false
    var reportComment = ""
    var isFeedbackShown = false
    /// Kept after a failed send, so the next try starts from it (spec 046).
    var feedbackMessage = ""
    /// Shown in the counter slot: a report's, a copy's or a feedback's outcome (specs 015, 016, 046).
    var notice: Notice?
    /// Cards whose broken photo was reported this session: sent once, and never served again (spec 015 #13-15).
    var reportedBrokenPhotos: Set<Card.ID> = []
    /// Picked in Settings (spec 016b).
    @Shared(.appStorage(AIApp.storageKey)) var aiApp: AIApp = .vibe
    @ObservationStateIgnored var activityTrail = ActivityTrail()
    /// The memory curves behind the caught-up mark (spec 035): only while caught up.
    var curves: CurvesFeature.State?
    /// The cards rated in this app session, oldest first, each once with its latest rating (spec 038).
    var history: [Rated] = []
    /// The index in `history` of the past card shown instead of the live screen; nil = the live screen.
    var revisiting: Int?
    var isRerating = false
    /// Asked for while caught up: the queue at the next card's due time (spec 040).
    var upcoming: Upcoming?
    /// The cards come from `upcoming` or the snapshot, not yet from a queue load: the next load reconciles them.
    var isProvisional = false
    @ObservationStateIgnored var saved = SavedSnapshot()
    /// The dot picked on a place card, which reveals it at once (spec 051): only a free pin waits for a confirming tap.
    var placePick: String?
    /// Network maps by `version`: one download serves every place card of a network (spec 051 decision 4).
    var networkMaps: [String: NetworkMap] = [:]
    var networkMapsLoading: Set<String> = []
    /// A map fetch failed: the map slot offers to retry, and nothing is fetched again until it's tapped.
    var networkMapFailed = false
    /// The pin on a hidden place-it location card, in its map's units, then the confirmed pick once revealed (spec
    /// 056); nil = none yet.
    var geoPin: CGPoint?
    var geoPinnedAt: Date?
    /// Area maps by `version`: one download serves every location card of a map (spec 056 decision 11).
    var areaMaps: [String: AreaMap] = [:]
    var areaMapsLoading: Set<String> = []
    /// An area map fetch failed: as `networkMapFailed`.
    var areaMapFailed = false

    /// A pin dropped on a free map waits for its confirming tap: the screen inhales toward it (`placeTint` under
    /// Reduce Motion).
    var isPlacePending: Bool { geoPin != nil && !isRevealed && revisiting == nil }

    /// A tap on the map drops, moves or confirms a pin: a hidden place-it location card on the live screen.
    var canPin: Bool {
      phase == .studying && !isRevealed && editing == nil && !isReviewing && revisiting == nil && !isReportMenuShown
        && cards.first?.geo?.angle == .place
    }

    var revisited: Rated? { revisiting.map { history[$0] } }

    /// Where Study is in `history`: a past card's index, or `history.count` for the live screen.
    var position: Int { revisiting ?? history.count }

    /// A back swipe (or "Previous Card") would show an older card.
    var canGoBack: Bool {
      (phase == .studying || phase.isCaughtUp) && editing == nil && !isReviewing && !isRerating && swipeEase == nil
        && !isReportMenuShown && position > 0
    }

    var canGoForward: Bool { revisiting != nil && !isRerating }

    /// A past card's rating row and drag can keep or change its rating.
    var canRerate: Bool { revisiting != nil && !isRerating }

    /// What releasing the drag now would send.
    var swipeRating: Rating? { swipeEase.flatMap(StudyFeature.rating(forEase:)) }

    /// What the rating row shows on the drag's side (spec 019): the grade a release would give, or the side's
    /// first grade (not armed) in the dead zone. Nil = at rest, including at the touch-down point.
    var rowEcho: RowEcho? {
      if let releasedRating { return RowEcho(rating: releasedRating, isArmed: true) }
      // ≈ 2 pt of drag: below it, touch-down jitter keeps the row at rest.
      if let ease = swipeEase, abs(ease - 0.5) >= 0.01 {
        return RowEcho(rating: swipeRating ?? (ease > 0.5 ? .good : .hard), isArmed: swipeRating != nil)
      }
      // A past card echoes the rating it was given (spec 038).
      return revisited.map { RowEcho(rating: $0.rating, isArmed: true) }
    }

    /// The card text fades to 0.3 across the dead zone, so a nudge keeps the answer readable (spec 019).
    var cardTextOpacity: Double {
      guard let ease = swipeEase else { return 1 }
      return 1 - 0.7 * min(abs(ease - 0.5) * 2 / 0.3, 1)
    }

    /// The buttons can be tapped, a drag can rate, and VoiceOver offers the ratings.
    var canRate: Bool {
      phase == .studying && isRevealed && editing == nil && !isReviewing && revisiting == nil
    }

    /// The menu's card section (report, ask) is offered exactly when the card can be rated.
    var canReport: Bool { canRate }

    /// A long press opens the menu wherever Study shows and nothing else holds the screen (spec 046 decision 2).
    var canOpenMenu: Bool {
      editing == nil && swipeEase == nil && !isReportMenuShown && phase != .notSetUp && phase != .unauthorized
    }

    /// Inline edit (010) needs one text field on each side; photo and multi-field cards use the deck editor (014d).
    var canEditInline: Bool {
      guard let card = cards.first else { return false }
      return card.type == .basic && card.prompt.count == 1 && card.answer.count == 1 && !card.prompt.contains(Card.photoField)
        && !card.answer.contains(Card.photoField)
    }

    var answerHint: String? { cards.first?.answerHint }

    /// The current map or place card's data notice: the Study menu offers it (spec 049 decision 17).
    var mapAttribution: String? {
      cards.first?.transit?.map?.attribution
        ?? cards.first?.transit?.place.flatMap { networkMaps[$0.version]?.attribution }
        ?? cards.first?.geo.flatMap { areaMaps[$0.version]?.attribution }
    }

    /// Restores the last queue, if any, so the first frame shows it (spec 040 decision 7).
    public init() {
      guard let snapshot = saved.value else { return }
      @Dependency(\.date.now) var now
      restore(snapshot, now: now)
    }

    /// The side of the revealed card being edited in place (spec 010).
    public enum Field: Hashable, Sendable {
      case front, back
    }

    /// A card rated this session and the rating it holds now.
    struct Rated: Equatable {
      var card: Card
      var rating: Rating
    }

    struct RowEcho: Equatable {
      var rating: Rating
      /// Releasing now sends `rating`; false in the dead zone.
      var isArmed: Bool
    }

    enum Notice: Equatable {
      case reported, failed, copied, copiedNotInstalled(String), rerateFailed, feedbackSent, feedbackFailed
      /// A ladder step a rating just completed: its label ("At risk", "15 new").
      case stepDone(String)

      var isStepDone: Bool {
        if case .stepDone = self { true } else { false }
      }
    }

    enum Phase: Equatable {
      /// `empty` only when the deck has no card at all: held (reported) cards still count (spec 015 decision 7).
      case loading, studying, caughtUp(nextDue: Date?), empty, offline, notSetUp, unauthorized

      var isCaughtUp: Bool {
        if case .caughtUp = self { true } else { false }
      }
    }
  }

  public enum Action: BindableAction {
    case binding(BindingAction<State>)
    /// Not a binding: ending the edit on a typed newline needs the draft before and after.
    case draftChanged(String)
    case onAppear
    case revealTapped
    case cardTapped
    /// A tap on a hidden place card's map landed on this station's dot (spec 051): select, move or confirm.
    case placeStationTapped(String)
    case networkMapResponse(version: String, Result<NetworkMap, any Error>)
    case networkMapRetryTapped
    /// A tap on a hidden place-it location card's map away from its pin (spec 056): drops or moves the pin there.
    case geoMapTapped(CGPoint)
    /// A tap on the pin: confirms it, once it has been seen.
    case geoPinTapped
    case areaMapResponse(version: String, Result<AreaMap, any Error>)
    case areaMapRetryTapped
    /// A double tap on the revealed card outside its editable text: the quick report (spec 050).
    case cardDoubleTapped
    /// A double tap, a long press or VoiceOver's "Edit" on a side's editable text (spec 050).
    case editRequested(State.Field)
    case editEnded
    case ratingTapped(Rating)
    case swipeChanged(fraction: Double)
    case swipeEnded(fraction: Double)
    /// The back swipe committed, or VoiceOver's "Previous Card": one card older (spec 038).
    case backSwiped
    /// The forward swipe committed, or VoiceOver's "Next Card": one card newer, then the live screen.
    case forwardSwiped
    /// VoiceOver's escape on a past card: straight back to the live screen.
    case pastCardDismissed
    /// The user signed out: this session's history goes with them.
    case signedOut
    case retryButtonTapped
    case deckButtonTapped
    case addButtonTapped
    case deckChanged
    case scenePhaseChanged(ScenePhase)
    /// The caught-up / empty / offline timer elapsed (spec 018).
    case autoRefreshFired
    case remainingTapped
    /// `attempts`: 2 after the quiet retry (spec 059), for the activity log.
    case queueResponse(Result<Queue, any Error>, afterRating: Bool, attempts: Int)
    /// The answer to the `upcomingCards` asked while caught up until `at` (spec 040).
    case upcomingResponse(Result<[Card], any Error>, at: Date)
    /// The stats fetched after a rating or a report that left cards in the batch; only a rating shows a step notice.
    case ladderResponse(Result<DeckStats, any Error>, afterRating: Bool)
    case reviewResponse(Result<Reviewed, any Error>, rating: Rating)
    case rerateResponse(Result<Reviewed, any Error>, cardID: Card.ID, rating: Rating)
    /// The card view (keyed by card) or the caught-up view appeared: ends a rating's latency measure (spec 037).
    case cardAppeared(Card.ID)
    case caughtUpAppeared
    case editSaveResponse(Result<Card, any Error>, previous: Card)
    /// VoiceOver's "Report" action on the revealed card opens the menu.
    case reportActionTapped
    /// A long press anywhere on Study without a gesture of its own (spec 046).
    case longPressed
    case settingsTapped
    case connectTapped
    case feedbackTapped
    /// The map-data row of the Study menu: opens OpenStreetMap's copyright page.
    case mapCreditTapped
    case feedbackSubmitted
    case feedbackResponse(Result<Void, any Error>)
    case askTapped
    case askOpened(Bool)
    case reportReasonTapped(ReportReason)
    case reportCommentSubmitted
    case reportResponse(Result<Void, any Error>, cardID: Card.ID)
    case brokenPhotoReportResponse(Result<Void, any Error>, cardID: Card.ID)
    case noticeExpired
    /// A photo on the card couldn't be loaded (error or 10 s timeout); `side` is where it shows.
    case photoLoadFailed(cardID: Card.ID, url: String, side: State.Field, isNoConnection: Bool)
    case curves(CurvesFeature.Action)
    case delegate(Delegate)

    @CasePathable
    public enum Delegate {
      case deckRequested, addCardRequested, settingsRequested, connectRequested
      /// No credential, or the server rejected it after a refresh (spec 030c): only signing in helps.
      case signInRequired(sessionExpired: Bool)
      /// Each `/stats` Study gets, so the app keeps the reminder on them without a request of its own (backlog 167).
      case statsLoaded(DeckStats)
    }
  }

  @Dependency(\.activity) var activity
  @Dependency(\.apiClient) var apiClient
  @Dependency(\.askAI) var askAI
  @Dependency(\.continuousClock) var clock
  @Dependency(\.date) var date
  @Dependency(\.openURL) var openURL

  /// The ODbL notice OpenStreetMap asks a map credit to link to.
  static let mapCopyrightURL = URL(string: "https://www.openstreetmap.org/copyright")!

  /// One queue load: the due cards and the stats, fetched together (spec 021 decision 7).
  public struct Queue: Sendable {
    var cards: [Card]
    var stats: DeckStats
  }

  private enum CancelID { case load, ladder, notice, autoRefresh }

  /// How many rated cards a back swipe can reach (spec 038).
  static let historyLimit = 100

  /// How often Study checks for new cards while there is nothing to study (spec 018).
  static let autoRefreshInterval: Duration = .seconds(30)

  public init() {}

  /// How long a notice stays: 2 s; `-noticeSeconds <s>` (debug builds) lengthens it so slow UI-test runners see it.
  static let noticeDuration: Duration = {
    #if DEBUG
      let seconds = UserDefaults.standard.double(forKey: "noticeSeconds")
      if seconds > 0 { return .seconds(seconds) }
    #endif
    return .seconds(2)
  }()

  /// The drag's scale: the ring's radius as a fraction of the card's width.
  static let ringRadius = 0.25

  /// The drag projected on the up-right diagonal, in card widths (spec 019): `clamp(dx − dy, −d, d)`, so right,
  /// up and up-right count the full distance as positive, left, down and down-left as negative, and the
  /// up-left / down-right diagonals cancel. `translation` is in screen points (y down).
  static func swipeFraction(translation: CGSize, cardWidth: CGFloat) -> Double {
    guard cardWidth > 0 else { return 0 }
    let distance = hypot(translation.width, translation.height)
    return min(max(translation.width - translation.height, -distance), distance) / cardWidth
  }

  /// The ease value for a drag of `fraction` card widths: 0.5 at touch-down, 0 or 1 on the ring.
  static func ease(forSwipe fraction: Double) -> Double {
    min(max(0.5 + fraction / (2 * ringRadius), 0), 1)
  }

  /// FSRS takes four grades; the middle band is a dead zone so going back to the start cancels.
  static func rating(forEase ease: Double) -> Rating? {
    switch ease {
    case ...RatingBands.forgot: .again
    case ...RatingBands.hard: .hard
    case ..<RatingBands.gotIt: nil
    case ..<RatingBands.easy: .good
    default: .easy
    }
  }

  public var body: some ReducerOf<Self> {
    BindingReducer()
    Reduce { state, action in
      switch action {
      case .binding(\.isReportCommentShown):
        // The comment alert sits on the menu sheet: cancelling it closes both.
        if !state.isReportCommentShown { state.isReportMenuShown = false }
        return .none

      case .binding(\.isFeedbackShown):
        if !state.isFeedbackShown { state.isReportMenuShown = false }
        return .none

      case .binding:
        return .none

      case let .draftChanged(draft):
        // A vertical field types return instead of submitting (iOS 27): a typed newline ends the edit.
        guard let kept = Self.droppingTypedNewlines(old: state.draft, new: draft) else {
          state.draft = draft
          return .none
        }
        state.draft = kept
        return endEdit(&state)

      case .onAppear:
        // Another server's queue is another account's: start from nothing (spec 040 decision 8).
        if let snapshot = state.saved.value, snapshot.baseURL != apiClient.baseURL() {
          state.clearAccount(phase: .loading)
        }
        return fetchQueue(&state, trigger: .appear)

      case .deckChanged:
        return fetchQueue(&state, trigger: .deckChanged)

      case .autoRefreshFired, .scenePhaseChanged(.active):
        // The review's or the edit's response updates the queue; a list fetched meanwhile could undo it.
        // While editing, a new list could replace the card under the user's fingers.
        // Dropped, the timer starts over from the current phase (none while studying).
        guard !state.isReviewing, !state.isRerating, state.editing == nil, !state.isSavingEdit else {
          return armAutoRefresh(state)
        }
        state.promoteUpcoming(now: date.now)
        // A load still in flight (launch's `onAppear`) answers for this one: resending it doubled each request, as
        // the first copy was already on the wire when cancelled (backlog 167). `activityLogging` clears the trail.
        guard state.activityTrail.load == nil else { return .none }
        let trigger: Activity.LoadTrigger = if case .autoRefreshFired = action { .autoRefresh } else { .foreground }
        return fetchQueue(&state, trigger: trigger)

      case .scenePhaseChanged(.inactive):
        // On the way back from the background, before `.active`: shows due cards, fetches nothing (spec 018).
        state.promoteUpcoming(now: date.now)
        // On the way out, before iOS snapshots the app switcher: an old error must not greet the return. `.active`
        // always reloads, so a peek at Control Center never leaves the loading state (spec 059).
        guard state.phase == .offline else { return .none }
        state.phase = .loading
        return .merge(.cancel(id: CancelID.autoRefresh), cancelLoad(&state))

      case .scenePhaseChanged(.background):
        // A load failing while suspended must not greet the return with an error (spec 059). A request left in flight
        // is suspended with the app and times out minutes later (backlog 167); `.active` reloads the queue and stats.
        if state.phase == .offline { state.phase = .loading }
        return .merge(.cancel(id: CancelID.autoRefresh), .cancel(id: CancelID.ladder), cancelLoad(&state))

      case .scenePhaseChanged:
        return .none

      case .retryButtonTapped:
        state.phase = .loading
        return .merge(.cancel(id: CancelID.autoRefresh), fetchQueue(&state, trigger: .retry))

      case .cardTapped where state.cards.first?.transit?.angle == .place || state.cards.first?.geo != nil:
        // A place or location card reveals by a confirmed pick or Show answer, never by a tap beside its map.
        return .none

      case .revealTapped, .cardTapped:
        reveal(&state)
        return .none

      case let .placeStationTapped(name):
        guard state.phase == .studying, !state.isRevealed, state.editing == nil, !state.isReviewing,
          state.revisiting == nil, !state.isReportMenuShown, state.cards.first?.transit?.place != nil
        else { return .none }
        // An existing dot can't be misplaced: no confirming tap, the answer at once.
        state.placePick = name
        reveal(&state)
        return .none

      case let .networkMapResponse(version, .success(map)):
        state.networkMapsLoading.remove(version)
        state.networkMaps[version] = map
        return .none

      case let .networkMapResponse(version, .failure):
        state.networkMapsLoading.remove(version)
        state.networkMapFailed = true
        return .none

      case .networkMapRetryTapped:
        state.networkMapFailed = false
        return .none

      case let .geoMapTapped(point):
        guard state.canPin else { return .none }
        state.geoPin = point
        state.geoPinnedAt = date.now
        return .none

      case .geoPinTapped:
        guard state.canPin, let pinnedAt = state.geoPinnedAt else { return .none }
        // A quick double tap drops the pin only: the inhale must be seen before a tap can confirm.
        if date.now >= pinnedAt.addingTimeInterval(0.3) { reveal(&state) }
        return .none

      case let .areaMapResponse(version, .success(map)):
        state.areaMapsLoading.remove(version)
        state.areaMaps[version] = map
        return .none

      case let .areaMapResponse(version, .failure):
        state.areaMapsLoading.remove(version)
        state.areaMapFailed = true
        return .none

      case .areaMapRetryTapped:
        state.areaMapFailed = false
        return .none

      case .cardDoubleTapped:
        guard state.canReport, !state.isReportMenuShown else { return .none }
        if let revealedAt = state.revealedAt, date.now < revealedAt.addingTimeInterval(0.5) { return .none }
        state.isQuickReport = true
        state.isReportMenuShown = true
        return .none

      case let .editRequested(field):
        guard state.isRevealed, state.editing == nil, !state.isSavingEdit, !state.isReviewing, state.phase == .studying,
          state.canEditInline, let card = state.cards.first
        else { return .none }
        if let revealedAt = state.revealedAt, date.now < revealedAt.addingTimeInterval(0.5) { return .none }
        state.editing = field
        state.draft = card.text(field)
        state.editFailed = false
        state.notice = nil
        return cancelLoad(&state)

      case .editEnded:
        return endEdit(&state)

      case let .editSaveResponse(result, previous):
        state.isSavingEdit = false
        // `.active` skips its reload while an edit saves: after an offline return, nothing else would load (spec 059).
        let reload = state.phase == .loading ? fetchQueue(&state, trigger: .other) : .none
        guard state.cards[id: previous.id] != nil else { return reload }
        switch result {
        case let .success(card):
          state.cards[id: card.id] = card
        case .failure:
          state.cards[id: previous.id] = previous
          state.editFailed = true
        }
        return reload

      case let .ratingTapped(rating):
        if state.revisiting != nil { return rerate(rating, state: &state) }
        return review(rating, state: &state)

      case let .swipeChanged(fraction):
        guard state.canRate || state.canRerate else { return .none }
        state.swipeEase = Self.ease(forSwipe: fraction)
        return .none

      case let .swipeEnded(fraction):
        // A drag can outlive `canRate` (a refresh fails mid-drag): the release always clears the ring.
        state.swipeEase = nil
        let rating = Self.rating(forEase: Self.ease(forSwipe: fraction))
        if state.revisiting != nil {
          // Another grade than the given one stays echoed while the re-rate is in flight.
          if state.canRerate, let rating, rating != state.revisited?.rating { state.releasedRating = rating }
          return rerate(rating, state: &state)
        }
        guard state.canRate, let rating else { return .none }
        state.releasedRating = rating
        return review(rating, state: &state)

      case .backSwiped:
        guard state.canGoBack else { return .none }
        state.revisiting = state.position - 1
        return .none

      case .forwardSwiped:
        guard state.canGoForward, let index = state.revisiting else { return .none }
        state.revisiting = index + 1 < state.history.count ? index + 1 : nil
        return .none

      case .pastCardDismissed:
        guard state.canGoForward else { return .none }
        state.revisiting = nil
        return .none

      case .signedOut:
        return forgetAccount(&state, phase: .notSetUp)

      case .deckButtonTapped:
        return .merge(endEdit(&state), .send(.delegate(.deckRequested)))

      case .addButtonTapped:
        return .merge(endEdit(&state), .send(.delegate(.addCardRequested)))

      case .remainingTapped:
        guard state.ladder != nil else { return .none }
        state.isMilestonesShown = true
        return .none

      case let .queueResponse(.success(queue), afterRating, _):
        var cards = queue.cards
        // The report may not have landed yet (or failed): a skipped card must not come back.
        cards.removeAll { $0.id != state.cards.first?.id && state.reportedBrokenPhotos.contains($0.id) }
        // Never yank the visible card: while the server still serves it, it stays first.
        if let index = cards.firstIndex(where: { $0.id == state.cards.first?.id }) {
          cards.insert(cards.remove(at: index), at: 0)
        }
        if cards.first?.id != state.cards.first?.id {
          state.isRevealed = false
          state.swipeEase = nil
        }
        state.cards = IdentifiedArray(uniqueElements: cards)
        state.isProvisional = false
        if cards.isEmpty {
          state.phase = queue.stats.total == 0 ? .empty : .caughtUp(nextDue: queue.stats.nextDue)
        } else {
          state.phase = .studying
        }
        if state.phase.isCaughtUp, state.notice?.isStepDone == true {
          state.notice = nil
        }
        let notice = updateLadder(&state, stats: queue.stats, afterRating: afterRating)
        let upcoming = fetchUpcoming(&state)
        let snapshot = StudySnapshot(
          baseURL: apiClient.baseURL(), cards: Array(state.cards), stats: queue.stats, upcoming: state.upcoming
        )
        state.saved.$value.withLock { $0 = snapshot }
        return .merge(.send(.delegate(.statsLoaded(queue.stats))), notice, armAutoRefresh(state), upcoming)

      case let .upcomingResponse(.success(cards), at):
        guard state.phase == .caughtUp(nextDue: at) else { return .none }
        state.upcoming = State.Upcoming(at: at, cards: cards)
        return .none

      case .upcomingResponse(.failure, _):
        return .none

      case let .ladderResponse(.success(stats), afterRating):
        state.saved.$value.withLock { $0?.stats = stats }
        return .merge(.send(.delegate(.statsLoaded(stats))), updateLadder(&state, stats: stats, afterRating: afterRating))

      case .ladderResponse(.failure, _):
        return .none

      case let .reviewResponse(.success(reviewed), rating):
        state.isReviewing = false
        state.releasedRating = nil
        state.isRevealed = false
        state.cards.remove(id: reviewed.card.id)
        // Only a card's latest review can be replaced, so a card rated again keeps only its newest entry.
        state.history.removeAll { $0.card.id == reviewed.card.id }
        state.history.append(State.Rated(card: reviewed.card, rating: rating))
        state.history.removeFirst(max(0, state.history.count - Self.historyLimit))
        // Provisional cards are reconciled by the next load; the rating cancelled the one in flight (spec 040).
        return state.cards.isEmpty || state.isProvisional
          ? fetchQueue(&state, trigger: .rating) : fetchLadder(afterRating: true)

      case let .queueResponse(.failure(error), _, _), let .reviewResponse(.failure(error), _):
        state.isReviewing = false
        // The card and its pan leave the screen, so a held drag may never send its release.
        state.swipeEase = nil
        state.releasedRating = nil
        guard (error as? APIError)?.isUnauthorized != true else { return unauthorized(&state) }
        state.phase = .offline
        state.isNoConnection = (error as? URLError)?.code.isNoConnection == true
        return armAutoRefresh(state)

      case let .rerateResponse(.success(reviewed), cardID, rating):
        state.isRerating = false
        state.releasedRating = nil
        if let index = state.history.firstIndex(where: { $0.card.id == cardID }) {
          state.history[index] = State.Rated(card: reviewed.card, rating: rating)
        }
        state.revisiting = nil
        // The re-rated card may be due again now, or no longer due.
        return fetchQueue(&state, trigger: .other)

      case let .rerateResponse(.failure(error), cardID, _):
        state.isRerating = false
        state.releasedRating = nil
        guard (error as? APIError)?.isUnauthorized != true else { return unauthorized(&state) }
        // Deleted, or no longer the card's latest review within 24 h: it can never be changed.
        if let status = (error as? APIError)?.statusCode, status == 404 || status == 409 {
          state.history.removeAll { $0.card.id == cardID }
          state.revisiting = nil
        }
        state.notice = .rerateFailed
        return expireNotice()

      case .reportActionTapped:
        guard state.canReport else { return .none }
        state.isQuickReport = false
        state.isReportMenuShown = true
        return .none

      case .longPressed:
        guard state.canOpenMenu else { return .none }
        state.isQuickReport = false
        state.isReportMenuShown = true
        return .none

      case .settingsTapped:
        state.isReportMenuShown = false
        return .send(.delegate(.settingsRequested))

      case .connectTapped:
        state.isReportMenuShown = false
        return .send(.delegate(.connectRequested))

      case .mapCreditTapped:
        state.isReportMenuShown = false
        return .run { [openURL] _ in
          await openURL(Self.mapCopyrightURL)
        }

      case .feedbackTapped:
        state.isFeedbackShown = true
        return .none

      case .feedbackSubmitted:
        let message = state.feedbackMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return .none }
        state.isFeedbackShown = false
        state.isReportMenuShown = false
        return .run { [apiClient] send in
          await send(.feedbackResponse(Result { try await apiClient.sendFeedback(message) }))
        }

      case .feedbackResponse(.success):
        state.feedbackMessage = ""
        state.notice = .feedbackSent
        return expireNotice()

      case .feedbackResponse(.failure):
        state.notice = .feedbackFailed
        return expireNotice()

      case .askTapped:
        guard state.canReport, let card = state.cards.first else { return .none }
        state.isReportMenuShown = false
        let text = AskText.make(for: card)
        let url = state.aiApp.link(for: text)
        state.notice = .copied
        return .merge(
          .run { [askAI] send in
            askAI.copy(text)
            if let url { await send(.askOpened(askAI.open(url))) }
          },
          expireNotice()
        )

      case .askOpened(true):
        return .none

      case .askOpened(false):
        state.notice = .copiedNotInstalled(state.aiApp.title)
        return expireNotice()

      case .reportReasonTapped(.other):
        state.reportComment = ""
        state.isReportCommentShown = true
        return .none

      case let .reportReasonTapped(reason):
        return report(reason, comment: nil, state: &state)

      case .reportCommentSubmitted:
        let comment = state.reportComment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !comment.isEmpty else { return .none }
        state.isReportCommentShown = false
        return report(.other, comment: comment, state: &state)

      case let .reportResponse(.success, cardID):
        state.isReviewing = false
        state.isRevealed = false
        state.cards.remove(id: cardID)
        state.notice = .reported
        // The API holds the card: the counter drops it, without a step notice.
        return .merge(expireNotice(), state.cards.isEmpty ? fetchQueue(&state, trigger: .other) : fetchLadder(afterRating: false))

      case .reportResponse(.failure, _):
        state.isReviewing = false
        state.notice = .failed
        return .none

      case .noticeExpired:
        if state.notice != .failed { state.notice = nil }
        return .none

      case let .photoLoadFailed(cardID, url, side, isNoConnection):
        // A missing network is not a broken photo: the card stays, with its placeholder (spec 067 decision 5).
        guard !isNoConnection else { return .none }
        // A broken answer photo leaves the card studyable; a broken prompt can't be asked, so it's skipped.
        if side == .front, state.cards.first?.id == cardID {
          state.cards.removeFirst()
          state.isRevealed = false
          state.swipeEase = nil
        }
        guard state.reportedBrokenPhotos.insert(cardID).inserted else {
          return state.cards.isEmpty && state.phase == .studying ? fetchQueue(&state, trigger: .other) : .none
        }
        // Until the report lands the API still serves this card instead of its sibling: the refetch waits for it.
        if state.cards.isEmpty, state.phase == .studying { state.phase = .loading }
        let comment = String(url.prefix(500))
        return .run { [apiClient] send in
          await send(
            .brokenPhotoReportResponse(Result { try await apiClient.reportCard(cardID, .brokenPhoto, comment) }, cardID: cardID)
          )
        }

      case .brokenPhotoReportResponse(.success, _):
        return state.cards.isEmpty && state.phase == .loading
          ? fetchQueue(&state, trigger: .other) : fetchLadder(afterRating: false)

      case let .brokenPhotoReportResponse(.failure, cardID):
        // Not held by the API, so it may come back on the next load; refetching now would only loop on it.
        state.reportedBrokenPhotos.remove(cardID)
        guard state.cards.isEmpty, state.phase == .loading else { return .none }
        // Stats only, for caught up: refetching the cards would serve the broken photo again.
        state.activityTrail.startLoad(.other, at: activity.now())
        return .run { [apiClient] send in
          await send(
            .queueResponse(
              Result { try await Queue(cards: [], stats: apiClient.stats()) }, afterRating: false, attempts: 1
            )
          )
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)

      case .cardAppeared, .caughtUpAppeared, .curves, .delegate:
        return .none
      }
    }
    // Caught up from any other phase starts from the logo again (spec 035). Leaving it keeps the curves, so the
    // outgoing screen fades out as it was, chart included (spec 040).
    .onChange(of: \.phase.isCaughtUp) { _, state in
      if state.phase.isCaughtUp { state.curves = CurvesFeature.State() }
      return .none
    }
    .onChange(of: \.cards) { _, state in
      state.saved.$value.withLock { $0?.cards = Array(state.cards) }
      return .none
    }
    .onChange(of: \.upcoming) { _, state in
      state.saved.$value.withLock { $0?.upcoming = state.upcoming }
      return .none
    }
    .onChange(of: \.cards.first?.id) { _, state in
      state.placePick = nil
      state.geoPin = nil
      state.geoPinnedAt = nil
      return .none
    }
    .ifLet(\.curves, action: \.curves) { CurvesFeature() }
    Reduce { state, _ in .merge(fetchNetworkMaps(&state), fetchAreaMaps(&state)) }
    activityLogging
  }

  /// Shows the answer. The lift that ends a long press may land as the card's tap: the menu it opened keeps the card
  /// hidden (046). A place card's pick stays, as the confirmed one.
  private func reveal(_ state: inout State) {
    guard !state.isRevealed, !state.isReportMenuShown else { return }
    state.isRevealed = true
    state.revealedAt = date.now
  }

  /// Fetches the network map of the current and the next card when one is a place card or a zoomable map card (spec
  /// 052) whose map isn't here or on its way, so the next card's map is ready as it comes in. Stops after a failure
  /// until the user retries.
  private func fetchNetworkMaps(_ state: inout State) -> Effect<Action> {
    guard !state.networkMapFailed else { return .none }
    var effects: [Effect<Action>] = []
    for (networkId, version) in state.cards.prefix(2).compactMap(\.networkMapRef)
    where state.networkMaps[version] == nil && !state.networkMapsLoading.contains(version) {
      state.networkMapsLoading.insert(version)
      effects.append(
        .run { [apiClient] send in
          await send(.networkMapResponse(version: version, Result { try await apiClient.networkMap(networkId) }))
        }
      )
    }
    return .merge(effects)
  }

  /// Fetches the area map of the current and the next card when one is a location card whose map isn't here or on its
  /// way (spec 056 decision 11), as `fetchNetworkMaps`.
  private func fetchAreaMaps(_ state: inout State) -> Effect<Action> {
    guard !state.areaMapFailed else { return .none }
    var effects: [Effect<Action>] = []
    for geo in state.cards.prefix(2).compactMap(\.geo)
    where state.areaMaps[geo.version] == nil && !state.areaMapsLoading.contains(geo.version) {
      state.areaMapsLoading.insert(geo.version)
      effects.append(
        .run { [apiClient, id = geo.map, version = geo.version] send in
          await send(.areaMapResponse(version: version, Result { try await apiClient.areaMap(id) }))
        }
      )
    }
    return .merge(effects)
  }

  private func review(_ rating: Rating, state: inout State) -> Effect<Action> {
    guard !state.isReviewing, let card = state.cards.first else { return .none }
    state.isReviewing = true
    state.editFailed = false
    state.notice = nil
    // A load in flight may predate the review and would bring the rated card back.
    return .merge(
      cancelLoad(&state),
      .run { [apiClient] send in
        await send(.reviewResponse(Result { try await apiClient.review(card.id, rating) }, rating: rating))
      }
    )
  }

  /// A past card's rating (spec 038): its given rating keeps it and goes back to the live screen, any other replaces
  /// that review. A drag released in the dead zone (`nil`) does nothing.
  private func rerate(_ rating: Rating?, state: inout State) -> Effect<Action> {
    guard state.canRerate, let rating, let rated = state.revisited else { return .none }
    guard rating != rated.rating, let reviewedAt = rated.card.lastReview else {
      state.releasedRating = nil
      state.revisiting = nil
      return .none
    }
    state.isRerating = true
    state.notice = nil
    return .run { [apiClient] send in
      await send(
        .rerateResponse(
          Result { try await apiClient.rerate(rated.card.id, rating, reviewedAt) }, cardID: rated.card.id, rating: rating
        )
      )
    }
  }

  /// The server refused the credential: only signing in helps, and the session's history goes with it.
  private func unauthorized(_ state: inout State) -> Effect<Action> {
    .merge(forgetAccount(&state, phase: .unauthorized), .send(.delegate(.signInRequired(sessionExpired: true))))
  }

  /// `clearAccount`, and cancels the loads, ladder and timer in flight, so a late answer can't write the account back.
  private func forgetAccount(_ state: inout State, phase: State.Phase) -> Effect<Action> {
    state.clearAccount(phase: phase)
    return .merge(cancelLoad(&state), .cancel(id: CancelID.ladder), .cancel(id: CancelID.autoRefresh))
  }

  /// Sends the report as a rating would: it blocks the buttons, the drag and refresh until it's answered.
  private func report(_ reason: ReportReason, comment: String?, state: inout State) -> Effect<Action> {
    guard state.canReport, let card = state.cards.first else { return .none }
    state.isReportMenuShown = false
    state.isReviewing = true
    state.editFailed = false
    state.notice = nil
    return .merge(
      cancelLoad(&state),
      .run { [apiClient] send in
        await send(.reportResponse(Result { try await apiClient.reportCard(card.id, reason, comment) }, cardID: card.id))
      }
    )
  }

  /// One quiet reload when the next card is due (at most 30 s, at least 1 s away), or every 30 s while there is
  /// nothing to study, to pick up cards an agent adds. Any other phase stops it (spec 018).
  private func armAutoRefresh(_ state: State) -> Effect<Action> {
    let delay: Duration
    switch state.phase {
    case let .caughtUp(nextDue?):
      let untilDue = Duration.seconds(nextDue.timeIntervalSince(date.now))
      delay = min(max(untilDue, .seconds(1)), Self.autoRefreshInterval)
    case .caughtUp(nil), .empty, .offline:
      delay = Self.autoRefreshInterval
    case .loading, .studying, .notSetUp, .unauthorized:
      return .cancel(id: CancelID.autoRefresh)
    }
    return .run { [clock] send in
      try await clock.sleep(for: delay)
      await send(.autoRefreshFired)
    }
    .cancellable(id: CancelID.autoRefresh, cancelInFlight: true)
  }

  /// Only the latest post-rating (or post-report) stats land.
  private func fetchLadder(afterRating: Bool) -> Effect<Action> {
    .run { [apiClient] send in
      await send(.ladderResponse(Result { try await apiClient.stats() }, afterRating: afterRating))
    }
    .cancellable(id: CancelID.ladder, cancelInFlight: true)
  }

  /// Stores the new ladder; after a rating, a step it completed shows its notice (spec 021 decision 8), except on
  /// "All caught up", which already says every step is done.
  private func updateLadder(_ state: inout State, stats: DeckStats, afterRating: Bool) -> Effect<Action> {
    let ladder = Ladder(stats: stats)
    let step = afterRating ? state.ladder.flatMap { ladder.notice(after: $0) } : nil
    state.ladder = ladder
    guard let step, !state.phase.isCaughtUp else { return .none }
    state.notice = .stepDone(step)
    return expireNotice()
  }

  private func expireNotice() -> Effect<Action> {
    .run { [clock] send in
      try await clock.sleep(for: Self.noticeDuration)
      await send(.noticeExpired)
    }
    .cancellable(id: CancelID.notice, cancelInFlight: true)
  }

  /// Saves the edited side optimistically: the trimmed text shows at once and the server's card replaces it.
  /// An unchanged or blank text just ends the edit. Idempotent, since focus loss can follow Done.
  /// `new` without the newlines typed since `old` (the card's own newlines stay), or nil if none were typed.
  static func droppingTypedNewlines(old: String, new: String) -> String? {
    let prefix = zip(old, new).prefix { $0 == $1 }.count
    let suffix = zip(old.dropFirst(prefix).reversed(), new.dropFirst(prefix).reversed()).prefix { $0 == $1 }.count
    let typed = new.dropFirst(prefix).dropLast(suffix)
    guard typed.contains(where: \.isNewline) else { return nil }
    return String(new.prefix(prefix)) + typed.filter { !$0.isNewline } + String(new.suffix(suffix))
  }

  private func endEdit(_ state: inout State) -> Effect<Action> {
    guard let field = state.editing, let previous = state.cards.first else { return .none }
    state.editing = nil
    let text = state.draft.trimmingCharacters(in: .whitespacesAndNewlines)
    var card = previous
    card.setText(text, for: field)
    guard !text.isEmpty, card != previous else { return .none }
    state.cards[id: card.id] = card
    state.isSavingEdit = true
    return .run { [apiClient, card] send in
      await send(
        .editSaveResponse(Result { try await apiClient.updateCard(card.id, card.text(.front), card.text(.back)) }, previous: previous)
      )
    }
  }

  /// Cancels the queue load in flight, and forgets its start: the next load starts its own (spec 060).
  private func cancelLoad(_ state: inout State) -> Effect<Action> {
    state.activityTrail.load = nil
    return .cancel(id: CancelID.load)
  }

  /// Without a server URL and a credential there is nothing to ask: no request, sign in first (specs 008, 030c).
  /// Every load shares one cancel id, so a slow response never overwrites a newer one; it also cancels a pending
  /// post-rating ladder, whose older stats would overwrite the load's. A quick transport failure is retried once
  /// after 1 s, quietly; a timeout already waited long enough (spec 059). `trigger` is for the activity log (spec 060).
  private func fetchQueue(_ state: inout State, trigger: Activity.LoadTrigger) -> Effect<Action> {
    guard apiClient.isConfigured() else {
      return .merge(forgetAccount(&state, phase: .notSetUp), .send(.delegate(.signInRequired(sessionExpired: false))))
    }
    state.activityTrail.startLoad(trigger, at: activity.now())
    let afterRating = trigger == .rating
    let load: Effect<Action> = .run { [apiClient, clock] send in
      @Sendable func queue() async -> Result<Queue, any Error> {
        await Result {
          async let cards = apiClient.dueCards(100)
          async let stats = apiClient.stats()
          return try await Queue(cards: cards, stats: stats)
        }
      }
      var result = await queue()
      var attempts = 1
      if case let .failure(error as URLError) = result, ![.timedOut, .cancelled].contains(error.code) {
        try await clock.sleep(for: .seconds(1))
        result = await queue()
        attempts = 2
      }
      await send(.queueResponse(result, afterRating: afterRating, attempts: attempts))
    }
    .cancellable(id: CancelID.load, cancelInFlight: true)
    return .merge(.cancel(id: CancelID.ladder), load)
  }

  /// While caught up until a known time, asks once what will be due then (spec 040 decision 2); any other phase
  /// forgets it. A newer load cancels the request.
  private func fetchUpcoming(_ state: inout State) -> Effect<Action> {
    guard case let .caughtUp(nextDue?) = state.phase else {
      state.upcoming = nil
      return .none
    }
    guard state.upcoming?.at != nextDue else { return .none }
    state.upcoming = nil
    return .run { [apiClient] send in
      await send(.upcomingResponse(Result { try await apiClient.upcomingCards(nextDue, 100) }, at: nextDue))
    }
    .cancellable(id: CancelID.load)
  }
}

extension Card {
  static let photoField = "photo"
  static let nameField = "name"
  static let descriptionField = "description"

  /// The network map a place card or a zoomable map card is drawn on: the network to fetch it from, and its version.
  var networkMapRef: (networkId: UUID, version: String)? {
    if let place = transit?.place { return (place.networkId, place.version) }
    if let zoom = transit?.map?.zoom { return (zoom.networkId, zoom.version) }
    return nil
  }

  /// The fields of `names` that have a value: an empty field isn't on the card.
  func shown(_ names: [String]) -> [String] {
    names.filter { fields[$0]?.isEmpty == false }
  }

  /// What a person card asks to recall, from its answer labels: "Name and description?". Nil for basic cards.
  var answerHint: String? {
    guard type == .person else { return nil }
    let list = shown(answer).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
    return list.prefix(1).uppercased() + list.dropFirst() + "?"
  }

  /// The prompt (`.front`) or answer (`.back`) text of a card with one text field per side (`canEditInline`).
  func text(_ side: StudyFeature.State.Field) -> String {
    fields[fieldName(side)] ?? ""
  }

  /// Updates the note's field and the card's rendered side together, as the server would.
  mutating func setText(_ text: String, for side: StudyFeature.State.Field) {
    fields[fieldName(side)] = text
    switch side {
    case .front: front = text
    case .back: back = text
    }
  }

  /// "" for a side without fields (a station card's answer), never a crash.
  private func fieldName(_ side: StudyFeature.State.Field) -> String {
    (side == .front ? prompt.first : answer.first) ?? ""
  }
}
