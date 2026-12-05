import SwiftUI
import UIKit

// Whole-paragraph line breaking (docs/design-system.md, "Line breaking"). `BalancedLines` can only pick a width for
// SwiftUI's greedy wrapping, which is enough for two or three lines. For a longer paragraph the narrowest width that
// keeps the line count is barely narrower than the column, and greedy wrapping at that width pushes a long word down
// early: the lines grow toward the bottom (a staircase). `EvenLines` chooses all the breaks at once (Knuth–Plass's
// minimum raggedness), measuring with TextKit's font, and draws the lines with explicit breaks.

/// Chooses a paragraph's line breaks together, for even lines.
enum EvenLines {
  enum Goal: Sendable {
    /// Every line about as long as the others, the last included (CSS `text-wrap: balance`).
    case balanced
    /// Lines but the last near the measure with an even rag, the last at least half of it (CSS `text-wrap: pretty`).
    case pretty
  }

  /// The lines `string` breaks into within `width`, each paragraph (a writer's line break) on its own. Breaks only at
  /// spaces (never inside "full-time" or "Jul 2026–Feb 2027"), never starts a line with a dash ("— SE") or with a
  /// number cut from the word before it ("Feb / 2027"), and never ends on a stub (a last line under half the widest).
  /// Balanced, a line wider than the one above (a notch) only comes where unbreakable words force it, as small as
  /// possible. Takes as few lines as greedy wrapping, or up to two more when that keeps the dash, number and stub
  /// rules. Nil when it all fits one line, or when a word is wider than `width` (left to `Text`, which
  /// hyphenates it).
  static func lines(
    _ string: String, width: CGFloat, goal: Goal, measure: (String) -> CGFloat
  ) -> [String]? {
    guard width > 0 else { return nil }
    var lines: [String] = []
    for paragraph in string.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      guard let paragraphLines = Self.paragraphLines(String(paragraph), width: width, goal: goal, measure: measure)
      else { return nil }
      lines += paragraphLines
    }
    return lines.count > 1 ? lines : nil
  }

  /// One paragraph's lines; nil when a word is wider than `width`.
  private static func paragraphLines(
    _ paragraph: String, width: CGFloat, goal: Goal, measure: (String) -> CGFloat
  ) -> [String]? {
    let pieces = Self.pieces(of: paragraph)
    let n = pieces.count
    guard n > 0 else { return [""] }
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
    guard count > 1 else { return [paragraph.trimmingCharacters(in: .whitespaces)] }
    let tries = (count...min(count + 2, n)).compactMap {
      starts(pieces, widths: widths, lines: $0, width: width, goal: goal)
    }
    // The fewest lines that keep the hard rules (notches are only costed: avoiding one with an extra line made
    // captions too tall); when none do, the cheapest, an extra line costing as much as an empty one.
    let chosen = tries.first { keepsRules($0, pieces: pieces, widths: widths, goal: goal) }
      ?? tries.min { $0.cost + extraLineCost($0, count, width) < $1.cost + extraLineCost($1, count, width) }
    guard let starts = chosen?.starts else { return nil }
    return zip(starts, starts.dropFirst() + [n]).map { pieces[$0..<$1].joined().trimmingCharacters(in: .whitespaces) }
  }

  /// The cheapest way to set the pieces on exactly `count` lines (Knuth–Plass's minimum raggedness): the piece each
  /// line starts at. best[k][j][i]: pieces 0..<j on k lines whose last line starts at piece i; the line's start is part
  /// of the state so a line's cost can depend on the line above it (the shape).
  private static func starts(
    _ pieces: [String], widths: [[CGFloat?]], lines count: Int, width: CGFloat, goal: Goal
  ) -> (starts: [Int], cost: CGFloat)? {
    let n = pieces.count
    let infinity = CGFloat.greatestFiniteMagnitude
    var best = Array(repeating: Array(repeating: Array(repeating: infinity, count: n + 1), count: n + 1),
                     count: count + 1)
    var from = best.map { $0.map { $0.map { _ in -1 } } }
    for j in 1...n {
      if let w = widths[0][j] { best[1][j][0] = cost(w, above: nil, width: width, isLast: j == n, goal: goal) }
    }
    for k in stride(from: 2, through: count, by: 1) {
      for i in 1..<n {
        let start = breaksStartRule(before: i, in: pieces) ? broken(width) : 0
        for h in 0..<i where best[k - 1][i][h] < infinity {
          let above = widths[h][i]
          for j in (i + 1)...n {
            guard let w = widths[i][j] else { break }
            let total = best[k - 1][i][h] + start + cost(w, above: above, width: width, isLast: j == n, goal: goal)
            if total < best[k][j][i] {
              best[k][j][i] = total
              from[k][j][i] = h
            }
          }
        }
      }
    }
    guard var i = best[count][n].indices.min(by: { best[count][n][$0] < best[count][n][$1] }),
          best[count][n][i] < infinity
    else { return nil }
    let total = best[count][n][i]
    var starts: [Int] = []
    var end = n
    for k in stride(from: count, to: 0, by: -1) {
      starts.insert(i, at: 0)
      let above = from[k][end][i]
      end = i
      i = above
    }
    return (starts, total)
  }

  /// A dash or a cut number at a line's start costs more than any layout without one.
  private static func broken(_ width: CGFloat) -> CGFloat { 1000 * width * width }

  private static func extraLineCost(_ layout: (starts: [Int], cost: CGFloat), _ count: Int, _ width: CGFloat) -> CGFloat {
    CGFloat(layout.starts.count - count) * width * width
  }

  /// No line starts with a dash or a cut number and, balanced, the last line is at least half the widest (pretty only
  /// costs a stub: an extra line would push the hint down).
  private static func keepsRules(
    _ layout: (starts: [Int], cost: CGFloat), pieces: [String], widths: [[CGFloat?]], goal: Goal
  ) -> Bool {
    let starts = layout.starts
    if starts.dropFirst().contains(where: { breaksStartRule(before: $0, in: pieces) }) { return false }
    let lineWidths = zip(starts, starts.dropFirst() + [pieces.count]).compactMap { widths[$0][$1] }
    guard goal == .balanced, let last = lineWidths.last, let widest = lineWidths.max() else { return true }
    return last >= 0.5 * widest
  }

  /// A line's cost. Balanced: every line near the measure (with a fixed count, that evens them), a line wider than the
  /// one above it (a notch) costing far more, so a notch stays as small as the words allow, and a last line under half
  /// the measure too. Pretty: lines but the last near the measure, the last at least half of it: a stub costs 100× the
  /// shortfall squared, so a looser rag above wins over a stub (spec 042: "and cluster settings." under two full lines).
  private static func cost(_ w: CGFloat, above: CGFloat?, width: CGFloat, isLast: Bool, goal: Goal) -> CGFloat {
    let short = isLast ? pow(max(0, 0.5 * width - w), 2) : 0
    switch goal {
    case .balanced:
      let growth = above.map { max(0, w - $0) } ?? 0
      return pow(width - w, 2) + 100 * pow(growth, 2) + 4 * short
    case .pretty:
      return isLast ? 100 * short : pow(width - w, 2)
    }
  }

  /// A line starting with a number cut from the word before it ("Feb / 2027", "Jun / 2026") or with a dash ("— SE").
  private static func breaksStartRule(before i: Int, in pieces: [String]) -> Bool {
    let first = pieces[i].first
    let startsWithNumber = first?.isNumber ?? false
    let afterWord = pieces[i - 1].trimmingCharacters(in: .whitespaces).last?.isLetter ?? false
    return (startsWithNumber && afterWord) || first == "\u{2014}" || first == "\u{2013}"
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
/// it. Centred lines are balanced, leading ones pretty (an even rag, no stub); either way the block of lines (its
/// widest line) is centred in the width.
public struct EvenText: View {
  let string: String
  let font: CardFont
  let alignment: TextAlignment
  @Environment(\.cardStyle) private var cardStyle
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var width: CGFloat?

  public init(_ string: String, font: CardFont, alignment: TextAlignment) {
    self.string = string
    self.font = font
    self.alignment = alignment
  }

  /// A point spare per line: SwiftUI and TextKit round differently, and a line a hair too wide would wrap again.
  static let slack: CGFloat = 2

  public var body: some View {
    let size = min(dynamicTypeSize, .accessibility2)
    let goal: EvenLines.Goal = alignment == .center ? .balanced : .pretty
    let lines = width.flatMap { width in
      EvenLines.lines(string, width: width - Self.slack, goal: goal) {
        font.width(of: $0, size: size, style: cardStyle)
      }
    }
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
    .frame(maxWidth: .infinity, alignment: .center)
    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
  }
}

