import APIClient
import Foundation
import WidgetKit

/// Fetches `/stats` once per timeline with the widget's own token from the shared Keychain (spec 030c decision 6).
struct DeckWidgetProvider: TimelineProvider {
  func placeholder(in context: Context) -> DeckWidgetEntry {
    .sample
  }

  func getSnapshot(in context: Context, completion: @escaping @Sendable (DeckWidgetEntry) -> Void) {
    if context.isPreview {
      completion(.sample)
      return
    }
    Task { completion(await Self.fetch(now: .now).entry) }
  }

  func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<DeckWidgetEntry>) -> Void) {
    if context.isPreview {
      completion(Timeline(entries: [.sample], policy: .never))
      return
    }
    Task {
      let (entry, refresh) = await Self.fetch(now: .now)
      completion(Timeline(entries: [entry], policy: .after(refresh)))
    }
  }

  private static func fetch(now: Date) async -> (entry: DeckWidgetEntry, refresh: Date) {
    let client = APIClient.widgetValue
    guard client.isConfigured() else {
      return (DeckWidgetEntry(date: now, content: .signedOut), DeckWidgetEntry.nextRefresh(stats: nil, now: now, calendar: .current))
    }
    let result: Result<DeckStats, any Error>
    do {
      let stats = try await client.stats()
      WidgetStatsCache.save(stats)
      result = .success(stats)
    } catch {
      result = .failure(error)
    }
    let entry = DeckWidgetEntry(date: now, content: .make(result: result, cached: WidgetStatsCache.load()))
    return (entry, DeckWidgetEntry.nextRefresh(stats: try? result.get(), now: now, calendar: .current))
  }
}
