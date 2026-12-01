/// A new token's lifetime, picked on 030d's New Token form and in 033b's connect guides.
public enum TokenExpiry: CaseIterable, Equatable, Sendable {
  case never, days30, days90, year

  public var title: String {
    switch self {
    case .never: "Never"
    case .days30: "30 days"
    case .days90: "90 days"
    case .year: "1 year"
    }
  }

  /// `expires_in_days` for `POST /me/tokens`; nil never expires.
  public var days: Int? {
    switch self {
    case .never: nil
    case .days30: 30
    case .days90: 90
    case .year: 365
    }
  }
}
