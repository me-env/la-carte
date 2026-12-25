import CoreGraphics
import DesignSystem
import Testing

@testable import StudyFeature

/// Spec 061: every map card's map has one frame and one centre (AC 1), the title and answer hang their gaps away from
/// it (AC 2, 3), and a short stage keeps the whole map, at least 240 tall (AC 7).
struct MapCardStageTests {
  /// An iPhone 17 Pro's stage, between the top bar and the action row.
  static let stage: CGFloat = 689

  @Test func theMapIs340TallAndCentredLiftedWhateverTheSlotsHold() {
    let slots: [(title: CGFloat, answer: CGFloat)] = [(0, 61), (113, 46), (113, 0), (61, 46), (0, 0)]
    for (title, answer) in slots {
      let frame = MapCardStage.mapFrame(stage: Self.stage, title: title, answer: answer)
      #expect(frame.height == 340, "\(title), \(answer)")
      #expect(frame.top + frame.height / 2 == Self.stage / 2 - Theme.Station.placeOpticalLift, "\(title), \(answer)")
    }
  }

  @Test func aSlotIsItsContentAndItsGapOrNothing() {
    #expect(MapCardStage.slot(0, gap: Theme.Station.placeMapGap) == 0)
    #expect(MapCardStage.slot(36, gap: Theme.Station.placeMapGap) == 60)
  }

  @Test func aShortStageShrinksTheMapToKeepBothSlotsWhole() {
    let frame = MapCardStage.mapFrame(stage: 480, title: 100, answer: 50)
    #expect(frame.height == 264)
    #expect(frame.top == 100)
    #expect(480 - frame.top - frame.height >= 50)
  }

  @Test func underTheMinimumTheStageStacksFromTheTop() {
    let frame = MapCardStage.mapFrame(stage: 400, title: 100, answer: 50)
    #expect(frame.height == Theme.Station.mapCardMinHeight)
    #expect(frame.top == Theme.Spacing.m + 100)
  }
}
