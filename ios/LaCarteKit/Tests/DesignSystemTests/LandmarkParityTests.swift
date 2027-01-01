@testable import APIClient
import CoreGraphics
import Foundation
import Testing

@testable import DesignSystem

/// Spec 066 AC 12: the tables the web's `placeMap.test.ts` checks too, with its text measure
/// (`StationMapZoomTests.webMeasure`): each kept landmark and the side its name took, nil for a marker alone.
@MainActor
struct LandmarkParityTests {
  typealias Viewport = PlaceMap.Viewport
  typealias Side = PlaceMap.LabelSide

  static let map = NetworkMap.parisFixture
  static let measure = StationMapZoomTests.webMeasure

  static func sides(_ places: [PlaceMap.Landmark]) -> [(String, Side?)] {
    places.map { place in
      let size = measure.place(place.name)
      let side = place.label.flatMap { label in
        PlaceMap.landmarkSides.first { PlaceMap.labelOffset(diameter: Theme.Station.placeLandmark, size: size, $0) == label }
      }
      return (place.name, side)
    }
  }

  static func expectTable(_ got: [(String, Side?)], _ expected: [(String, Side?)]) {
    #expect(got.map(\.0) == expected.map(\.0))
    for ((name, side), (_, want)) in zip(got, expected) {
      #expect(side == want, "\(name)")
    }
  }

  /// AC 3, 12: the Paris place fixture laid out for 3.8× (3.36×) in 390 × 340: 25 markers, six with a name.
  @Test func parisAt336() {
    let layout = Viewport(
      size: CGSize(width: 390, height: 340), insets: Theme.Station.mapCardFades, zoom: 3.8
    ).labelLayout()
    let places = PlaceMap.visiblePlaces(Self.map, hidden: [], viewport: layout, measure: Self.measure.place)
    let alone = [
      "Eiffel Tower", "Louvre", "Notre-Dame", "Sacré-Cœur", "Arc de Triomphe", "Panthéon", "Pompidou Centre",
      "Palais Garnier", "Musée d'Orsay", "Luxembourg Gardens", "Montparnasse Tower", "Place des Vosges", "Grand Palais",
      "Luxor Obelisk", "Buttes-Chaumont Park", "Jardin des Plantes",
    ].map { ($0, nil as Side?) }
    Self.expectTable(
      Self.sides(places),
      alone + [
        ("La Villette Park", .upperRight), ("Moulin Rouge", nil), ("Montsouris Park", nil), ("Catacombs", nil),
        ("Stade de France", .right), ("Bois de Boulogne", .left), ("Bois de Vincennes", .right),
        ("Parc des Princes", .upperLeft), ("Basilica of Saint-Denis", .right),
      ]
    )
  }

  static let anvers: TransitMap = {
    let url = Bundle.module.url(forResource: "anvers-map", withExtension: "json")!
    return try! JSONDecoder.api.decode(Card.self, from: Data(contentsOf: url)).transit!.map!
  }()

  /// AC 1, 12: the Anvers map card in 390 × 340, at its start: its offered names, and Sacré-Cœur above its marker,
  /// away from the ring.
  @Test func anversMapCard() {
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
    let labels = PlaceMap.drawnLabels(
      Self.map, layout: start.labelLayout(start: start), target: target, names: names, answer: nil, pick: nil,
      hidden: card.zoom?.hiddenPlaces ?? [],
      roundels: served.map { PlaceMap.PlaceLabel(name: $0.line.line, box: $0.rect, in: start) }, measure: Self.measure
    )
    #expect(labels.names.map(\.name) == ["Barbès–Rochechouart", "Pigalle", "La Chapelle"])
    Self.expectTable(
      Self.sides(labels.places),
      [
        ("Eiffel Tower", .right), ("Louvre", .left), ("Notre-Dame", .lowerRight), ("Sacré-Cœur", .above),
        ("Arc de Triomphe", .right), ("Panthéon", .below), ("Pompidou Centre", .lowerRight), ("Palais Garnier", .left),
        ("Musée d'Orsay", .lowerRight), ("Luxembourg Gardens", .below), ("Montparnasse Tower", .lowerLeft),
        ("Sainte-Chapelle", .left), ("Place des Vosges", .upperLeft), ("Canal Saint-Martin", .right),
        ("Champ de Mars", .below), ("Grand Palais", .lowerLeft), ("Luxor Obelisk", .below), ("Place Vendôme", .left),
        ("Buttes-Chaumont Park", .above), ("Jardin des Plantes", .right), ("La Villette Park", .right),
        ("Palais de Chaillot", .lowerRight), ("Montsouris Park", .left), ("Catacombs", .upperRight),
        ("Stade de France", .right), ("Bois de Boulogne", .left), ("Bois de Vincennes", .right),
        ("Parc des Princes", .lowerLeft), ("Basilica of Saint-Denis", .upperLeft),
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
    #expect(lines(cards[3]) == ["8", "9", "1", "5", "7", "11", "14"])
    #expect(lines(cards[4]) == ["3", "5", "8", "9", "11", "2", "14"])
    #expect(lines(cards[5]) == ["3", "5", "8", "11"])
  }

  /// 049's static square with the web's measure: Grands Boulevards' and Sentier's 11 give way to the markers, as on
  /// the web (`transitMap.test.ts`).
  @Test func staticSquareRoundelsWithTheWebsMeasure() {
    func lines(_ map: TransitMap) -> [String] { StationMap.Layout(map, measure: Self.measure).roundels.map(\.line.line) }
    let maps = StationMapLayoutTests.maps
    #expect(lines(maps[3]) == ["8", "9", "1", "3", "4", "7", "12", "14"])
    #expect(lines(maps[5]) == ["3", "1", "4", "5", "7", "8", "9", "14"])
  }
}
