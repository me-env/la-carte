import APIClient
import Foundation

/// Where the reminder settings live (`@Shared(.appStorage)` in the App Group suite, spec 055 decision 5), so Settings,
/// the app and the background refresh read the same values.
public enum ReminderSettings {
  public static let enabledKey = "reminder.enabled"
  public static let minuteKey = "reminder.minute"
  public static let defaultMinute = 1200
}

/// Whether the app may show notifications; provisional and ephemeral count as authorized.
public enum Permission: String, Equatable, Sendable {
  case notDetermined = "not_determined"
  case denied
  case authorized
}

/// The one notification the app keeps pending: "<S>-day streak" at `date`.
public struct StreakReminder: Equatable, Sendable {
  public var date: Date
  public var streak: Int

  public init(date: Date, streak: Int) {
    self.date = date
    self.streak = streak
  }

  public var title: String { "\(streak)-day streak" }
  public var body: String { "You haven't reviewed today. One review keeps it going." }
}

/// What to schedule: the reminder, if any, and when the background refresh should next rebuild it (spec 055 decision 3).
public struct ReminderPlan: Equatable, Sendable {
  public var reminder: StreakReminder?
  public var refreshAt: Date?

  public init(reminder: StreakReminder?, refreshAt: Date?) {
    self.reminder = reminder
    self.refreshAt = refreshAt
  }

  public static let none = ReminderPlan(reminder: nil, refreshAt: nil)

  /// Today is the last day of `history`. Pending today with a streak → today at the chosen time; studied today →
  /// tomorrow at that time, with the same streak. A time at or before `now` is dropped. The refresh runs an hour
  /// before the next chosen time after `now`, whether or not a reminder is pending.
  public static func plan(
    stats: DeckStats, isOn: Bool, permission: Permission, minuteOfDay: Int, now: Date, calendar: Calendar
  ) -> ReminderPlan {
    guard isOn, permission == .authorized else { return .none }
    let refreshAt = nextRefresh(minuteOfDay: minuteOfDay, after: now, calendar: calendar)
    let daysAfterStart = stats.history.count - (stats.history.hasSuffix("s") ? 0 : 1)
    guard stats.streak > 0,
      let day = calendar.date(byAdding: .day, value: daysAfterStart, to: stats.historyStart),
      let date = time(minuteOfDay, on: day, calendar: calendar),
      date > now
    else { return ReminderPlan(reminder: nil, refreshAt: refreshAt) }
    return ReminderPlan(reminder: StreakReminder(date: date, streak: stats.streak), refreshAt: refreshAt)
  }

  private static func nextRefresh(minuteOfDay: Int, after now: Date, calendar: Calendar) -> Date? {
    let refreshMinute = (minuteOfDay - 60 + 24 * 60) % (24 * 60)
    guard let sameDay = time(refreshMinute, on: now, calendar: calendar) else { return nil }
    return sameDay > now ? sameDay : calendar.date(byAdding: .day, value: 1, to: sameDay)
  }

  private static func time(_ minuteOfDay: Int, on day: Date, calendar: Calendar) -> Date? {
    calendar.date(bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: day)
  }
}
