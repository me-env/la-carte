import BackgroundTasks
import Dependencies
import DependenciesMacros
import Foundation
import UserNotifications

/// The streak reminder's local notification and the background refresh that rebuilds it (spec 055).
@DependencyClient
public struct ReminderClient: Sendable {
  public var permission: @Sendable () async -> Permission = { .notDetermined }
  /// Asks for `[.alert, .sound]`; an error counts as refused.
  public var requestPermission: @Sendable () async -> Bool = { false }
  /// Replaces the pending reminder and the refresh request with the plan's (none = removes both).
  public var update: @Sendable (_ plan: ReminderPlan) async -> Void
  /// Replaces only the refresh request, leaving the pending reminder as it is.
  public var requestRefresh: @Sendable (_ at: Date) async -> Void
}

extension DependencyValues {
  public var reminderClient: ReminderClient {
    get { self[ReminderClient.self] }
    set { self[ReminderClient.self] = newValue }
  }
}

extension ReminderClient: DependencyKey {
  static let notificationID = "streak-reminder"
  /// `BGTaskSchedulerPermittedIdentifiers` in `ios/Config/Info.plist`.
  static var refreshTaskID: String { (Bundle.main.bundleIdentifier ?? "") + ".reminder-refresh" }

  /// `LA_CARTE_NOTIFICATIONS=allow|deny|denied` (DEBUG) answers without the system alert, for UI tests.
  public static var liveValue: ReminderClient {
    #if DEBUG
      if let mode = ProcessInfo.processInfo.environment["LA_CARTE_NOTIFICATIONS"] {
        return fake(mode)
      }
    #endif
    return ReminderClient(
      permission: {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: .notDetermined
        case .denied: .denied
        default: .authorized
        }
      },
      requestPermission: {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
      },
      update: { plan in
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notificationID])
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: refreshTaskID)
        if let reminder = plan.reminder {
          let content = UNMutableNotificationContent()
          content.title = reminder.title
          content.body = reminder.body
          content.sound = .default
          let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
          let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
          try? await center.add(UNNotificationRequest(identifier: notificationID, content: content, trigger: trigger))
        }
        if let refreshAt = plan.refreshAt {
          submitRefresh(at: refreshAt)
        }
      },
      requestRefresh: { date in
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: refreshTaskID)
        submitRefresh(at: date)
      }
    )
  }

  private static func submitRefresh(at date: Date) {
    let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
    request.earliestBeginDate = date
    try? BGTaskScheduler.shared.submit(request)
  }

  public static let testValue = ReminderClient()

  public static let previewValue = ReminderClient(
    permission: { .authorized }, requestPermission: { true }, update: { _ in }, requestRefresh: { _ in }
  )

  #if DEBUG
    /// `allow` and `deny` start not determined and answer the first request; `denied` starts denied.
    static func fake(_ mode: String) -> ReminderClient {
      let permission = LockIsolated<Permission>(mode == "denied" ? .denied : .notDetermined)
      return ReminderClient(
        permission: { permission.value },
        requestPermission: {
          permission.withValue {
            if $0 == .notDetermined { $0 = mode == "allow" ? .authorized : .denied }
            return $0 == .authorized
          }
        },
        update: { _ in },
        requestRefresh: { _ in }
      )
    }
  #endif
}
