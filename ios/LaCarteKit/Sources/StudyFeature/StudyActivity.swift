import APIClient
import ActivityClient
import ComposableArchitecture
import Foundation

extension StudyFeature.State {
  /// What the screen shows, for `screen_state` (spec 060): a studying phase without a card draws nothing yet.
  var visibleState: Activity.VisibleState {
    switch phase {
    case .loading: .loading
    case .studying: cards.isEmpty ? .loading : .studying
    case .caughtUp: .caughtUp
    case .empty: .empty
    case .offline: .offline
    case .notSetUp, .unauthorized: .signedOut
    }
  }
}

extension StudyFeature {
  /// What the activity log saw after the previous action (spec 029): when the visible card was shown and revealed,
  /// and whether a request was already in flight. Always equal, so logging never changes the state tests compare.
  struct ActivityTrail: Equatable {
    var shownCardID: Card.ID?
    var shownAt: Date?
    var revealedAt: Date?
    var isReviewing = false
    var isRerating = false
    var reportReason: ReportReason?
    var latency: LatencyTrail?
    /// The screen after the previous action, and since when it is on screen: nil before `onAppear` and in the
    /// background, so time away never counts (spec 060).
    var visibleState: Activity.VisibleState = .loading
    var visibleSince: Date?
    /// The queue load in flight, set where it starts and cleared by `activityLogging` on its answer or `cancelLoad`.
    /// Study's `.active` also reads it, to let a load in flight answer instead of resending it (backlog 167).
    var load: LoadTrail?

    static func == (_: Self, _: Self) -> Bool { true }

    /// A load replacing one still in flight (a deck change, a re-rate) keeps its trigger and start (spec 060).
    mutating func startLoad(_ trigger: Activity.LoadTrigger, at now: Date) {
      if load == nil { load = LoadTrail(trigger: trigger, startedAt: now) }
    }
  }

  /// A queue load's start, for `queue_fetched` (spec 060).
  struct LoadTrail {
    var trigger: Activity.LoadTrigger
    var startedAt: Date
  }

  /// A rating's timing in flight (spec 037): from the rating to the screen that follows it.
  struct LatencyTrail {
    var startedAt: Date
    var reviewedAt: Date?
    var reviewMs: Int?
    var serverMs: Int?
    var refilledAt: Date?
    var refillMs: Int?
  }

  /// Runs after the core reducer: logs what `action` did, without changing anything a view reads. It clears
  /// `ActivityTrail.load` once the queue answers, which Study's `.active` relies on (backlog 167).
  var activityLogging: some ReducerOf<Self> {
    Reduce { state, action in
      let events = activityEvents(action, &state)
      guard !events.isEmpty else { return .none }
      return .run { [activity] _ in
        for event in events { activity.log(event) }
      }
    }
  }

  /// The events `action` produced, in order, ending with `card_shown` when the visible card changed.
  private func activityEvents(_ action: Action, _ state: inout State) -> [Activity] {
    let now = activity.now()
    let trail = state.activityTrail
    // A rating or a report was sent by this action (both set `isReviewing`).
    let isNewRequest = state.isReviewing && !trail.isReviewing
    var events: [Activity] = []

    func rated(_ rating: Rating?, input: Activity.RatingInput) {
      // A re-rate keeps the given rating until it succeeds (spec 038).
      if state.isRerating, !trail.isRerating, let rating, let past = state.revisited {
        events.append(.rerated(cardID: past.card.id, rating: rating, previousRating: past.rating, input: input))
      }
      guard isNewRequest, let rating, let card = state.cards.first else { return }
      state.activityTrail.latency = LatencyTrail(startedAt: now)
      events.append(
        .rated(
          cardID: card.id, rating: rating, input: input,
          msToReveal: Self.milliseconds(from: trail.shownAt, to: trail.revealedAt),
          msToRate: Self.milliseconds(from: trail.revealedAt, to: now)
        )
      )
    }

    let visible = state.phase == .studying ? state.cards.first : nil
    var isAppearing = false
    switch action {
    case .onAppear:
      isAppearing = true
    case .scenePhaseChanged(.active):
      isAppearing = true
      events.append(.appForeground)
    case .scenePhaseChanged(.background):
      state.activityTrail.latency = nil
      state.activityTrail.visibleSince = nil
      events.append(.appBackground)
    case let .queueResponse(.success(queue), afterRating, attempts):
      if afterRating, let reviewedAt = trail.latency?.reviewedAt {
        state.activityTrail.latency?.refilledAt = now
        state.activityTrail.latency?.refillMs = Self.milliseconds(from: reviewedAt, to: now)
      }
      state.activityTrail.load = nil
      let stats = queue.stats
      events.append(
        .queueFetched(
          count: queue.cards.count, due: stats.due, new: stats.new, total: stats.total, nextDue: stats.nextDue,
          ms: Self.milliseconds(from: trail.load?.startedAt ?? now, to: now), trigger: trail.load?.trigger ?? .other,
          attempts: attempts, changed: visible?.id != trail.shownCardID || state.visibleState != trail.visibleState
        )
      )
    case let .queueResponse(.failure(error), _, _):
      state.activityTrail.latency = nil
      state.activityTrail.load = nil
      events.append(.failed(.queue, error))
    case let .ladderResponse(.failure(error), _):
      events.append(.failed(.stats, error))
    case .revealTapped, .cardTapped, .placeStationTapped, .geoPinTapped:
      guard state.isRevealed, trail.revealedAt == nil, let cardID = trail.shownCardID else { break }
      state.activityTrail.revealedAt = now
      events.append(.answerRevealed(cardID: cardID, msSinceShown: Self.milliseconds(from: trail.shownAt, to: now)))
    case let .ratingTapped(rating):
      rated(rating, input: .button)
    case .swipeEnded:
      rated(state.releasedRating, input: .drag)
    case let .reviewResponse(.success(reviewed), _):
      guard let latency = trail.latency else { break }
      state.activityTrail.latency?.reviewedAt = now
      state.activityTrail.latency?.reviewMs = Self.milliseconds(from: latency.startedAt, to: now)
      state.activityTrail.latency?.serverMs = reviewed.serverMs
    case let .reviewResponse(.failure(error), _):
      state.activityTrail.latency = nil
      events.append(.failed(.review, cardID: state.cards.first?.id, error))
    case let .rerateResponse(.failure(error), cardID, _):
      events.append(.failed(.rerate, cardID: cardID, error))
    case .backSwiped:
      // The live screen comes back later without the rating's next screen to measure (spec 038 decision 9).
      state.activityTrail.latency = nil
    case let .reportReasonTapped(reason) where isNewRequest:
      state.activityTrail.reportReason = reason
    case .reportCommentSubmitted where isNewRequest:
      state.activityTrail.reportReason = .other
    case let .reportResponse(.success, cardID):
      events.append(.reportSent(cardID: cardID, reason: trail.reportReason ?? .other))
    case let .reportResponse(.failure(error), cardID):
      events.append(.failed(.report, cardID: cardID, error))
    case let .photoLoadFailed(cardID, _, side, _):
      events.append(.photoFailed(cardID: cardID, side: side == .front ? .front : .back))
    case let .brokenPhotoReportResponse(.success, cardID):
      events.append(.reportSent(cardID: cardID, reason: .brokenPhoto))
    case let .brokenPhotoReportResponse(.failure(error), cardID):
      events.append(.failed(.report, cardID: cardID, error))
    case let .editSaveResponse(.success(card), _):
      events.append(.noteEdited(noteID: card.noteId, cardID: card.id, source: .inline))
    case let .editSaveResponse(.failure(error), previous):
      events.append(.failed(.updateCard, cardID: previous.id, error))
    case .cardAppeared:
      events += latencyEvent(.nextCard, &state, now: now)
    case .caughtUpAppeared:
      events += latencyEvent(.caughtUp, &state, now: now)
    default:
      break
    }

    if let screen = screenStateEvent(&state, isAppearing: isAppearing, now: now) { events.append(screen) }
    if visible?.id != trail.shownCardID {
      state.activityTrail.shownCardID = visible?.id
      state.activityTrail.shownAt = now
      state.activityTrail.revealedAt = nil
      if let visible {
        events.append(.cardShown(cardID: visible.id, noteID: visible.noteId, type: visible.type, prompt: visible.prompt))
      }
    }
    state.activityTrail.isReviewing = state.isReviewing
    state.activityTrail.isRerating = state.isRerating
    return events
  }

  /// `screen_state` when the screen (re)appears, or when what it shows changed while on screen.
  private func screenStateEvent(_ state: inout State, isAppearing: Bool, now: Date) -> Activity? {
    let previous = state.activityTrail.visibleState
    let current = state.visibleState
    state.activityTrail.visibleState = current
    let event: Activity
    if isAppearing {
      event = .screenState(
        screen: .study, state: current, previous: nil, previousMs: nil, provisional: state.isProvisional
      )
    } else if current != previous, let since = state.activityTrail.visibleSince {
      event = .screenState(
        screen: .study, state: current, previous: previous, previousMs: Self.milliseconds(from: since, to: now),
        provisional: state.isProvisional
      )
    } else {
      return nil
    }
    state.activityTrail.visibleSince = now
    return event
  }

  /// Ends the pending measure, if its responses are in: `study_latency` unless it took over 60 s.
  private func latencyEvent(_ outcome: Activity.LatencyOutcome, _ state: inout State, now: Date) -> [Activity] {
    guard let latency = state.activityTrail.latency, let reviewedAt = latency.reviewedAt,
      let reviewMs = latency.reviewMs
    else { return [] }
    state.activityTrail.latency = nil
    let totalMs = Self.milliseconds(from: latency.startedAt, to: now)
    guard totalMs <= 60_000 else { return [] }
    return [
      .studyLatency(
        outcome: outcome, totalMs: totalMs, requestMs: reviewMs + (latency.refillMs ?? 0), reviewMs: reviewMs,
        refillMs: latency.refillMs, serverMs: latency.serverMs,
        renderMs: Self.milliseconds(from: latency.refilledAt ?? reviewedAt, to: now)
      )
    ]
  }

  private static func milliseconds(from start: Date?, to end: Date?) -> Int? {
    guard let start, let end else { return nil }
    return milliseconds(from: start, to: end)
  }

  private static func milliseconds(from start: Date, to end: Date) -> Int {
    Int((end.timeIntervalSince(start) * 1000).rounded())
  }
}
