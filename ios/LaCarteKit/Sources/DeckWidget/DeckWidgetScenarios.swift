import APIClient
import Foundation

extension DeckWidgetEntry {
  /// Spec 024's scenarios, today = Sun 2026-11-22: the one fixture set for the gallery, the renders and the tests.
  /// Every scenario with cards due carries its ladder counts, so the status line reads as Study's counter (spec 047).
  /// Days are `yyyy-MM-dd` strings, so ranges read as in the spec's table; every day not listed is missed.
  static func scenarios(calendar: Calendar) -> [(id: String, entry: DeckWidgetEntry)] {
    func day(_ string: String, hour: Int = 0, minute: Int = 0) -> Date {
      let parts = string.split(separator: "-").compactMap { Int($0) }
      return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour, minute: minute))!
    }
    let today = "2026-11-22"
    let now = day(today, hour: 12)
    let evening = day(today, hour: 18, minute: 40)

    func entry(
      _ studied: [ClosedRange<String>],
      frozen: [String] = [],
      streak: Int,
      streakStart: String?,
      total: Int = 42,
      due: Int = 0,
      dueNew: Int = 0,
      newToday: Int = 0,
      atRisk: (done: Int, total: Int) = (0, 0),
      reviews: (done: Int, total: Int) = (0, 0),
      nextDue: Date? = nil
    ) -> DeckWidgetEntry {
      let historyStart = studied.first.map { day($0.lowerBound) } ?? day(today)
      var history = ""
      var date = historyStart
      while true {
        let key = Self.dayString(date, calendar: calendar)
        history.append(
          frozen.contains(key) ? "f" : studied.contains { $0.contains(key) } ? "s" : key == today ? "p" : "m"
        )
        if key == today { break }
        date = calendar.date(byAdding: .day, value: 1, to: date)!
      }
      let stats = DeckStats(
        total: total, due: due, new: dueNew, reviewedToday: history.last == "s" ? 5 : 0, nextDue: nextDue,
        streak: streak, newToday: newToday, dueNew: dueNew, atRiskTotal: atRisk.total, atRiskDone: atRisk.done,
        reviewsTotal: reviews.total, reviewsDone: reviews.done, history: history, historyStart: historyStart,
        streakStart: streakStart.map { day($0) }
      )
      return DeckWidgetEntry(date: now, content: .stats(stats))
    }

    return [
      ("zero", entry([], streak: 0, streakStart: nil, total: 0)),
      ("three", entry(["2026-11-20"..."2026-11-22"], streak: 3, streakStart: "2026-11-20", nextDue: evening)),
      ("nine", entry(["2026-11-13"..."2026-11-21"], streak: 9, streakStart: "2026-11-13", due: 8, reviews: (0, 8))),
      (
        "freezes",
        entry(
          ["2026-10-26"..."2026-10-26", "2026-10-29"..."2026-11-22"], frozen: ["2026-11-05", "2026-11-16"],
          streak: 25, streakStart: "2026-10-29", nextDue: day("2026-11-24", hour: 9)
        )
      ),
      (
        "broken",
        entry(
          ["2026-11-08"..."2026-11-17", "2026-11-20"..."2026-11-22"], streak: 3, streakStart: "2026-11-20",
          nextDue: evening
        )
      ),
      (
        "lone",
        entry(
          ["2026-10-30"..."2026-11-14", "2026-11-17"..."2026-11-17", "2026-11-20"..."2026-11-22"], streak: 3,
          streakStart: "2026-11-20", nextDue: evening
        )
      ),
      (
        "sixty",
        entry(
          ["2026-09-01"..."2026-09-21", "2026-09-24"..."2026-11-22"], streak: 60, streakStart: "2026-09-24", due: 3,
          reviews: (2, 5)
        )
      ),
      (
        "sixtyFrozen",
        entry(
          ["2026-09-01"..."2026-09-21", "2026-09-24"..."2026-11-22"], frozen: ["2026-11-20"], streak: 60,
          streakStart: "2026-09-24", due: 3, reviews: (2, 5)
        )
      ),
      (
        "twoHundred",
        entry(
          ["2026-03-01"..."2026-05-03", "2026-05-06"..."2026-11-21"], streak: 200, streakStart: "2026-05-06", due: 12,
          reviews: (0, 12)
        )
      ),
      (
        "eightHundred",
        // Study's current step is Reviews: "4 to review"; the 60 new cards wait for the next step.
        entry(
          ["2024-06-01"..."2024-09-10", "2024-09-13"..."2026-11-21"], streak: 800, streakStart: "2024-09-13",
          due: 64, dueNew: 60, newToday: 14, reviews: (0, 4)
        )
      ),
      (
        "atRisk",
        // Back from a break: "8 at risk".
        entry(
          ["2026-10-01"..."2026-11-10", "2026-11-22"..."2026-11-22"], streak: 1, streakStart: "2026-11-22",
          due: 86, dueNew: 40, atRisk: (6, 14), reviews: (6, 52)
        )
      ),
      (
        "report",
        // The 2026-12-06 user report (spec 047): "8 to review", not 16.
        entry(
          ["2026-11-18"..."2026-11-22"], streak: 5, streakStart: "2026-11-18", due: 16, dueNew: 8,
          reviews: (1, 9)
        )
      ),
      (
        "newStep",
        // Reviews done, 9 of the first 15 new: "6 new".
        entry(
          ["2026-11-11"..."2026-11-22"], streak: 12, streakStart: "2026-11-11", due: 40, dueNew: 40, newToday: 9,
          reviews: (52, 52)
        )
      ),
    ]
  }

  private static func dayString(_ date: Date, calendar: Calendar) -> String {
    let day = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", day.year!, day.month!, day.day!)
  }
}
