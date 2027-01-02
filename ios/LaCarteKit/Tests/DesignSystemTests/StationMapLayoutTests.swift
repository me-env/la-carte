import APIClient
import Foundation
import Testing

@testable import DesignSystem

/// Spec 049 AC 22–24: the map's layout, on the API's snapshots (Châtelet map and lines, La Défense, Grands Boulevards,
/// République, Sentier).
@MainActor
struct StationMapLayoutTests {
  typealias Layout = StationMap.Layout

  nonisolated static let maps = [Card].stationMapFixtures.compactMap(\.transit?.map)
  var chatelet: TransitMap { Self.maps[0] }
  var chateletLines: TransitMap { Self.maps[1] }
  var laDefense: TransitMap { Self.maps[2] }
  var grandsBoulevards: TransitMap { Self.maps[3] }
  var republique: TransitMap { Self.maps[4] }
  var sentier: TransitMap { Self.maps[5] }

  static func layout(_ map: TransitMap) -> Layout { Layout(map, measure: .system(.large)) }

  static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = b.x - a.x, dy = b.y - a.y
    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / max(dx * dx + dy * dy, 0.0001)))
    return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
  }

  // MARK: AC 24

  @Test(arguments: maps.indices)
  func placementIsDeterministic(_ index: Int) {
    #expect(Self.layout(Self.maps[index]) == Self.layout(Self.maps[index]))
  }

  @Test(arguments: maps.indices)
  func noTwoLabelsOrRoundelsComeWithin4Points(_ index: Int) {
    let layout = Self.layout(Self.maps[index])
    let boxes = layout.roundels.map(\.rect) + layout.labels.map(\.rect)
    for i in boxes.indices {
      #expect(layout.frame.contains(boxes[i]), "\(boxes[i]) leaves the square")
      for j in boxes.indices where j > i {
        #expect(!boxes[i].insetBy(dx: -1.99, dy: -1.99).intersects(boxes[j].insetBy(dx: -1.99, dy: -1.99)), "\(i) \(j)")
      }
    }
  }

  /// Spec 061 N5: a roundel's whole box lies inside the fades.
  @Test(arguments: maps.indices)
  func aRoundelLiesInsideTheFades(_ index: Int) {
    let layout = Self.layout(Self.maps[index])
    for roundel in layout.roundels {
      #expect(layout.feathered.contains(roundel.rect), "\(roundel.line.line) in the fade")
    }
  }

  @Test(arguments: maps.indices)
  func aNeighbourLabelCoversNoOtherDotIsClearlyItsOwnAndKeepsOffTheTargetsRowAndColumn(_ index: Int) throws {
    let layout = Self.layout(Self.maps[index])
    for label in layout.labels where !label.isPlace {
      let own = try #require(layout.dots.first { $0.station == label.station })
      for dot in layout.dots where dot.station != label.station {
        #expect(!dot.rect.insetBy(dx: -3.99, dy: -3.99).intersects(label.rect), "\(label.text) on dot \(dot.station)")
      }
      #expect(layout.isOwn(label.rect, by: own), "\(label.text) reads as another dot's")
      #expect(!layout.isInKeepOut(label.rect, of: own), "\(label.text) on the target's row or column")
    }
  }

  /// Spec 066 AC 2, 3, 5, 7a, 11: 16 pt markers and their names 24 inside the square; a badge keeps 3 pt from every
  /// dot, a name clears every dot (grown by `placeDotClearance`), the markers and the neighbour labels, and no dot or
  /// track crosses between a name and its marker; both keep the ring's 16 pt margin.
  @Test(arguments: maps.indices)
  func aLandmarkStaysInsideTheSquareAndClearOfDotsMarkersAndTheRing(_ index: Int) throws {
    let layout = Self.layout(Self.maps[index])
    let ring = try #require(layout.dots.first { $0.ring == .target }).rect
    let margin = Theme.Station.placeLandmarkRingMargin + Theme.Station.placeLabelClearance
    let c = Theme.Station.placeLabelClearance
    let d = Theme.Station.placeDotClearance - 0.01
    let room = Theme.Station.placeLandmarkHalo + Theme.Station.placeLandmarkDotMargin - 0.01
    for marker in layout.markers {
      #expect(marker.size == CGSize(width: 16, height: 16))
      #expect(!layout.dots.contains { $0.rect.insetBy(dx: -room, dy: -room).intersects(marker) }, "a badge by a dot")
      #expect(layout.landmarkBounds.contains(marker), "a marker within 24 of the square's edge")
      #expect(!ring.insetBy(dx: -margin, dy: -margin).intersects(marker), "a marker by the ring")
    }
    let names = layout.labels.filter { !$0.isPlace }.map(\.rect)
    let tracks = layout.casings.flatMap { casing in
      zip(casing.points, casing.points.dropFirst()).map { ($0, $1, casing.width / 2) }
    }
    for (marker, place) in zip(layout.markers, layout.labels.filter(\.isPlace)) {
      let mark = PlaceMap.LabelMark(center: CGPoint(x: marker.midX, y: marker.midY), diameter: 16, size: place.rect.size)
      let side = try #require(
        PlaceMap.landmarkSides.first {
          let box = PlaceMap.labelRect(mark, $0)
          return abs(box.minX - place.rect.minX) < 0.001 && abs(box.minY - place.rect.minY) < 0.001
        }
      )
      let gap = PlaceMap.landmarkGap(marker, place.rect, side)
      #expect(!layout.dots.contains { StationMap.overlaps($0.rect, gap) }, "a dot between \(place.text) and its marker")
      #expect(
        !tracks.contains { a, b, w in PlaceMap.segmentHitsRect(a, b, gap.insetBy(dx: -w, dy: -w)) },
        "a track between \(place.text) and its marker"
      )
    }
    for place in layout.labels where place.isPlace {
      #expect(layout.landmarkBounds.contains(place.rect), "\(place.text) within 24 of the square's edge (spec 061 N5)")
      #expect(!layout.dots.contains { $0.rect.insetBy(dx: -d, dy: -d).intersects(place.rect) }, "\(place.text) on a dot")
      let grown = place.rect.insetBy(dx: -c + 0.01, dy: -c + 0.01)
      #expect(!(layout.markers + names).contains { $0.intersects(grown) }, "\(place.text) on a marker or name")
      #expect(!ring.insetBy(dx: -margin, dy: -margin).intersects(place.rect), "\(place.text) by the ring")
    }
  }

  /// Spec 066 AC 11 (decision 3): a marker whose box would leave the square's `landmarkBounds` is dropped.
  @Test func aMarkerOutsideTheBoundsIsDropped() {
    let bounds = CGRect(x: 24, y: 24, width: 292, height: 292)
    let placed = PlaceMap.placeLandmarks(
      [("In", CGPoint(x: 100, y: 100)), ("Out", CGPoint(x: 30, y: 200))], measure: { _ in CGSize(width: 40, height: 16) },
      ring: nil, marks: [], dots: [], tracks: [], inside: bounds
    )
    #expect(placed.map(\.index) == [0])
  }

  /// Spec 061 N14: the lines card's square grows to its band (402 on an iPhone 17 Pro); the geometry scales about the
  /// centre, the dots keep their size, and the labels and roundels keep their rules.
  @Test(arguments: maps.indices)
  func aBiggerSquareScalesTheGeometryAndKeepsTheRules(_ index: Int) {
    let map = Self.maps[index]
    let small = Self.layout(map), big = Layout(map, measure: .system(.large), side: 402)
    let ratio = big.unit / small.unit
    #expect(small.dots.count == big.dots.count)
    for (a, b) in zip(small.dots, big.dots) {
      #expect(a.diameter == b.diameter)
      #expect(abs((b.center.x - big.center.x) - (a.center.x - small.center.x) * ratio) < 1e-9)
      #expect(abs((b.center.y - big.center.y) - (a.center.y - small.center.y) * ratio) < 1e-9)
    }
    #expect((big.roundels.map(\.rect) + big.labels.map(\.rect)).allSatisfy(big.frame.contains))
    #expect(big.roundels.allSatisfy { big.feathered.contains($0.rect) })
    #expect(big.labels.filter(\.isPlace).allSatisfy { big.landmarkBounds.contains($0.rect) })
    #expect(big.markers.allSatisfy { big.landmarkBounds.contains($0) })
  }

  /// The label rules' results on real payloads at iOS text sizes; the web runs the same rules (QA bug 1 fix: a3c659b).
  @Test func realPayloadsGetTheWebsNames() {
    func names(_ map: TransitMap) -> (neighbours: Set<String>, places: Set<String>, markers: Int) {
      let layout = Self.layout(map)
      let labels = layout.labels
      return (
        Set(labels.filter { !$0.isPlace }.map(\.text)), Set(labels.filter(\.isPlace).map(\.text)), layout.markers.count
      )
    }
    // A line's stroke in a first or last letter drops Louvre–Rivoli (which leaves room for Louvre), Jacques
    // Bonsergent and Sentier's Arts et Métiers at iOS text sizes. Since spec 061 N5 moved the station map's roundels
    // inside the fades, Les Halles finds no slot there at iOS sizes (the web's measure keeps it).
    let chateletNames: Set = ["Hôtel de Ville", "Pont Neuf", "Cité", "Les Halles", "Pont Marie", "Pyramides"]
    #expect(names(chatelet).neighbours == chateletNames.subtracting(["Les Halles"]))
    // Spec 066: a landmark is drawn whole, clear of every dot, or not at all: the Louvre's and Notre-Dame's names find
    // no side clear of the dots and names, and Pompidou Centre's marker is on a dot. Without the names, the Louvre's
    // name still finds no side without a line or dot between it and its marker (decision 6).
    #expect(names(chatelet).places == ["Sainte-Chapelle"])
    #expect(names(chatelet).markers == 1)
    #expect(names(chateletLines).neighbours == chateletNames)
    #expect(names(chateletLines).places == ["Sainte-Chapelle"])
    #expect(names(chateletLines).markers == 1)
    #expect(names(republique).neighbours == ["Temple", "Filles du Calvaire", "Arts et Métiers", "Goncourt", "Parmentier"])
    #expect(names(republique).places == [])
    #expect(names(republique).markers == 0)
    // Spec 057 N12, a label width only: iOS's Opéra is 38 pt wide, the web's 28. Left of its dot, at the web's box
    // (13.85, 166.12, 28 × 16), iOS's (3.85, 166.12, 38 × 16) reaches line 9's stroke with its first letter; the
    // slots above it hit the served 9 roundel at (30, 130.87, 20 × 20); every other slot has a stroke in an end letter.
    #expect(names(grandsBoulevards).neighbours == ["Bonne Nouvelle"])
    // Spec 061 N5: the Louvre, in the fade's outer part, is dropped.
    #expect(names(grandsBoulevards).places == [])
    #expect(names(grandsBoulevards).markers == 0)
    // Spec 057 N12: the served 3, off the target ring, takes Bourse's place.
    #expect(names(sentier).neighbours == [])
    #expect(names(sentier).places == ["Louvre"])
    #expect(names(sentier).markers == 1)
    #expect(names(laDefense).neighbours == ["Pont de Neuilly"])
  }

  /// Spec 057 N12's Sentier labels (Arts et Métiers; spec 066's Louvre) come with the web's text measure: at iOS sizes
  /// Arts et Métiers is wider, and a line runs through its last letter.
  @Test func sentierGetsTheWebsLabelsWithTheWebsMeasure() {
    let labels = Layout(sentier, measure: StationMapZoomTests.webMeasure).labels
    #expect(labels.map(\.text) == ["Arts et Métiers", "Louvre"])
  }

  /// Spec 057 N12's Grands Boulevards labels (Bonne Nouvelle, Opéra; no Louvre since spec 061 N5) come with the web's
  /// text measure, Opéra in the web's box.
  @Test func grandsBoulevardsGetsTheWebsLabelsWithTheWebsMeasure() throws {
    let labels = Layout(grandsBoulevards, measure: StationMapZoomTests.webMeasure).labels
    #expect(labels.map(\.text) == ["Bonne Nouvelle", "Opéra"])
    let opera = try #require(labels.first { $0.text == "Opéra" }?.rect)
    #expect([opera.minX, opera.minY, opera.width, opera.height].map { ($0 * 100).rounded() / 100 } == [13.85, 166.12, 28, 16])
  }

  /// QA bug 1: line 7 ran flush through the last letter of "Louvre–Rivoli", its centreline 0.6 pt past the box. A
  /// stroke's painted width (half `mapStroke` either side) counts: another station's line never reaches a label's
  /// first or last letter (`mapLabelEnd` × its height), and its own only above or below it (`mapLabelEndInset`).
  /// Crossing as the layout and the web test it (sampled every 2 pt).
  @Test(arguments: maps.indices)
  func noLinesPaintedStrokeRunsThroughALabelsFirstOrLastLetter(_ index: Int) {
    let map = Self.maps[index]
    let layout = Self.layout(map)
    let reach = Theme.Station.mapStroke / 2
    for label in layout.labels where !label.isPlace {
      let rect = label.rect, end = Theme.Station.mapLabelEnd * rect.height
      let letters = [rect.minX, rect.maxX - end].map {
        CGRect(x: $0 - reach, y: rect.minY, width: end + 2 * reach, height: rect.height)
      }
      for stroke in layout.strokes {
        let edge = map.edges[stroke.edge]
        let isOwn = [edge.a, edge.b].contains(label.station)
        let zones = isOwn ? letters.map { $0.insetBy(dx: 0, dy: Theme.Station.mapLabelEndInset * rect.height) } : letters
        for (a, b) in zip(stroke.points, stroke.points.dropFirst()) {
          let inside = zones.contains { Layout.crosses(Layout.Segment(from: a, to: b, ends: [edge.a, edge.b]), $0) }
          #expect(!inside, "line \(stroke.line.line)\(isOwn ? " (own)" : "") through an end letter of \(label.text)")
        }
      }
    }
  }

  @Test func aRoundelSitsOnItsStrokeWhereItBends() {
    for map in Self.maps {
      let layout = Self.layout(map)
      for roundel in layout.roundels {
        let center = CGPoint(x: roundel.rect.midX, y: roundel.rect.midY)
        let onStroke = layout.strokes.filter { $0.line.line == roundel.line.line }.contains { stroke in
          zip(stroke.points, stroke.points.dropFirst()).contains { Self.distance(center, $0, $1) < 0.01 }
        }
        #expect(onStroke, "line \(roundel.line.line) roundel off its stroke")
      }
    }
  }

  @Test(arguments: maps.indices)
  func onlyNeighboursAndPlacesAreLabelled(_ index: Int) {
    let map = Self.maps[index]
    let layout = Self.layout(map)
    let neighbours = Set(map.stations.dropFirst().compactMap(\.name))
    #expect(layout.labels.filter { !$0.isPlace }.allSatisfy { neighbours.contains($0.text) })
    #expect(!layout.labels.contains { $0.text == map.stations[0].name })
    let places = layout.labels.filter(\.isPlace)
    #expect(places.count == layout.markers.count)
    #expect(places.allSatisfy { place in map.base.places.contains { $0.name == place.text } })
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

  @Test(arguments: maps.indices)
  func theAskedStationsLinesAllGetARoundel(_ index: Int) {
    let map = Self.maps[index]
    let roundels = Self.layout(map).roundels.map(\.line.line)
    #expect(Set(map.stationLines.map(\.line)).isSubset(of: roundels), "\(map.stations[0].name ?? "")")
    #expect(Array(roundels.prefix(map.stationLines.count)) == map.stationLines.map(\.line))
  }

  /// Spec 057 N12: the roundels on the same payloads, in placement order (the asked station's lines first, never
  /// dropped), as the web places them. Where strokes cross `mapFeather` in (N7, N11).
  @Test func realPayloadsGetTheWebsRoundels() {
    func roundels(_ map: TransitMap) -> [String] { Self.layout(map).roundels.map(\.line.line) }
    // 3 on both by the onward fallback (spec 061 N5): it crosses, and no 12 / 24 / 36 pt step fits. A roundel's whole
    // box inside the square inset 40 (N5): Châtelet's 10, Grands Boulevards' 5 and République's 7 find no place.
    #expect(roundels(chatelet) == ["1", "4", "7", "11", "14", "3"])
    #expect(roundels(chateletLines) == ["1", "4", "7", "11", "14"])
    #expect(roundels(laDefense) == ["1"])
    // 7's inward walk goes on past the dot its stroke ends at (N11).
    #expect(roundels(grandsBoulevards) == ["8", "9", "1", "3", "4", "7", "11", "12", "14"])
    #expect(roundels(republique) == ["3", "5", "8", "9", "11", "2", "4"])
    #expect(roundels(sentier) == ["3", "1", "4", "5", "7", "8", "9", "11", "14"])
  }

  /// Spec 057 N12: République's 2 at (255, 59); Sentier's 3, off the target ring, slides to (98, 148).
  @Test func roundelsMoveWhereTheWebsDo() throws {
    func center(_ map: TransitMap, _ line: String) throws -> CGPoint {
      let rect = try #require(Self.layout(map).roundels.first { $0.line.line == line }).rect
      return CGPoint(x: rect.midX, y: rect.midY)
    }
    for (map, line, x, y) in [(republique, "2", 255.0, 59.0), (sentier, "3", 98.0, 148.0)] {
      let at = try center(map, line)
      #expect(abs(at.x - x) < 1 && abs(at.y - y) < 1, "\(line) at \(at)")
    }
  }

  /// Spec 057 AC 14: no roundel within a badge's width of the target ring (33 pt from its centre), and none on a label.
  @Test(arguments: maps.indices)
  func roundelsKeepOffTheTargetAndTheLabels(_ index: Int) {
    let layout = Self.layout(Self.maps[index])
    for roundel in layout.roundels {
      #expect(Layout.distance(layout.center, roundel.rect) >= 33, "\(roundel.line.line) by the target")
      #expect(!layout.labels.contains { StationMap.overlaps($0.rect, roundel.rect) }, "\(roundel.line.line) on a label")
    }
  }

  @Test func sharedTrackRoundelsSitEachOnItsOwnStroke() throws {
    let layout = Self.layout(republique)
    let eight = try #require(layout.roundels.first { $0.line.line == "8" })
    let nine = try #require(layout.roundels.first { $0.line.line == "9" })
    for (roundel, other) in [(eight, "9"), (nine, "8")] {
      let center = CGPoint(x: roundel.rect.midX, y: roundel.rect.midY)
      let offOther = layout.strokes.filter { $0.line.line == other }.allSatisfy { stroke in
        zip(stroke.points, stroke.points.dropFirst()).allSatisfy { Self.distance(center, $0, $1) > 1 }
      }
      #expect(offOther, "line \(roundel.line.line) roundel on line \(other)'s stroke")
    }
  }

  @Test func labelBoxesAreTheWebsBBoxHeight() {
    let measure = Layout.Measure.system(.large)
    #expect(measure.label("Cité").height == 16)
    #expect(measure.place("Louvre").height == 16)
  }

  @Test func everyLineGetsOneRoundelInsideTheSquare() {
    let layout = Self.layout(laDefense)
    #expect(layout.roundels.map(\.line.line) == ["1"])
    #expect(Set(Self.layout(chatelet).roundels.map(\.line.line)).isSubset(of: chatelet.lines.map(\.line)))
  }

  @Test func aLabelCrossedByAnotherLineIsCrossedOnlyThroughItsMiddle() {
    let rect = CGRect(x: 100, y: 100, width: 60, height: 16)
    func segment(_ from: CGPoint, _ to: CGPoint) -> Layout.Segment { Layout.Segment(from: from, to: to, ends: [1, 2]) }
    let steep = segment(CGPoint(x: 130, y: 80), CGPoint(x: 132, y: 140))
    let along = segment(CGPoint(x: 90, y: 108), CGPoint(x: 170, y: 108))
    #expect(Layout.cover([steep], rect) <= Theme.Station.mapLabelCrossing * rect.height)
    #expect(Layout.cover([along], rect) > Theme.Station.mapLabelCrossing * rect.height)
    #expect(!Layout.crosses(steep, CGRect(x: 98, y: 98, width: 10, height: 20)))
    #expect(Layout.crosses(steep, rect))
  }

  // MARK: AC 23

  @Test func aSharedEdgeDrawsItsLinesSideBySideCentredOnItsTrack() throws {
    let layout = Self.layout(grandsBoulevards)
    let edge = try #require(grandsBoulevards.edges.firstIndex { $0.a == 0 && $0.b == 1 })
    #expect(grandsBoulevards.edges[edge].lines == ["8", "9"])
    let strokes = layout.strokes.filter { $0.edge == edge }
    #expect(strokes.map(\.line.line) == ["8", "9"])
    #expect(strokes.allSatisfy { $0.isShared })
    let track = layout.track(grandsBoulevards.edges[edge], grandsBoulevards.stations)
    for (k, point) in track.enumerated() {
      let a = strokes[0].points[k], b = strokes[1].points[k]
      #expect(abs((a.x + b.x) / 2 - point.x) < 0.001 && abs((a.y + b.y) / 2 - point.y) < 0.001)
      #expect(abs(hypot(a.x - b.x, a.y - b.y) - Theme.Station.mapStroke) < 0.001)
    }
    #expect(layout.strokes.filter { !$0.isShared }.allSatisfy { stroke in grandsBoulevards.edges[stroke.edge].lines.count == 1 })
  }

  @Test(arguments: maps.indices)
  func anEdgeToAStationOutsideRunsPastTheSquareAndOnlyAStationInsideItContinues(_ index: Int) {
    let map = Self.maps[index]
    let layout = Self.layout(map)
    let limit = 1 + Theme.Station.mapFade / layout.unit
    for edge in map.edges {
      let ends = [map.stations[edge.a], map.stations[edge.b]]
      let track = layout.track(edge, map.stations)
      let continued = ends.filter { !$0.inside && abs($0.x) <= limit && abs($0.y) <= limit }.count
      #expect(track.count == 2 + edge.points.count / 2 + continued)
      if ends.contains(where: { !$0.inside }) {
        #expect(track.contains { !layout.square.contains($0) })
      }
    }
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
      of: chatelet.stations.compactMap(\.name) + chatelet.base.places.map(\.name)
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
        == "Map around the hidden station. Lines 1. Next to: Pont de Neuilly"
    )
    #expect(
      StationMap.accessibilityLabel(laDefense, revealed: true)
        == "Map around La Défense. Lines 1. Next to: Pont de Neuilly"
    )
    let front = StationMap.accessibilityLabel(chateletLines, revealed: false)
    #expect(front.hasPrefix("Map around Châtelet. Next to: "))
    #expect(!front.contains("Lines"))
    #expect(StationMap.accessibilityLabel(chateletLines, revealed: true).hasPrefix("Map around Châtelet. Lines 1, 4, 7, 11, 14. Next to: "))
  }
}
