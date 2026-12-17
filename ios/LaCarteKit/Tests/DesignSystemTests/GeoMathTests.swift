import APIClient
import CoreGraphics
import Foundation
import Testing

@testable import DesignSystem

/// Spec 056 AC 22: the location card's geometry matches the API's reference (`geo.py`) on the shared fixtures, as the
/// web's `geoMap.ts` does.
struct GeoMathTests {
  typealias Viewport = PlaceMap.Viewport

  /// One row of `api/tests/fixtures/geo/taps.json`: a tap on a map in a frame, and what it means.
  struct Tap: Decodable {
    struct Point: Decodable { var x: Double, y: Double }
    struct Size: Decodable { var w: Double, h: Double }
    struct Window: Decodable { var x: Double, y: Double, zoom: Double }
    struct Position: Decodable { var lat: Double, lon: Double }
    var map: String
    var frame: Size
    var viewport: Window
    var target: Position
    var tap: Point
    var unit: Point
    var lat: Double
    var lon: Double
    var km: Double
    var verdict: String
  }

  static let fixtures = URL(filePath: #filePath)
    .deletingLastPathComponent().appending(path: "../../../../api/tests/fixtures/geo").standardized

  static let taps: [Tap] = {
    let data = try! Data(contentsOf: fixtures.appending(path: "taps.json"))
    return try! JSONDecoder().decode([Tap].self, from: data)
  }()

  static let maps = ["france": AreaMap.franceFixture, "paris": .parisFixture, "world": .worldFixture]

  @Test(arguments: taps.indices)
  func aTapMeansWhatTheAPISays(_ index: Int) throws {
    let row = Self.taps[index]
    let map = try #require(Self.maps[row.map])
    let viewport = Viewport(
      size: CGSize(width: row.frame.w, height: row.frame.h), zoom: row.viewport.zoom,
      center: CGPoint(x: row.viewport.x, y: row.viewport.y), maxZoom: map.maxZoom, clamp: .center
    )
    let unit = viewport.unit(CGPoint(x: row.tap.x, y: row.tap.y))
    #expect(abs(unit.x - row.unit.x) < 1e-5 && abs(unit.y - row.unit.y) < 1e-5, "\(index): unit \(unit)")
    let position = GeoMath.unproject(map, unit)
    #expect(abs(position.lat - row.lat) < 1e-5 && abs(position.lon - row.lon) < 1e-5, "\(index): \(position)")
    let km = GeoMath.haversineKm(position, (row.target.lat, row.target.lon))
    #expect(abs(km - row.km) < 0.002, "\(index): \(km) km")
    let target = Geo(
      angle: .place, map: row.map, version: map.version, lat: row.target.lat, lon: row.target.lon,
      start: GeoStart(x: 0, y: 0, halfWidth: 1)
    )
    #expect(GeoMath.verdict(map: map, target: target, pick: unit) == row.verdict, "\(index)")
  }

  /// Projecting a position and back gives it again; the fixture cards' targets lie on their maps.
  @Test func projectsAndUnprojects() throws {
    for card in [Card].geoFixtures {
      let geo = try #require(card.geo)
      let map = try #require(Self.maps[geo.map])
      let point = GeoMath.project(map, lat: geo.lat, lon: geo.lon)
      #expect(abs(point.x) <= 1 && abs(point.y) <= 1, "\(card.front)")
      let back = GeoMath.unproject(map, point)
      #expect(abs(back.lat - geo.lat) < 1e-9 && abs(back.lon - geo.lon) < 1e-9)
    }
    #expect(GeoMath.project(.worldFixture, lat: 0, lon: 90) == CGPoint(x: 0.5, y: 0))
  }

  /// One row of `api/tests/fixtures/geo/distances.json`: a distance and its text, as `geo.py` writes it.
  struct Distance: Decodable {
    var km: Double
    var text: String
  }

  static let distances: [Distance] = {
    let data = try! Data(contentsOf: fixtures.appending(path: "distances.json"))
    return try! JSONDecoder().decode([Distance].self, from: data)
  }()

  /// AC 22: one decimal under 10 km, whole km with a thousands separator above, halves rounded up, like `geo.py`.
  @Test(arguments: distances.indices)
  func distanceTextMatchesTheAPI(_ index: Int) {
    let row = Self.distances[index]
    #expect(GeoMath.distanceText(row.km) == row.text, "\(row.km) km")
  }

  /// No pin, no verdict (gave up).
  @Test func noPinNoVerdict() throws {
    let lyon = try #require([Card].geoFixtures[0].geo)
    #expect(GeoMath.verdict(map: .franceFixture, target: lyon, pick: nil) == nil)
    let onTarget = GeoMath.project(.franceFixture, lat: lyon.lat, lon: lyon.lon)
    #expect(GeoMath.verdict(map: .franceFixture, target: lyon, pick: onTarget) == "Right")
  }

  /// Decision 7, AC 11: a card starts centred on its `start` at zoom `1 / half_width`, so the place-it target lies
  /// 30–60 % of the way from the centre to the nearer edge, and the name-it target at the centre.
  @Test func startViewport() throws {
    let size = CGSize(width: 342, height: 470)
    for card in [Card].geoFixtures {
      let geo = try #require(card.geo)
      let map = try #require(Self.maps[geo.map])
      let viewport = GeoMath.startViewport(geo.start, map: map, size: size)
      #expect(abs(viewport.zoom - 1 / geo.start.halfWidth) < 1e-9)
      #expect(viewport.center == CGPoint(x: geo.start.x, y: geo.start.y))
      let unit = GeoMath.project(map, lat: geo.lat, lon: geo.lon)
      let target = viewport.point(unit.x, unit.y)
      let fromMiddle = hypot(target.x - size.width / 2, target.y - size.height / 2) / (size.width / 2)
      if geo.angle == .place {
        #expect(fromMiddle >= 0.3 - 1e-4 && fromMiddle <= 0.6 + 1e-4, "\(card.front): \(fromMiddle)")
      } else {
        #expect(fromMiddle < 1e-4, "\(card.front)")
      }
    }
  }

  /// AC 12: a geo map zooms within 1…`max_zoom` and pans its centre within −1…1 at any zoom.
  @Test func geoClamp() {
    let size = CGSize(width: 342, height: 470)
    let far = Viewport(size: size, zoom: 200, center: CGPoint(x: 3, y: -3), maxZoom: 24, clamp: .center).clamped()
    #expect(far == Viewport(size: size, zoom: 24, center: CGPoint(x: 1, y: -1), maxZoom: 24, clamp: .center))
    let fitted = Viewport(size: size, center: CGPoint(x: -0.8, y: 0.9), maxZoom: 24, clamp: .center).clamped()
    #expect(fitted.center == CGPoint(x: -0.8, y: 0.9))
    #expect(fitted.panned(by: CGSize(width: -1_000, height: 0)).center.x == 1)
    #expect(fitted.zoomed(by: 100, at: CGPoint(x: 171, y: 235)).zoom == 24)
  }

  /// Decision 8: a tap within 22 pt of the pin's centre confirms it.
  @Test func pinHitTest() {
    let viewport = Viewport(size: CGSize(width: 342, height: 470), maxZoom: 24, clamp: .center)
    let pin = CGPoint(x: 0.1, y: 0.1)
    let mark = viewport.point(pin.x, pin.y)
    #expect(GeoMath.isOnPin(CGPoint(x: mark.x + 22, y: mark.y), pin: pin, viewport: viewport))
    #expect(!GeoMath.isOnPin(CGPoint(x: mark.x + 16, y: mark.y + 16), pin: pin, viewport: viewport))
  }

  /// Decision 9: the reveal frames the answer and the pick 44 pt inside the sides and 64 pt inside the top and
  /// bottom, never past the start zoom, whatever the zoom while hidden; the answer alone at the start zoom.
  @Test func revealViewport() throws {
    let size = CGSize(width: 402, height: 470)
    let lyon = try #require([Card].geoFixtures[0].geo)
    let map = AreaMap.franceFixture
    let startZoom = 1 / lyon.start.halfWidth
    let answer = GeoMath.project(map, lat: lyon.lat, lon: lyon.lon)
    let pick = CGPoint(x: 0.523157, y: -0.086152)  // taps.json: 149 km away
    let framed = GeoMath.revealViewport(size: size, map: map, start: lyon.start, answer: answer, pick: pick)
    let inside = CGRect(origin: .zero, size: size).insetBy(dx: 44 - 1e-6, dy: 64 - 1e-6)
    for point in [answer, pick] {
      let drawn = framed.point(point.x, point.y)
      #expect(inside.contains(drawn), "\(drawn)")
    }
    #expect(framed.zoom <= startZoom)
    #expect(framed.center == CGPoint(x: (answer.x + pick.x) / 2, y: (answer.y + pick.y) / 2))
    let near = CGPoint(x: answer.x + 0.001, y: answer.y)
    let closeBy = GeoMath.revealViewport(size: size, map: map, start: lyon.start, answer: answer, pick: near)
    #expect(abs(closeBy.zoom - startZoom) < 1e-9, "\(closeBy)")
    let alone = GeoMath.revealViewport(size: size, map: map, start: lyon.start, answer: answer, pick: nil)
    #expect(abs(alone.zoom - startZoom) < 1e-9, "\(alone)")
    #expect(hypot(alone.center.x - answer.x, alone.center.y - answer.y) < 1e-12, "\(alone)")
  }

  @Test func aMapIsLabelledByWhatItShows() {
    #expect(GeoMap.label(.franceFixture) == "Map of France")
    #expect(GeoMap.label(.parisFixture) == "Map of Paris")
    #expect(GeoMap.label(.worldFixture) == "World map")
  }
}
