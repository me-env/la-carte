import SwiftUI
import UIKit

/// The face Study draws card text in, picked in Settings (spec 041). Card text only: chrome stays SF.
public enum CardTypeface: String, CaseIterable, Sendable {
  case system, americanTypewriter

  public var title: String {
    switch self {
    case .system: "System"
    case .americanTypewriter: "American Typewriter"
    }
  }
}

/// How Study draws card text (spec 041): the face and the heavier first letter, device-local settings that `AppView`
/// passes down through `\.cardStyle`.
public struct CardStyle: Equatable, Sendable {
  public var typeface: CardTypeface
  public var firstLetter: Bool

  public init(typeface: CardTypeface, firstLetter: Bool) {
    self.typeface = typeface
    self.firstLetter = firstLetter
  }

  public static let standard = CardStyle(typeface: .system, firstLetter: false)
}

extension EnvironmentValues {
  @Entry public var cardStyle: CardStyle = .standard
}

extension CardFont {
  /// American Typewriter has one face for every card weight; its accent is the semibold face (decision 5, 6).
  static let typewriter = "AmericanTypewriter"
  static let typewriterAccent = "AmericanTypewriter-Semibold"

  public func font(_ cardStyle: CardStyle) -> Font {
    font(cardStyle, accented: false)
  }

  /// The same face at a given text size, for TextKit measuring (spec 017).
  public func uiFont(_ size: DynamicTypeSize, style cardStyle: CardStyle) -> UIFont {
    uiFont(size, style: cardStyle, accented: false)
  }

  /// Extra leading: American Typewriter sets tight (~1.15 against SF's ~1.4), so it gets 0.3 × its size.
  public func lineSpacing(_ cardStyle: CardStyle) -> CGFloat {
    cardStyle.typeface == .americanTypewriter ? 0.3 * pointSize(cardStyle) : 0
  }

  /// The string in this font, each word's first character a weight step heavier when the style asks for it. Still one
  /// `Text`, so it stays one accessibility element and copies as the plain string.
  public func text(_ string: String, style cardStyle: CardStyle) -> Text {
    guard cardStyle.firstLetter else { return Text(verbatim: string).font(font(cardStyle)) }
    var attributed = AttributedString()
    for segment in CardText.accentSegments(string) {
      var run = AttributedString(segment.text)
      run.font = font(cardStyle, accented: segment.accent)
      attributed += run
    }
    return Text(attributed)
  }

  func font(_ cardStyle: CardStyle, accented: Bool) -> Font {
    switch cardStyle.typeface {
    case .system:
      .system(style, weight: accented ? heavierWeight : weight)
    case .americanTypewriter:
      .custom(accented ? Self.typewriterAccent : Self.typewriter, size: pointSize(cardStyle), relativeTo: style)
    }
  }

  func uiFont(_ size: DynamicTypeSize, style cardStyle: CardStyle, accented: Bool) -> UIFont {
    let pointSize = uiFont(size).pointSize * scale(cardStyle)
    switch cardStyle.typeface {
    case .system:
      return .systemFont(ofSize: pointSize, weight: Self.uiWeight(accented ? heavierWeight : weight))
    case .americanTypewriter:
      return UIFont(name: accented ? Self.typewriterAccent : Self.typewriter, size: pointSize)
        ?? .systemFont(ofSize: pointSize)
    }
  }

  /// One step up: medium → semibold, regular → medium. Never bold.
  private var heavierWeight: Font.Weight {
    weight == .medium ? .semibold : .medium
  }

  private static func uiWeight(_ weight: Font.Weight) -> UIFont.Weight {
    switch weight {
    case .semibold: .semibold
    case .medium: .medium
    default: .regular
    }
  }

  /// American Typewriter reads smaller in running text: `.body` answers grow to 19/17 of SF's size; questions keep it.
  private func scale(_ cardStyle: CardStyle) -> CGFloat {
    cardStyle.typeface == .americanTypewriter && style == .body ? 19.0 / 17 : 1
  }

  /// The size at the default text size, which `.custom(_:size:relativeTo:)` scales with Dynamic Type.
  private func pointSize(_ cardStyle: CardStyle) -> CGFloat {
    uiFont(.large).pointSize * scale(cardStyle)
  }
}

extension CardText {
  /// A run of a card's text: the first character of a word (drawn heavier, spec 041) or anything else.
  struct Segment: Equatable {
    var text: String
    var accent: Bool
  }

  /// Splits text into runs whose first characters of words are accented. A word is a run of letters or digits; a
  /// character is a grapheme cluster, so "é", flags and emoji sequences stay whole. Emoji and punctuation are never
  /// accented; text without spaces (CJK) is one word. The runs join back into the string unchanged.
  static func accentSegments(_ string: String) -> [Segment] {
    var segments: [Segment] = []
    var plain = ""
    var inWord = false
    for character in string {
      // A first scalar that is a letter or digit can still start an emoji ("1️⃣", "ℹ️"): its VS16 or keycap gives it away.
      let isWordCharacter = (character.isLetter || character.isNumber)
        && !character.unicodeScalars.contains { $0 == "\u{FE0F}" || $0 == "\u{20E3}" }
      if isWordCharacter, !inWord {
        if !plain.isEmpty { segments.append(Segment(text: plain, accent: false)) }
        segments.append(Segment(text: String(character), accent: true))
        plain = ""
      } else {
        plain.append(character)
      }
      inWord = isWordCharacter
    }
    if !plain.isEmpty { segments.append(Segment(text: plain, accent: false)) }
    return segments
  }
}
