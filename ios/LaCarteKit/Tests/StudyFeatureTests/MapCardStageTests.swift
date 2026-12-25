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

  /// Code review on 8029391: the centred top equals `slot` up to rounding here; it must still centre.
  @Test func aFractionalShrinkStillCentres() {
    let (stage, title, answer) = (482 + 1.0 / 3, 95.667, 87.333)
    let frame = MapCardStage.mapFrame(stage: stage, title: title, answer: answer)
    #expect(abs(frame.top + frame.height / 2 - (stage / 2 - Theme.Station.placeOpticalLift)) < 1e-9)
  }

  /// Over third-of-a-point stages and slots: whenever 240 fits, the map is centred and both slots are whole.
  @Test func everyFittingStageCentresTheMap() {
    let lift = Theme.Station.placeOpticalLift
    for step in 0...960 {
      let stage = 400 + CGFloat(step) / 3
      for title in [0, 60 + 1.0 / 3, 95 + 2.0 / 3, 120 + 1.0 / 3] {
        for answer in [0, 46 + 2.0 / 3, 87 + 1.0 / 3] {
          let slot = max(title, answer)
          guard stage - 2 * slot - 2 * lift >= Theme.Station.mapCardMinHeight else { continue }
          let frame = MapCardStage.mapFrame(stage: stage, title: title, answer: answer)
          #expect(abs(frame.top + frame.height / 2 - (stage / 2 - lift)) < 1e-9, "\(stage), \(title), \(answer)")
          #expect(frame.top >= title - 1e-9 && stage - frame.top - frame.height >= answer - 1e-9)
        }
      }
    }
  }

  @Test func underTheMinimumTheStageStacksFromTheTop() {
    let frame = MapCardStage.mapFrame(stage: 400, title: 100, answer: 50)
    #expect(frame.height == Theme.Station.mapCardMinHeight)
    #expect(frame.top == Theme.Spacing.m + 100)
  }
}
