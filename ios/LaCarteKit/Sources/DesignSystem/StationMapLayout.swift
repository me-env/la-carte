import APIClient
import SwiftUI
import UIKit

extension StationMap {
  /// Where everything on a map goes (spec 049 "Design notes"), computed from the payload and the label sizes alone,
  /// so both faces of a card share it. Placed in priority order, a later item never moving an earlier one: the
  /// target, the asked station's roundels, neighbour labels (nearest the target first), at most `mapPlaceLimit`
  /// places, then the other lines' roundels (spec 057 N11). A label that fits nowhere is dropped, never squeezed.
  /// Points are in the 340 pt square.
  struct Layout: Equatable {
    var casings: [Casing] = []
    var strokes: [Stroke] = []
    var dots: [Dot] = []
    var roundels: [Roundel] = []
    var labels: [Label] = []

    struct Casing: Equatable {
      var points: [CGPoint]
      var width: CGFloat
    }

    /// One line's stroke along an edge, offset from the track when the edge is shared.
    struct Stroke: Equatable {
      var line: TransitLine
      var edge: Int
      var points: [CGPoint]
      var isShared: Bool
    }

    struct Dot: Equatable {
      var station: Int
      var center: CGPoint
      var diameter: CGFloat
      var ring: Ring
      /// A kept edge ends at it (always true for the target). Off-line dots recede on a revealed lines card.
      var isOnLine: Bool

      var rect: CGRect {
        CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
      }
    }

    enum Ring: Equatable {
      case target, interchange, line(TransitLine), neutral
    }

    struct Roundel: Equatable {
      var line: TransitLine
      var rect: CGRect
    }

    struct Label: Equatable {
      /// As drawn: a place is uppercased.
      var text: String
      var rect: CGRect
      var isPlace: Bool
      /// The labelled dot (`stations` index); nil for a place.
      var station: Int?
    }

    /// The sizes the labels are drawn at.
    struct Measure {
      var label: (String) -> CGSize
      var place: (String) -> CGSize

      /// The fonts the view draws with, at a text size.
      static func system(_ category: UIContentSizeCategory) -> Measure {
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        let label = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits)
        let caption = UIFont.preferredFont(forTextStyle: .caption2, compatibleWith: traits)
        let place = UIFont.systemFont(ofSize: caption.pointSize, weight: .semibold)
        return Measure(
          label: { size($0, label, kern: 0) },
          place: { size($0, place, kern: Theme.Station.mapPlaceTracking) }
        )
      }

      /// The text's box as the web's `getBBox()` measures it: 1.2 em high rounded up, the span of a name's accents and
      /// descenders. iOS 27's SF reports a 1.42 em `lineHeight` of mostly empty room, which would shift every label
      /// test away from the web's.
      private static func size(_ text: String, _ font: UIFont, kern: CGFloat) -> CGSize {
        let size = (text as NSString).size(withAttributes: [.font: font, .kern: kern])
        return CGSize(width: ceil(size.width), height: ceil(1.2 * font.pointSize))
      }
    }

    static let side = Theme.Station.maxWidth
    /// Points per window unit: −1…1 fills the square inside the fade band.
    static let unit = (side - 2 * Theme.Station.mapFade) / 2
    static let center = CGPoint(x: side / 2, y: side / 2)
    /// The square inside the fades (spec 057 N7, N11, 061 N5): the lines cross its edge, roundels lie inside it.
    static let feathered = CGRect(x: 0, y: 0, width: side, height: side)
      .insetBy(dx: Theme.Station.mapFeather, dy: Theme.Station.mapFeather)
    /// What a neighbour label must stay inside.
    static let frame = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: 2, dy: 2)
    /// What a landmark label must stay inside (spec 061 N5): out of the fade's outer half.
    static let landmarks = CGRect(x: 0, y: 0, width: side, height: side)
      .insetBy(dx: Theme.Station.placeLandmarkInset, dy: Theme.Station.placeLandmarkInset)

    static func point(_ x: Double, _ y: Double) -> CGPoint {
      CGPoint(x: center.x + x * unit, y: center.y + y * unit)
    }

    /// Flat x, y pairs as points.
    static func points(_ flat: [Double]) -> [CGPoint] {
      stride(from: 0, to: flat.count - 1, by: 2).map { point(flat[$0], flat[$0 + 1]) }
    }

    init(_ map: TransitMap, measure: Measure) {
      let colors = Dictionary(map.lines.map { ($0.line, $0) }, uniquingKeysWith: { first, _ in first })
      var linesAt: [Int: [String]] = [:]
      for edge in map.edges {
        for station in [edge.a, edge.b] {
          for line in edge.lines where !(linesAt[station] ?? []).contains(line) {
            linesAt[station, default: []].append(line)
          }
        }
      }

      // Strokes, and their segments with the edge's ends so a label can tell its own lines from others'.
      var segments: [Segment] = []
      for (index, edge) in map.edges.enumerated() {
        let track = Self.track(edge, map.stations)
        casings.append(Casing(points: track, width: CGFloat(edge.lines.count) * Theme.Station.mapStroke + 2 * Theme.Station.mapCasing))
        for (k, line) in edge.lines.enumerated() {
          let points = Self.offset(track, by: Self.offset(k, of: edge.lines.count))
          strokes.append(
            Stroke(
              line: colors[line] ?? TransitLine(line: line, color: "#888888", textColor: "#FFFFFF"), edge: index, points: points,
              isShared: edge.lines.count > 1
            )
          )
          segments += zip(points, points.dropFirst()).map { Segment(from: $0, to: $1, ends: [edge.a, edge.b]) }
        }
      }

      for (index, station) in map.stations.enumerated() where station.inside {
        let lines = linesAt[index] ?? []
        let ring: Ring =
          if index == 0 { .target }
          else if map.ask == .lines { .neutral }
          else if lines.count > 1 { .interchange }
          else if let line = lines.first.flatMap({ colors[$0] }) { .line(line) }
          else { .neutral }
        let diameter =
          switch ring {
          case .target: Theme.Station.mapTarget
          case .interchange: Theme.Station.mapInterchange
          case .line, .neutral: Theme.Station.mapDot
          }
        dots.append(
          Dot(
            station: index, center: Self.point(station.x, station.y), diameter: diameter, ring: ring,
            isOnLine: index == 0 || !lines.isEmpty
          )
        )
      }

      // Roundels (spec 057 N11): the asked station's lines, then the labels clear of them, then the other lines.
      let own = linesAt[0] ?? []
      let scene = RoundelScene(
        inner: Self.feathered, strokes: strokes,
        edges: map.edges, dots: dots.map(\.rect), target: Self.center, isInside: { map.stations[$0].inside }
      )
      roundels = StationMap.edgeRoundels(scene, lines: map.lines.filter { own.contains($0.line) }, isServed: true, taken: [])
      placeNeighbours(map, measure: measure, segments: segments)
      placePlaces(map, measure: measure, segments: segments)
      roundels += StationMap.edgeRoundels(
        scene, lines: map.lines.filter { !own.contains($0.line) }, isServed: false, taken: taken
      )
    }

    // MARK: Placement

    private var taken: [CGRect] { roundels.map(\.rect) + labels.map(\.rect) }

    private func hitsDot(_ rect: CGRect, except station: Int? = nil, padding: CGFloat) -> Bool {
      dots.contains { $0.station != station && $0.rect.insetBy(dx: -padding, dy: -padding).intersects(rect) }
    }

    private func hitsTaken(_ rect: CGRect, padding: CGFloat) -> Bool {
      taken.contains { $0.insetBy(dx: -padding, dy: -padding).intersects(rect) }
    }

    /// A neighbour label's candidate slot.
    private struct Slot {
      var rect: CGRect
      /// Within 90° of "away from the target".
      var isAway: Bool
    }

    /// (4) Neighbour labels, nearest the target first, in one of 8 slots around their dot: the half facing away
    /// from the target first; beside, then diagonal, then above or below (slid away from the target, then toward it).
    /// Tiers, first hit wins: no stroke crossing it; only its own lines; other lines crossing its middle steeply. No
    /// line through its first or last letter.
    private mutating func placeNeighbours(_ map: TransitMap, measure: Measure, segments: [Segment]) {
      let order = map.stations.indices
        .filter { $0 != 0 && map.stations[$0].inside && map.stations[$0].name != nil }
        .sorted { (Self.distance(map.stations[$0]), $0) < (Self.distance(map.stations[$1]), $1) }
      for index in order {
        guard let name = map.stations[index].name, let dot = dots.first(where: { $0.station == index }) else { continue }
        let size = measure.label(name)
        let away = atan2(dot.center.y - Self.center.y, dot.center.x - Self.center.x)
        let sideways: CGFloat = dot.center.x >= Self.center.x ? 1 : -1
        let others = segments.filter { !$0.ends.contains(index) }
        let directions = (0..<8).map { Double($0) * .pi / 4 }.sorted { Self.slotKey($0, away: away) < Self.slotKey($1, away: away) }
        var slots: [Slot] = []
        for direction in directions {
          let shifts: [(CGFloat, CGFloat)] =
            abs(sin(direction)) < 0.1 ? [(0, 0), (0, -size.height / 3), (0, size.height / 3)]
            : abs(cos(direction)) < 0.1 ? [0, 1, -1, 2, -2, 3, -3].map { (sideways * CGFloat($0) * size.width / 6, 0) }
            : [(0, 0)]
          for (dx, dy) in shifts {
            let rect = Self.slot(dot, direction: direction, size: size).offsetBy(dx: dx, dy: dy)
            guard Self.frame.contains(rect),
              !hitsDot(rect, except: index, padding: Theme.Station.mapLabelClearance),
              !hitsTaken(rect, padding: Theme.Station.mapLabelClearance),
              isOwn(rect, by: dot),
              !Self.isInKeepOut(rect, of: dot)
            else { continue }
            slots.append(Slot(rect: rect, isAway: Self.angle(direction, from: away) <= .pi / 2 + 0.01))
          }
        }
        let end = Theme.Station.mapLabelEnd * size.height
        let body = Theme.Station.mapLabelEndInset * size.height
        // A line is its stroke, not its centre: each end is widened by half a stroke on both sides.
        func ends(_ rect: CGRect) -> [CGRect] {
          [rect.minX, rect.maxX - end].map {
            CGRect(x: $0, y: rect.minY, width: end, height: rect.height).insetBy(dx: -Theme.Station.mapStroke / 2, dy: 0)
          }
        }
        func halo(_ rect: CGRect) -> CGRect { rect.insetBy(dx: -Theme.Station.mapHalo, dy: -Theme.Station.mapHalo) }
        func endsClear(_ rect: CGRect) -> Bool {
          !ends(rect).contains { end in segments.contains { Self.crosses($0, end.insetBy(dx: 0, dy: body)) } }
        }
        // Each test is a pair of tiers: the away half first, then any slot. Tested only when reached.
        let tests: [(CGRect) -> Bool] = [
          // No stroke crosses it (halo included).
          { rect in !segments.contains { Self.crosses($0, halo(rect)) } },
          // Only the dot's own lines cross it (halo included), none through its first or last letter.
          { rect in !others.contains { Self.crosses($0, halo(rect)) } && endsClear(rect) },
          // Other lines only cross it between its first and last letter, steeply: under `mapLabelCrossing` × its height.
          { rect in
            Self.cover(others, rect) <= Theme.Station.mapLabelCrossing * rect.height
              && !ends(rect).contains { end in others.contains { Self.crosses($0, end) } } && endsClear(rect)
          },
        ]
        let pick = tests.lazy.compactMap { test in
          slots.first { $0.isAway && test($0.rect) } ?? slots.first { !$0.isAway && test($0.rect) }
        }
        .first
        if let pick { labels.append(Label(text: name, rect: pick.rect, isPlace: false, station: index)) }
      }
    }

    /// The label is clearly its own dot's. Every other dot, seen from the label's anchor (its point nearest its own
    /// dot): more than 4 pt farther and at least twice as far as its own dot; its ring more than 1 pt farther from the
    /// label; when level with the label, more than 12 pt beyond either end. The target's ring: 12 pt farther.
    func isOwn(_ rect: CGRect, by own: Dot) -> Bool {
      let mine = Self.distance(own.center, rect)
      let ownRing = mine - own.diameter / 2
      let anchor = CGPoint(
        x: min(max(own.center.x, rect.minX), rect.maxX), y: min(max(own.center.y, rect.minY), rect.maxY)
      )
      return dots.allSatisfy { other in
        guard other.station != own.station else { return true }
        let ring = Self.distance(other.center, rect) - other.diameter / 2
        guard other.station != 0 else { return ring >= ownRing + 12 }
        let far = Self.norm(other.center.x - anchor.x, other.center.y - anchor.y)
        let reach = 12 + other.diameter / 2
        let isLevel = other.center.y > rect.minY && other.center.y < rect.maxY
        let endsNearIt = isLevel && other.center.x >= rect.minX - reach && other.center.x < rect.maxX + reach
        return far > mine + 4 && far >= 2 * mine && ring > ownRing + 1 && !endsNearIt
      }
    }

    /// The target's row band (ring + clearance above and below, 75 pt either side) and column band (40 pt above and
    /// below): a name there reads as the answer, unless its own dot sits between it and the target: the label lies
    /// past the dot and the dot is on the label's row (row band) or in its column (column band).
    static func isInKeepOut(_ rect: CGRect, of own: Dot) -> Bool {
      let band = Theme.Station.mapTarget / 2 + Theme.Station.mapLabelClearance
      let row = CGRect(x: center.x - 75, y: center.y - band, width: 150, height: 2 * band)
      let column = CGRect(x: center.x - band, y: center.y - 40, width: 2 * band, height: 80)
      let c = own.center, radius = own.diameter / 2
      let beyondX = c.x > center.x ? rect.minX >= c.x + radius : rect.maxX <= c.x - radius
      let beyondY = c.y > center.y ? rect.minY >= c.y + radius : rect.maxY <= c.y - radius
      let ownRow = c.y + radius > rect.minY && c.y - radius < rect.maxY
      let ownColumn = c.x + radius > rect.minX && c.x - radius < rect.maxX
      return (rect.intersects(row) && !(beyondX && ownRow)) || (rect.intersects(column) && !(beyondY && ownColumn))
    }

    /// (5) Places, nearest the target first, at most `mapPlaceLimit`: centred on the point, else above, below, then
    /// beside it, then the same 24 pt off; `placeLandmarkInset` inside the square (spec 061 N5), 6 pt clear of dots; a
    /// line may cross one, never run along it.
    private mutating func placePlaces(_ map: TransitMap, measure: Measure, segments: [Segment]) {
      let places = map.base.places.enumerated()
        .sorted { p, q in (Self.norm(p.element.x, p.element.y), p.offset) < (Self.norm(q.element.x, q.element.y), q.offset) }
        .map(\.element)
      var shown = 0
      for place in places where shown < Theme.Station.mapPlaceLimit {
        let text = place.name.uppercased()
        let size = measure.place(text)
        let center = Self.point(place.x, place.y)
        let side = size.width / 2 + 6
        let shift = Theme.Station.mapPlaceShift
        let offsets: [(CGFloat, CGFloat)] = [
          (0, 0), (0, -shift), (0, shift), (side, 0), (-side, 0), (side, -shift), (-side, -shift), (side, shift),
          (-side, shift), (0, -2 * shift), (0, 2 * shift), (side, -2 * shift), (-side, -2 * shift), (side, 2 * shift),
          (-side, 2 * shift),
        ]
        let fits = offsets.map { dx, dy in
          CGRect(x: center.x + dx - size.width / 2, y: center.y + dy - size.height / 2, width: size.width, height: size.height)
        }
        .filter { rect in
          Self.landmarks.contains(rect) && !hitsDot(rect, padding: 6)
            && !hitsTaken(rect, padding: Theme.Station.mapLabelClearance)
            && Self.cover(segments, rect) <= rect.height
        }
        let pick =
          fits.first { rect in !segments.contains { Self.crosses($0, rect.insetBy(dx: -3, dy: -3)) } } ?? fits.first
        if let pick {
          labels.append(Label(text: text, rect: pick, isPlace: true, station: nil))
          shown += 1
        }
      }
    }

    // MARK: Geometry

    struct Segment {
      var from: CGPoint
      var to: CGPoint
      /// The edge's stations.
      var ends: [Int]
    }

    /// An edge's track in points; an end outside the window but inside the square continues past the square along its
    /// last segment (an end beyond the square already reaches past it, and extending a segment almost parallel to the
    /// square's edge would smear it along the fade band).
    static func track(_ edge: TransitMap.Edge, _ stations: [TransitMap.Station]) -> [CGPoint] {
      let a = stations[edge.a], b = stations[edge.b]
      var points = [point(a.x, a.y)] + Self.points(edge.points) + [point(b.x, b.y)]
      func beyond(_ from: CGPoint, _ to: CGPoint) -> CGPoint {
        let length = max(Self.norm(to.x - from.x, to.y - from.y), 0.001)
        return CGPoint(x: to.x + (to.x - from.x) / length * side, y: to.y + (to.y - from.y) / length * side)
      }
      let square = 1 + Theme.Station.mapFade / unit
      func continues(_ station: TransitMap.Station) -> Bool {
        !station.inside && abs(station.x) <= square && abs(station.y) <= square
      }
      if continues(b) { points.append(beyond(points[points.count - 2], points[points.count - 1])) }
      if continues(a) { points.insert(beyond(points[1], points[0]), at: 0) }
      return points
    }

    /// The `k`th of `count` side-by-side strokes: `mapStroke` apart, centred on the track.
    static func offset(_ k: Int, of count: Int) -> CGFloat {
      (CGFloat(k) - CGFloat(count - 1) / 2) * Theme.Station.mapStroke
    }

    /// The polyline moved `distance` to its right (screen coordinates), each point along its local normal.
    static func offset(_ points: [CGPoint], by distance: CGFloat) -> [CGPoint] {
      guard distance != 0 else { return points }
      return points.indices.map { i in
        let a = points[max(i - 1, 0)], b = points[min(i + 1, points.count - 1)]
        let length = max(Self.norm(b.x - a.x, b.y - a.y), 0.001)
        return CGPoint(x: points[i].x - (b.y - a.y) / length * distance, y: points[i].y + (b.x - a.x) / length * distance)
      }
    }

    /// The parameters (0…1) where the segment enters and leaves the rect, nil when it misses it (Liang–Barsky).
    static func clip(_ a: CGPoint, _ b: CGPoint, _ rect: CGRect) -> (CGFloat, CGFloat)? {
      let dx = b.x - a.x, dy = b.y - a.y
      var enter: CGFloat = 0, exit: CGFloat = 1
      for (p, q) in [(-dx, a.x - rect.minX), (dx, rect.maxX - a.x), (-dy, a.y - rect.minY), (dy, rect.maxY - a.y)] {
        if p == 0 {
          if q < 0 { return nil }
        } else if p < 0 {
          enter = max(enter, q / p)
        } else {
          exit = min(exit, q / p)
        }
        if enter > exit { return nil }
      }
      return (enter, exit)
    }

    /// Whether the segment passes through the rect, sampled every 2 pt (as the web measures it).
    static func crosses(_ segment: Segment, _ rect: CGRect) -> Bool {
      guard mayCross(segment, rect) else { return false }
      let a = segment.from, b = segment.to
      let n = max(Int(Self.norm(b.x - a.x, b.y - a.y) / 2), 1)
      return (0...n).contains { rect.contains(sample(segment, $0, of: n)) }
    }

    /// How many points of the segments lie inside the rect, sampled every point: a line crossing a label covers
    /// about its height, one running along it more.
    static func cover(_ segments: [Segment], _ rect: CGRect) -> CGFloat {
      segments.reduce(0) { sum, segment in
        guard mayCross(segment, rect) else { return sum }
        let a = segment.from, b = segment.to
        let length = Self.norm(b.x - a.x, b.y - a.y)
        let n = max(Int(length), 1)
        let inside = (0..<n).count { rect.contains(sample(segment, $0, of: n)) }
        return sum + CGFloat(inside) * length / CGFloat(n)
      }
    }

    /// The segment's bounding box meets the rect: no sample can lie inside it otherwise.
    static func mayCross(_ segment: Segment, _ rect: CGRect) -> Bool {
      let a = segment.from, b = segment.to
      return max(a.x, b.x) >= rect.minX && min(a.x, b.x) <= rect.maxX && max(a.y, b.y) >= rect.minY
        && min(a.y, b.y) <= rect.maxY
    }

    /// The `t`th of `n` steps along the segment.
    static func sample(_ segment: Segment, _ t: Int, of n: Int) -> CGPoint {
      let a = segment.from, b = segment.to
      return CGPoint(x: a.x + (b.x - a.x) * CGFloat(t) / CGFloat(n), y: a.y + (b.y - a.y) * CGFloat(t) / CGFloat(n))
    }

    /// The point `length` along the polyline from its first point; it stops at its end.
    static func walk(_ points: [CGPoint], _ length: CGFloat) -> CGPoint {
      var left = length
      for (at, to) in zip(points, points.dropFirst()) where left > 0 {
        let d = Self.norm(to.x - at.x, to.y - at.y)
        if d >= left { return CGPoint(x: at.x + (to.x - at.x) * left / d, y: at.y + (to.y - at.y) * left / d) }
        left -= d
      }
      return left > 0 ? points[points.count - 1] : points[0]
    }

    static func length(_ points: [CGPoint]) -> CGFloat {
      zip(points, points.dropFirst()).reduce(0) { $0 + Self.norm($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    /// A label of `size` in the slot `direction` (radians, screen axes) of a dot, `mapLabelGap` off its ring.
    static func slot(_ dot: Dot, direction: Double, size: CGSize) -> CGRect {
      let radius = dot.diameter / 2 + Theme.Station.mapLabelGap
      let dx = cos(direction), dy = sin(direction)
      let x = dot.center.x + radius * dx, y = dot.center.y + radius * dy
      return CGRect(
        x: abs(dx) < 0.1 ? x - size.width / 2 : dx > 0 ? x : x - size.width,
        y: abs(dy) < 0.1 ? y - size.height / 2 : dy > 0 ? y : y - size.height,
        width: size.width, height: size.height
      )
    }

    /// Away half first; beside (E/W), diagonal, then above/below (N/S); then the angle to "away".
    static func slotKey(_ direction: Double, away: Double) -> (Int, Int, Double) {
      let turn = angle(direction, from: away)
      let place = abs(sin(direction)) < 0.1 ? 0 : abs(cos(direction)) < 0.1 ? 2 : 1
      return (turn <= .pi / 2 + 0.01 ? 0 : 1, place, turn)
    }

    static func angle(_ a: Double, from b: Double) -> Double {
      let d = abs(a - b).truncatingRemainder(dividingBy: 2 * .pi)
      return min(d, 2 * .pi - d)
    }

    static func distance(_ p: CGPoint, _ rect: CGRect) -> CGFloat {
      Self.norm(max(rect.minX - p.x, 0, p.x - rect.maxX), max(rect.minY - p.y, 0, p.y - rect.maxY))
    }

    static func distance(_ station: TransitMap.Station) -> Double { Self.norm(station.x, station.y) }

    /// `hypot` as the web's `Math.hypot` computes it (V8: the larger side × √(1 + ratio²)); libm rounds some lengths
    /// differently, and the sampled stroke and ownership tests sit on exact thresholds, so both platforms must agree.
    static func norm(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
      let big = max(abs(x), abs(y)), small = min(abs(x), abs(y))
      return big == 0 ? 0 : (1 + (small / big) * (small / big)).squareRoot() * big
    }
  }
}

extension StationMap {
  /// One drawn map as the roundel rule sees it (spec 057 N11), in the points it is drawn in: the station map's square,
  /// the zoomable map card at its start framing, or a revealed place card.
  struct RoundelScene {
    /// The drawn frame inset by `mapFeather`: where the lines leave the map, and what a roundel lies wholly inside.
    var inner: CGRect
    /// The drawn strokes, one per line per edge (`edges` index), at their drawn offsets.
    var strokes: [Layout.Stroke]
    var edges: [TransitMap.Edge]
    /// The drawn dots' boxes, the target's ring included.
    var dots: [CGRect]
    /// The target's centre: a roundel keeps a badge's width from its ring.
    var target: CGPoint
    /// The station is drawn: a line walks on through it.
    var isInside: (Int) -> Bool
  }

  /// The roundels of `lines`, in order (spec 057 N11). Each line's candidates, per crossing of its stroke with `inner`'s
  /// edge (clockwise from north around `inner`'s centre): at the crossing and 10 pt out, then 12, 24, 36 pt inward
  /// along the line, on through its drawn stations onto its next edge; a served line then every 4 pt to the line's end.
  /// The first valid one wins: wholly inside `inner`, out of the fades (spec 061 N5), 4 pt clear of every dot, 6 pt
  /// clear of `taken` and the roundels placed before, a badge's width from the target ring. A served line is never
  /// dropped: failing that, it may touch a dot, then ignore them. Any other line with no valid candidate then tries every 4 pt along the same
  /// onward paths to the line's end, the points inside `inner` only, same validity (spec 061 N5). One roundel a line
  /// at most.
  nonisolated static func edgeRoundels(
    _ scene: RoundelScene, lines: [TransitLine], isServed: Bool, taken: [CGRect]
  ) -> [Layout.Roundel] {
    var taken = taken
    var roundels: [Layout.Roundel] = []
    let clearance = Theme.Station.mapTarget / 2 + Theme.Station.mapRoundel
    for line in lines {
      let width = Theme.Station.mapRoundel + (line.line.count > 2 ? 6 : 0)
      func box(_ center: CGPoint) -> CGRect {
        CGRect(
          x: center.x - width / 2, y: center.y - Theme.Station.mapRoundel / 2, width: width,
          height: Theme.Station.mapRoundel
        )
      }
      let (steps, fallback) = candidates(scene, line: line.line, isServed: isServed)
      let boxes = steps.map(box)
      /// `dotPadding` nil: the dots are ignored (the target's clearance still keeps it off the ring).
      func fits(_ box: CGRect, dotPadding: CGFloat?) -> Bool {
        scene.inner.contains(box) && !taken.contains { overlaps($0.insetBy(dx: -6, dy: -6), box) }
          && Layout.distance(scene.target, box) >= clearance
          && !(dotPadding.map { pad in scene.dots.contains { overlaps($0.insetBy(dx: -pad, dy: -pad), box) } } ?? false)
      }
      let passes: [([CGRect], CGFloat?)] = isServed ? [(boxes, 4), (boxes, 0), (boxes, nil)] : [(boxes, 4), (fallback.map(box), 4)]
      guard let box = passes.lazy.compactMap({ list, pad in list.first { fits($0, dotPadding: pad) } }).first else { continue }
      roundels.append(Layout.Roundel(line: line, rect: box))
      taken.append(box)
    }
    return roundels
  }

  /// A line's roundel centres in the rule's order, and a line not served's fallback (every 4 pt on, inside `inner`).
  private nonisolated static func candidates(
    _ scene: RoundelScene, line: String, isServed: Bool
  ) -> (steps: [CGPoint], fallback: [CGPoint]) {
    let inner = scene.inner
    var keyed: [(key: (Double, Double, Int), center: CGPoint)] = []
    var fallback: [(key: (Double, Double, Int), center: CGPoint)] = []
    for stroke in scene.strokes where stroke.line.line == line {
      let points = stroke.points
      for s in points.indices.dropFirst() {
        let a = points[s - 1], b = points[s]
        let aInside = inner.contains(a)
        guard aInside != inner.contains(b), let (enter, exit) = Layout.clip(a, b, inner) else { continue }
        let t = aInside ? exit : enter
        let cross = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        let turn = atan2(cross.x - inner.midX, -(cross.y - inner.midY))
        let clock = turn < 0 ? turn + 2 * .pi : turn
        let out = [cross] + (aInside ? Array(points[s...]) : points[..<s].reversed())
        keyed += [((0, clock, 0), Layout.walk(out, 0)), ((0, clock, 1), Layout.walk(out, 10))]
        let edge = scene.edges[stroke.edge]
        let inward = [cross] + (aInside ? points[..<s].reversed() : Array(points[s...]))
        let path = onward(inward, from: stroke, end: aInside ? edge.a : edge.b, scene)
        for k in 1...3 {
          keyed.append(((Double(k + 1), clock, k + 1), Layout.walk(path, CGFloat(12 * k))))
        }
        let length = Layout.length(path)
        for d in stride(from: CGFloat(40), through: length, by: 4) {
          let center = Layout.walk(path, d)
          if isServed {
            keyed.append(((100 + Double(d), clock, 0), center))
          } else if inner.contains(center) {
            fallback.append(((100 + Double(d), clock, 0), center))
          }
        }
      }
    }
    return (keyed.sorted { $0.key < $1.key }.map(\.center), fallback.sorted { $0.key < $1.key }.map(\.center))
  }

  /// `path` (ending at station `end` of `from`'s edge) continued along the same line: at a drawn station, onto the
  /// line's first other stroke there not yet walked, and so on to the line's end.
  private nonisolated static func onward(_ path: [CGPoint], from: Layout.Stroke, end: Int, _ scene: RoundelScene) -> [CGPoint] {
    var path = path, at = end, walked: Set = [from.edge]
    while scene.isInside(at),
      let next = scene.strokes.first(where: { stroke in
        stroke.line.line == from.line.line && !walked.contains(stroke.edge)
          && [scene.edges[stroke.edge].a, scene.edges[stroke.edge].b].contains(at)
      })
    {
      walked.insert(next.edge)
      let edge = scene.edges[next.edge]
      path += edge.a == at ? next.points : next.points.reversed()
      at = edge.a == at ? edge.b : edge.a
    }
    return path
  }

  /// Strict overlap: boxes that only touch don't overlap (as the web's `intersects`).
  nonisolated static func overlaps(_ r: CGRect, _ s: CGRect) -> Bool {
    r.minX < s.maxX && s.minX < r.maxX && r.minY < s.maxY && s.minY < r.maxY
  }
}
