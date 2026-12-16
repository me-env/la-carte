import APIClient
import CoreGraphics
import Testing

@testable import DesignSystem

/// Spec 052 AC 5, 6, 11: a station map card on the Paris network map: its start framing, its offered names and its
/// roundels, on the API's map cards (Châtelet, La Défense) in 340² and 300² frames. The web's `placeMap.ts` tests the
/// same rows.
@MainActor
struct StationMapZoomTests {
  typealias Viewport = PlaceMap.Viewport

  static let map = NetworkMap.parisFixture
  static let cards = [Card].stationMapFixtures.compactMap(\.transit?.map)
  static let chatelet = cards[0]
  static let laDefense = cards[2]
  static let measure = StationMap.Layout.Measure.system(.large)
  /// The web's text measure (`web/tests/textBox.ts`), so both clients check the same table (AC 11): names at 13 px,
  /// 0.42 em a character; places at 11 px, 0.59 em + 0.6; 1.2 em high; rounded up.
  static let webMeasure = StationMap.Layout.Measure(
    label: { CGSize(width: ceil(CGFloat($0.unicodeScalars.count) * (13 * 0.42)), height: ceil(13 * 1.2)) },
    place: { CGSize(width: ceil(CGFloat($0.unicodeScalars.count) * (11 * 0.59 + 0.6)), height: ceil(11 * 1.2)) }
  )

  static func index(_ name: String?) -> Int {
    map.stations.firstIndex { $0.name == name }!
  }

  static func start(_ card: TransitMap, side: CGFloat) -> Viewport {
    let target = map.stations[index(card.stations[0].name)]
    return .window(
      center: CGPoint(x: target.x, y: target.y), halfWidth: card.zoom!.halfWidth, size: CGSize(width: side, height: side)
    )
  }

  static func roundels(_ card: TransitMap, _ viewport: Viewport) -> [StationMap.Layout.Roundel] {
    let target = map.stations[index(card.stations[0].name)]
    return PlaceMap.startRoundels(
      StationMap.Layout(card, measure: measure).roundels, map: map, viewport: viewport,
      origin: CGPoint(x: target.x, y: target.y), halfWidth: card.zoom!.halfWidth
    )
  }

  static func names(
    _ card: TransitMap, _ viewport: Viewport, roundels: [CGRect], measure: (String) -> CGSize = measure.label
  ) -> [PlaceMap.PlaceLabel] {
    PlaceMap.offeredNames(
      map, names: card.stations.dropFirst().compactMap(\.name).map(index), target: index(card.stations[0].name),
      viewport: viewport, roundels: roundels, measure: measure
    )
  }

  /// The names drawn at the start framing with the web's measure, each with the side it took ("Cité right").
  static func sides(_ card: TransitMap, side: CGFloat) -> [String] {
    let viewport = start(card, side: side)
    let names = names(card, viewport, roundels: roundels(card, viewport).map(\.rect), measure: webMeasure.label)
    let diameter = Theme.Station.placeSize(Theme.Station.placeDot, zoom: viewport.zoom)
    return names.map { name in
      let station = map.stations[index(name.name)]
      let mark = PlaceMap.LabelMark(
        center: viewport.point(station.x, station.y), diameter: diameter, size: webMeasure.label(name.name)
      )
      let side = PlaceMap.LabelSide.allCases.first { PlaceMap.labelRect(mark, $0) == name.box }
      return "\(name.name) \(side.map { "\($0)" } ?? "?")"
    }
  }

  /// Decision 4: `z0 = (s − 20) / (half_width · s)`, centred on the asked station (neither is clamped here).
  @Test(arguments: [
    (0, 340, 9.356871), (0, 300, 9.190527), (2, 340, 4.492632), (2, 300, 4.412763),
  ] as [(Int, CGFloat, CGFloat)])
  func theStartFramingIsTheWindow(_ card: Int, _ side: CGFloat, _ zoom: CGFloat) {
    let card = Self.cards[card]
    let viewport = Self.start(card, side: side)
    #expect(abs(viewport.zoom - zoom) < 1e-6)
    let target = Self.map.stations[Self.index(card.stations[0].name)]
    let point = viewport.point(target.x, target.y)
    #expect(abs(point.x - side / 2) < 1e-9 && abs(point.y - side / 2) < 1e-9)
    // The window's edge, 20 pt inside the frame.
    #expect(abs(viewport.point(target.x + card.zoom!.halfWidth, target.y).x - (side - 20)) < 1e-9)
  }

  /// Châtelet starts at "Zoom 936%"; a window at the network's edge starts clamped, off-centre but inside the frame.
  @Test func theStartFramingIsClamped() {
    #expect(Int((Self.start(Self.chatelet, side: 340).zoom * 100).rounded()) == 936)
    let edge = Viewport.window(center: CGPoint(x: 0.95, y: 0), halfWidth: 0.2, size: CGSize(width: 340, height: 340))
    #expect(abs(edge.zoom - 150 / 34) < 1e-9)
    #expect(abs(edge.center.x - (1 - 34 / 150)) < 1e-9)
    let target = edge.point(0.95, 0)
    #expect(target.x > 170 && target.x < 340)
    // A window wider than the network: the fitted view.
    #expect(Viewport.window(center: CGPoint(x: 0.5, y: 0.5), halfWidth: 2, size: CGSize(width: 340, height: 340)).zoom == 1)
  }

  /// AC 6: from the start framing a pinch goes down to 1× (the whole network) and up to 16×, no further.
  @Test func zoomStaysWithin1And16() {
    let start = Self.start(Self.chatelet, side: 340)
    let middle = CGPoint(x: 170, y: 170)
    let out = start.zoomed(by: 0.01, at: middle)
    #expect(out.zoom == 1 && out.center == .zero)
    #expect(start.zoomed(by: 100, at: middle).zoom == 16)
  }

  /// Decision 5 "Roundels": moved means the centre off by more than 2 pt or the zoom by more than 2 %.
  @Test func theMapHasMovedPast2PointsOr2Percent() {
    let start = Self.start(Self.chatelet, side: 340)
    #expect(!start.hasMoved(from: start))
    #expect(!start.panned(by: CGSize(width: 1.9, height: 0)).hasMoved(from: start))
    #expect(start.panned(by: CGSize(width: 2.1, height: 0)).hasMoved(from: start))
    #expect(!start.zoomed(by: 1.019, at: CGPoint(x: 170, y: 170)).hasMoved(from: start))
    #expect(start.zoomed(by: 1.021, at: CGPoint(x: 170, y: 170)).hasMoved(from: start))
  }

  /// The "5 of 7" gate (Design notes): Châtelet at its start framing in 340² draws at least 5 of its 7 offered names,
  /// with its roundels shown.
  @Test func chateletDrawsMostOfItsNames() {
    let viewport = Self.start(Self.chatelet, side: 340)
    let names = Self.names(Self.chatelet, viewport, roundels: Self.roundels(Self.chatelet, viewport).map(\.rect))
    let offered = Self.chatelet.stations.dropFirst().compactMap(\.name)
    #expect(offered.count == 7)
    #expect(names.count >= 5, "\(names.map(\.name))")
    print("StationMapZoomTests: Châtelet 340² names \(names.count) of 7: \(names.map(\.name))")
  }

  /// AC 11: the web's table (`placeMap.test.ts`), with its measure: which names each card draws at its start framing, and
  /// on which side.
  @Test func namesTakeTheSameSidesAsOnTheWeb() {
    #expect(
      Self.sides(Self.chatelet, side: 340) == [
        "Hôtel de Ville upperRight", "Pont Neuf lowerLeft", "Cité right", "Les Halles right", "Louvre–Rivoli lowerLeft",
        "Pont Marie lowerLeft", "Pyramides upperRight",
      ]
    )
    #expect(
      Self.sides(Self.chatelet, side: 300) == [
        "Hôtel de Ville upperRight", "Pont Neuf lowerLeft", "Cité lowerRight", "Louvre–Rivoli lowerLeft",
        "Pyramides right",
      ]
    )
    for side: CGFloat in [340, 300] {
      #expect(Self.sides(Self.laDefense, side: side) == ["Pont de Neuilly lowerLeft"])
    }
  }

  /// AC 11: every name drawn is inside the frame, clear of the target, the roundels and the other names, and nearer
  /// its own dot than any other dot.
  @Test(arguments: [(0, 340), (0, 300), (2, 340), (2, 300)] as [(Int, CGFloat)])
  func namesNeverCollide(_ card: Int, _ side: CGFloat) {
    let card = Self.cards[card]
    let viewport = Self.start(card, side: side)
    let roundels = Self.roundels(card, viewport).map(\.rect)
    let names = Self.names(card, viewport, roundels: roundels)
    let target = Self.map.stations[Self.index(card.stations[0].name)]
    let targetBox = PlaceMap.markRect(center: viewport.point(target.x, target.y), diameter: Theme.Station.mapTarget)
    let frame = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: 8, dy: 8)
    let dots = Self.map.stations.map { viewport.point($0.x, $0.y) }
    func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
      hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }
    for (i, name) in names.enumerated() {
      #expect(frame.contains(name.box), "\(name.name)")
      let grown = name.box.insetBy(dx: -4, dy: -4)
      #expect(!grown.intersects(targetBox), "\(name.name)")
      #expect(!roundels.contains { grown.intersects($0) }, "\(name.name)")
      #expect(!names[(i + 1)...].contains { grown.intersects($0.box) }, "\(name.name)")
      let own = Self.index(name.name)
      let nearest = dots.indices.min { distance(dots[$0], name.box) < distance(dots[$1], name.box) }
      #expect(nearest == own, "\(name.name)")
    }
  }

  /// Decision 5: below 3× no name is drawn. In a large frame, so that at 3× the neighbours sit clear of the target.
  @Test func noNamesBelow3x() {
    var viewport = Self.start(Self.chatelet, side: 1000)
    viewport.zoom = 2.99
    #expect(Self.names(Self.chatelet, viewport.clamped(), roundels: []).isEmpty)
    viewport.zoom = 3
    #expect(!Self.names(Self.chatelet, viewport.clamped(), roundels: []).isEmpty)
  }

  /// Design notes "Roundels": at the start framing 049's roundels ride their own line's stroke, inside the frame.
  @Test(arguments: [0, 2])
  func roundelsRideTheirStrokes(_ card: Int) {
    let card = Self.cards[card]
    let viewport = Self.start(card, side: 340)
    let roundels = Self.roundels(card, viewport)
    #expect(!roundels.isEmpty)
    let frame = CGRect(x: 0, y: 0, width: 340, height: 340).insetBy(dx: 2, dy: 2)
    #expect(roundels.allSatisfy { frame.contains($0.rect) })
    #expect(Set(roundels.map(\.line.line)).isSubset(of: card.lines.map(\.line)))
  }

  /// AC 11: Châtelet's roundels at its start framing, as on the web, in both frames.
  @Test(arguments: [340, 300] as [CGFloat])
  func chateletRoundelsMatchTheWeb(_ side: CGFloat) {
    let viewport = Self.start(Self.chatelet, side: side)
    #expect(Self.roundels(Self.chatelet, viewport).map(\.line.line) == ["1", "4", "11", "14", "3", "5", "8", "10"])
  }
}
