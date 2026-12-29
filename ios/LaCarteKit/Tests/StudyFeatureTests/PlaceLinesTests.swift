import APIClient
import Testing

@testable import StudyFeature

/// Spec 064 AC 9: a hidden place card names one line and only whether there are others.
struct PlaceLinesTests {
  let lines = ["1", "4", "7", "11", "14"].map { TransitLine(line: $0, color: "#000000", textColor: "#FFFFFF") }

  @Test func oneLineShowsTheRoundelOnlyOnBothFaces() {
    let one = Array(lines.prefix(1))
    #expect(PlaceLines(one, revealed: false) == PlaceLines(one, revealed: true))
    #expect(PlaceLines(one, revealed: false).shown == one)
    #expect(!PlaceLines(one, revealed: false).more)
  }

  @Test func twoLinesHideTheSameWayAsFive() {
    let two = Array(lines.prefix(2))
    #expect(PlaceLines(two, revealed: false) == PlaceLines(lines, revealed: false))
    #expect(PlaceLines(lines, revealed: false).shown.map(\.line) == ["1"])
    #expect(PlaceLines(lines, revealed: false).more)
  }

  @Test func revealedShowsEveryLineInOrderAndNoMark() {
    #expect(PlaceLines(Array(lines.prefix(2)), revealed: true).shown.map(\.line) == ["1", "4"])
    #expect(PlaceLines(lines, revealed: true).shown.map(\.line) == ["1", "4", "7", "11", "14"])
    #expect(!PlaceLines(lines, revealed: true).more)
  }
}
