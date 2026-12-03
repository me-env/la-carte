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
  /// American Typewriter has one face for every card weight (decision 5); its accent is that face stroked (decision 6).
  static let typewriter = "AmericanTypewriter"
  /// Semibold read as random bold letters, so the accent thickens the regular face instead (design-critic 2026-12-03):
  /// a stroke 1.75 % of the size wide, like UIKit's `strokeWidth` -1.75.
  static let typewriterAccentStroke: CGFloat = 0.0175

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
  @ViewBuilder
  public func text(_ string: String, style cardStyle: CardStyle) -> some View {
    if !cardStyle.firstLetter {
      Text(verbatim: string).font(font(cardStyle))
    } else if cardStyle.typeface == .americanTypewriter {
      CardText.accentSegments(string)
        .map { segment in
          let run = Text(verbatim: segment.text).font(font(cardStyle))
          return segment.accent ? run.customAttribute(StrokedAccent()) : run
        }
        .reduce(Text(verbatim: "")) { Text("\($0)\($1)") }
        .textRenderer(StrokedAccent.Renderer(width: Self.typewriterAccentStroke * pointSize(cardStyle)))
    } else {
      Text(CardText.accentSegments(string).reduce(into: AttributedString()) { attributed, segment in
        var run = AttributedString(segment.text)
        run.font = font(cardStyle, accented: segment.accent)
        attributed += run
      })
    }
  }

  /// The typewriter accent is a stroke drawn by `StrokedAccent.Renderer`, not a face, so `accented` only changes SF.
  func font(_ cardStyle: CardStyle, accented: Bool) -> Font {
    switch cardStyle.typeface {
    case .system:
      .system(style, weight: accented ? heavierWeight : weight)
    case .americanTypewriter:
      .custom(Self.typewriter, size: pointSize(cardStyle), relativeTo: style)
    }
  }

  func uiFont(_ size: DynamicTypeSize, style cardStyle: CardStyle, accented: Bool) -> UIFont {
    let pointSize = uiFont(size).pointSize * scale(cardStyle)
    switch cardStyle.typeface {
    case .system:
      return .systemFont(ofSize: pointSize, weight: Self.uiWeight(accented ? heavierWeight : weight))
    case .americanTypewriter:
      return UIFont(name: Self.typewriter, size: pointSize)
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

  /// Splits text into runs whose first characters of words are accented. A word is a run of letters or digits, with an
  /// apostrophe (' or ’) between two of them kept inside ("cell's"); a character is a grapheme cluster, so "é", flags and
  /// emoji sequences stay whole. Words under 3 characters ("a", "of") are not accented; neither are emoji and
  /// punctuation. Text without spaces (CJK) is one word. The runs join back into the string unchanged.
  static func accentSegments(_ string: String) -> [Segment] {
    var segments: [Segment] = []
    var plain = ""
    var word = ""
    func endWord() {
      if word.count >= 3, let first = word.first {
        if !plain.isEmpty { segments.append(Segment(text: plain, accent: false)) }
        segments.append(Segment(text: String(first), accent: true))
        plain = String(word.dropFirst())
      } else {
        plain += word
      }
      word = ""
    }
    let characters = Array(string)
    for (index, character) in characters.enumerated() {
      let joinsWord = !word.isEmpty && (character == "'" || character == "\u{2019}")
        && index + 1 < characters.count && isWordCharacter(characters[index + 1])
      if isWordCharacter(character) || joinsWord {
        word.append(character)
      } else {
        endWord()
        plain.append(character)
      }
    }
    endWord()
    if !plain.isEmpty { segments.append(Segment(text: plain, accent: false)) }
    return segments
  }

  /// A first scalar that is a letter or digit can still start an emoji ("1️⃣", "ℹ️"): its VS16 or keycap gives it away.
  private static func isWordCharacter(_ character: Character) -> Bool {
    (character.isLetter || character.isNumber)
      && !character.unicodeScalars.contains { $0 == "\u{FE0F}" || $0 == "\u{20E3}" }
  }
}

/// Marks the typewriter accent's runs (spec 041). SwiftUI `Text` ignores UIKit's `strokeWidth`, so `Renderer` draws
/// these runs again shifted by half the stroke width each way, thickening them in the text colour like a stroke.
struct StrokedAccent: TextAttribute {
  struct Renderer: TextRenderer {
    var width: CGFloat

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
      let half = width / 2
      for run in layout.flatMap({ $0 }) {
        guard run[StrokedAccent.self] != nil else {
          context.draw(run)
          continue
        }
        for (x, y) in [(-half, 0), (half, 0), (0, -half), (0, half)] {
          var shifted = context
          shifted.translateBy(x: x, y: y)
          shifted.draw(run)
        }
      }
    }
  }
}
