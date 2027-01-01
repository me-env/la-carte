import APIClient
import CoreGraphics
import Testing

@testable import DesignSystem

/// Spec 052 AC 5, 6, 11: a station map card on the Paris network map: its start framing, its offered names and its
/// roundels, on the API's map cards (Châtelet, La Défense), in square frames for the framing and on the frames drawn
/// (spec 061 N5: 402 × 340, 390 × 340, the 240-tall minimum) for the names and roundels. The web's `placeMap.ts` tests
/// the same rows.
@MainActor
struct StationMapZoomTests {
  typealias Viewport = PlaceMap.Viewport

  static let map = NetworkMap.parisFixture
  nonisolated static let cards = [Card].stationMapFixtures.compactMap(\.transit?.map)
  static let chatelet = cards[0]
  static let laDefense = cards[2]
  static let measure = StationMap.Layout.Measure.system(.large)
  /// The web's text measure (`web/tests/textBox.ts`), so both clients check the same table (AC 11): names at 13 px,
  /// 0.42 em a character; landmarks at 13 px semibold, 0.45 em (spec 066); 1.2 em high; rounded up.
  static let webMeasure = StationMap.Layout.Measure(
    label: { CGSize(width: ceil(CGFloat($0.unicodeScalars.count) * (13 * 0.42)), height: ceil(13 * 1.2)) },
    place: { CGSize(width: ceil(CGFloat($0.unicodeScalars.count) * (13 * 0.45)), height: ceil(13 * 1.2)) }
  )

  static func index(_ name: String?) -> Int {
    map.stations.firstIndex { $0.name == name }!
  }

  /// The shared tables' squares, then the bleed frames a station map card is drawn in (spec 061 N5): iPhone 17 Pro,
  /// 390 wide, a short stage's minimum.
  nonisolated static let frames = [
    CGSize(width: 340, height: 340), CGSize(width: 300, height: 300), CGSize(width: 402, height: 340),
    CGSize(width: 390, height: 340), CGSize(width: 402, height: 240),
  ]

  static func start(_ card: TransitMap, side: CGFloat) -> Viewport {
    start(card, CGSize(width: side, height: side))
  }

  static func start(_ card: TransitMap, _ frame: CGSize) -> Viewport {
    let target = map.stations[index(card.stations[0].name)]
    return .window(center: CGPoint(x: target.x, y: target.y), halfWidth: card.zoom!.halfWidth, size: frame)
  }

  /// The card's roundels at its start framing (spec 057 N11).
  static func roundels(_ card: TransitMap, _ viewport: Viewport) -> [StationMap.Layout.Roundel] {
    let roundels = placed(card, viewport)
    return roundels.served + roundels.others
  }

  /// The served roundels' rects, which the card's names keep clear of (N11).
  static func served(_ card: TransitMap, _ viewport: Viewport) -> [CGRect] {
    placed(card, viewport).served.map(\.rect)
  }

  static func placed(
    _ card: TransitMap, _ viewport: Viewport
  ) -> (served: [StationMap.Layout.Roundel], others: [StationMap.Layout.Roundel]) {
    PlaceMap.cardRoundels(
      map, card: card, target: index(card.stations[0].name), names: card.stations.dropFirst().compactMap(\.name).map(index),
      hidden: card.zoom?.hiddenPlaces ?? [], viewport: viewport, measure: measure
    )
  }

  /// The cards with a start framing (all but the lines card).
  nonisolated static let zoomCards = cards.indices.filter { cards[$0].zoom != nil }

  /// The card's offered names in `viewport`'s zoom bucket (spec 065), clear of `roundels` (drawn at `viewport`).
  static func names(
    _ card: TransitMap, _ viewport: Viewport, roundels: [CGRect], measure: StationMap.Layout.Measure = measure
  ) -> [PlaceMap.PlaceLabel] {
    PlaceMap.drawnLabels(
      map, layout: viewport.labelLayout(start: start(card, viewport.size)), target: index(card.stations[0].name),
      names: card.stations.dropFirst().compactMap(\.name).map(index), answer: nil, pick: nil,
      hidden: card.zoom?.hiddenPlaces ?? [], roundels: roundels.map { PlaceMap.PlaceLabel(name: "", box: $0, in: viewport) },
      measure: measure
    ).names
  }

  /// The names drawn at the start framing with the web's measure, each with the side it took ("Cité right").
  static func sides(_ card: TransitMap, _ frame: CGSize) -> [String] {
    let viewport = start(card, frame)
    let names = names(card, viewport, roundels: served(card, viewport), measure: webMeasure)
    let diameter = Theme.Station.placeSize(Theme.Station.placeDot, zoom: viewport.labelLayout(start: viewport).zoom)
    return names.map { name in
      let size = webMeasure.label(name.name)
      let side = PlaceMap.LabelSide.allCases.first { PlaceMap.labelOffset(diameter: diameter, size: size, $0) == name.offset }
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

  /// The "5 of 7" gate (Design notes): Châtelet at its start framing on the iPhone's 402 × 340 draws at least 5 of its
  /// 7 offered names, with its roundels shown.
  @Test func chateletDrawsMostOfItsNames() {
    let viewport = Self.start(Self.chatelet, Self.frames[2])
    let names = Self.names(Self.chatelet, viewport, roundels: Self.served(Self.chatelet, viewport))
    let offered = Self.chatelet.stations.dropFirst().compactMap(\.name)
    #expect(offered.count == 7)
    #expect(names.count >= 5, "\(names.map(\.name))")
  }

  /// AC 11: the web's table (`placeMap.test.ts`), with its measure: which names each card draws at its start framing, and
  /// on which side (laid out at the start's zoom, spec 065; no frame test).
  @Test func namesTakeTheSameSidesAsOnTheWeb() {
    for frame in [Self.frames[0], Self.frames[2], Self.frames[3]] {
      #expect(
        Self.sides(Self.chatelet, frame) == [
          "Hôtel de Ville upperRight", "Pont Neuf lowerLeft", "Cité right", "Les Halles right", "Louvre–Rivoli lowerLeft",
          "Pont Marie lowerLeft", "Pyramides upperRight",
        ]
      )
    }
    // Without 061 N5's 24 pt inset, 300² keeps all but Les Halles; Pyramides goes upper-left, away from a roundel.
    #expect(
      Self.sides(Self.chatelet, Self.frames[1]) == [
        "Hôtel de Ville upperRight", "Pont Neuf lowerLeft", "Cité lowerRight", "Louvre–Rivoli lowerLeft", "Pont Marie right",
        "Pyramides upperLeft",
      ]
    )
    #expect(
      Self.sides(Self.chatelet, Self.frames[4]) == ["Pont Neuf lowerLeft", "Cité below", "Louvre–Rivoli lowerLeft", "Pyramides right"]
    )
    for frame in Self.frames.dropLast() {
      #expect(Self.sides(Self.laDefense, frame) == ["Pont de Neuilly upperRight"])
    }
    #expect(Self.sides(Self.laDefense, Self.frames[4]) == ["Pont de Neuilly lowerLeft"])
  }

  /// AC 11: every name drawn is 24 inside the frame (spec 061 N5), clear of the target, the roundels and the other
  /// names, and nearer its own dot than any other dot.
  @Test(arguments: zoomCards, frames)
  func namesNeverCollide(_ card: Int, _ size: CGSize) {
    let card = Self.cards[card]
    let viewport = Self.start(card, size)
    let layout = viewport.labelLayout(start: viewport)
    let served = Self.served(card, viewport)
    let roundels = served.map { PlaceMap.PlaceLabel(name: "", box: $0, in: viewport).box(in: layout) }
    let names = Self.names(card, viewport, roundels: served)
    let target = Self.map.stations[Self.index(card.stations[0].name)]
    let targetBox = PlaceMap.markRect(center: layout.point(target.x, target.y), diameter: Theme.Station.mapTarget)
    let dots = Self.map.stations.map { layout.point($0.x, $0.y) }
    func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
      hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }
    for (i, name) in names.enumerated() {
      let box = name.box(in: layout)
      let grown = box.insetBy(dx: -4, dy: -4)
      #expect(!grown.intersects(targetBox), "\(name.name)")
      #expect(!roundels.contains { grown.intersects($0) }, "\(name.name)")
      #expect(!names[(i + 1)...].contains { grown.intersects($0.box(in: layout)) }, "\(name.name)")
      let own = Self.index(name.name)
      let nearest = dots.indices.min { distance(dots[$0], box) < distance(dots[$1], box) }
      #expect(nearest == own, "\(name.name)")
    }
  }

  /// Decision 5, per zoom bucket (spec 065): names show in the buckets laid out from 3× on, the first from 2^1.75 ≈ 3.36×.
  /// In a large frame, so that there the neighbours sit clear of the target.
  @Test func noNamesBelowTheBucketLaidOutAt3x() {
    var viewport = Self.start(Self.chatelet, side: 1000)
    viewport.zoom = 3.3
    #expect(Self.names(Self.chatelet, viewport.clamped(), roundels: []).isEmpty)
    viewport.zoom = 3.4
    #expect(!Self.names(Self.chatelet, viewport.clamped(), roundels: []).isEmpty)
  }

  /// Spec 057 N11, AC 14, on the frames drawn (spec 061 N5): at the start framing every card's roundels sit on their
  /// own line's drawn stroke, wholly inside the frame inset by `mapFeather`; the asked station's lines all have one and
  /// come first; none is within 33 pt of the target's centre or on an offered name or a landmark.
  @Test(arguments: zoomCards, frames)
  func roundelsRideTheirStrokesServedFirstClearOfTheTargetAndLabels(_ index: Int, _ size: CGSize) {
    let card = Self.cards[index]
    let viewport = Self.start(card, size)
    let roundels = Self.roundels(card, viewport)
    let target = Self.index(card.stations[0].name)
    let inner = CGRect(origin: .zero, size: size).insetBy(dx: Theme.Station.mapFeather, dy: Theme.Station.mapFeather)
    let scene = PlaceMap.roundelScene(Self.map, viewport: viewport, target: target, inner: inner)
    let served = card.lines.map(\.line).filter { line in
      Self.map.edges.contains { ($0.a == target || $0.b == target) && $0.lines.contains(line) }
    }
    #expect(Array(roundels.map(\.line.line).prefix(served.count)) == served, "\(card.stations[0].name ?? "")")
    let labels = PlaceMap.drawnLabels(
      Self.map, layout: viewport.labelLayout(start: viewport), target: target,
      names: card.stations.dropFirst().compactMap(\.name).map(Self.index), answer: nil, pick: nil,
      hidden: card.zoom?.hiddenPlaces ?? [],
      roundels: Self.served(card, viewport).map { PlaceMap.PlaceLabel(name: "", box: $0, in: viewport) },
      measure: Self.measure
    )
    for roundel in roundels {
      let center = CGPoint(x: roundel.rect.midX, y: roundel.rect.midY)
      #expect(inner.contains(roundel.rect), "\(roundel.line.line) in the fade (spec 061 N5)")
      #expect(Set(card.lines.map(\.line)).contains(roundel.line.line))
      let onStroke = scene.strokes.filter { $0.line.line == roundel.line.line }.contains { stroke in
        zip(stroke.points, stroke.points.dropFirst()).contains { StationMapLayoutTests.distance(center, $0, $1) < 0.01 }
      }
      #expect(onStroke, "\(roundel.line.line) off its stroke")
      #expect(StationMap.Layout.distance(scene.target, roundel.rect) >= 33, "\(roundel.line.line) by the target")
      let boxes = labels.names.map { $0.box(in: viewport) } + labels.places.flatMap { $0.boxes(in: viewport) }
      #expect(!boxes.contains { StationMap.overlaps($0, roundel.rect) }, "\(roundel.line.line) on a label")
    }
  }

  /// Spec 057 N12 re-derived for spec 061 N5 (`inner` the frame inset by 40 at every size, the onward fallback), as
  /// the web's shared tables: Châtelet's roundels at its start framing.
  @Test(arguments: zip(frames, [
    ["1", "4", "7", "11", "14", "3", "10"], ["1", "4", "7", "11", "14"], ["1", "4", "7", "11", "14", "3", "10"],
    ["1", "4", "7", "11", "14", "3", "10"], ["1", "4", "7", "11", "14", "3"],
  ]))
  func chateletRoundelsOnEveryFrame(_ frame: CGSize, _ lines: [String]) {
    #expect(Self.roundels(Self.chatelet, Self.start(Self.chatelet, frame)).map(\.line.line) == lines)
  }

  /// The other cards' start roundels on the same frames. Grands Boulevards' 3, and its 7 on the bleed frames (spec 057
  /// AC 14), come from the onward fallback: no 12 / 24 / 36 pt step of theirs is clear of the station dots.
  @Test func otherCardsRoundelsOnEveryFrame() {
    let boulevards = ["8", "9", "1", "3", "4", "5", "7", "11", "12", "14"]
    let republique = ["3", "5", "8", "9", "11", "2", "4"]
    let sentier = ["3", "1", "4", "5", "7", "8", "9", "11", "14"]
    let sentierBleed = ["3", "1", "4", "5", "7", "8", "9", "11", "12", "14"]
    // Spec 061 N5, a roundel's whole box inside `inner`: on the squares Grands Boulevards' 5 (and 12 at 300²) and
    // République's 7 (and 4 at 300²) find no place; on 402 × 240 Grands Boulevards' 12 meets a name (no inset, 065).
    // Spec 066: the other lines' roundels keep clear of the landmarks too: Sentier's 11 at 300²; Grands Boulevards'
    // 12 finds room on 402 × 240 again.
    let expected: [(Int, [[String]])] = [
      (2, Array(repeating: ["1"], count: 5)),
      (3, [
        boulevards.filter { $0 != "5" }, boulevards.filter { !["5", "12"].contains($0) }, boulevards, boulevards,
        ["8", "9", "1", "5", "7", "11", "12", "14"],
      ]),
      (4, [republique, Array(republique.dropLast()), republique, republique, ["3", "5", "8", "9", "11", "2", "14"]]),
      (5, [sentier, sentier.filter { $0 != "11" }, sentierBleed, sentierBleed, ["3", "1", "5", "8", "9", "11", "14"]]),
    ]
    for (card, lists) in expected {
      for (frame, lines) in zip(Self.frames, lists) {
        let got = Self.roundels(Self.cards[card], Self.start(Self.cards[card], frame)).map(\.line.line)
        #expect(got == lines, "\(Self.cards[card].stations[0].name ?? "") \(frame)")
      }
    }
  }
}
