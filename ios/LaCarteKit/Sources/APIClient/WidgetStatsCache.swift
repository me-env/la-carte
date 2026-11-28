import Foundation

/// The widget's last fetched stats in the App Group, shown when a fetch fails. Signing out clears it, so another
/// account never sees them (spec 030c).
public enum WidgetStatsCache {
  static let key = "widget.lastStats"

  public static func save(_ stats: DeckStats, in defaults: UserDefaults = AppGroup.defaults) {
    defaults.set(try? JSONEncoder().encode(stats), forKey: key)
  }

  public static func load(from defaults: UserDefaults = AppGroup.defaults) -> DeckStats? {
    defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(DeckStats.self, from: $0) }
  }

  public static func clear(in defaults: UserDefaults = AppGroup.defaults) {
    defaults.removeObject(forKey: key)
  }
}
