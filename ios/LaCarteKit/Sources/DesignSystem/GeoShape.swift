import Foundation

/// A location map's line style (spec 056 design notes revision 2, "a line map in the metro language"): France's and the
/// world's base layers simplified and smoothed in screen points for the current zoom, so every coast, river and border
/// reads as a long soft curve. A 1:1 port of the web's `geoShape.ts`, on the same flat `[x0, y0, x1, y1, …]` arrays in
/// the map's unit frame; `unitsPerPt` is one screen point in units at the zoom bucket. Land (one polygon per land mass)
/// is snapped to a grid, which turns a ragged coast into calm runs and clean diagonals; rivers, borders and lakes go
/// through Douglas–Peucker. Everything is then rounded by Chaikin corner cutting.
enum GeoShape {
  /// Land's snapping grid, pt.
  static let grid = 6.0
  /// Douglas–Peucker tolerance for rivers and borders, and for lakes, pt.
  static let tolerance = 6.0
  static let lakeTolerance = 1.5
  /// Land's thinning after smoothing, pt: drops the smoothed ring's flattest points, never its shape.
  static let landTolerance = 0.25
  /// Chaikin corner-cutting passes.
  static let smoothing = 3
  /// An island smaller than this across is dropped, pt; one this size or more is kept even when the grid snap
  /// collapses it.
  static let minIsland = 10.0
  /// How far a border runs on past an end at a coast, pt: the coast is snapped and smoothed, the border isn't, so it
  /// can stop short; drawn clipped to the land, it meets the coast again.
  static let borderReach = 2 * grid
  /// Smaller pieces are dropped, pt: a lake across, a river along.
  static let minLake = 12.0
  static let minRiver = 40.0

  /// A grid cell of a snapped land ring.
  struct Cell: Equatable {
    var x: Int
    var y: Int
  }

  /// The zoom the shapes are built for: the zoom rounded to a half octave, so they're rebuilt as the map zooms, not
  /// every frame.
  static func zoomBucket(_ zoom: Double) -> Double {
    pow(2, jsRound(log2(zoom) * 2) / 2)
  }

  /// JavaScript's `Math.round` (halves toward +∞), so a cell or a bucket is the web's on a tie.
  static func jsRound(_ value: Double) -> Double {
    (value + 0.5).rounded(.down)
  }

  /// The larger side of the line's bounding box.
  static func extent(_ flat: [Double]) -> Double {
    var (x0, y0, x1, y1) = (Double.infinity, Double.infinity, -Double.infinity, -Double.infinity)
    for i in stride(from: 0, to: flat.count - 1, by: 2) {
      x0 = min(x0, flat[i])
      x1 = max(x1, flat[i])
      y0 = min(y0, flat[i + 1])
      y1 = max(y1, flat[i + 1])
    }
    return max(x1 - x0, y1 - y0, 0)
  }

  /// The line's length.
  static func lineLength(_ flat: [Double]) -> Double {
    stride(from: 2, to: flat.count - 1, by: 2).reduce(0) { total, i in
      total + hypot(flat[i] - flat[i - 2], flat[i + 1] - flat[i - 1])
    }
  }

  static func reversed(_ flat: [Double]) -> [Double] {
    stride(from: flat.count - 2, through: 0, by: -2).flatMap { [flat[$0], flat[$0 + 1]] }
  }

  /// Open lines chained end to end where an end of one is an end of another (France's 506 border fragments become a
  /// few long lines, smoothed as wholes).
  static func joinLines(_ lines: [[Double]]) -> [[Double]] {
    struct End: Hashable {
      var x: Double
      var y: Double
    }
    func end(_ flat: [Double], _ at: Int) -> End { End(x: flat[at], y: flat[at + 1]) }
    let pool = lines.filter { $0.count >= 4 }
    var used = Array(repeating: false, count: pool.count)
    var ends: [End: [Int]] = [:]
    for (i, flat) in pool.enumerated() {
      for key in [end(flat, 0), end(flat, flat.count - 2)] { ends[key, default: []].append(i) }
    }
    var out: [[Double]] = []
    for i in pool.indices where !used[i] {
      used[i] = true
      var line = pool[i]
      // Grow forward, then turn the line round and grow its other end.
      for _ in 0..<2 {
        while true {
          let key = end(line, line.count - 2)
          guard let next = ends[key]?.first(where: { !used[$0] }) else { break }
          used[next] = true
          let piece = end(pool[next], 0) == key ? pool[next] : reversed(pool[next])
          line += piece.dropFirst(2)
        }
        line = reversed(line)
      }
      out.append(line)
    }
    return out
  }

  /// Which ends of a line meet no other line (a coast or the map's edge, not a point where three countries meet).
  struct Ends {
    var start: Bool
    var end: Bool
  }

  /// Each line's free ends: its end points found nowhere else in `lines`, as a vertex of any line or its own other end.
  static func freeEnds(_ lines: [[Double]]) -> [Ends] {
    struct Point: Hashable {
      var x: Double
      var y: Double
    }
    var count: [Point: Int] = [:]
    for line in lines {
      for i in stride(from: 0, to: line.count - 1, by: 2) { count[Point(x: line[i], y: line[i + 1]), default: 0] += 1 }
    }
    func isFree(_ line: [Double], _ at: Int) -> Bool { count[Point(x: line[at], y: line[at + 1])] == 1 }
    return lines.map { Ends(start: isFree($0, 0), end: isFree($0, $0.count - 2)) }
  }

  /// The line run on straight for `distance` past each of its `free` ends.
  static func extended(_ flat: [Double], _ free: Ends, by distance: Double) -> [Double] {
    // The point `distance` past point `b`, coming from point `a` (offsets into `flat`).
    func past(_ a: Int, _ b: Int) -> [Double] {
      let (dx, dy) = (flat[b] - flat[a], flat[b + 1] - flat[a + 1])
      let length = hypot(dx, dy)
      guard length > 0 else { return [] }
      return [flat[b] + dx / length * distance, flat[b + 1] + dy / length * distance]
    }
    let n = flat.count
    return (free.start ? past(2, 0) : []) + flat + (free.end ? past(n - 4, n - 2) : [])
  }

  /// Douglas–Peucker: the line with every point within `tolerance` of the kept ones dropped; the ends stay.
  static func simplify(_ flat: [Double], tolerance: Double) -> [Double] {
    let n = flat.count / 2
    guard n > 2 else { return flat }
    var keep = Array(repeating: false, count: n)
    keep[0] = true
    keep[n - 1] = true
    var spans = [(0, n - 1)]
    while let (a, b) = spans.popLast() {
      let (ax, ay, bx, by) = (flat[2 * a], flat[2 * a + 1], flat[2 * b], flat[2 * b + 1])
      let (dx, dy) = (bx - ax, by - ay)
      let length = dx * dx + dy * dy
      let squared = length == 0 ? Double.leastNonzeroMagnitude : length
      var (worst, at) = (-1.0, -1)
      for i in (a + 1)..<b {
        let (px, py) = (flat[2 * i], flat[2 * i + 1])
        let t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / squared))
        let d = hypot(ax + t * dx - px, ay + t * dy - py)
        if d > worst { (worst, at) = (d, i) }
      }
      if worst > tolerance {
        keep[at] = true
        spans.append((a, at))
        spans.append((at, b))
      }
    }
    return flat.indices.filter { keep[$0 / 2] }.map { flat[$0] }
  }

  /// Chaikin corner cutting: each segment becomes its points at ¼ and ¾, `passes` times. An open line keeps its ends;
  /// a closed ring (no repeated closing point) comes out the same whatever its start and direction.
  static func chaikin(_ flat: [Double], closed: Bool, passes: Int) -> [Double] {
    var points = flat
    for _ in 0..<passes {
      let n = points.count / 2
      if n < 3 { return points }
      var out = closed ? [] : [points[0], points[1]]
      for i in 0..<(closed ? n : n - 1) {
        let j = (i + 1) % n
        let (x0, y0, x1, y1) = (points[2 * i], points[2 * i + 1], points[2 * j], points[2 * j + 1])
        out += [0.75 * x0 + 0.25 * x1, 0.75 * y0 + 0.25 * y1, 0.25 * x0 + 0.75 * x1, 0.25 * y0 + 0.75 * y1]
      }
      if !closed { out += [points[2 * n - 2], points[2 * n - 1]] }
      points = out
    }
    return points
  }

  /// A land ring on a `grid`-unit grid, as grid cells (no repeated closing point): repeats dropped; spikes (A, B, A)
  /// folded back to A until none are left; then two passes dropping saw-teeth and points on a straight run (a vertex
  /// whose triangle with its neighbours is under one cell), the first pass on cells whose `x + y` is even, the second
  /// on odd ones, so a one-cell staircase becomes a diagonal rather than vanishing. Every rule is local to a vertex: the
  /// result doesn't depend on where the ring starts or which way it runs. Empty when the ring collapses under three
  /// cells.
  static func snapRing(_ flat: [Double], grid: Double) -> [Cell] {
    // Snapped, repeats and spikes dropped as they come: a cell equal to the one before the last folds the spike back.
    var cells: [Cell] = []
    for i in stride(from: 0, to: flat.count - 1, by: 2) {
      let cell = Cell(x: Int(jsRound(flat[i] / grid)), y: Int(jsRound(flat[i + 1] / grid)))
      if cells.last == cell { continue }
      if cells.count >= 2, cells[cells.count - 2] == cell {
        cells.removeLast()
      } else {
        cells.append(cell)
      }
    }
    // Then where the ring closes: a repeated end, or a spike on either side of the start (its tip goes; the two equal
    // ends it leaves are a repeated end next time round).
    while true {
      if cells.count > 1, cells[0] == cells[cells.count - 1] {
        cells.removeLast()
      } else if cells.count > 2, cells[cells.count - 1] == cells[1] {
        cells.removeFirst()
      } else if cells.count > 2, cells[cells.count - 2] == cells[0] {
        cells.removeLast()
      } else {
        break
      }
    }
    var ring = cells
    for parity in [0, 1] {
      let before = ring
      let n = before.count
      if n < 5 { break }
      ring = before.indices.filter { i in
        let (a, cell, c) = (before[(i - 1 + n) % n], before[i], before[(i + 1) % n])
        let area = Double(abs((cell.x - a.x) * (c.y - a.y) - (c.x - a.x) * (cell.y - a.y))) / 2
        return area >= 1 || abs(cell.x + cell.y) % 2 != parity
      }
      .map { before[$0] }
    }
    return ring.count >= 3 ? ring : []
  }

  /// A land polygon's rings for the zoom: rings under `minIsland` across dropped; the rest snapped to `grid` (a ring
  /// the snap collapses kept as its lightly simplified outline), smoothed, then thinned of its flattest points.
  static func land(_ polygon: [[Double]], unitsPerPt: Double) -> [[Double]] {
    let grid = Self.grid * unitsPerPt
    return polygon.compactMap { ring in
      guard extent(ring) >= minIsland * unitsPerPt else { return nil }
      let cells = snapRing(ring, grid: grid)
      let outline =
        cells.isEmpty
        ? simplify(ring, tolerance: lakeTolerance * unitsPerPt)
        : cells.flatMap { [Double($0.x) * grid, Double($0.y) * grid] }
      guard outline.count >= 6 else { return nil }
      let smooth = chaikin(outline, closed: true, passes: smoothing)
      // Closed for Douglas–Peucker (the start kept twice), then open again.
      return Array(simplify(smooth + smooth.prefix(2), tolerance: landTolerance * unitsPerPt).dropLast(2))
    }
  }

  /// Lines (rivers, borders) for the zoom: simplified, pieces shorter than `minPt` dropped, smoothed.
  static func lines(_ lines: [[Double]], unitsPerPt: Double, minPt: Double) -> [[Double]] {
    lines
      .map { simplify($0, tolerance: tolerance * unitsPerPt) }
      .filter { $0.count >= 4 && lineLength($0) >= minPt * unitsPerPt }
      .map { chaikin($0, closed: false, passes: smoothing) }
  }

  /// A lake's rings for the zoom: rings under `minLake` across dropped, the rest lightly simplified and smoothed.
  static func lake(_ polygon: [[Double]], unitsPerPt: Double) -> [[Double]] {
    polygon
      .filter { extent($0) >= minLake * unitsPerPt }
      .map { chaikin(simplify($0, tolerance: lakeTolerance * unitsPerPt), closed: true, passes: smoothing) }
  }
}
