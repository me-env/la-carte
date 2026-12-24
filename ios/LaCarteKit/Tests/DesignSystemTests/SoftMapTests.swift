import CoreGraphics
import SwiftUI
import Testing

@testable import APIClient
@testable import DesignSystem

/// Spec 057: the place map's clear area and fades (AC 2–4, N4, N8), its landmarks (N10), the city base's shapes
/// (AC 8) and their cache (AC 9). The web's `placeMap.ts` / `geoShape.ts` tests check the same cases with the same
/// numbers.
struct SoftMapTests {
  typealias Viewport = PlaceMap.Viewport

  static let map = NetworkMap.parisFixture

  static func fades(top: CGFloat = 80, bottom: CGFloat = 80, x: CGFloat) -> EdgeInsets {
    EdgeInsets(top: top, leading: x, bottom: bottom, trailing: x)
  }

  /// The place map as the card draws it: the whole frame, with its fades.
  static func slotViewport(_ frame: CGSize, fades: EdgeInsets) -> Viewport {
    Viewport(size: frame, insets: Viewport.fades(in: frame, nominal: fades))
  }

  static func expectClose(_ a: CGFloat, _ b: CGFloat, _ what: String) {
    #expect(abs(a - b) < 1e-9, "\(what): \(a) vs \(b)")
  }

  // MARK: AC 3, N4, N8

  /// AC 3's worked examples: fades and `s` on the whole frame (no cap).
  @Test func theFadesAndScaleOnTheWholeFrame() {
    let cases: [(CGSize, EdgeInsets, (top: CGFloat, side: CGFloat, s: CGFloat))] = [
      (CGSize(width: 1600, height: 700), Theme.Station.mapCardFades(width: 1600), (80, 112, 270)),
      (CGSize(width: 390, height: 500), Theme.Station.mapCardFades(width: 390), (80, 48, 147)),
      (CGSize(width: 390, height: 440), Theme.Station.mapCardFades(width: 390), (79.2, 48, 140.8)),
      (CGSize(width: 640, height: 420), Self.fades(top: 128, x: 64), (75.6, 64, 134.4)),
      (CGSize(width: 640, height: 273), Self.fades(top: 128, x: 64), (49.14, 64, 87.36)),
    ]
    for (frame, nominal, expected) in cases {
      let viewport = Self.slotViewport(frame, fades: nominal)
      Self.expectClose(viewport.insets.top, expected.top, "top in \(frame)")
      Self.expectClose(viewport.insets.bottom, expected.top, "bottom in \(frame)")
      #expect(viewport.insets.leading == expected.side && viewport.insets.trailing == expected.side, "\(frame)")
      Self.expectClose(viewport.fittedScale, expected.s, "s in \(frame)")
    }
    Self.expectClose(
      Self.slotViewport(CGSize(width: 640, height: 273), fades: Self.fades(top: 128, x: 64)).revealMargin, 43.68,
      "low margin"
    )
  }

  /// N4: an iPhone SE's short place slot (375 × 300) gets 54/54/48 fades and `s` = 96.
  @Test func aShortSlotShrinksItsTopAndBottomFades() {
    let viewport = Self.slotViewport(CGSize(width: 375, height: 300), fades: Theme.Station.mapCardFades(width: 375))
    Self.expectClose(viewport.insets.top, 54, "top")
    Self.expectClose(viewport.insets.bottom, 54, "bottom")
    #expect(viewport.insets.leading == 48)
    Self.expectClose(viewport.fittedScale, 96, "s")
    #expect(viewport.revealMargin == 44)
  }

  /// How much of the base the base fade covers at a unit point: the most of any band over it.
  static func baseFadeCover(_ p: CGPoint) -> CGFloat {
    PlaceMap.baseFade.compactMap { band in
      let r = band.rect
      guard p.x >= r.minX - 1e-12, p.x <= r.maxX + 1e-12, p.y >= r.minY - 1e-12, p.y <= r.maxY + 1e-12 else {
        return nil
      }
      let along = CGPoint(x: band.clear.x - band.paper.x, y: band.clear.y - band.paper.y)
      let t = ((p.x - band.paper.x) * along.x + (p.y - band.paper.y) * along.y) / (along.x * along.x + along.y * along.y)
      return 1 - t
    }
    .max() ?? 0
  }

  /// AC 3 (N8): a base point within ±1.2 is uncovered, one at ±1.6 fully covered, linear between, per axis.
  @Test func theBaseFadesBetweenOnePointTwoAndOnePointSix() {
    for p in [CGPoint.zero, CGPoint(x: 1.2, y: 0), CGPoint(x: -1.1, y: 1.19), CGPoint(x: 0.5, y: -1.2)] {
      Self.expectClose(Self.baseFadeCover(p), 0, "\(p)")
    }
    for p in [CGPoint(x: 1.6, y: 0), CGPoint(x: -1.6, y: 0.3), CGPoint(x: 0, y: -1.6), CGPoint(x: 1.6, y: 1.6)] {
      Self.expectClose(Self.baseFadeCover(p), 1, "\(p)")
    }
    Self.expectClose(Self.baseFadeCover(CGPoint(x: 1.4, y: 0.5)), 0.5, "halfway right")
    Self.expectClose(Self.baseFadeCover(CGPoint(x: 0.3, y: -1.5)), 0.75, "most of the way up")
    #expect(Self.map.stations.allSatisfy { abs($0.x) <= 1 && abs($0.y) <= 1 }, "no track meets the fade")
  }

  /// N8: the fitted view doesn't pan, on the whole frame.
  @Test func theFittedViewDoesNotPan() {
    let fitted = Self.slotViewport(CGSize(width: 390, height: 500), fades: Theme.Station.mapCardFades(width: 390))
    #expect(fitted.panned(by: CGSize(width: 500, height: -500)).center == .zero)
  }

  // MARK: AC 2

  /// AC 2: the fitted view puts every station dot in the clear area (iOS fades; and the web's 128 top fade).
  @Test func theFittedViewFitsTheClearArea() {
    let cases = [
      (CGSize(width: 390, height: 500), Theme.Station.mapCardFades(width: 390)),
      (CGSize(width: 1280, height: 700), Theme.Station.mapCardFades(width: 1280)),
      (CGSize(width: 1280, height: 700), Self.fades(top: 128, x: Theme.Station.mapCardFadeX(width: 1280))),
      (CGSize(width: 640, height: 273), Self.fades(top: 128, x: 64)),
    ]
    for (frame, fades) in cases {
      let viewport = Self.slotViewport(frame, fades: fades)
      let clear = viewport.clear.insetBy(dx: -1e-9, dy: -1e-9)
      for station in Self.map.stations {
        #expect(clear.contains(viewport.point(station.x, station.y)), "\(station.name) in \(frame)")
      }
    }
  }

  // MARK: AC 4

  /// AC 4: a far wrong pick on Châtelet: the framing keeps both marks the reveal margin inside the clear area at a zoom
  /// of 1 or more, and both names lie inside it.
  @Test func theRevealFramesInTheClearArea() throws {
    let answer = try #require(Self.map.stations.first { $0.name == "Châtelet" })
    let pick = try #require(Self.map.stations.first { $0.name == "Balard" })
    let cases = [
      (CGSize(width: 390, height: 500), Theme.Station.mapCardFades(width: 390), 44.0),
      (CGSize(width: 1280, height: 700), Theme.Station.mapCardFades(width: 1280), 44),
      (CGSize(width: 640, height: 273), Self.fades(top: 128, x: 64), 43.68),
    ]
    for (frame, fades, m) in cases {
      let viewport = Self.slotViewport(frame, fades: fades).framing(answer: answer, pick: pick)
      Self.expectClose(viewport.revealMargin, m, "margin in \(frame)")
      #expect(viewport.zoom >= 1)
      let margin = viewport.clear.insetBy(dx: m - 1e-9, dy: m - 1e-9)
      let a = viewport.point(answer.x, answer.y), p = viewport.point(pick.x, pick.y)
      #expect(margin.contains(a) && margin.contains(p), "\(frame): \(a), \(p) in \(viewport.clear)")

      func mark(_ point: CGPoint, _ diameter: CGFloat) -> PlaceMap.LabelMark {
        PlaceMap.LabelMark(center: point, diameter: diameter, size: CGSize(width: 70, height: 18))
      }
      let labels = PlaceMap.placeLabels(
        Self.map, hidden: [], viewport: viewport, measure: { _ in CGSize(width: 60, height: 12) },
        answer: mark(a, Theme.Station.mapTarget), pick: mark(p, Theme.Station.placeSelected)
      )
      let names = try [#require(labels.answer), #require(labels.pick)]
      for name in names {
        #expect(viewport.clear.contains(name), "\(frame): name \(name) in \(viewport.clear)")
      }
      for place in labels.places {
        let bounds = CGRect(origin: .zero, size: frame).insetBy(dx: 24, dy: 24)
        #expect(bounds.contains(place.box), "\(frame): \(place.name)")
      }
    }
  }

  /// AC 4 (N4): on the short 640 × 273 slot a near pick, 0.02 units off, zooms in past 1× until the two stand apart.
  @Test func aNearPickZoomsInOnAShortSlot() throws {
    let answer = try #require(Self.map.stations.first { $0.name == "Châtelet" })
    let pick = NetworkMapStation(name: "Near", x: answer.x + 0.02, y: answer.y)
    let viewport = Self.slotViewport(CGSize(width: 640, height: 273), fades: Self.fades(top: 128, x: 64))
      .framing(answer: answer, pick: pick)
    let a = viewport.point(answer.x, answer.y), p = viewport.point(pick.x, pick.y)
    #expect(viewport.zoom > 1)
    #expect(hypot(a.x - p.x, a.y - p.y) >= 20)
  }

  // MARK: N10

  /// N10: on the place wrong state (Châtelet, pick Les Halles) Notre-Dame keeps its label, in a fade if need be, and
  /// every landmark stays `placeFadeMin` inside the frame.
  @MainActor @Test func notreDameIsLabelledOnTheWrongState() throws {
    let answer = try #require(Self.map.stations.first { $0.name == "Châtelet" })
    let pick = try #require(Self.map.stations.first { $0.name == "Les Halles" })
    let frame = CGSize(width: 402, height: 480)
    let viewport = Self.slotViewport(frame, fades: Theme.Station.mapCardFades(width: frame.width))
      .framing(answer: answer, pick: pick)
    let measure = StationMap.Layout.Measure.system(.large)
    func mark(_ station: NetworkMapStation, _ diameter: CGFloat) -> PlaceMap.LabelMark {
      PlaceMap.LabelMark(
        center: viewport.point(station.x, station.y), diameter: diameter, size: measure.label(station.name)
      )
    }
    let labels = PlaceMap.placeLabels(
      Self.map, hidden: [], viewport: viewport, measure: { measure.place($0.uppercased()) },
      answer: mark(answer, Theme.Station.mapTarget),
      pick: mark(pick, Theme.Station.placeSelected + 2 * Theme.Station.placeSelectedHalo)
    )
    #expect(labels.places.map(\.name).contains("Notre-Dame"), "\(labels.places.map(\.name))")
    let bounds = CGRect(origin: .zero, size: frame).insetBy(dx: 24, dy: 24)
    #expect(labels.places.allSatisfy { bounds.contains($0.box) })
  }

  // MARK: AC 8

  /// One point of the 390 × 500 phone's fitted view (`s` = 147) at zoom buckets 1, 4 and 16.
  static let buckets: [Double] = [1, 4, 16]
  static func unitsPerPt(_ bucket: Double) -> Double { 1 / (147 * bucket) }

  /// AC 8: rings under 12 pt across are dropped; polygon, ring and point counts as the web's.
  @Test func theCityBaseIsShapedLikeLakesAndLand() {
    let base = Self.map.base
    var counts: [String] = []
    for bucket in Self.buckets {
      let u = Self.unitsPerPt(bucket)
      let shaped = GeoShape.cityBase(water: base.water, parks: base.parks, unitsPerPt: u)
      let water = shaped.water.flatMap(\.self), parks = shaped.parks.flatMap(\.self)
      let bigWater = base.water.flatMap(\.self).filter { GeoShape.extent($0) >= GeoShape.minLake * u }
      let bigParks = base.parks.flatMap(\.self).filter { GeoShape.extent($0) >= GeoShape.minLake * u }
      #expect(water.count == bigWater.count, "bucket \(bucket): every water ring 12 pt across kept, the rest dropped")
      #expect(parks.count <= bigParks.count, "bucket \(bucket): small parks dropped")
      func count(_ polygons: [[[Double]]]) -> [Int] {
        [polygons.count, polygons.map(\.count).reduce(0, +), polygons.flatMap(\.self).map(\.count).reduce(0, +) / 2]
      }
      counts.append("\(Int(bucket)): water \(count(shaped.water)), parks \(count(shaped.parks))")
    }
    #expect(counts == Self.webCounts)
  }

  /// AC 8: the web's `shapeCityBase` on the same fixture and scales, (polygons, rings, points).
  static let webCounts = [
    "1: water [17, 25, 4080], parks [39, 39, 536]",
    "4: water [86, 123, 14852], parks [242, 246, 5081]",
    "16: water [117, 206, 38808], parks [269, 293, 15919]",
  ]

  // MARK: AC 9

  /// AC 9: zooming within a half octave reuses the shapes; crossing into the next rebuilds them once.
  @MainActor @Test func theShapesAreRebuiltPerZoomBucket() {
    let cache = PlaceMap.BaseCache()
    var viewport = Self.slotViewport(CGSize(width: 390, height: 500), fades: Theme.Station.mapCardFades(width: 390))
    func shape(at zoom: CGFloat) {
      viewport.zoom = zoom
      _ = cache.city(Self.map, unitsPerPt: viewport.unitsPerPt)
    }
    shape(at: 1)
    shape(at: 1.1)
    shape(at: 1.18)
    #expect(cache.shapings == 1)
    shape(at: 1.2)
    #expect(cache.shapings == 2)
    shape(at: 1.5)
    shape(at: 1.6)
    #expect(cache.shapings == 2)
    shape(at: 1.1)
    #expect(cache.shapings == 3)
  }
}
