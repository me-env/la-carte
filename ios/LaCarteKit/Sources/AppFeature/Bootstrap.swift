import APIClient
import ActivityClient
import ComposableArchitecture
import DesignSystem
import Foundation
import ReminderClient
import StudyFeature

/// Points `@Shared(.appStorage)` at the App Group suite and moves pre-widget settings there (spec 007).
/// Also registers the streak reminder's background refresh (spec 055), which iOS requires before launch ends, and
/// resolves the activity client, whose live value installs the request trace before the first request (spec 060).
/// The app shell calls it once, in `App.init`, before the first store exists.
public func bootstrap() {
  AppGroup.migrate([AppTheme.storageKey])
  KeychainItem.migrateAPITokenToSharedGroup()
  prepareDependencies {
    $0.defaultAppStorage = AppGroup.defaults
  }
  ReminderSync.registerBackgroundRefresh()
  // Resolved before any store exists so the live value installs the trace before the first request goes out.
  @Dependency(\.activity) var activity
  _ = activity
  if !keepsStudySnapshot(ProcessInfo.processInfo.environment) {
    try? FileManager.default.removeItem(at: StudySnapshot.fileURL)
  }
}

/// Test and dev launches never inherit the last queue (spec 040 decision 8): a launch environment naming a server or a
/// token starts without it, unless `LA_CARTE_KEEP_QUEUE=1`.
func keepsStudySnapshot(_ environment: [String: String]) -> Bool {
  environment["LA_CARTE_KEEP_QUEUE"] == "1"
    || !["LA_CARTE_API", "LA_CARTE_API_URL", "LA_CARTE_API_TOKEN"].contains { environment[$0] != nil }
}
