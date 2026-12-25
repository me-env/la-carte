import APIClient
import BackgroundTasks
import Dependencies
import Foundation

/// Rebuilds the pending reminder from a fresh `/stats`: the one path Settings, the app and the background refresh share.
public enum ReminderSync {
  /// Off, signed out or not authorized → removes the reminder and the refresh. `stats` the caller already has (the app:
  /// Study's latest) are used as they are; nil fetches them. A `/stats` failure keeps the pending reminder (offline
  /// doesn't drop it) and only requests the next refresh, so one offline refresh doesn't end the chain.
  public static func sync(
    stats known: DeckStats? = nil, isOn: Bool, minuteOfDay: Int, now: Date, calendar: Calendar, apiClient: APIClient,
    reminderClient: ReminderClient
  ) async {
    guard isOn, apiClient.isConfigured(), await reminderClient.permission() == .authorized else {
      await reminderClient.update(.none)
      return
    }
    let fetched = if let known { known } else { try? await apiClient.stats() }
    guard let stats = fetched else {
      if let refreshAt = ReminderPlan.nextRefresh(minuteOfDay: minuteOfDay, after: now, calendar: calendar) {
        await reminderClient.requestRefresh(refreshAt)
      }
      return
    }
    let plan = ReminderPlan.plan(
      stats: stats, isOn: isOn, permission: .authorized, minuteOfDay: minuteOfDay, now: now, calendar: calendar
    )
    await reminderClient.update(plan)
  }

  /// The background refresh's work: the settings come from the App Group defaults, where Settings stores them.
  public static func backgroundRefresh(
    apiClient: APIClient, reminderClient: ReminderClient, defaults: UserDefaults, now: Date, calendar: Calendar
  ) async {
    let isOn = defaults.bool(forKey: ReminderSettings.enabledKey)
    let minute = defaults.object(forKey: ReminderSettings.minuteKey) as? Int ?? ReminderSettings.defaultMinute
    await sync(
      isOn: isOn, minuteOfDay: minute, now: now, calendar: calendar, apiClient: apiClient, reminderClient: reminderClient
    )
  }

  /// Registers the refresh task's handler; must run before the app finishes launching (`bootstrap()`).
  public static func registerBackgroundRefresh() {
    BGTaskScheduler.shared.register(forTaskWithIdentifier: ReminderClient.refreshTaskID, using: nil) { task in
      @Dependency(\.apiClient) var apiClient
      @Dependency(\.reminderClient) var reminderClient
      let task = UncheckedSendable(task)
      let work = Task { [apiClient, reminderClient] in
        await backgroundRefresh(
          apiClient: apiClient, reminderClient: reminderClient, defaults: AppGroup.defaults, now: Date(),
          calendar: .autoupdatingCurrent
        )
        task.value.setTaskCompleted(success: !Task.isCancelled)
      }
      task.value.expirationHandler = { work.cancel() }
    }
  }
}
