import SwiftUI
import Testing
import UIKit

@testable import DesignSystem

/// Spec 041: the card font and the heavier first letter.
struct CardStyleTests {
  typealias Segment = CardText.Segment
  let typewriter = CardStyle(typeface: .americanTypewriter, firstLetter: false)

  func accented(_ string: String) -> [String] {
    CardText.accentSegments(string).filter(\.accent).map(\.text)
  }

  @Test func eachWordsFirstCharacterIsAccented() {
    #expect(CardText.accentSegments("the cat, 2 dogs") == [
      Segment(text: "t", accent: true), Segment(text: "he ", accent: false),
      Segment(text: "c", accent: true), Segment(text: "at, 2 ", accent: false),
      Segment(text: "d", accent: true), Segment(text: "ogs", accent: false),
    ])
  }

  /// Design-critic blind A/B 2026-12-03: words under 3 characters are never accented.
  @Test func shortWordsAreNotAccented() {
    #expect(accented("a") == [])
    #expect(accented("of") == [])
    #expect(accented("in") == [])
    #expect(accented("the") == ["t"])
    #expect(accented("a cup of tea in the sun") == ["c", "t", "t", "s"])
  }

  /// An apostrophe between two word characters stays inside the word.
  @Test func apostrophesStayInsideTheWord() {
    #expect(CardText.accentSegments("cell's") == [Segment(text: "c", accent: true), Segment(text: "ell's", accent: false)])
    #expect(CardText.accentSegments("l\u{2019}homme") == [
      Segment(text: "l", accent: true), Segment(text: "\u{2019}homme", accent: false),
    ])
    #expect(accented("'tis dogs' toys") == ["t", "d", "t"])
  }

  @Test func wordsSplitOnPunctuationAndLineBreaks() {
    #expect(accented("well-known\nl'été (xyz)") == ["w", "k", "l", "x"])
    #expect(accented("…!? — ") == [])
    #expect(accented("") == [])
  }

  /// AC 8: CJK without spaces is one word; emoji are never accented and flags stay whole.
  @Test func cjkIsOneWordAndEmojiAreNeverAccented() {
    #expect(accented("東京駅 — Tokyo 🗼") == ["東", "T"])
    #expect(accented("日本の首都 🇯🇵") == ["日"])
    #expect(CardText.accentSegments("🇯🇵").map(\.text) == ["🇯🇵"])
    #expect(accented("👩‍👩‍👧 family") == ["f"])
    #expect(accented("1️⃣xyz") == ["x"])
    #expect(accented("ℹ️ info") == ["i"])
    #expect(accented("Ⓜ️ metro") == ["m"])
  }

  /// "é" precomposed (U+00E9) or decomposed (e + U+0301) is one character: never cut from its accent.
  @Test func accentedLettersStayWhole() {
    let decomposed = "e\u{301}te\u{301}"
    #expect(accented("\u{E9}t\u{E9}") == ["\u{E9}"])
    #expect(accented(decomposed) == ["e\u{301}"])
    #expect(CardText.accentSegments(decomposed).map(\.text).joined().unicodeScalars.elementsEqual(decomposed.unicodeScalars))
  }

  /// AC 13: the accent is drawing only; the runs join back into the exact string.
  @Test func segmentsJoinBackIntoTheString() {
    for string in ["東京 — Tokyo 🗼", "日本の首都 🇯🇵", "  two\n\nlines  ", "e\u{301}clair, 1️⃣ x"] {
      #expect(CardText.accentSegments(string).map(\.text).joined() == string)
    }
  }

  /// AC 4: one weight step heavier, never bold.
  @Test func theAccentIsOneWeightStepHeavier() {
    #expect(weight(of: CardFont.cardFace.uiFont(.large, style: .standard, accented: true)) == UIFont.Weight.semibold.rawValue)
    #expect(weight(of: CardFont.cardAnswer.uiFont(.large, style: .standard, accented: true)) == UIFont.Weight.medium.rawValue)
    #expect(weight(of: CardFont.body.uiFont(.large, style: .standard)) == UIFont.Weight.regular.rawValue)
  }

  /// Decisions 5, 6: the regular face for every card weight and for the accent, which is that face stroked.
  @Test func americanTypewriterFaces() {
    #expect(CardFont.cardFace.uiFont(.large, style: typewriter).fontName == "AmericanTypewriter")
    #expect(CardFont.body.uiFont(.large, style: typewriter).fontName == "AmericanTypewriter")
    #expect(CardFont.cardFace.uiFont(.large, style: typewriter, accented: true).fontName == "AmericanTypewriter")
  }

  /// Decision 5: questions keep their tier's size, `.body` answers grow to 19/17, and lines get 0.3 × size.
  @Test func americanTypewriterSizesAndSpacing() {
    #expect(CardFont.cardFace.uiFont(.large, style: typewriter).pointSize == 34)
    #expect(CardFont.cardAnswer.uiFont(.large, style: typewriter).pointSize == 22)
    #expect(abs(CardFont.body.uiFont(.large, style: typewriter).pointSize - 19) < 0.01)
    #expect(CardFont.body.uiFont(.large, style: .standard).pointSize == 17)
    #expect(abs(CardFont.cardFace.lineSpacing(typewriter) - 10.2) < 0.01)
    #expect(abs(CardFont.body.lineSpacing(typewriter) - 5.7) < 0.01)
    #expect(CardFont.cardFace.lineSpacing(.standard) == 0)
  }

  @Test func theStandardStyleIsTheSystemFontWithoutAccent() {
    #expect(CardStyle.standard == CardStyle(typeface: .system, firstLetter: false))
    #expect(CardFont.cardFace.font(.standard) == CardFont.cardFace.font)
    #expect(EnvironmentValues().cardStyle == .standard)
  }

  private func weight(of font: UIFont) -> CGFloat? {
    let traits = font.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
    return traits?[.weight] as? CGFloat
  }
}
