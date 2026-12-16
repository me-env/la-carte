import Dependencies
import DependenciesMacros
import Foundation

/// Everything the app can ask the la-carte API. Mirrors `api/src/la_carte_api/rest.py`.
@DependencyClient
public struct APIClient: Sendable {
  public var dueCards: @Sendable (_ limit: Int) async throws -> [Card]
  /// `GET /cards/due?at=` (spec 040): the queue as the server would serve it at `at`, if nothing changes meanwhile.
  public var upcomingCards: @Sendable (_ at: Date, _ limit: Int) async throws -> [Card]
  public var updateCard: @Sendable (_ id: Card.ID, _ front: String, _ back: String) async throws -> Card
  /// The server's time comes from the `Server-Timing` header (spec 037).
  public var review: @Sendable (_ id: Card.ID, _ rating: Rating) async throws -> Reviewed
  /// `PUT /cards/{id}/review` (spec 038): replaces the card's latest review, the one recorded at `reviewedAt` (the
  /// card's `lastReview` after it), as if only `rating` had been given then. 409 once it can no longer be changed.
  public var rerate: @Sendable (_ id: Card.ID, _ rating: Rating, _ reviewedAt: Date) async throws -> Reviewed
  /// Holds the card out of study until an agent closes the report (spec 015). A nil `comment` sends no key.
  public var reportCard: @Sendable (_ id: Card.ID, _ reason: ReportReason, _ comment: String?) async throws -> Void
  /// `POST /feedback` (spec 046): a message about the app for the developer, not about one card (that's a report).
  public var sendFeedback: @Sendable (_ message: String) async throws -> Void
  public var stats: @Sendable () async throws -> DeckStats
  /// `GET /cards/curves` (spec 035): cards with a review at or after `since` (all reviewed cards when nil), each with
  /// its reviews at or after `from`.
  public var curves: @Sendable (_ since: Date?, _ from: Date) async throws -> Curves
  /// `GET /notes`: the notes matching both the search text and the type (spec 045); nil means any.
  public var notes: @Sendable (_ query: String?, _ type: NoteType?) async throws -> [Note]
  public var addNote: @Sendable (_ draft: NoteDraft) async throws -> Note
  /// Sends every field of the draft's type (absent ones as `""`, which clears them) and the full set of directions.
  public var updateNote: @Sendable (_ id: Note.ID, _ draft: NoteDraft) async throws -> Note
  public var deleteNote: @Sendable (_ id: Note.ID) async throws -> Void
  /// `GET /networks/{id}/map` (spec 051): the whole network for its `place` cards.
  public var networkMap: @Sendable (_ id: UUID) async throws -> NetworkMap
  /// `GET /maps/{id}` (spec 056): the base map of a `location` card's `geo.map`.
  public var areaMap: @Sendable (_ id: String) async throws -> AreaMap
  /// `POST /activity` (spec 029): returns on 2xx, throws `APIError` on any other status.
  public var sendActivity: @Sendable (_ events: [ActivityEvent]) async throws -> Void
  /// `GET /me/tokens`: the user's live personal access tokens, newest first, the widget's `stats` one included.
  public var listTokens: @Sendable () async throws -> [PersonalToken]
  /// `POST /me/tokens` with the `deck` scope; `nil` days never expire. The reply is the only one holding `token`.
  public var createToken: @Sendable (_ name: String, _ expiresInDays: Int?) async throws -> PersonalToken
  public var revokeToken: @Sendable (_ id: PersonalToken.ID) async throws -> Void
  /// False until there is a server URL and a credential: features ask to sign in instead of loading (spec 030c).
  public var isConfigured: @Sendable () -> Bool = { false }
  /// The server the app talks to; nil in a build without `LA_CARTE_DEFAULT_API_URL` (spec 030c decision 5).
  public var baseURL: @Sendable () -> URL? = { nil }
}

extension APIClient: TestDependencyKey {
  public static let testValue = APIClient()
  public static var previewValue: APIClient { .inMemory(cards: .fixtures) }
}

extension DependencyValues {
  public var apiClient: APIClient {
    get { self[APIClient.self] }
    set { self[APIClient.self] = newValue }
  }
}
