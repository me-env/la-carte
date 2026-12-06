import APIClient
import Foundation
import Testing

@testable import DeckWidget

/// Spec 007 #16-#21: what the widget shows and when it refreshes, with a fixed clock, zone and locale.
struct DeckWidgetEntryTests {
  struct Offline: Error {}

  let stats = DeckStats(total: 42, due: 8, new: 3, reviewedToday: 5, nextDue: nil, streak: 12)
  let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    return calendar
  }()
  let locale = Locale(identifier: "en_GB")
  /// 2026-11-21 10:00 in Paris.
  let now = Date(timeIntervalSince1970: 1_795_251_600)

  // MARK: Content (#20)

  @Test func aSuccessfulFetchShowsItsStats() {
    let cached = DeckStats(total: 1, due: 0, new: 0, reviewedToday: 0, nextDue: nil)
    #expect(DeckWidgetEntry.Content.make(result: .success(stats), cached: cached) == .stats(stats))
  }

  @Test func aFailedFetchShowsTheCachedStatsUnchanged() {
    #expect(DeckWidgetEntry.Content.make(result: .failure(Offline()), cached: stats) == .stats(stats))
  }

  /// Spec 047 #8: the cached stats read as the counter Study showed when they were fetched.
  @Test func aCachedStatsShowsItsLaddersCounter() throws {
    let report = DeckStats(
      total: 42, due: 16, new: 8, reviewedToday: 1, nextDue: nil, dueNew: 8, reviewsTotal: 9, reviewsDone: 1
    )
    guard case let .stats(cached) = DeckWidgetEntry.Content.make(result: .failure(Offline()), cached: report) else {
      throw Offline()
    }
    #expect(DeckWidgetEntry.statusText(cached) == "8 to review")
  }

  @Test func aFailedFetchWithoutCacheIsUnavailable() {
    #expect(DeckWidgetEntry.Content.make(result: .failure(Offline()), cached: nil) == .unavailable)
  }

  // MARK: Refresh (#21)

  @Test func refreshesWithinHalfAnHourWhenCardsAreDue() {
    #expect(DeckWidgetEntry.nextRefresh(stats: stats, now: now, calendar: calendar) == now + 30 * 60)
  }

  @Test func refreshesAtLocalMidnightWhenItComesFirst() {
    let lateEvening = now + 13 * 3600 + 45 * 60  // 23:45 Paris
    let midnight = now + 14 * 3600  // 00:00 Paris, the 22nd
    #expect(DeckWidgetEntry.nextRefresh(stats: stats, now: lateEvening, calendar: calendar) == midnight)
  }

  @Test func refreshesWhenTheNextCardComesDueIfNothingIsDue() {
    var caughtUp = stats
    caughtUp.due = 0
    caughtUp.nextDue = now + 600
    #expect(DeckWidgetEntry.nextRefresh(stats: caughtUp, now: now, calendar: calendar) == now + 600)

    caughtUp.nextDue = now + 3 * 3600
    #expect(DeckWidgetEntry.nextRefresh(stats: caughtUp, now: now, calendar: calendar) == now + 30 * 60)
  }

  @Test func nextDueIsIgnoredWhileCardsAreDueOrWhenUnavailable() {
    var due = stats
    due.nextDue = now + 600
    #expect(DeckWidgetEntry.nextRefresh(stats: due, now: now, calendar: calendar) == now + 30 * 60)
    #expect(DeckWidgetEntry.nextRefresh(stats: nil, now: now, calendar: calendar) == now + 30 * 60)
  }

  // MARK: Text (#17, #19)

  @Test func streakText() {
    #expect(DeckWidgetEntry.streakText(12) == "12-day streak")
    #expect(DeckWidgetEntry.streakText(1) == "1-day streak")
    #expect(DeckWidgetEntry.streakText(0) == "Start a streak today")
  }

  func scenario(_ id: String) throws -> DeckStats {
    let entry = DeckWidgetEntry.scenarios(calendar: calendar).first { $0.id == id }?.entry
    guard case let .stats(stats) = entry?.content else { throw Offline() }
    return stats
  }

  /// Specs 024 #18, 047 #7.
  @Test func accessibilityText() throws {
    func text(_ id: String) throws -> String { DeckWidgetEntry.accessibilityText(stats: try scenario(id)) }
    #expect(try text("zero") == "Start a streak today, no cards yet")
    #expect(try text("nine") == "9-day streak, today still to do, 8 to review")
    #expect(try text("three") == "3-day streak, studied today, all caught up")
    #expect(try text("eightHundred") == "800-day streak, today still to do, 4 to review")
    #expect(try text("atRisk") == "1-day streak, studied today, 8 at risk")
    #expect(try text("newStep") == "12-day streak, studied today, 6 new")

    let backFromABreak = DeckStats(
      total: 42, due: 8, new: 0, reviewedToday: 0, nextDue: nil, streak: 9, atRiskTotal: 8, history: "sp"
    )
    #expect(DeckWidgetEntry.accessibilityText(stats: backFromABreak) == "9-day streak, today still to do, 8 at risk")
  }

  /// Spec 047 #6, #9: the status line is Study's counter.
  @Test func statusTextIsStudysCounter() throws {
    let expected = [
      "zero": "No cards yet", "three": "All caught up", "nine": "8 to review", "sixty": "3 to review",
      "twoHundred": "12 to review", "eightHundred": "4 to review", "atRisk": "8 at risk", "report": "8 to review",
      "newStep": "6 new",
    ]
    for (id, text) in expected {
      #expect(DeckWidgetEntry.statusText(try scenario(id)) == text, "\(id)")
    }
  }

  /// Every step done with cards still due: Study's fallback, "{due} to review".
  @Test func statusTextFallsBackToTheDueCount() {
    #expect(DeckWidgetEntry.statusText(stats) == "8 to review")
  }

  @Test func nextDueWithinADayShowsTheTime() {
    let evening = now + 8 * 3600 + 40 * 60  // 18:40 Paris
    #expect(DeckWidgetEntry.nextDueText(evening, now: now, calendar: calendar, locale: locale) == "Next at 18:40")
  }

  @Test func nextDueLaterShowsTheDay() {
    let later = now + 3 * 86_400
    #expect(DeckWidgetEntry.nextDueText(later, now: now, calendar: calendar, locale: locale) == "Next on 24 Nov")
  }
}
