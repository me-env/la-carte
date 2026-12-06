import APIClient
import Foundation
import Testing

@testable import DesignSystem

/// Spec 049 AC 22–24: the map's layout, on the API's snapshots (Châtelet map and lines, La Défense, Grands Boulevards).
@MainActor
struct StationMapLayoutTests {
  typealias Layout = StationMap.Layout

  nonisolated static let maps = [Card].stationMapFixtures.compactMap(\.transit?.map)
  var chatelet: TransitMap { Self.maps[0] }
  var chateletLines: TransitMap { Self.maps[1] }
  var laDefense: TransitMap { Self.maps[2] }
  var grandsBoulevards: TransitMap { Self.maps[3] }

  static func layout(_ map: TransitMap) -> Layout { Layout(map, measure: .system(.large)) }

  // MARK: AC 24

  @Test(arguments: maps.indices)
  func placementIsDeterministic(_ index: Int) {
    #expect(Self.layout(Self.maps[index]) == Self.layout(Self.maps[index]))
  }

  @Test(arguments: maps.indices)
  func noTwoLabelsRoundelsOrTheCreditComeWithin4Points(_ index: Int) {
    let layout = Self.layout(Self.maps[index])
    let boxes = [layout.credit] + layout.roundels.map(\.rect) + layout.labels.map(\.rect)
    for i in boxes.indices {
      #expect(Layout.frame.contains(boxes[i]), "\(boxes[i]) leaves the square")
      for j in boxes.indices where j > i {
        #expect(!boxes[i].insetBy(dx: -1.99, dy: -1.99).intersects(boxes[j].insetBy(dx: -1.99, dy: -1.99)), "\(i) \(j)")
      }
    }
  }

  @Test(arguments: maps.indices)
  func aNeighbourLabelCoversNoOtherDotAndIsNearestItsOwn(_ index: Int) throws {
    let layout = Self.layout(Self.maps[index])
    for label in layout.labels where !label.isPlace {
      let own = try #require(layout.dots.first { $0.station == label.station })
      let mine = Layout.distance(own.center, label.rect)
      for dot in layout.dots where dot.station != label.station {
        #expect(!dot.rect.insetBy(dx: -3.99, dy: -3.99).intersects(label.rect), "\(label.text) on dot \(dot.station)")
        #expect(Layout.distance(dot.center, label.rect) > mine + 4, "\(label.text) nearer dot \(dot.station)")
      }
    }
  }

  @Test(arguments: maps.indices)
  func onlyNeighboursAndAtMostThreePlacesAreLabelled(_ index: Int) {
    let map = Self.maps[index]
    let layout = Self.layout(map)
    let neighbours = Set(map.stations.dropFirst().compactMap(\.name))
    #expect(layout.labels.filter { !$0.isPlace }.allSatisfy { neighbours.contains($0.text) })
    #expect(!layout.labels.contains { $0.text == map.stations[0].name })
    let places = layout.labels.filter(\.isPlace)
    #expect(places.count <= Theme.Station.mapPlaceLimit)
    #expect(places.allSatisfy { place in map.base.places.contains { $0.name.uppercased() == place.text } })
  }

  @Test func neighboursArePlacedNearestTheTargetFirstAndADroppedOneStaysInTheAccessibilityLabel() {
    let layout = Self.layout(chatelet)
    #expect(layout.labels.filter { !$0.isPlace }.count >= 5)
    let order = layout.labels.compactMap(\.station)
    #expect(order == order.sorted { hypot(chatelet.stations[$0].x, chatelet.stations[$0].y) < hypot(chatelet.stations[$1].x, chatelet.stations[$1].y) })
    let spoken = StationMap.accessibilityLabel(chatelet, revealed: false)
    for name in chatelet.stations.dropFirst().compactMap(\.name) {
      #expect(spoken.contains(name), "\(name) missing from the accessibility label")
    }
  }

  @Test func everyLineGetsOneRoundelInsideTheSquare() {
    let layout = Self.layout(laDefense)
    #expect(layout.roundels.map(\.line.line) == ["1"])
    #expect(Set(Self.layout(chatelet).roundels.map(\.line.line)).isSubset(of: chatelet.lines.map(\.line)))
  }

  // MARK: AC 23

  @Test func aSharedEdgeDrawsItsLinesSideBySideCentredOnItsTrack() throws {
    let layout = Self.layout(grandsBoulevards)
    let edge = try #require(grandsBoulevards.edges.firstIndex { $0.a == 0 && $0.b == 1 })
    #expect(grandsBoulevards.edges[edge].lines == ["8", "9"])
    let strokes = layout.strokes.filter { $0.edge == edge }
    #expect(strokes.map(\.line.line) == ["8", "9"])
    #expect(strokes.allSatisfy { $0.isShared })
    let track = Layout.track(grandsBoulevards.edges[edge], grandsBoulevards.stations)
    for (k, point) in track.enumerated() {
      let a = strokes[0].points[k], b = strokes[1].points[k]
      #expect(abs((a.x + b.x) / 2 - point.x) < 0.001 && abs((a.y + b.y) / 2 - point.y) < 0.001)
      #expect(abs(hypot(a.x - b.x, a.y - b.y) - Theme.Station.mapStroke) < 0.001)
    }
    #expect(layout.strokes.filter { !$0.isShared }.allSatisfy { stroke in grandsBoulevards.edges[stroke.edge].lines.count == 1 })
  }

  @Test func anEdgeToAStationOutsideRunsPastTheSquare() throws {
    let edge = try #require(laDefense.edges.first { !laDefense.stations[$0.a].inside || !laDefense.stations[$0.b].inside })
    let track = Layout.track(edge, laDefense.stations)
    #expect(track.contains { !CGRect(x: 0, y: 0, width: Layout.side, height: Layout.side).contains($0) })
  }

  // MARK: AC 22

  @Test func aLinesCardDrawsEveryDotAlikeAndRecedesOnlyDotsOffItsLines() {
    let layout = Self.layout(chateletLines)
    #expect(layout.dots[0].ring == .target)
    #expect(layout.dots.dropFirst().allSatisfy { $0.ring == .neutral && $0.diameter == Theme.Station.mapDot })
    let onLines = Set(chateletLines.edges.flatMap { [$0.a, $0.b] })
    #expect(layout.dots.dropFirst().allSatisfy { $0.isOnLine == onLines.contains($0.station) })
    #expect(layout.dots.contains { !$0.isOnLine })
    // Roundels are placed for the hidden lines too, so the revealed face adds them without moving anything.
    #expect(layout.roundels.count == chateletLines.lines.count)
  }

  @Test func bothAsksOfAStationShareItsDotsAndLabelledNames() {
    let station = Self.layout(chatelet), lines = Self.layout(chateletLines)
    #expect(station.dots.map(\.center) == lines.dots.map(\.center))
    #expect(Set(station.labels.map(\.text)).union(lines.labels.map(\.text)).isSubset(
      of: chatelet.stations.compactMap(\.name) + chatelet.base.places.map { $0.name.uppercased() }
    ))
  }

  @Test func aStationCardRingsInterchangesInInkAndOtherDotsInTheirLine() {
    let layout = Self.layout(chatelet)
    #expect(layout.dots[0].ring == .target)
    #expect(layout.dots[0].diameter == Theme.Station.mapTarget)
    #expect(layout.dots.contains { $0.ring == .interchange && $0.diameter == Theme.Station.mapInterchange })
    #expect(layout.dots.contains { if case .line = $0.ring { $0.diameter == Theme.Station.mapDot } else { false } })
  }

  @Test func theAccessibilityLabelHidesWhatTheCardAsks() {
    #expect(
      StationMap.accessibilityLabel(laDefense, revealed: false)
        == "Map around the hidden station. Lines 1. Next to: Esplanade de La Défense"
    )
    #expect(
      StationMap.accessibilityLabel(laDefense, revealed: true) == "Map around La Défense. Lines 1. Next to: Esplanade de La Défense"
    )
    let front = StationMap.accessibilityLabel(chateletLines, revealed: false)
    #expect(front.hasPrefix("Map around Châtelet. Next to: "))
    #expect(!front.contains("Lines"))
    #expect(StationMap.accessibilityLabel(chateletLines, revealed: true).hasPrefix("Map around Châtelet. Lines 1, 4, 7, 11, 14. Next to: "))
  }
}
