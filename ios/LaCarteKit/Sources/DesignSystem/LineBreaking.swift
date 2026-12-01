import CoreFoundation
import NaturalLanguage
import SwiftUI

// Line breaking (docs/design-system.md, "Line breaking"). SwiftUI `Text` already avoids a one-word last line (its
// default behaves like TextKit's `.standard` strategy), but it has no hyphenation and no balanced wrapping: it ignores
// a paragraph style's `hyphenationFactor`, and `TextRenderer` only draws lines that are already broken. These two
// helpers add what the card text needs: soft hyphens for long words, and balanced lines for short centred text.

extension String {
  /// The text with soft hyphens (U+00AD) at the hyphenation points of each word of `minLength`+ characters, keeping
  /// `keep`+ characters on each side, so a word too long for the line breaks with a hyphen instead of mid-letter.
  /// The language is detected from the text (a card can be in any language), else English. Display only: never put
  /// the result in an edit field, a draft or an accessibility label.
  public func hyphenated(minLength: Int = 10, keep: Int = 4) -> String {
    let locale = Self.hyphenationLocale(for: self)
    var result = ""
    var cursor = startIndex
    enumerateSubstrings(in: startIndex..<endIndex, options: .byWords) { word, range, _, _ in
      guard let word, word.count >= minLength else { return }
      result += self[cursor..<range.lowerBound]
      result += Self.softHyphenated(word, locale: locale, keep: keep)
      cursor = range.upperBound
    }
    result += self[cursor...]
    return result
  }

  /// One word with soft hyphens at its hyphenation points (UTF-16 offsets from Core Foundation).
  private static func softHyphenated(_ word: String, locale: CFLocale, keep: Int) -> String {
    let utf16 = Array(word.utf16)
    let cfWord = word as CFString
    let range = CFRange(location: 0, length: utf16.count)
    var points: [Int] = []
    var before = utf16.count - keep + 1
    while before > keep {
      let point = CFStringGetHyphenationLocationBeforeIndex(cfWord, before, range, 0, locale, nil)
      guard point != kCFNotFound, point >= keep else { break }
      if point <= utf16.count - keep { points.append(point) }
      before = point
    }
    var out = utf16
    for point in points { out.insert(0x00AD, at: point) }  // points run backwards, so earlier offsets hold
    return String(decoding: out, as: UTF16.self)
  }

  private static func hyphenationLocale(for text: String) -> CFLocale {
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(text)
    if let language = recognizer.dominantLanguage {
      let locale = Locale(identifier: language.rawValue) as CFLocale
      if CFStringIsHyphenationAvailableForLocale(locale) { return locale }
    }
    return Locale(identifier: "en") as CFLocale
  }
}

/// Lays out one text at the narrowest width that keeps its line count, so a wrapped centred text has even lines
/// (CSS `text-wrap: balance`) instead of a full line over a stub. One line, or no width proposed: unchanged.
public struct BalancedLines: Layout {
  /// Off: the text lays out as without this layout (lets a view switch it, e.g. by alignment, keeping its identity).
  public var isEnabled: Bool

  public init(isEnabled: Bool = true) { self.isEnabled = isEnabled }

  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let text = subviews.first else { return .zero }
    guard isEnabled else { return text.sizeThatFits(proposal) }
    return Self.balanced(text, width: proposal.width).size
  }

  public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard let text = subviews.first else { return }
    guard isEnabled else { return text.place(at: bounds.origin, proposal: proposal) }
    let width = Self.balanced(text, width: proposal.width).width
    text.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
               proposal: ProposedViewSize(width: width, height: nil))
  }

  /// The width to propose to the text, and the size it then takes. Bisects between half the width (no balanced
  /// line is shorter: all lines but the last were nearly full) and the full width, to half a point.
  static func balanced(_ text: LayoutSubview, width: CGFloat?) -> (width: CGFloat?, size: CGSize) {
    let full = text.sizeThatFits(ProposedViewSize(width: width, height: nil))
    let oneLine = text.sizeThatFits(.unspecified)
    guard let width, width.isFinite, full.height > oneLine.height + 0.5 else { return (width, full) }
    var low = full.width / 2
    var high = full.width
    while high - low > 0.5 {
      let mid = (low + high) / 2
      if text.sizeThatFits(ProposedViewSize(width: mid, height: nil)).height <= full.height + 0.5 {
        high = mid
      } else {
        low = mid
      }
    }
    return (high, text.sizeThatFits(ProposedViewSize(width: high, height: nil)))
  }
}

extension View {
  /// Even lines for short centred text: card text, titles, empty and caught-up messages (`BalancedLines`).
  public func balancedLines(_ isEnabled: Bool = true) -> some View {
    BalancedLines(isEnabled: isEnabled) { self }
  }
}
