import APIClient
import CoreGraphics
import DesignSystem
import Testing

@testable import StudyFeature

/// Spec 061 N1, N12: every map card's block (title box, 24, map, 24, answer box) is centred in the stage, at least 20
/// under the stage's top, the map what the stage leaves, between 240 (AC 7) and 520.
struct MapCardStageTests {
  /// An iPhone 17 Pro's stage as laid out (y 122–766: 16 under the top bar, 16 over the action row), and its boxes at
  /// the default text size, as the UI tests measure them: the title box the name row (40.67), 16 and the 44 pt roundel
  /// row (N10); the answer box one subheadline result line.
  static let stage: CGFloat = 644
  static let (title, answer): (CGFloat, CGFloat) = (100 + 2.0 / 3, 20)

  /// N12 (amended), AC 14: on an iPhone 17 Pro the map takes the stage under 20 of headroom, 455.3 ± 2 tall: title
  /// box 142–242.67, map frame 266.67–722, answer box 746–766 in screen y (stage at 122).
  @Test func theMapTakesTheStageOnThe17Pro() {
    let block = MapCardStage.block(stage: Self.stage, title: Self.title, answer: Self.answer)
    #expect(abs(block.map - 455.3) <= 2)
    #expect(block.top == 20)
    #expect(abs(122 + block.top + Self.title + 24 - (266 + 2.0 / 3)) < 1e-9)
    #expect(abs(block.top + Self.title + 24 + block.map + 24 + Self.answer - Self.stage) < 1e-9)
  }

  /// N12: a hypothetical tall stage (taller than any iPhone's) caps the map at 520 and centres the block.
  @Test func aTallStageCapsTheMap() {
    let block = MapCardStage.block(stage: 800, title: Self.title, answer: Self.answer)
    #expect(block.map == Theme.Station.mapCardHeight)
    let height = Self.title + 24 + block.map + 24 + Self.answer
    #expect(abs(block.top + height / 2 - 800 / 2) < 1e-9)
  }

  @Test func aShortStageShrinksTheMapToKeepBothBoxesWhole() {
    let block = MapCardStage.block(stage: 480, title: 100, answer: 50)
    #expect(block.map == 262)
    #expect(block.top == Theme.Station.placeTitleHeadroom)
  }

  /// AC 7: with room for a 240 map but not for the headroom too (room 250), the headroom gives way: the block ends at
  /// the stage's bottom instead of overflowing it.
  @Test func aShortStageGivesUpHeadroomBeforeOverflowing() {
    let block = MapCardStage.block(stage: 100 + 50 + 48 + 250, title: 100, answer: 50)
    #expect(block.map == Theme.Station.mapCardMinHeight)
    #expect(block.top == 10)
  }

  /// Over third-of-a-point stages and boxes: whenever 240 fits, the block is whole inside the stage, at least 20 under
  /// its top when the headroom fits too, and centred unless that would put it closer.
  @Test func everyFittingStageCentresTheBlock() {
    let headroom = Theme.Station.placeTitleHeadroom
    for step in 0...960 {
      let stage = 400 + CGFloat(step) / 3
      for title in [60 + 1.0 / 3, 89, 95 + 2.0 / 3, 120 + 1.0 / 3] {
        for answer in [20, 20 + 1.0 / 3, 46 + 2.0 / 3] {
          let room = stage - title - answer - 48
          guard room >= Theme.Station.mapCardMinHeight else { continue }
          let block = MapCardStage.block(stage: stage, title: title, answer: answer)
          let height = title + 48 + block.map + answer
          #expect(block.map >= Theme.Station.mapCardMinHeight && block.map <= Theme.Station.mapCardHeight)
          #expect(block.top >= min(headroom, stage - height), "\(stage), \(title), \(answer)")
          #expect(block.top + height <= stage + 1e-9, "\(stage), \(title), \(answer)")
          if (stage - height) / 2 >= headroom {
            #expect(abs(block.top + height / 2 - stage / 2) < 1e-9, "\(stage), \(title), \(answer)")
          }
        }
      }
    }
  }

  /// N14, AC 14: a "?" card's fallback square is pinned to the band's top, so its title stays put when the network
  /// map (the whole band) replaces it; the lines-map square sits at the band's bottom, the title hugging it.
  @Test func aStationCardsFallbackSquareKeepsTheTitleWhereTheNetworkMapPutsIt() {
    let block = MapCardStage.block(stage: Self.stage, title: Self.title, answer: Self.answer)
    let square: CGFloat = 402
    let fallback = MapCardStage.mapOffset(band: block.map, map: square, pinnedTop: true)
    let network = MapCardStage.mapOffset(band: block.map, map: block.map, pinnedTop: true)
    #expect(fallback == network)
    #expect(MapCardStage.mapOffset(band: block.map, map: square, pinnedTop: false) == block.map - square)
  }

  @Test func underTheMinimumTheBlockStartsAtTheTop() {
    let block = MapCardStage.block(stage: 400, title: 100, answer: 50)
    #expect(block.map == Theme.Station.mapCardMinHeight)
    #expect(block.top == Theme.Spacing.m)
  }

  /// AC 12: a card has badges on both faces or on neither, so nothing moves on reveal: place and lines-map cards have
  /// them, hidden-station and location cards don't (AC 11). `mapCardHasBadges` takes the card alone, not its face.
  @MainActor @Test func badgesBelongToTheCardNotTheFace() {
    #expect([Card].placeFixtures.allSatisfy(StudyCardView.mapCardHasBadges))
    #expect(!([Card].geoFixtures.contains(where: StudyCardView.mapCardHasBadges)))
    for card in [Card].stationMapFixtures {
      #expect(StudyCardView.mapCardHasBadges(card) == (card.transit?.map?.ask == .lines), "\(card.id)")
    }
    #expect([Card].stationMapFixtures.contains { $0.transit?.map?.ask == .lines })
    #expect([Card].stationMapFixtures.contains { $0.transit?.map?.ask == .station })
  }
}
