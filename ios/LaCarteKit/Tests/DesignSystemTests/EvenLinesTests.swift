import CoreGraphics
import SwiftUI
import Testing

@testable import DesignSystem

/// `EvenLines` (docs/design-system.md, "Line breaking"), measured in characters so the expectations are exact.
struct EvenLinesTests {
  let measure: (String) -> CGFloat = { CGFloat($0.count) }
  /// A greedy wrap at 40 leaves "Jun 2026." alone under four full lines.
  let text = "Solutions Engineer, Field Engineering EMEA, Lyon. — SE staffed full-time on the Harbor Freight "
    + "Assistant project (Jul 2026–Feb 2027); joined Acme in Jun 2026."

  @Test func prettyKeepsTheLineCountAndLiftsTheStub() throws {
    let lines = try #require(EvenLines.lines(text, width: 40, goal: .pretty, measure: measure))
    #expect(lines.joined().filter { !$0.isWhitespace } == text.filter { !$0.isWhitespace })
    #expect(lines.count == 5)
    #expect(lines.allSatisfy { $0.count <= 40 })
    #expect(try #require(lines.last).count >= 14)  // greedy wrapping left 9 ("Jun 2026.")
  }

  @Test func balancedEvensEveryLine() throws {
    let lines = try #require(EvenLines.lines(text, width: 40, goal: .balanced, measure: measure))
    #expect(lines.count == 5)
    let widths = lines.map { $0.count }
    #expect(try #require(widths.max()) - (try #require(widths.min())) <= 14)
  }

  @Test func breaksOnlyAtBreakingSpaces() {
    #expect(EvenLines.pieces(of: "full-time (Jul 2026–Feb 2027)") == ["full-time ", "(Jul ", "2026–Feb ", "2027)"])
    #expect(EvenLines.pieces(of: "Lyon. — SE") == ["Lyon. ", "— ", "SE"])
    #expect(EvenLines.pieces(of: "330\u{00A0}m tall") == ["330\u{00A0}m ", "tall"])
  }

  @Test func balancedNeverGrowsDownward() throws {
    let lines = try #require(EvenLines.lines(text, width: 34, goal: .balanced, measure: measure))
    let widths = lines.map { $0.count }
    // A line may outgrow the one above by a hair (15 % of the measure) to keep a date range whole.
    for (above, line) in zip(widths, widths.dropFirst()) { #expect(line <= above + 5, "\(lines)") }
    #expect(try #require(widths.last) < (try #require(widths.max())), "\(lines)")
    #expect(!lines.contains { $0.first?.isNumber == true }, "\(lines)")  // no "Feb / 2027"
    #expect(!lines.contains { $0.hasPrefix("\u{2014}") }, "\(lines)")  // no "— SE"
  }

  @Test func breaksEachParagraphOnItsOwn() throws {
    let text = "Head baker at the corner bakery since 2019.\nRuns the Saturday bread class for kids and the Sunday market "
      + "stall by the river."
    let lines = try #require(EvenLines.lines(text, width: 30, goal: .pretty, measure: measure))
    #expect(lines.contains { $0.hasSuffix("since 2019.") }, "\(lines)")
    #expect(lines.joined(separator: " ").filter { !$0.isWhitespace } == text.filter { !$0.isWhitespace })
    // Greedy wrapping left "river." (6) alone; the paragraph's last line is at least half the measure.
    #expect(try #require(lines.last).count >= 15, "\(lines)")
    #expect(EvenLines.lines("Ada\nLovelace", width: 20, goal: .pretty, measure: measure) == ["Ada", "Lovelace"])
  }

  /// The real captions at the caption width (288 pt), system and typewriter (with its heavier first letter): no stub,
  /// no dash or cut number at a line's start, and any notch (a line wider than the one above) small.
  @Test(arguments: [CardStyle.standard, CardStyle(typeface: .americanTypewriter, firstLetter: true)])
  func captionIsEven(style: CardStyle) throws {
    let measure = { CardFont.body.width(of: $0, size: .large, style: style) }
    for caption in ["Runs the Saturday bread class for kids and the Sunday market stall by the river.", text] {
      let lines = try #require(EvenLines.lines(caption, width: 288, goal: .balanced, measure: measure))
      let widths = lines.map(measure)
      let widest = try #require(widths.max())
      #expect(try #require(widths.last) >= 0.5 * widest, "\(widths)")
      #expect(!lines.contains { $0.first?.isNumber == true || $0.hasPrefix("\u{2014}") }, "\(lines)")
      for (above, line) in zip(widths, widths.dropFirst()) { #expect(line <= above + 0.15 * 288, "\(widths)") }
    }
  }

  /// A dash or a cut number is never at a line's start, even when that costs a line or a notch, in either face.
  @Test(arguments: [CardStyle.standard, CardStyle(typeface: .americanTypewriter, firstLetter: true)])
  func noDashOrCutNumberAtALineStart(style: CardStyle) throws {
    for (font, width, goal) in [(CardFont.body, CGFloat(288), EvenLines.Goal.balanced),
                                (CardFont.cardFaceSmall, 358, .pretty)] {
      let lines = try #require(EvenLines.lines(text, width: width, goal: goal) {
        font.width(of: $0, size: .large, style: style)
      })
      #expect(!lines.contains { $0.first?.isNumber == true || $0.hasPrefix("\u{2014}") }, "\(lines)")
    }
  }

  /// Spec 042 AC 1 and 6: a long answer ends on a line at least half its widest, in the iPhone 17 Pro column (370 pt
  /// less `EvenText.slack`) and at layout D's width (the render's "Which internal tool…" question draws 352 pt wide,
  /// less the slack). Back B: at a cost of 4, "and cluster settings." (44 %) beat a looser rag above; description P is
  /// the revealed description on a person card with no photo.
  @Test(arguments: [CGFloat(368), 350])
  func prettyNeverEndsOnAStub(width: CGFloat) throws {
    let measure = { CardFont.body.width(of: $0, size: .large, style: .standard) }
    let back = "The shared configuration repository and build system that owns service routes, releases, and cluster "
      + "settings."
    let description = "PRX (radio side). Head of audio/video distribution projects, North Radio group. Main scoping "
      + "contact: ingest workflow, SFTP drop to the partner portal; entry point for the named radio tech contact "
      + "(compliance referent still TBD)."
    for (answer, count) in [(back, 3), (description, 6)] {
      let lines = try #require(EvenLines.lines(answer, width: width, goal: .pretty, measure: measure))
      let widths = lines.map(measure)
      #expect(lines.count == count, "\(lines)")
      #expect(try #require(widths.last) >= 0.5 * (try #require(widths.max())), "\(lines)")
    }
  }

  @Test func leavesOneLineAndOverlongWordsToText() {
    #expect(EvenLines.lines("Ada Example", width: 40, goal: .pretty, measure: measure) == nil)
    #expect(EvenLines.lines("Donaudampfschifffahrtsgesellschaft ist", width: 20, goal: .pretty, measure: measure) == nil)
  }
}
