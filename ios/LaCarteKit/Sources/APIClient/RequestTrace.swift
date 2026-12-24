import Dependencies
import Foundation

/// Where `HTTP` stamps the session and request id headers and reports each request (spec 060 decision 2). The
/// activity client installs into `shared` at launch; until both are set, requests go out untraced. The session rotates
/// when `.appForeground` is logged, concurrently with the first loads after `.active`, so the first request after a
/// foreground may carry the previous session: join requests to events by request id, not by session.
public final class RequestTrace: Sendable {
  public static let shared = RequestTrace()

  private let currentSession = LockIsolated<UUID?>(nil)
  private let report = LockIsolated<(@Sendable (RequestRecord) -> Void)?>(nil)

  public init() {}

  /// The current activity session, sent as `X-LaCarte-Session`.
  public var session: UUID? {
    get { currentSession.value }
    set { currentSession.setValue(newValue) }
  }

  /// Called once per request sent, when it ends.
  public var finished: (@Sendable (RequestRecord) -> Void)? {
    get { report.value }
    set { report.setValue(newValue) }
  }
}

/// One HTTP request as the activity log keeps it: never the query, never a path id.
public struct RequestRecord: Equatable, Sendable {
  public var method: String
  public var route: String
  /// The HTTP status, 0 without a response.
  public var status: Int
  public var ms: Int
  /// Why no response came; nil with a response.
  public var error: URLError.Code?
  public var requestID: UUID
  /// The request carried a search text.
  public var search: Bool

  public init(
    method: String, route: String, status: Int, ms: Int, error: URLError.Code?, requestID: UUID, search: Bool
  ) {
    self.method = method
    self.route = route
    self.status = status
    self.ms = ms
    self.error = error
    self.requestID = requestID
    self.search = search
  }

  /// The API's path segments, kept as they are in a route template; any other segment is an id.
  static let literals: Set<String> = [
    "cards", "due", "review", "report", "feedback", "stats", "curves", "notes", "networks", "map", "maps", "activity",
    "me", "tokens",
  ]

  /// `cards/<uuid>/review` → `/cards/{id}/review`.
  static func route(_ path: String) -> String {
    "/" + path.split(separator: "/").map { literals.contains(String($0)) ? String($0) : "{id}" }.joined(separator: "/")
  }
}
