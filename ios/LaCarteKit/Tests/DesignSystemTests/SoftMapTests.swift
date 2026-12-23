import CoreGraphics
import SwiftUI
import Testing

@testable import APIClient
@testable import DesignSystem

/// Spec 057: the place map's clear area and slot cap (AC 2–4, N1), the city base's shapes (AC 8, N2) and their cache
/// (AC 9). The web's `placeMap.ts` / `geoShape.ts` tests check the same cases with the same numbers.
struct SoftMapTests {
  typealias Viewport = PlaceMap.Viewport

  static let map = NetworkMap.parisFixture

  static func fades(top: CGFloat = 80, bottom: CGFloat = 80, x: CGFloat) -> EdgeInsets {
    EdgeInsets(top: top, leading: x, bottom: bottom, trailing: x)
  }

  /// The place map as the card draws it: in its frame's visible slot, with the slot's fades.
  static func slotViewport(_ frame: CGSize, fades: EdgeInsets) -> Viewport {
    let slot = Viewport.slot(in: frame, fades: fades)
    return Viewport(size: slot.frame.size, insets: slot.fades)
  }

  static func expectClose(_ a: CGFloat, _ b: CGFloat, _ what: String) {
    #expect(abs(a - b) < 1e-9, "\(what): \(a) vs \(b)")
  }

  // MARK: AC 3, N1

  /// AC 3's four worked examples.
  @Test func theSlotIsCappedAtTheBasesEdgePerSide() {
    // 1600 × 700, fades 80/80, fadeX 112: s = 270, width capped to 864, height uncapped, all fades nominal.
    let wide = Viewport.slot(in: CGSize(width: 1600, height: 700), fades: Theme.Station.mapCardFades(width: 1600))
    #expect(Theme.Station.mapCardFadeX(width: 1600) == 112)
    Self.expectClose(wide.frame.width, 864, "wide width")
    Self.expectClose(wide.frame.minX, 368, "wide left")
    #expect(wide.frame.minY == 0 && wide.frame.height == 700)
    #expect(wide.fades == Self.fades(x: 112))

    // 390 × 500, fades 80/80/48: s = 147, width uncapped, height capped to 470.4, fades stay 80.
    let phone = Viewport.slot(in: CGSize(width: 390, height: 500), fades: Theme.Station.mapCardFades(width: 390))
    #expect(phone.frame.minX == 0 && phone.frame.width == 390)
    Self.expectClose(phone.frame.height, 470.4, "phone height")
    Self.expectClose(phone.frame.minY, 14.8, "phone top")
    #expect(phone.fades == Self.fades(x: 48))

    // 390 × 440: uncapped both ways.
    let short = Viewport.slot(in: CGSize(width: 390, height: 440), fades: Theme.Station.mapCardFades(width: 390))
    #expect(short.frame == CGRect(x: 0, y: 0, width: 390, height: 440))
    #expect(short.fades == Self.fades(x: 48))

    // 640 × 420 with the web's 128 top fade: s = 106, slot 339.2 × 339.2, all four fades 63.6 (0.6·s).
    let desk = Viewport.slot(in: CGSize(width: 640, height: 420), fades: Self.fades(top: 128, x: 64))
    Self.expectClose(desk.frame.width, 339.2, "desk width")
    Self.expectClose(desk.frame.height, 339.2, "desk height")
    Self.expectClose(desk.frame.midX, 320, "desk centre x")
    Self.expectClose(desk.frame.midY, 234, "desk centre y")
    for fade in [desk.fades.top, desk.fades.leading, desk.fades.bottom, desk.fades.trailing] {
      Self.expectClose(fade, 63.6, "desk fade")
    }
  }

  /// N1 3: the slot's own clear area keeps the frame's `s` and centre, so −1…1 is still the fitted view.
  @Test func theSlotKeepsTheFittedScale() {
    for (frame, s) in [(CGSize(width: 1600, height: 700), 270.0), (CGSize(width: 390, height: 500), 147)] {
      let viewport = Self.slotViewport(frame, fades: Theme.Station.mapCardFades(width: frame.width))
      Self.expectClose(viewport.fittedScale, s, "s in \(frame)")
    }
    let desk = Self.slotViewport(CGSize(width: 640, height: 420), fades: Self.fades(top: 128, x: 64))
    Self.expectClose(desk.fittedScale, 106, "s on the desk")
    Self.expectClose(desk.point(0, 0).x, desk.size.width / 2, "desk centre")
  }

  /// AC 3: at 1× and at any zoom or pan the slot shows nothing beyond ±1.6 units.
  @Test func theSlotNeverShowsPastTheBase() {
    let frames = [
      CGSize(width: 1600, height: 700), CGSize(width: 390, height: 500), CGSize(width: 390, height: 440),
      CGSize(width: 1280, height: 700),
    ]
    for frame in frames {
      let fitted = Self.slotViewport(frame, fades: Theme.Station.mapCardFades(width: frame.width))
      let corners = [CGPoint.zero, CGPoint(x: fitted.size.width, y: fitted.size.height)]
      var views = [fitted]
      for zoom in [2.0, 6, 16] {
        let zoomed = fitted.zoomed(by: zoom, at: CGPoint(x: fitted.size.width / 2, y: fitted.size.height / 2))
        for drag in [CGSize(width: 1e5, height: 1e5), CGSize(width: -1e5, height: -1e5)] {
          views.append(zoomed.panned(by: drag))
        }
      }
      views.append(fitted.panned(by: CGSize(width: 500, height: -500)))
      for view in views {
        for corner in corners {
          let unit = view.unit(corner)
          #expect(abs(unit.x) <= 1.6 + 1e-9 && abs(unit.y) <= 1.6 + 1e-9, "\(frame) at \(view.zoom)×: \(unit)")
        }
      }
    }
  }

  // MARK: AC 2

  /// AC 2: the fitted view puts every station dot in the clear area (iOS fades; and the web's 128 top fade).
  @Test func theFittedViewFitsTheClearArea() {
    let cases = [
      (CGSize(width: 390, height: 500), Theme.Station.mapCardFades(width: 390)),
      (CGSize(width: 1280, height: 700), Theme.Station.mapCardFades(width: 1280)),
      (CGSize(width: 1280, height: 700), Self.fades(top: 128, x: Theme.Station.mapCardFadeX(width: 1280))),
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

  /// AC 4: a far wrong pick on Châtelet: the framing keeps both marks 44 pt inside the clear area, and both names lie
  /// inside it.
  @Test func theRevealFramesInTheClearArea() throws {
    let answer = try #require(Self.map.stations.first { $0.name == "Châtelet" })
    let pick = try #require(Self.map.stations.first { $0.name == "Balard" })
    for frame in [CGSize(width: 390, height: 500), CGSize(width: 1280, height: 700)] {
      let viewport = Self.slotViewport(frame, fades: Theme.Station.mapCardFades(width: frame.width))
        .framing(answer: answer, pick: pick)
      let margin = viewport.clear.insetBy(dx: 44 - 1e-9, dy: 44 - 1e-9)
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
        #expect(viewport.clear.insetBy(dx: 8, dy: 8).contains(place.box), "\(frame): \(place.name)")
      }
    }
  }

  // MARK: AC 8, N2

  /// One point of the 390 × 500 phone's fitted view (`s` = 147) at zoom buckets 1, 4 and 16.
  static let buckets: [Double] = [1, 4, 16]
  static func unitsPerPt(_ bucket: Double) -> Double { 1 / (147 * bucket) }

  /// The sharpest turn's shorter segment, pt: 0 when no turn between consecutive segments of the closed ring is over
  /// 90°.
  static func sharpTurn(_ ring: [Double], unitsPerPt: Double) -> Double {
    let points = stride(from: 0, to: ring.count - 1, by: 2).map { CGPoint(x: ring[$0], y: ring[$0 + 1]) }
    let segments = zip(points, points.dropFirst() + points.prefix(1)).map { CGPoint(x: $1.x - $0.x, y: $1.y - $0.y) }
    return zip(segments, segments.dropFirst() + segments.prefix(1)).reduce(0) { worst, pair in
      let (u, v) = pair
      guard u.x * v.x + u.y * v.y < 0 else { return worst }
      return max(worst, min(hypot(u.x, u.y), hypot(v.x, v.y)) / unitsPerPt)
    }
  }

  /// AC 8: rings under 12 pt across are dropped, the rest smoothed; ring and point counts the web matches. Smoothed:
  /// no water turn sharper than 90° between segments a grid cell (6 pt) long, since its shore is stroked. Parks aren't
  /// held to it: the grid snap leaves some zero-width spikes (a strip along a road folded onto itself), which fill
  /// nothing and have no outline.
  @Test func theCityBaseIsShapedLikeLakesAndLand() {
    let base = Self.map.base
    var counts: [String] = []
    for bucket in Self.buckets {
      let u = Self.unitsPerPt(bucket)
      let shaped = GeoShape.cityBase(water: base.water, parks: base.parks, unitsPerPt: u)
      let water = shaped.water.flatMap(\.self), parks = shaped.parks.flatMap(\.self)
      let bigWater = base.water.flatMap(\.self).filter { GeoShape.extent($0) >= GeoShape.minLake * u }
      let bigParks = base.parks.flatMap(\.self).filter { GeoShape.extent($0) >= GeoShape.minLake * u }
      #expect(water.count <= bigWater.count, "bucket \(bucket): small water dropped")
      #expect(parks.count <= bigParks.count, "bucket \(bucket): small parks dropped")
      #expect(water.allSatisfy { $0.count >= 6 }, "bucket \(bucket): no water ring flattened to a line")
      #expect(
        water.allSatisfy { Self.sharpTurn($0, unitsPerPt: u) < GeoShape.grid }, "bucket \(bucket): water smoothed"
      )
      counts.append(
        "\(Int(bucket)): water \(water.count) rings \(water.map(\.count).reduce(0, +) / 2) points, "
          + "parks \(parks.count) rings \(parks.map(\.count).reduce(0, +) / 2) points"
      )
    }
    #expect(counts == Self.webCounts)
  }

  /// AC 8: the counts the web's `shapeCityBase` must return on the same fixture and scales (water rings the lake
  /// shaping flattens to under 3 points dropped, as here).
  static let webCounts = [
    "1: water 25 rings 4080 points, parks 39 rings 536 points",
    "4: water 121 rings 14848 points, parks 246 rings 5081 points",
    "16: water 206 rings 38808 points, parks 293 rings 15919 points",
  ]

  /// N2: the shore is kept to the base's clip inset by its own width.
  @Test func theShoreStaysOffTheClip() {
    let box = GeoShape.shoreBox(bound: 1.6, unitsPerPt: 0.01)
    #expect(abs(box.minX + 1.585) < 1e-12 && abs(box.maxY - 1.585) < 1e-12)
  }

  // MARK: AC 9

  /// AC 9: zooming within a half octave reuses the shapes; crossing into the next rebuilds them once.
  @MainActor @Test func theShapesAreRebuiltPerZoomBucket() {
    let cache = PlaceMap.BaseCache()
    var viewport = Viewport(size: CGSize(width: 390, height: 470.4), insets: Self.fades(x: 48))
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
