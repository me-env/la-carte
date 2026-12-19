import APIClient
import CoreGraphics
import Foundation
import Testing

@testable import DesignSystem

/// Spec 056 design notes revision 2: the line map's shaping, case for case with the web's `geoShape.test.ts`.
struct GeoShapeTests {
  typealias Cell = GeoShape.Cell

  /// A ring's points as a set (start and direction don't matter).
  struct Point: Hashable {
    var x: Double
    var y: Double
  }

  static func pointSet(_ flat: [Double]) -> Set<Point> {
    Set(stride(from: 0, to: flat.count - 1, by: 2).map { Point(x: flat[$0], y: flat[$0 + 1]) })
  }

  static func rotated(_ flat: [Double], by: Int) -> [Double] {
    Array(flat[(2 * by)...] + flat[..<(2 * by)])
  }

  static func cellsFlat(_ cells: [Cell]) -> [Double] {
    cells.flatMap { [Double($0.x), Double($0.y)] }
  }

  static func cells(_ pairs: [(Int, Int)]) -> [Cell] {
    pairs.map { Cell(x: $0.0, y: $0.1) }
  }

  /// The web's `geoShape.ts` on France at Brest's start (`Fixtures/make-geoShape-web.ts`).
  struct Web: Decodable {
    var unitsPerPt: Double
    var island: Int
    var lake: Int
    var cells: [[Int]]
    var land: [[Double]]
    var lakes: [[Double]]
    var rivers: [[Double]]
    var joinedRivers: Int
  }

  static func expectSame(_ swift: [[Double]], _ web: [[Double]], _ what: String) {
    #expect(swift.map(\.count) == web.map(\.count), "\(what): point counts")
    for (a, b) in zip(swift, web) where a.count == b.count {
      #expect(zip(a, b).allSatisfy { abs($0 - $1) < 1e-12 }, "\(what): points")
    }
  }

  @Test func theSamePointsAsTheWeb() throws {
    let url = try #require(Bundle.module.url(forResource: "geoShape-web", withExtension: "json"))
    let web = try JSONDecoder().decode(Web.self, from: Data(contentsOf: url))
    let france = AreaMap.franceFixture
    let island = france.land[web.island]
    #expect(GeoShape.snapRing(island[0], grid: GeoShape.grid * web.unitsPerPt).map { [$0.x, $0.y] } == web.cells)
    Self.expectSame(GeoShape.land(island, unitsPerPt: web.unitsPerPt), web.land, "land")
    Self.expectSame(GeoShape.lake(france.water[web.lake], unitsPerPt: web.unitsPerPt), web.lakes, "lake")
    let rivers = GeoShape.joinLines(france.rivers)
    #expect(rivers.count == web.joinedRivers)
    let shaped = GeoShape.lines(rivers, unitsPerPt: web.unitsPerPt, minPt: GeoShape.minRiver)
    Self.expectSame(Array(shaped.prefix(web.rivers.count)), web.rivers, "rivers")
  }

  @Test func zoomBucketRoundsTheZoomToAHalfOctave() {
    #expect(GeoShape.zoomBucket(1) == 1)
    #expect(GeoShape.zoomBucket(1.1) == 1)
    #expect(abs(GeoShape.zoomBucket(1.3) - 2.squareRoot()) < 1e-9)
    #expect(abs(GeoShape.zoomBucket(3) - 2 * 2.squareRoot()) < 1e-9)
    #expect(GeoShape.zoomBucket(3.9) == 4)
  }

  @Test func extentIsTheLargerSideAndLengthSumsTheSegments() {
    #expect(GeoShape.extent([0, 0, 3, 1, 1, 2]) == 3)
    #expect(GeoShape.lineLength([0, 0, 3, 4, 3, 10]) == 11)
  }

  @Test func joinLinesChainsFragmentsWhoseEndsMeet() throws {
    let joined = GeoShape.joinLines([
      [2, 0, 3, 0],
      [0, 0, 1, 0, 2, 0],
      [4, 0, 3, 0],  // backwards
      [10, 10, 11, 11],  // apart
    ])
    #expect(joined.count == 2)
    let long = try #require(joined.first { $0.count > 4 })
    let whole: [Double] = [0, 0, 1, 0, 2, 0, 3, 0, 4, 0]
    #expect(long == whole || GeoShape.reversed(long) == whole)
    #expect(joined.contains([10, 10, 11, 11]))
  }

  @Test func joinLinesJoinsFrancesBordersKeepingEveryPoint() {
    let borders = AreaMap.franceFixture.borders
    let joined = GeoShape.joinLines(borders)
    #expect(Double(joined.count) < Double(borders.count) / 4)
    func points(_ lines: [[Double]]) -> Int { lines.reduce(0) { $0 + $1.count / 2 } }
    // Each join drops the one shared point.
    #expect(points(joined) == points(borders) - (borders.count - joined.count))
  }

  @Test func simplifyDropsPointsWithinTheTolerance() {
    #expect(GeoShape.simplify([0, 0, 1, 0.1, 2, -0.1, 3, 0], tolerance: 0.5) == [0, 0, 3, 0])
    #expect(GeoShape.simplify([0, 0, 1, 2, 2, 0], tolerance: 0.5) == [0, 0, 1, 2, 2, 0])
    #expect(GeoShape.simplify([0, 0, 1, 1], tolerance: 5) == [0, 0, 1, 1])
  }

  @Test func chaikinOnAnOpenLineKeepsItsEnds() {
    #expect(GeoShape.chaikin([0, 0, 4, 0, 4, 4], closed: false, passes: 1) == [0, 0, 1, 0, 3, 0, 4, 1, 4, 3, 4, 4])
  }

  @Test func chaikinOnARingIsTheSameWhateverItsStartOrDirection() {
    let square: [Double] = [0, 0, 4, 0, 4, 4, 0, 4]
    #expect(GeoShape.chaikin(square, closed: true, passes: 1).count == 16)
    let smoothed = GeoShape.chaikin(square, closed: true, passes: 3)
    #expect(smoothed.count == 8 * 8)
    #expect(Self.pointSet(GeoShape.chaikin(Self.rotated(square, by: 1), closed: true, passes: 3)) == Self.pointSet(smoothed))
    #expect(Self.pointSet(GeoShape.chaikin(GeoShape.reversed(square), closed: true, passes: 3)) == Self.pointSet(smoothed))
  }

  @Test func snapRingSnapsToTheGridAndDropsRepeats() {
    #expect(
      GeoShape.snapRing([0.1, 0, 0.2, 0.1, 10.2, 0, 10, 9.8, 0, 10.1], grid: 1)
        == Self.cells([(0, 0), (10, 0), (10, 10), (0, 10)])
    )
  }

  @Test func snapRingFoldsSpikesBackAlsoAcrossTheStart() {
    let square: [Double] = [0, 0, 10, 0, 10, 10, 0, 10]
    let spiked: [Double] = [0, 0, 5, 0, 5, -3, 5, 0, 10, 0, 10, 10, 0, 10]
    #expect(GeoShape.snapRing(spiked, grid: 1) == GeoShape.snapRing(square, grid: 1))
    for by in 0..<7 {
      let snapped = GeoShape.snapRing(Self.rotated(spiked, by: by), grid: 1)
      #expect(Self.pointSet(Self.cellsFlat(snapped)) == Self.pointSet(square), "rotated by \(by)")
    }
  }

  @Test func snapRingThinsAStaircaseAndKeepsRealCorners() {
    let stairs: [Double] = [0, 0, 2, 0, 3, 0, 3, 1, 4, 1, 4, 2, 5, 2, 5, 3, 6, 3, 6, 10, 0, 10]
    #expect(GeoShape.snapRing(stairs, grid: 1) == Self.cells([(0, 0), (3, 0), (6, 3), (6, 10), (0, 10)]))
  }

  @Test func snapRingIsEmptyWhenTheRingCollapses() {
    #expect(GeoShape.snapRing([0, 0, 0.2, 0, 0.2, 0.2], grid: 1).isEmpty)
    #expect(GeoShape.snapRing([0, 0, 3, 0, 0, 0], grid: 1).isEmpty)
  }

  @Test func snapRingIsTheSameWhateverItsStartAndDirection() throws {
    let ring = try #require(AreaMap.franceFixture.land.compactMap(\.first).max { $0.count < $1.count })
    let grid = 0.004
    let expected = Self.pointSet(Self.cellsFlat(GeoShape.snapRing(ring, grid: grid)))
    #expect(expected.count > 20)
    for by in [1, 17, 300] {
      #expect(Self.pointSet(Self.cellsFlat(GeoShape.snapRing(Self.rotated(ring, by: by), grid: grid))) == expected)
    }
    #expect(Self.pointSet(Self.cellsFlat(GeoShape.snapRing(GeoShape.reversed(ring), grid: grid))) == expected)
  }

  static let unitsPerPt = 0.001

  @Test func landIsSnappedSmoothedAndThinnedIslandsUnderTenPointsLeftOut() throws {
    let speck: [Double] = [0, 0, 0.001, 0, 0.001, 0.001]
    let islet: [Double] = [0.6, 0.6, 0.606, 0.6, 0.606, 0.606, 0.6, 0.606]  // 6 pt across: 4 cells, still dropped
    let island: [Double] = [0.7, 0.7, 0.712, 0.7, 0.712, 0.712, 0.7, 0.712]  // 12 pt across
    #expect(GeoShape.land([speck, islet, island], unitsPerPt: Self.unitsPerPt).count == 1)
    // France's mainland at about its start (0.004 units a point).
    let mainland = try #require(AreaMap.franceFixture.land.compactMap(\.first).max { $0.count < $1.count })
    let shaped = try #require(GeoShape.land([mainland], unitsPerPt: 0.004 / GeoShape.grid).first)
    let grid = 0.004
    let smooth = GeoShape.chaikin(
      GeoShape.snapRing(mainland, grid: grid).flatMap { [Double($0.x) * grid, Double($0.y) * grid] }, closed: true,
      passes: GeoShape.smoothing
    )
    // Only points of the smoothed ring, under half of them, its size unchanged.
    #expect(Self.pointSet(shaped).isSubset(of: Self.pointSet(smooth)))
    #expect(shaped.count < smooth.count / 2)
    #expect(abs(GeoShape.extent(shaped) - GeoShape.extent(smooth)) < 1e-9)
  }

  @Test func anIslandTenPointsAcrossIsKeptEvenWhenTheSnapCollapsesIt() throws {
    let sliver: [Double] = [0, 0, 0.03, 0, 0.03, 0.001, 0, 0.001]  // 30 × 1 pt: one row of cells
    let splinter: [Double] = [0, 0, 0.008, 0, 0.008, 0.001, 0, 0.001]  // 8 × 1 pt
    #expect(GeoShape.snapRing(sliver, grid: GeoShape.grid * Self.unitsPerPt).isEmpty)
    let shaped = GeoShape.land([sliver, splinter], unitsPerPt: Self.unitsPerPt)
    #expect(shaped.count == 1)
    #expect(GeoShape.extent(try #require(shaped.first)) > 0.02)
  }

  /// Japan's main islands survive at Tokyo's start, phone and desktop, and at every zoom in.
  @Test func japansMainIslandsSurviveAtEveryZoom() throws {
    let world = AreaMap.worldFixture
    // Rings by their bounds (west, east, south, north).
    let islands: [(String, [Double])] = [
      ("Hokkaido", [139.8, 145.8, 41.4, 45.5]), ("Honshu", [130.9, 142, 33.5, 41.5]),
      ("Shikoku", [132, 134.7, 32.8, 34.4]), ("Kyushu", [129.6, 132, 31, 33.9]),
    ]
    func ring(_ bounds: [Double]) -> [[Double]]? {
      world.land.first { polygon in
        guard let flat = polygon.first else { return false }
        let lons = stride(from: 0, to: flat.count, by: 2).map { flat[$0] * world.degPerUnit }
        let lats = stride(from: 1, to: flat.count, by: 2).map { -flat[$0] * world.degPerUnit }
        func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.1 } ?? false }
        return near(lons.min(), bounds[0]) && near(lons.max(), bounds[1]) && near(lats.min(), bounds[2])
          && near(lats.max(), bounds[3])
      }
    }
    let tokyo = try #require([Card].geoFixtures[4].geo)
    for frame in [CGSize(width: 342, height: 470), CGSize(width: 390, height: 560), CGSize(width: 1040, height: 700)] {
      let start = GeoMath.startViewport(tokyo.start, map: world, size: frame)
      var zoom = Double(start.zoom)
      while zoom <= world.maxZoom {
        let unitsPerPt = 1 / (Double(min(frame.width, frame.height)) / 2 * GeoShape.zoomBucket(zoom))
        for (name, bounds) in islands {
          let polygon = try #require(ring(bounds), "\(name)")
          #expect(GeoShape.land(polygon, unitsPerPt: unitsPerPt).count == 1, "\(name) at \(frame.width) pt, zoom \(zoom)")
        }
        zoom *= 2.squareRoot()
      }
    }
  }

  @Test func shortRiversAreDroppedTheRestSimplifiedAndSmoothed() throws {
    let short: [Double] = [0, 0, (GeoShape.minRiver - 1) * Self.unitsPerPt, 0]
    let long: [Double] = [0, 0, 0.02, 0.001, 0.04, 0, 0.06, 0.03]
    let shaped = GeoShape.lines([short, long], unitsPerPt: Self.unitsPerPt, minPt: GeoShape.minRiver)
    #expect(shaped.count == 1)
    let line = try #require(shaped.first)
    // The 1 pt wobble is gone: 3 points, smoothed three times (3 → 6 → 12 → 24 points).
    #expect(line.count == 48)
    #expect(Array(line.prefix(2)) == [0, 0])
    #expect(Array(line.suffix(2)) == [0.06, 0.03])
  }

  @Test func aBorderRunsOnPastAFreeEndOnly() {
    // A tri-point at (1, 0): the second line ends on the first, so only the first's ends and the second's far end
    // are free.
    let lines: [[Double]] = [[0, 0, 1, 0, 2, 0], [1, 0, 1, 1]]
    let free = GeoShape.freeEnds(lines)
    #expect(free.map(\.start) == [true, false])
    #expect(free.map(\.end) == [true, true])
    #expect(GeoShape.extended(lines[0], free[0], by: 0.5) == [-0.5, 0, 0, 0, 1, 0, 2, 0, 2.5, 0])
    #expect(GeoShape.extended(lines[1], free[1], by: 0.5) == [1, 0, 1, 1, 1, 1.5])
  }

  @Test func smallLakesAreDropped() {
    let side = (GeoShape.minLake - 1) * Self.unitsPerPt
    let pond: [Double] = [0, 0, side, 0, 0, side]
    let lake: [Double] = [0, 0, 0.05, 0, 0.05, 0.05, 0, 0.05]
    #expect(GeoShape.lake([lake, pond], unitsPerPt: Self.unitsPerPt).count == 1)
  }
}
