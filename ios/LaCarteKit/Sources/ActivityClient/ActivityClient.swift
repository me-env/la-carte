import APIClient
import Dependencies
import DependenciesMacros
import Foundation

/// Records what the user does for the user's own server (spec 029), without ever blocking or failing visibly.
@DependencyClient
public struct ActivityClient: Sendable {
  /// Fire and forget: returns at once, never throws, never blocks on I/O.
  public var log: @Sendable (_ activity: Activity) -> Void = { _ in }
  /// The time durations are measured with. Fixed in tests, so features that log need no `date` override.
  public var now: @Sendable () -> Date = { Date() }
  /// Drops every unsent event, in memory and on disk, after those already logged (account deleted, spec 030c).
  public var deleteBuffer: @Sendable () -> Void = {}
}

extension ActivityClient: DependencyKey {
  /// Launch environment: `LA_CARTE_ACTIVITY=off` disables logging; `LA_CARTE_ACTIVITY_URL` sends to that server
  /// instead of the app's (QA), and is the only way a `mock*` API mode logs at all. Installs into
  /// `RequestTrace.shared`, so the app's requests are logged from the first one (spec 060).
  public static var liveValue: ActivityClient {
    let environment = ProcessInfo.processInfo.environment
    guard isEnabled(environment: environment) else {
      return ActivityClient(log: { _ in }, now: { Date() }, deleteBuffer: {})
    }
    let activityURL = environment["LA_CARTE_ACTIVITY_URL"].flatMap(APIClient.httpURL)
    let api = api(environment: environment, activityURL: activityURL)
    // Without a server URL and a token, events still buffer and nothing is sent; the QA URL needs no token.
    return live(
      api: api,
      isConfigured: { activityURL != nil || api.isConfigured() },
      fileURL: .applicationSupportDirectory.appending(path: "activity.jsonl"),
      trace: .shared
    ).client
  }

  /// No-op: logging never feeds back into state, so features that log don't force every test to stub it.
  public static let testValue = ActivityClient(
    log: { _ in }, now: { Date(timeIntervalSince1970: 0) }, deleteBuffer: {}
  )
  public static let previewValue = testValue

  /// A client that keeps what is logged, for TestStore assertions.
  public static func recording() -> (ActivityClient, LockIsolated<[Activity]>) {
    let logged = LockIsolated<[Activity]>([])
    return (
      ActivityClient(
        log: { activity in logged.withValue { $0.append(activity) } }, now: testValue.now, deleteBuffer: {}
      ),
      logged
    )
  }

  static func isEnabled(environment: [String: String]) -> Bool {
    guard environment["LA_CARTE_ACTIVITY"] != "off" else { return false }
    let isMock = environment["LA_CARTE_API"]?.hasPrefix("mock") == true
    return !isMock || environment["LA_CARTE_ACTIVITY_URL"].flatMap(APIClient.httpURL) != nil
  }

  /// `log` stamps the envelope on the calling thread and hands it to an `ActivityLog`, created on the first call.
  /// `finish` stops logging and returns once every logged event is in the file: the sync point for tests.
  /// `trace` gets the current session and logs each request it reports as `request`.
  static func live(
    api: APIClient,
    isConfigured: @escaping @Sendable () -> Bool,
    fileURL: URL,
    trace: RequestTrace? = nil
  ) -> (client: ActivityClient, finish: @Sendable () async -> Void) {
    let info = Bundle.main.infoDictionary ?? [:]
    let appVersion = info["CFBundleShortVersionString"] as? String ?? ""
    let build = info["CFBundleVersion"] as? String ?? ""
    let os = ProcessInfo.processInfo.operatingSystemVersion
    let osName = "iOS \(os.majorVersion).\(os.minorVersion)" + (os.patchVersion > 0 ? ".\(os.patchVersion)" : "")
    let session = LockIsolated(Session())
    let buffering = LockIsolated<Task<Void, Never>?>(nil)
    let (stream, continuation) = AsyncStream.makeStream(of: ActivityLog.Entry.self)
    @Sendable func startBuffering() {
      buffering.withValue { buffering in
        guard buffering == nil else { return }
        buffering = Task.detached(priority: .utility) {
          await ActivityLog(fileURL: fileURL, isConfigured: isConfigured, send: api.sendActivity).run(stream)
        }
      }
    }

    let client = ActivityClient(
      log: { activity in
        let event = session.withValue { session in
          let id = session.id(for: activity)
          trace?.session = id
          return ActivityEvent(
            id: UUID(), kind: activity.kind, at: Date(), timeZone: .current, session: id,
            appVersion: appVersion, build: build, os: osName, cardID: activity.cardID, data: activity.data
          )
        }
        startBuffering()
        continuation.yield(.event(event))
      },
      now: { Date() },
      deleteBuffer: {
        startBuffering()
        continuation.yield(.deleteAll)
      }
    )
    trace?.session = session.value.id
    trace?.finished = { [log = client.log] record in log(.request(record)) }
    return (client, {
      continuation.finish()
      await buffering.value?.value
    })
  }

  /// The app's server and token, or `LA_CARTE_ACTIVITY_URL`, on a session of its own so a slow activity request
  /// never holds a connection Study needs.
  private static func api(environment: [String: String], activityURL: URL?) -> APIClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 20
    configuration.httpMaximumConnectionsPerHost = 1
    configuration.networkServiceType = .background
    configuration.waitsForConnectivity = false
    let session = URLSession(configuration: configuration)
    return .live(
      environment: environment,
      baseURL: { activityURL ?? APIClient.serverURL(environment: environment) },
      load: { try await session.data(for: $0) },
      trace: nil,
      timeout: nil
    )
  }
}

/// The `session` of each event: one per launch, and a new one each time the app comes back to the foreground. The
/// launch's own first `app_foreground` keeps the launch session, so one launch is one session.
struct Session {
  private(set) var id = UUID()
  private var hasForegrounded = false

  mutating func id(for activity: Activity) -> UUID {
    if activity == .appForeground {
      if hasForegrounded { id = UUID() }
      hasForegrounded = true
    }
    return id
  }
}

extension DependencyValues {
  public var activity: ActivityClient {
    get { self[ActivityClient.self] }
    set { self[ActivityClient.self] = newValue }
  }
}
