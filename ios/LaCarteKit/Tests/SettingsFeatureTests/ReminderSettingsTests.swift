import ActivityClient
import APIClient
import ComposableArchitecture
import Foundation
import ReminderClient
import Testing
import UIKit

@testable import SettingsFeature

/// Spec 055, the Reminder section. An extension of `SettingsFeatureTests`, so the bundle keeps one suite.
extension SettingsFeatureTests {
  static let paris: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    return calendar
  }()
  /// 2026-12-16 09:00 in Paris, today pending with a 12-day streak.
  static let now = paris.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!
  static let stats = DeckStats(
    total: 10, due: 2, new: 0, reviewedToday: 0, nextDue: nil, streak: 12, history: "sssp",
    historyStart: paris.date(from: DateComponents(year: 2026, month: 12, day: 13))!
  )

  static func plan(minute: Int) -> ReminderPlan {
    ReminderPlan.plan(stats: stats, isOn: true, permission: .authorized, minuteOfDay: minute, now: now, calendar: paris)
  }

  /// AC 2: Settings reads the permission, never asks for it, and schedules nothing while the switch is off.
  @Test func openingSettingsOnlyReadsThePermission() async {
    let store = TestStore(initialState: SettingsFeature.State()) {
      SettingsFeature()
    } withDependencies: {
      $0.apiClient.baseURL = { nil }
      $0.authClient.me = { throw Offline() }
      $0.reminderClient.permission = { .notDetermined }
    }

    await store.send(.onAppear)
    await store.receive(\.meResponse.failure)
    await store.receive(\.reminderPermissionResponse, .notDetermined) {
      $0.reminderPermission = .notDetermined
    }
    #expect(!store.state.isReminderOn)
  }

  /// AC 3 and 14: turning it on asks once; granted → on at 20:00, synced and logged.
  @Test func turningItOnAsksOnceThenSchedules() async {
    let requests = LockIsolated(0)
    let updates = LockIsolated<[ReminderPlan]>([])
    let (activity, logged) = ActivityClient.recording()
    let stats = Self.stats
    var state = SettingsFeature.State()
    state.reminderPermission = .notDetermined
    let store = TestStore(initialState: state) {
      SettingsFeature()
    } withDependencies: {
      $0.activity = activity
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { stats }
      $0.calendar = Self.paris
      $0.date.now = Self.now
      $0.reminderClient.permission = { .authorized }
      $0.reminderClient.requestPermission = {
        requests.withValue { $0 += 1 }
        return true
      }
      $0.reminderClient.update = { plan in updates.withValue { $0.append(plan) } }
    }

    await store.send(.reminderToggled(true))
    await store.receive(\.reminderPermissionRequestResponse) {
      $0.reminderPermission = .authorized
      $0.$reminderEnabled.withLock { $0 = true }
    }
    await store.finish()
    #expect(requests.value == 1)
    #expect(store.state.isReminderOn)
    #expect(store.state.reminderMinute == 20 * 60)
    #expect(updates.value == [Self.plan(minute: 20 * 60)])
    #expect(updates.value.first?.reminder?.streak == 12)
    #expect(logged.value == [.reminderChanged(isOn: true, minute: 20 * 60, permission: "authorized")])
  }

  /// AC 4: refused → stays off, the denied row shows, nothing is scheduled.
  @Test func refusingThePromptLeavesItOff() async {
    let (activity, logged) = ActivityClient.recording()
    var state = SettingsFeature.State()
    state.reminderPermission = .notDetermined
    let store = TestStore(initialState: state) {
      SettingsFeature()
    } withDependencies: {
      $0.activity = activity
      $0.reminderClient.requestPermission = { false }
    }

    await store.send(.reminderToggled(true))
    await store.receive(\.reminderPermissionRequestResponse) {
      $0.reminderPermission = .denied
    }
    await store.finish()
    #expect(!store.state.reminderEnabled)
    #expect(!store.state.isReminderOn)
    #expect(logged.value == [.reminderChanged(isOn: false, minute: 20 * 60, permission: "denied")])
  }

  /// AC 5: already denied → shown off even when stored on; Open Settings opens the app's notification settings.
  @Test func deniedShowsOffAndOpensTheNotificationSettings() async {
    let opened = LockIsolated<URL?>(nil)
    var state = SettingsFeature.State()
    state.$reminderEnabled.withLock { $0 = true }
    state.reminderPermission = .denied
    let store = TestStore(initialState: state) {
      SettingsFeature()
    } withDependencies: {
      $0.openURL = OpenURLEffect { opened.setValue($0); return true }
    }
    #expect(!store.state.isReminderOn)

    await store.send(.reminderOpenSettingsTapped)
    await store.finish()
    #expect(opened.value == URL(string: UIApplication.openNotificationSettingsURLString))
  }

  /// AC 6: back from iOS Settings with notifications allowed, the stored switch shows again.
  @Test func comingBackRereadsThePermission() async {
    var state = SettingsFeature.State()
    state.$reminderEnabled.withLock { $0 = true }
    state.reminderPermission = .denied
    let store = TestStore(initialState: state) {
      SettingsFeature()
    } withDependencies: {
      $0.reminderClient.permission = { .authorized }
    }

    await store.send(.scenePhaseChanged(.inactive))
    await store.send(.scenePhaseChanged(.active))
    await store.receive(\.reminderPermissionResponse, .authorized) {
      $0.reminderPermission = .authorized
    }
    #expect(store.state.isReminderOn)
  }

  /// AC 7 and 14.
  @Test func turningItOffRemovesTheReminder() async {
    let updates = LockIsolated<[ReminderPlan]>([])
    let (activity, logged) = ActivityClient.recording()
    var state = SettingsFeature.State()
    state.$reminderEnabled.withLock { $0 = true }
    state.reminderPermission = .authorized
    let store = TestStore(initialState: state) {
      SettingsFeature()
    } withDependencies: {
      $0.activity = activity
      $0.reminderClient.update = { plan in updates.withValue { $0.append(plan) } }
    }

    await store.send(.reminderToggled(false)) {
      $0.$reminderEnabled.withLock { $0 = false }
    }
    await store.finish()
    #expect(!store.state.isReminderOn)
    #expect(updates.value == [.none])
    #expect(logged.value == [.reminderChanged(isOn: false, minute: 20 * 60, permission: "authorized")])
  }

  /// AC 8 and 14: the picked time is stored, survives a relaunch and moves the reminder.
  @Test func pickingATimeStoresItAndReschedules() async {
    let updates = LockIsolated<[ReminderPlan]>([])
    let (activity, logged) = ActivityClient.recording()
    let stats = Self.stats
    var state = SettingsFeature.State()
    state.$reminderEnabled.withLock { $0 = true }
    state.reminderPermission = .authorized
    let store = TestStore(initialState: state) {
      SettingsFeature()
    } withDependencies: {
      $0.activity = activity
      $0.apiClient.isConfigured = { true }
      $0.apiClient.stats = { stats }
      $0.calendar = Self.paris
      $0.date.now = Self.now
      $0.reminderClient.permission = { .authorized }
      $0.reminderClient.update = { plan in updates.withValue { $0.append(plan) } }
    }

    await store.send(.reminderTimePicked(hour: 21, minute: 30)) {
      $0.$reminderMinute.withLock { $0 = 21 * 60 + 30 }
    }
    await store.finish()
    #expect(updates.value == [Self.plan(minute: 21 * 60 + 30)])
    #expect(logged.value == [.reminderChanged(isOn: true, minute: 21 * 60 + 30, permission: "authorized")])
    @Dependency(\.defaultAppStorage) var defaults
    #expect(defaults.integer(forKey: "reminder.minute") == 21 * 60 + 30)
    #expect(defaults.bool(forKey: "reminder.enabled"))
    let relaunched = SettingsFeature.State()
    #expect(relaunched.reminderMinute == 21 * 60 + 30)
    #expect(relaunched.reminderEnabled)
  }
}
