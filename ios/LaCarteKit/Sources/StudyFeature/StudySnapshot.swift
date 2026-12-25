import APIClient
import ComposableArchitecture
import CurvesFeature
import Foundation

/// The last queue Study knew, on disk, so a cold launch draws it on its first frame (spec 040 decision 6).
public struct StudySnapshot: Codable, Equatable, Sendable {
  /// The server it came from: a snapshot from another server is dropped.
  var baseURL: URL?
  var cards: [Card]
  var stats: DeckStats
  var upcoming: StudyFeature.State.Upcoming?

  /// In the app's own Caches: not backed up, not shared with the widget; signing out deletes it.
  public static let fileURL = URL.cachesDirectory.appending(component: "study-queue.json")
}

extension SharedKey where Self == FileStorageKey<StudySnapshot?> {
  static var studySnapshot: Self { .fileStorage(StudySnapshot.fileURL) }
}

extension StudyFeature.State {
  /// The cards the server said would be due at `at` (spec 040 decision 2), asked for while caught up.
  struct Upcoming: Codable, Equatable, Sendable {
    var at: Date
    var cards: [Card]
  }

  /// The persisted snapshot. Always equal, like `ActivityTrail`: it only mirrors `cards`, the last stats and
  /// `upcoming`, which tests already compare; with the file in State, an answer the TestStore already received
  /// would write it under the previous step's assertion. The snapshot's own tests read the file.
  struct SavedSnapshot: Equatable {
    @Shared(.studySnapshot) var value: StudySnapshot?

    static func == (_: Self, _: Self) -> Bool { true }
  }

  /// The stats Study last loaded (nil before any, or signed out), so the app needs no `/stats` of its own (backlog 167).
  public var lastStats: DeckStats? { saved.value?.stats }

  /// What the snapshot shows before the first answer (spec 040 decision 7): its cards, provisional; else caught up
  /// (promoted at once if its upcoming cards are due by `now`) or empty, as its stats say.
  mutating func restore(_ snapshot: StudySnapshot, now: Date) {
    ladder = Ladder(stats: snapshot.stats)
    if !snapshot.cards.isEmpty {
      cards = IdentifiedArray(snapshot.cards, uniquingIDsWith: { first, _ in first })
      phase = .studying
      isProvisional = true
    } else if snapshot.stats.total == 0 {
      phase = .empty
    } else {
      phase = .caughtUp(nextDue: snapshot.stats.nextDue)
      upcoming = snapshot.upcoming
      if !promoteUpcoming(now: now) { curves = CurvesFeature.State() }
    }
  }

  /// Another account may come next (spec 040 decision 8): nothing of this one stays on screen or on disk.
  mutating func clearAccount(phase: Phase) {
    self.phase = phase
    cards = []
    isRevealed = false
    isProvisional = false
    upcoming = nil
    ladder = nil
    curves = nil
    history = []
    revisiting = nil
    saved.$value.withLock { $0 = nil }
  }

  /// Shows the upcoming cards once their time has passed (spec 040 decision 3): synchronously, provisional, with the
  /// same guard as a refresh. False when there is nothing to promote.
  @discardableResult
  mutating func promoteUpcoming(now: @autoclosure () -> Date) -> Bool {
    guard case let .caughtUp(nextDue?) = phase, let upcoming, upcoming.at == nextDue, !upcoming.cards.isEmpty,
      !isReviewing, !isRerating, editing == nil, !isSavingEdit, nextDue <= now()
    else { return false }
    phase = .studying
    cards = IdentifiedArray(upcoming.cards, uniquingIDsWith: { first, _ in first })
    isRevealed = false
    isProvisional = true
    self.upcoming = nil
    return true
  }
}
