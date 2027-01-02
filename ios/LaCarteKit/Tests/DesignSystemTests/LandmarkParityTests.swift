@testable import APIClient
import CoreGraphics
import Foundation
import Testing

@testable import DesignSystem

/// Spec 066 AC 12: the tables the web's `placeMap.test.ts` checks too, with its text measure
/// (`StationMapZoomTests.webMeasure`): each landmark drawn and the side its name took.
@MainActor
struct LandmarkParityTests {
  typealias Viewport = PlaceMap.Viewport
  typealias Side = PlaceMap.LabelSide

  static let map = NetworkMap.parisFixture
  static let measure = StationMapZoomTests.webMeasure

  static func sides(_ places: [PlaceMap.Landmark]) throws -> [(String, Side)] {
    try places.map { place in
      let size = measure.place(place.name)
      let side = try #require(
        PlaceMap.landmarkSides.first {
          PlaceMap.labelOffset(diameter: Theme.Station.placeLandmark, size: size, $0) == place.labelOffset
        }
      )
      return (place.name, side)
    }
  }

  static func expectTable(_ got: [(String, Side)], _ expected: [(String, Side)]) {
    #expect(got.map(\.0) == expected.map(\.0))
    for ((name, side), (_, want)) in zip(got, expected) {
      #expect(side == want, "\(name): \(side)")
    }
  }

  /// The Paris place fixture laid out for `zoom` in 390 × 340 without fades (170 pt per unit at 1×, the web's frame),
  /// no marks.
  static func paris(_ zoom: CGFloat) -> [PlaceMap.Landmark] {
    let layout = Viewport(size: CGSize(width: 390, height: 340), zoom: zoom).labelLayout()
    return PlaceMap.visiblePlaces(map, hidden: [], viewport: layout, measure: measure.place)
  }

  /// AC 3, 12: laid out for ≈ 3.8× (at 3.36×), only the outer landmarks have room for marker and name: six are
  /// drawn, each named.
  @Test func parisAt336() throws {
    try Self.expectTable(
      Self.sides(Self.paris(3.8)),
      [
        ("La Villette Park", .upperRight), ("Montsouris Park", .below), ("Stade de France", .right),
        ("Bois de Boulogne", .left), ("Bois de Vincennes", .right), ("Parc des Princes", .lowerLeft),
      ]
    )
  }

  /// AC 3, 12: laid out at 6× (the web's `visiblePlaces` view): the Louvre is not drawn yet, and the Catacombs never
  /// are, Denfert-Rochereau's dot being on their point.
  @Test func parisAt6xDropsTheCatacombsUnderTheirStationsDot() throws {
    let layout = Viewport(size: CGSize(width: 390, height: 340), insets: Theme.Station.mapCardFades, zoom: 6)
    let places = PlaceMap.visiblePlaces(Self.map, hidden: [], viewport: layout, measure: Self.measure.place)
    try Self.expectTable(
      Self.sides(places),
      [
        ("Eiffel Tower", .upperRight), ("Sacré-Cœur", .left), ("Panthéon", .left), ("La Villette Park", .upperRight),
        ("Montsouris Park", .below), ("Stade de France", .right), ("Bois de Boulogne", .right),
        ("Bois de Vincennes", .right),
      ]
    )
  }

  /// The hidden Châtelet place card in `frame`, zoomed by `zoom` from the fitted start view anchored at Châtelet's dot
  /// (the web's `placeMap.test.ts` view): that view and the landmarks, laid out on its zoom bucket's layout, whose
  /// marker is in the frame.
  static func chatelet(_ frame: CGSize, _ zoom: CGFloat) throws -> (view: Viewport, shown: [PlaceMap.Landmark]) {
    let chatelet = try #require(map.stations.first { $0.name == "Châtelet" })
    let fitted = Viewport(size: frame)
    let view = fitted.zoomed(by: zoom, at: fitted.point(chatelet.x, chatelet.y))
    let shown = PlaceMap.visiblePlaces(map, hidden: [], viewport: view.labelLayout(), measure: measure.place)
      .filter { CGRect(origin: .zero, size: frame).intersects($0.marker(in: view)) }
    return (view, shown)
  }

  /// AC 9 (decision 4's table): on the hidden Châtelet card, exactly these landmarks have their marker in the frame,
  /// each named, on these sides; in the zoomed view, every badge keeps 3 pt from every dot, no name is on a dot (grown
  /// by `placeDotClearance`), and no dot or track crosses between a name and its marker.
  @Test(arguments: [
    (
      CGSize(width: 342, height: 480),
      [
        (3.8, [("La Villette Park", Side.upperRight), ("Montsouris Park", .below)]),
        (6, [("Panthéon", .left)]),
        (6.8, [("Louvre", .left), ("Panthéon", .left)]),
      ]
    ),
    (
      CGSize(width: 390, height: 340),
      [
        (3.8, [("Montsouris Park", .below)]),
        (6, [("Panthéon", .left)]),
        (6.8, [("Louvre", .left), ("Panthéon", .left)]),
      ]
    ),
  ] as [(CGSize, [(CGFloat, [(String, Side)])])])
  func theChateletCardShowsOnlyWholeLandmarksClearOfTheDots(_ frame: CGSize, _ table: [(CGFloat, [(String, Side)])])
    throws
  {
    for (zoom, expected) in table {
      let (view, shown) = try Self.chatelet(frame, zoom)  // checked as drawn, as the web does
      Self.expectTable(try Self.sides(shown), expected)
      let dots = Self.map.stations.map {
        PlaceMap.markRect(
          center: view.point($0.x, $0.y), diameter: Theme.Station.placeSize(Theme.Station.placeDot, zoom: view.zoom)
        )
      }
      let tracks = PlaceMap.trackSegments(Self.map, view)
      let room = Theme.Station.placeLandmarkHalo + Theme.Station.placeLandmarkDotMargin
      let clearance = Theme.Station.placeDotClearance
      for (place, (_, side)) in zip(shown, try Self.sides(shown)) {
        let marker = place.marker(in: view), label = place.label(in: view)
        let gap = PlaceMap.landmarkGap(marker, label, side)
        let at = "\(place.name) at \(zoom)× in \(frame)"
        #expect(!dots.contains { StationMap.overlaps($0, marker.insetBy(dx: -room, dy: -room)) }, "badge by a dot: \(at)")
        #expect(!dots.contains { StationMap.overlaps($0, label.insetBy(dx: -clearance, dy: -clearance)) }, "on a dot: \(at)")
        #expect(!dots.contains { StationMap.overlaps($0, gap) }, "a dot in the gap: \(at)")
        #expect(
          !tracks.contains { PlaceMap.segmentHitsRect($0.a, $0.b, gap.insetBy(dx: -$0.halfWidth, dy: -$0.halfWidth)) },
          "a track in the gap: \(at)"
        )
      }
    }
  }

  static let anvers: TransitMap = {
    let url = Bundle.module.url(forResource: "anvers-map", withExtension: "json")!
    return try! JSONDecoder.api.decode(Card.self, from: Data(contentsOf: url)).transit!.map!
  }()

  /// AC 1, 12: the Anvers map card in 390 × 340, at its start: its offered names, and Sacré-Cœur above its marker,
  /// away from the ring.
  static func anversLabels() -> PlaceMap.Labels {
    let card = Self.anvers
    let index = { (name: String) in Self.map.stations.firstIndex { $0.name == name }! }
    let target = index("Anvers")
    let names = card.stations.dropFirst().compactMap(\.name).map(index)
    let start = Viewport.window(
      center: CGPoint(x: Self.map.stations[target].x, y: Self.map.stations[target].y),
      halfWidth: card.zoom!.halfWidth, size: CGSize(width: 390, height: 340)
    )
    let served = PlaceMap.cardRoundels(
      Self.map, card: card, target: target, names: names, hidden: card.zoom?.hiddenPlaces ?? [], viewport: start,
      measure: Self.measure
    ).served
    return PlaceMap.drawnLabels(
      Self.map, layout: start.labelLayout(start: start), target: target, names: names, answer: nil, pick: nil,
      hidden: card.zoom?.hiddenPlaces ?? [],
      roundels: served.map { PlaceMap.PlaceLabel(name: $0.line.line, box: $0.rect, in: start) }, measure: Self.measure
    )
  }

  @Test func anversMapCard() throws {
    let labels = Self.anversLabels()
    #expect(labels.names.map(\.name) == ["Barbès–Rochechouart", "Pigalle", "La Chapelle"])
    try Self.expectTable(
      Self.sides(labels.places),
      [
        ("Eiffel Tower", .below), ("Louvre", .left), ("Notre-Dame", .lowerRight), ("Sacré-Cœur", .above),
        ("Panthéon", .below), ("Musée d'Orsay", .lowerRight), ("Luxembourg Gardens", .below),
        ("Sainte-Chapelle", .left), ("Grand Palais", .left), ("Place Vendôme", .left),
        ("Buttes-Chaumont Park", .above), ("Jardin des Plantes", .right), ("La Villette Park", .right),
        ("Palais de Chaillot", .lowerRight), ("Montsouris Park", .left), ("Stade de France", .right),
        ("Bois de Boulogne", .left), ("Bois de Vincennes", .right), ("Parc des Princes", .lowerLeft),
        ("Basilica of Saint-Denis", .left),
      ]
    )
  }

  /// The zoomable cards' roundels on 402 × 240 with the web's measure: the web's rows (its `placeMap.test.ts`).
  @Test func roundelsOn402x240WithTheWebsMeasure() {
    func lines(_ card: TransitMap) -> [String] {
      let start = StationMapZoomTests.start(card, CGSize(width: 402, height: 240))
      let index = { (name: String) in Self.map.stations.firstIndex { $0.name == name }! }
      let placed = PlaceMap.cardRoundels(
        Self.map, card: card, target: index(card.stations[0].name!),
        names: card.stations.dropFirst().compactMap(\.name).map(index), hidden: card.zoom?.hiddenPlaces ?? [],
        viewport: start, measure: Self.measure
      )
      return (placed.served + placed.others).map(\.line.line)
    }
    let cards = StationMapZoomTests.cards
    #expect(lines(cards[3]) == ["8", "9", "1", "5", "7", "11", "12", "14"])
    #expect(lines(cards[4]) == ["3", "5", "8", "9", "11", "2", "14"])
    #expect(lines(cards[5]) == ["3", "1", "5", "8", "9", "11", "14"])
  }

  /// 049's static square with the web's measure, as on the web (`transitMap.test.ts`).
  @Test func staticSquareRoundelsWithTheWebsMeasure() {
    func lines(_ map: TransitMap) -> [String] { StationMap.Layout(map, measure: Self.measure).roundels.map(\.line.line) }
    let maps = StationMapLayoutTests.maps
    #expect(lines(maps[3]) == ["8", "9", "1", "3", "4", "7", "11", "12", "14"])
    #expect(lines(maps[5]) == ["3", "1", "4", "5", "7", "8", "9", "11", "14"])
  }
}
