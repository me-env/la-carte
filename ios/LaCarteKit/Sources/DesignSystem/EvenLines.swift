import SwiftUI
import UIKit

// Whole-paragraph line breaking (docs/design-system.md, "Line breaking"). `BalancedLines` can only pick a width for
// SwiftUI's greedy wrapping, which is enough for two or three lines. For a longer paragraph the narrowest width that
// keeps the line count is barely narrower than the column, and greedy wrapping at that width pushes a long word down
// early: the lines grow toward the bottom (a staircase). `EvenLines` chooses all the breaks at once (Knuth–Plass's
// minimum raggedness), measuring with TextKit's font, and draws the lines with explicit breaks.

/// Chooses a paragraph's line breaks together, for even lines.
public enum EvenLines {
  public enum Goal: Sendable {
    /// Every line about as long as the others, the last included (CSS `text-wrap: balance`).
    case balanced
    /// Lines but the last near the measure with an even rag, the last at least half of it (CSS `text-wrap: pretty`).
    case pretty
  }

  /// The lines `string` breaks into within `width`, with as few lines as greedy wrapping takes. Breaks only at
  /// spaces (never inside "full-time" or "Jul 2026–Feb 2027"), and avoids putting a number at a line's start away
  /// from the word before it ("Feb / 2027"). Nil when it fits one line, or when a word is wider than `width` (left to
  /// `Text`, which hyphenates it).
  public static func lines(
    _ string: String, width: CGFloat, goal: Goal, measure: (String) -> CGFloat
  ) -> [String]? {
    let pieces = Self.pieces(of: string)
    let n = pieces.count
    guard n > 1, width > 0 else { return nil }
    // widths[i][j]: the line of pieces i..<j, without its trailing space; nil once it overflows.
    var widths: [[CGFloat?]] = Array(repeating: Array(repeating: nil, count: n + 1), count: n)
    for i in 0..<n {
      var line = ""
      for j in (i + 1)...n {
        line += pieces[j - 1]
        let w = measure(line.trimmingCharacters(in: .whitespaces))
        guard w <= width else { break }
        widths[i][j] = w
      }
      if widths[i][i + 1] == nil { return nil }
    }
    // Greedy line count: the fewest lines possible.
    var count = 0
    var start = 0
    while start < n {
      var end = start + 1
      while end < n, widths[start][end + 1] != nil { end += 1 }
      start = end
      count += 1
    }
    guard count > 1 else { return nil }

    // best[k][j][i]: the cheapest way to set pieces 0..<j on k lines whose last line starts at piece i. The last
    // line's start is part of the state so a line's cost can depend on the line above it (the shape).
    let infinity = CGFloat.greatestFiniteMagnitude
    var best = Array(repeating: Array(repeating: Array(repeating: infinity, count: n + 1), count: n + 1),
                     count: count + 1)
    var from = best.map { $0.map { $0.map { _ in -1 } } }
    for j in 1...n {
      if let w = widths[0][j] { best[1][j][0] = cost(w, above: nil, width: width, isLast: j == n, goal: goal) }
    }
    if count > 1 {
      for k in 2...count {
        for i in 1..<n {
          let penalty = breakPenalty(before: i, in: pieces, width: width)
          for h in 0..<i where best[k - 1][i][h] < infinity {
            let above = widths[h][i]
            for j in (i + 1)...n {
              guard let w = widths[i][j] else { break }
              let total = best[k - 1][i][h] + penalty + cost(w, above: above, width: width, isLast: j == n, goal: goal)
              if total < best[k][j][i] {
                best[k][j][i] = total
                from[k][j][i] = h
              }
            }
          }
        }
      }
    }
    guard var i = best[count][n].indices.min(by: { best[count][n][$0] < best[count][n][$1] }),
          best[count][n][i] < infinity
    else { return nil }
    var lines: [String] = []
    var end = n
    for k in stride(from: count, to: 0, by: -1) {
      lines.insert(pieces[i..<end].joined().trimmingCharacters(in: .whitespaces), at: 0)
      let above = from[k][end][i]
      end = i
      i = above
    }
    return lines
  }

  /// A line's cost. Balanced: every line near the measure (with a fixed count, that evens them), and no line wider
  /// than the one above it (no staircase, no notch, the last never the widest). Pretty: lines but the last near the
  /// measure, the last at least half of it.
  private static func cost(_ w: CGFloat, above: CGFloat?, width: CGFloat, isLast: Bool, goal: Goal) -> CGFloat {
    switch goal {
    case .balanced:
      let growth = above.map { max(0, w - $0) } ?? 0
      return pow(width - w, 2) + 2 * pow(growth, 2)
    case .pretty:
      return isLast ? pow(max(0, 0.5 * width - w), 2) * 4 : pow(width - w, 2)
    }
  }

  /// Starting a line with a number cut from the word before it ("Feb / 2027", "Jun / 2026") or with a dash ("— SE")
  /// costs as much as a line far off the measure.
  private static func breakPenalty(before i: Int, in pieces: [String], width: CGFloat) -> CGFloat {
    let first = pieces[i].first
    let startsWithNumber = first?.isNumber ?? false
    let afterWord = pieces[i - 1].trimmingCharacters(in: .whitespaces).last?.isLetter ?? false
    let startsWithDash = first == "\u{2014}" || first == "\u{2013}"
    return (startsWithNumber && afterWord) || startsWithDash ? pow(0.25 * width, 2) : 0
  }

  /// The text cut after each run of breaking spaces (a no-break space U+00A0 or U+202F holds its words together).
  static func pieces(of string: String) -> [String] {
    var pieces: [String] = []
    var current = ""
    let characters = Array(string)
    func breaks(_ character: Character) -> Bool {
      character.isWhitespace && character != "\u{00A0}" && character != "\u{202F}"
    }
    for (index, character) in characters.enumerated() {
      current.append(character)
      let next = index + 1 < characters.count ? characters[index + 1] : nil
      if breaks(character), let next, !breaks(next) {
        pieces.append(current)
        current = ""
      }
    }
    if !current.isEmpty { pieces.append(current) }
    return pieces
  }
}

extension CardFont {
  /// A line's width as drawn in this font at a text size, heavier first letters included (spec 041).
  func width(of line: String, size: DynamicTypeSize, style cardStyle: CardStyle) -> CGFloat {
    let attributed = NSMutableAttributedString()
    let segments = cardStyle.firstLetter && cardStyle.typeface == .system
      ? CardText.accentSegments(line) : [CardText.Segment(text: line, accent: false)]
    for segment in segments {
      let font = uiFont(size, style: cardStyle, accented: segment.accent)
      attributed.append(NSAttributedString(string: segment.text, attributes: [.font: font]))
    }
    return attributed.boundingRect(
      with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin], context: nil
    ).width.rounded(.up)
  }
}

/// Card text whose lines are chosen together (`EvenLines`): fills the width it is offered and lays its lines out in
/// it. `alignment` aligns the lines with each other; `centredBlock` centres the block of lines (its widest line) in
/// the width, otherwise the block sits on the alignment's edge.
public struct EvenText: View {
  let string: String
  let font: CardFont
  let goal: EvenLines.Goal
  let alignment: TextAlignment
  let centredBlock: Bool
  @Environment(\.cardStyle) private var cardStyle
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var width: CGFloat?

  public init(
    _ string: String, font: CardFont, goal: EvenLines.Goal, alignment: TextAlignment, centredBlock: Bool
  ) {
    self.string = string
    self.font = font
    self.goal = goal
    self.alignment = alignment
    self.centredBlock = centredBlock
  }

  /// A point spare per line: SwiftUI and TextKit round differently, and a line a hair too wide would wrap again.
  static let slack: CGFloat = 2

  public var body: some View {
    let size = min(dynamicTypeSize, .accessibility2)
    let lines = width.flatMap { width in
      EvenLines.lines(string, width: width - Self.slack, goal: goal) {
        font.width(of: $0, size: size, style: cardStyle)
      }
    }
    let blockEdge: HorizontalAlignment = centredBlock ? .center : alignment.horizontalEdge
    return Group {
      if let lines {
        font.text(lines.joined(separator: "\n"), style: cardStyle)
          .fixedSize(horizontal: true, vertical: true)
          .accessibilityLabel(Text(verbatim: string))
      } else {
        font.text(string, style: cardStyle).balancedLines(alignment == .center)
      }
    }
    .lineSpacing(font.lineSpacing(cardStyle))
    .multilineTextAlignment(alignment)
    .frame(maxWidth: .infinity, alignment: Alignment(horizontal: blockEdge, vertical: .center))
    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
  }
}

extension TextAlignment {
  fileprivate var horizontalEdge: HorizontalAlignment {
    switch self {
    case .leading: .leading
    case .center: .center
    case .trailing: .trailing
    }
  }
}
