import CoreGraphics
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

  @Test func leavesTheWritersLineBreaksToText() {
    #expect(EvenLines.lines("Solutions Engineer, Field Engineering EMEA\nLyon office", width: 20, goal: .pretty,
                            measure: measure) == nil)
  }

  @Test func leavesOneLineAndOverlongWordsToText() {
    #expect(EvenLines.lines("Ada Example", width: 40, goal: .pretty, measure: measure) == nil)
    #expect(EvenLines.lines("Donaudampfschifffahrtsgesellschaft ist", width: 20, goal: .pretty, measure: measure) == nil)
  }
}
