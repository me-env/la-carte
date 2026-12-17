import APIClient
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

  @Test func landIsSnappedSimplifiedAndSmoothedSmallRingsLeftOut() throws {
    let island: [Double] = [0, 0, 0.1, 0, 0.1, 0.1, 0, 0.1]
    let speck: [Double] = [0, 0, 0.001, 0, 0.001, 0.001]
    let islet: [Double] = [0.6, 0.6, 0.606, 0.6, 0.606, 0.606, 0.6, 0.606]  // 6 pt across
    let shaped = GeoShape.land([island, speck, islet], unitsPerPt: Self.unitsPerPt)
    #expect(shaped.count == 1)
    let ring = try #require(shaped.first)
    #expect(ring.count == 4 * 2 * 8)
    #expect(GeoShape.extent(ring) > 0.05)
  }

  @Test func aStaircaseOfOneCellStepsBecomesOneSegmentBeforeSmoothing() throws {
    // A right triangle whose 100 pt hypotenuse is a staircase of 6 pt steps: 3 corners, so 3 × 8 points.
    var triangle: [Double] = []
    for i in 0...16 { triangle += [Double(i) * 0.006, Double(i) * 0.006, Double(i + 1) * 0.006, Double(i) * 0.006] }
    triangle += [0.102, 0.102, 0, 0.102]
    let ring = try #require(GeoShape.land([triangle], unitsPerPt: Self.unitsPerPt).first)
    #expect(ring.count == 3 * 2 * 8)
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

  @Test func smallLakesAreDropped() {
    let side = (GeoShape.minLake - 1) * Self.unitsPerPt
    let pond: [Double] = [0, 0, side, 0, 0, side]
    let lake: [Double] = [0, 0, 0.05, 0, 0.05, 0.05, 0, 0.05]
    #expect(GeoShape.lake([lake, pond], unitsPerPt: Self.unitsPerPt).count == 1)
  }
}
