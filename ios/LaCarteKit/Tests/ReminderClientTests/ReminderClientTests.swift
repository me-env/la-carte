import APIClient
import Dependencies
import Foundation
import Testing

@testable import ReminderClient

/// Spec 055's scenario table (AC 9): device zone Europe/Paris, reminder at 20:00 unless said otherwise.
struct ReminderPlanTests {
  struct Scenario: Sendable, CustomTestStringConvertible {
    var id: String
    var now: Date
    /// The stats' today, the last letter of `history`.
    var today: Date
    var history: String
    var streak: Int
    var isOn = true
    var permission = Permission.authorized
    var minute = 20 * 60
    var reminder: StreakReminder?
    var refreshAt: Date?

    var testDescription: String { id }
  }

  static let scenarios: [Scenario] = [
    Scenario(
      id: "pendingBefore", now: day(16, 9), today: day(16), history: "ssp", streak: 5,
      reminder: StreakReminder(date: day(16, 20), streak: 5), refreshAt: day(16, 19)
    ),
    Scenario(
      id: "pendingAfter", now: day(16, 20, 30), today: day(16), history: "ssp", streak: 5,
      reminder: nil, refreshAt: day(17, 19)
    ),
    Scenario(
      id: "studied", now: day(16, 9), today: day(16), history: "sss", streak: 6,
      reminder: StreakReminder(date: day(17, 20), streak: 6), refreshAt: day(16, 19)
    ),
    Scenario(
      id: "studiedLate", now: day(16, 22), today: day(16), history: "sss", streak: 6,
      reminder: StreakReminder(date: day(17, 20), streak: 6), refreshAt: day(17, 19)
    ),
    Scenario(
      id: "noStreak", now: day(16, 9), today: day(16), history: "smp", streak: 0,
      reminder: nil, refreshAt: day(16, 19)
    ),
    Scenario(
      id: "frozenYesterday", now: day(16, 9), today: day(16), history: "ssfp", streak: 7,
      reminder: StreakReminder(date: day(16, 20), streak: 7), refreshAt: day(16, 19)
    ),
    Scenario(
      id: "staleStudied", now: day(17, 8), today: day(16), history: "sss", streak: 6,
      reminder: StreakReminder(date: day(17, 20), streak: 6), refreshAt: day(17, 19)
    ),
    Scenario(
      id: "stalePast", now: day(17, 21), today: day(16), history: "sss", streak: 6,
      reminder: nil, refreshAt: day(18, 19)
    ),
    Scenario(
      id: "off", now: day(16, 9), today: day(16), history: "ssp", streak: 5, isOn: false,
      reminder: nil, refreshAt: nil
    ),
    Scenario(
      id: "denied", now: day(16, 9), today: day(16), history: "ssp", streak: 5, permission: .denied,
      reminder: nil, refreshAt: nil
    ),
    Scenario(
      id: "notDetermined", now: day(16, 9), today: day(16), history: "ssp", streak: 5, permission: .notDetermined,
      reminder: nil, refreshAt: nil
    ),
    Scenario(
      id: "earlyTime", now: day(16, 9), today: day(16), history: "sss", streak: 6, minute: 30,
      reminder: StreakReminder(date: day(17, 0, 30), streak: 6), refreshAt: day(16, 23, 30)
    ),
  ]

  @Test(arguments: scenarios)
  func planFollowsTheRule(_ scenario: Scenario) {
    let plan = ReminderPlan.plan(
      stats: Self.stats(history: scenario.history, today: scenario.today, streak: scenario.streak),
      isOn: scenario.isOn, permission: scenario.permission, minuteOfDay: scenario.minute, now: scenario.now,
      calendar: Self.paris
    )
    #expect(plan == ReminderPlan(reminder: scenario.reminder, refreshAt: scenario.refreshAt))
  }

  /// AC 10.
  @Test func theNotificationSaysTheStreak() {
    let reminder = StreakReminder(date: Self.day(16, 20), streak: 12)
    #expect(reminder.title == "12-day streak")
    #expect(reminder.body == "You haven't reviewed today. One review keeps it going.")
    #expect(StreakReminder(date: Self.day(16, 20), streak: 1).title == "1-day streak")
  }

  static let paris: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    return calendar
  }()

  /// A wall-clock time in December 2026, Paris.
  static func day(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    paris.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
  }

  static func stats(history: String, today: Date, streak: Int) -> DeckStats {
    DeckStats(
      total: 10, due: 0, new: 0, reviewedToday: history.hasSuffix("s") ? 1 : 0, nextDue: nil, streak: streak,
      history: history, historyStart: paris.date(byAdding: .day, value: 1 - history.count, to: today)!
    )
  }
}

/// AC 13: the background refresh reads the settings from the App Group defaults and rebuilds both requests.
struct ReminderBackgroundRefreshTests {
  struct Offline: Error {}

  @Test func refreshesTheReminderAndTheNextRefresh() async {
    let defaults = Self.defaults(isOn: true, minute: 21 * 60 + 30)
    let updates = LockIsolated<[ReminderPlan]>([])
    await ReminderSync.backgroundRefresh(
      apiClient: Self.api(stats: ReminderPlanTests.stats(history: "ssp", today: ReminderPlanTests.day(16), streak: 12)),
      reminderClient: Self.reminderClient(recording: updates), defaults: defaults,
      now: ReminderPlanTests.day(16, 9), calendar: ReminderPlanTests.paris
    )
    #expect(
      updates.value == [
        ReminderPlan(
          reminder: StreakReminder(date: ReminderPlanTests.day(16, 21, 30), streak: 12),
          refreshAt: ReminderPlanTests.day(16, 20, 30)
        )
      ]
    )
  }

  @Test func offRemovesBoth() async {
    let updates = LockIsolated<[ReminderPlan]>([])
    await ReminderSync.backgroundRefresh(
      apiClient: Self.api(stats: ReminderPlanTests.stats(history: "ssp", today: ReminderPlanTests.day(16), streak: 12)),
      reminderClient: Self.reminderClient(recording: updates), defaults: Self.defaults(isOn: false, minute: nil),
      now: ReminderPlanTests.day(16, 9), calendar: ReminderPlanTests.paris
    )
    #expect(updates.value == [.none])
  }

  @Test func signedOutRemovesBoth() async {
    var api = APIClient()
    api.isConfigured = { false }
    let updates = LockIsolated<[ReminderPlan]>([])
    await ReminderSync.backgroundRefresh(
      apiClient: api, reminderClient: Self.reminderClient(recording: updates),
      defaults: Self.defaults(isOn: true, minute: nil), now: ReminderPlanTests.day(16, 9),
      calendar: ReminderPlanTests.paris
    )
    #expect(updates.value == [.none])
  }

  /// Offline: the pending reminder stays, and the next refresh is still requested so the chain goes on.
  @Test func aStatsFailureKeepsThePendingReminderAndRequestsTheNextRefresh() async {
    var api = APIClient()
    api.isConfigured = { true }
    api.stats = { throw Offline() }
    let updates = LockIsolated<[ReminderPlan]>([])
    let refreshes = LockIsolated<[Date]>([])
    await ReminderSync.backgroundRefresh(
      apiClient: api, reminderClient: Self.reminderClient(recording: updates, refreshes: refreshes),
      defaults: Self.defaults(isOn: true, minute: 21 * 60 + 30), now: ReminderPlanTests.day(16, 22),
      calendar: ReminderPlanTests.paris
    )
    #expect(updates.value.isEmpty)
    #expect(refreshes.value == [ReminderPlanTests.day(17, 20, 30)])
  }

  /// 20:00 when only the switch was stored.
  @Test func theDefaultTimeIsEightPM() async {
    let updates = LockIsolated<[ReminderPlan]>([])
    await ReminderSync.backgroundRefresh(
      apiClient: Self.api(stats: ReminderPlanTests.stats(history: "ssp", today: ReminderPlanTests.day(16), streak: 5)),
      reminderClient: Self.reminderClient(recording: updates), defaults: Self.defaults(isOn: true, minute: nil),
      now: ReminderPlanTests.day(16, 9), calendar: ReminderPlanTests.paris
    )
    #expect(updates.value.map(\.reminder?.date) == [ReminderPlanTests.day(16, 20)])
  }

  static func defaults(isOn: Bool, minute: Int?) -> UserDefaults {
    let defaults = UserDefaults(suiteName: "ReminderBackgroundRefreshTests-\(UUID().uuidString)")!
    defaults.set(isOn, forKey: ReminderSettings.enabledKey)
    if let minute { defaults.set(minute, forKey: ReminderSettings.minuteKey) }
    return defaults
  }

  static func api(stats: DeckStats) -> APIClient {
    var api = APIClient()
    api.isConfigured = { true }
    api.stats = { stats }
    return api
  }

  static func reminderClient(
    recording updates: LockIsolated<[ReminderPlan]>, refreshes: LockIsolated<[Date]> = LockIsolated([])
  ) -> ReminderClient {
    ReminderClient(
      permission: { .authorized }, requestPermission: { true },
      update: { plan in updates.withValue { $0.append(plan) } },
      requestRefresh: { date in refreshes.withValue { $0.append(date) } }
    )
  }
}
