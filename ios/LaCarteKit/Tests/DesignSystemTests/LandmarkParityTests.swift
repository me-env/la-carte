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
      #expect(side == want, "\(name)")
    }
  }

  /// The Paris place fixture laid out for `zoom` in the 390 × 340 place card (130 pt per unit at 1×), no marks.
  static func paris(_ zoom: CGFloat) -> (places: [PlaceMap.Landmark], layout: Viewport) {
    let layout = Viewport(size: CGSize(width: 390, height: 340), insets: Theme.Station.mapCardFades, zoom: zoom)
      .labelLayout()
    return (PlaceMap.visiblePlaces(map, hidden: [], viewport: layout, measure: measure.place), layout)
  }

  /// AC 3, 12: laid out for ≈ 3.8× (at 3.36×), only the outer landmarks have room for marker and name: five are
  /// drawn, each named.
  @Test func parisAt336() throws {
    try Self.expectTable(
      Self.sides(Self.paris(3.8).places),
      [
        ("La Villette Park", .upperRight), ("Stade de France", .right), ("Bois de Boulogne", .left),
        ("Bois de Vincennes", .right), ("Parc des Princes", .upperLeft),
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
        ("Bois de Vincennes", .right), ("Parc des Princes", .lowerLeft),
      ]
    )
  }

  /// AC 9 (decision 4's frame): the hidden Châtelet place card in 342 × 480, zoomed from the fitted start view
  /// anchored at Châtelet's dot (the web's `placeMap.test.ts` view). The landmarks whose marker is in the frame are
  /// exactly these, each with its name, and none has its marker or name on a dot (grown by `placeDotClearance`).
  @Test func theChateletCardShowsOnlyWholeLandmarksClearOfTheDots() throws {
    let expected: [(CGFloat, [String])] = [
      (3.8, ["Place Vendôme", "La Villette Park", "Montsouris Park"]),
      (6, ["Panthéon"]),
      (6.8, ["Louvre", "Notre-Dame", "Panthéon", "Musée d'Orsay", "Sainte-Chapelle"]),
    ]
    let chatelet = try #require(Self.map.stations.first { $0.name == "Châtelet" })
    let fitted = Viewport(size: CGSize(width: 342, height: 480))
    for (zoom, names) in expected {
      let view = fitted.zoomed(by: zoom, at: fitted.point(chatelet.x, chatelet.y))
      let layout = view.labelLayout()
      let frame = CGRect(origin: .zero, size: view.size)
      let shown = PlaceMap.visiblePlaces(Self.map, hidden: [], viewport: layout, measure: Self.measure.place)
        .filter { frame.intersects($0.marker(in: view)) }
      #expect(shown.map(\.name) == names, "at \(zoom)×")
      let dot = Theme.Station.placeSize(Theme.Station.placeDot, zoom: view.zoom) + 2 * Theme.Station.placeDotClearance
      let dots = Self.map.stations.map { PlaceMap.markRect(center: view.point($0.x, $0.y), diameter: dot) }
      for place in shown {
        for box in place.boxes(in: view) {
          #expect(!dots.contains { StationMap.overlaps($0, box) }, "\(place.name) on a dot at \(zoom)×")
        }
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
        ("Arc de Triomphe", .right), ("Panthéon", .below), ("Musée d'Orsay", .lowerRight),
        ("Luxembourg Gardens", .below), ("Sainte-Chapelle", .left), ("Place des Vosges", .upperLeft),
        ("Grand Palais", .lowerLeft), ("Luxor Obelisk", .below), ("Place Vendôme", .left),
        ("Buttes-Chaumont Park", .above), ("Jardin des Plantes", .right), ("La Villette Park", .right),
        ("Palais de Chaillot", .lowerRight), ("Montsouris Park", .left), ("Stade de France", .right),
        ("Bois de Boulogne", .left), ("Bois de Vincennes", .right), ("Parc des Princes", .lowerLeft),
        ("Basilica of Saint-Denis", .upperLeft),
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
