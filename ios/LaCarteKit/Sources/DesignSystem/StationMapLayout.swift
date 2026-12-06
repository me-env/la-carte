import APIClient
import SwiftUI
import UIKit

extension StationMap {
  /// Where everything on a map goes (spec 049 "Design notes"), computed from the payload and the label sizes alone,
  /// so both faces of a card share it. Placed in priority order, a later item never moving an earlier one: the
  /// credit's box, the target, roundels, neighbour labels (nearest the target first), then at most
  /// `mapPlaceLimit` places. A label that fits nowhere is dropped, never squeezed. Points are in the 340 pt square.
  struct Layout: Equatable {
    var casings: [Casing] = []
    var strokes: [Stroke] = []
    var dots: [Dot] = []
    var roundels: [Roundel] = []
    var labels: [Label] = []
    var credit: CGRect = .zero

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
      var credit: (String) -> CGSize

      /// The fonts the view draws with, at a text size.
      static func system(_ category: UIContentSizeCategory) -> Measure {
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        let label = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits)
        let caption = UIFont.preferredFont(forTextStyle: .caption2, compatibleWith: traits)
        let place = UIFont.systemFont(ofSize: caption.pointSize, weight: .semibold)
        let credit = UIFont.systemFont(ofSize: Theme.Station.mapCredit)
        return Measure(
          label: { size($0, label, kern: 0) },
          place: { size($0, place, kern: Theme.Station.mapPlaceTracking) },
          credit: { size($0, credit, kern: 0) }
        )
      }

      private static func size(_ text: String, _ font: UIFont, kern: CGFloat) -> CGSize {
        let size = (text as NSString).size(withAttributes: [.font: font, .kern: kern])
        return CGSize(width: ceil(size.width), height: ceil(font.lineHeight))
      }
    }

    static let side = Theme.Station.maxWidth
    /// Points per window unit: −1…1 fills the square inside the fade band.
    static let unit = (side - 2 * Theme.Station.mapFade) / 2
    static let center = CGPoint(x: side / 2, y: side / 2)
    /// The unfaded window.
    static let inner = CGRect(x: 0, y: 0, width: side, height: side)
      .insetBy(dx: Theme.Station.mapFade, dy: Theme.Station.mapFade)
    /// What a label or roundel must stay inside.
    static let frame = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: 2, dy: 2)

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
              line: colors[line] ?? TransitLine(line: line, color: "", textColor: ""), edge: index, points: points,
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

      // (1) The credit's box, bottom-trailing, 2 pt in.
      let creditSize = measure.credit(map.credit)
      credit = CGRect(
        x: Self.side - 2 - creditSize.width, y: Self.side - 2 - creditSize.height,
        width: creditSize.width, height: creditSize.height
      )
      placeRoundels(map, strokes: strokes)
      placeNeighbours(map, measure: measure, segments: segments)
      placePlaces(map, measure: measure, segments: segments)
    }

    // MARK: Placement

    private var taken: [CGRect] { [credit] + roundels.map(\.rect) + labels.map(\.rect) }

    private func hitsDot(_ rect: CGRect, except station: Int? = nil, padding: CGFloat) -> Bool {
      dots.contains { $0.station != station && $0.rect.insetBy(dx: -padding, dy: -padding).intersects(rect) }
    }

    private func hitsTaken(_ rect: CGRect, padding: CGFloat) -> Bool {
      taken.contains { $0.insetBy(dx: -padding, dy: -padding).intersects(rect) }
    }

    /// (3) One roundel per line where its stroke crosses into the fade band: every crossing (at the edge, then 10 pt
    /// into the band; clockwise from north) before any slide inward (12, 24, 36 pt along the stroke).
    private mutating func placeRoundels(_ map: TransitMap, strokes: [Stroke]) {
      let steps: [CGFloat] = [0, -10, 12, 24, 36]
      for line in map.lines {
        var candidates: [(key: (Int, Double, Int), center: CGPoint)] = []
        for stroke in strokes where stroke.line.line == line.line {
          for (a, b) in zip(stroke.points, stroke.points.dropFirst()) {
            let aInside = Self.inner.contains(a)
            guard aInside != Self.inner.contains(b), let (enter, exit) = Self.clip(a, b, Self.inner) else { continue }
            let t = aInside ? exit : enter
            let cross = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            let length = max(hypot(b.x - a.x, b.y - a.y), 0.001)
            let inward = aInside
              ? CGPoint(x: (a.x - b.x) / length, y: (a.y - b.y) / length)
              : CGPoint(x: (b.x - a.x) / length, y: (b.y - a.y) / length)
            for (rank, step) in steps.enumerated() {
              let key = (rank < 2 ? 0 : rank, Self.clock(cross), rank)
              candidates.append((key, CGPoint(x: cross.x + inward.x * step, y: cross.y + inward.y * step)))
            }
          }
        }
        let width = Theme.Station.mapRoundel + (line.line.count > 2 ? 6 : 0)
        let placed = candidates.sorted { $0.key < $1.key }.lazy.map { candidate in
          CGRect(
            x: candidate.center.x - width / 2, y: candidate.center.y - Theme.Station.mapRoundel / 2,
            width: width, height: Theme.Station.mapRoundel
          )
        }
        .first { rect in
          Self.frame.contains(rect) && !hitsDot(rect, padding: 4) && !hitsTaken(rect, padding: 6)
        }
        if let placed { roundels.append(Roundel(line: line, rect: placed)) }
      }
    }

    /// (4) Neighbour labels, nearest the target first, in one of 8 slots around their dot: the half facing away
    /// from the target first; beside, then diagonal, then above or below. A slot crossing another station's line is
    /// never used; one crossing only the dot's own lines only when no clear slot is left.
    private mutating func placeNeighbours(_ map: TransitMap, measure: Measure, segments: [Segment]) {
      let order = map.stations.indices
        .filter { $0 != 0 && map.stations[$0].inside && map.stations[$0].name != nil }
        .sorted { (Self.distance(map.stations[$0]), $0) < (Self.distance(map.stations[$1]), $1) }
      for index in order {
        guard let name = map.stations[index].name, let dot = dots.first(where: { $0.station == index }) else { continue }
        let size = measure.label(name)
        let away = atan2(dot.center.y - Self.center.y, dot.center.x - Self.center.x)
        let directions = (0..<8).map { Double($0) * .pi / 4 }.sorted { Self.slotKey($0, away: away) < Self.slotKey($1, away: away) }
        var slots: [(rect: CGRect, isAway: Bool, isClear: Bool, crossesOthers: Bool)] = []
        for direction in directions {
          let isBeside = abs(sin(direction)) < 0.1
          for shift in isBeside ? [0, -size.height / 3, size.height / 3] : [0] {
            let rect = Self.slot(dot, direction: direction, size: size).offsetBy(dx: 0, dy: shift)
            guard Self.frame.contains(rect),
              !hitsDot(rect, except: index, padding: Theme.Station.mapLabelClearance),
              !hitsTaken(rect, padding: Theme.Station.mapLabelClearance),
              isNearest(rect, to: dot)
            else { continue }
            let crossing = segments.filter { Self.clip($0.from, $0.to, rect) != nil }
            slots.append(
              (
                rect, Self.angle(direction, from: away) <= .pi / 2 + 0.01, crossing.isEmpty,
                crossing.contains { !$0.ends.contains(index) }
              )
            )
          }
        }
        let tiers: [(away: Bool, clear: Bool)] = [(true, true), (false, true), (true, false), (false, false)]
        let pick = tiers.lazy.compactMap { tier in
          slots.first { !$0.crossesOthers && (!tier.away || $0.isAway) && (!tier.clear || $0.isClear) }
        }
        .first
        if let pick { labels.append(Label(text: name, rect: pick.rect, isPlace: false, station: index)) }
      }
    }

    /// Every other dot is more than 4 pt farther from the label than its own, the target more than 12 pt.
    private func isNearest(_ rect: CGRect, to own: Dot) -> Bool {
      let mine = Self.distance(own.center, rect)
      return dots.allSatisfy { other in
        other.station == own.station
          || Self.distance(other.center, rect) > mine + (other.station == 0 ? 12 : Theme.Station.mapLabelClearance)
      }
    }

    /// (5) Places, nearest the target first, at most `mapPlaceLimit`: centred on the point, else above, below, then
    /// beside it; inside the unfaded window; a line may cross one, never run along it.
    private mutating func placePlaces(_ map: TransitMap, measure: Measure, segments: [Segment]) {
      let places = map.base.places.enumerated()
        .sorted { (hypot($0.element.x, $0.element.y), $0.offset) < (hypot($1.element.x, $1.element.y), $1.offset) }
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
          (-side, shift),
        ]
        let fits = offsets.map { dx, dy in
          CGRect(x: center.x + dx - size.width / 2, y: center.y + dy - size.height / 2, width: size.width, height: size.height)
        }
        .filter { rect in
          Self.inner.contains(rect) && !hitsDot(rect, padding: 2)
            && !hitsTaken(rect, padding: Theme.Station.mapLabelClearance)
            && segments.reduce(0, { $0 + Self.length($1, in: rect) }) <= rect.height
        }
        let pick = fits.first { rect in
          !segments.contains { Self.clip($0.from, $0.to, rect.insetBy(dx: -3, dy: -3)) != nil }
        } ?? fits.first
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

    /// An edge's track in points; an end outside the window continues past the square along its last segment.
    static func track(_ edge: TransitMap.Edge, _ stations: [TransitMap.Station]) -> [CGPoint] {
      let a = stations[edge.a], b = stations[edge.b]
      var points = [point(a.x, a.y)] + Self.points(edge.points) + [point(b.x, b.y)]
      func beyond(_ from: CGPoint, _ to: CGPoint) -> CGPoint {
        let length = max(hypot(to.x - from.x, to.y - from.y), 0.001)
        return CGPoint(x: to.x + (to.x - from.x) / length * side, y: to.y + (to.y - from.y) / length * side)
      }
      if !b.inside { points.append(beyond(points[points.count - 2], points[points.count - 1])) }
      if !a.inside { points.insert(beyond(points[1], points[0]), at: 0) }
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
        let length = max(hypot(b.x - a.x, b.y - a.y), 0.001)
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

    /// How much of the segment lies inside the rect.
    static func length(_ segment: Segment, in rect: CGRect) -> CGFloat {
      guard let (enter, exit) = clip(segment.from, segment.to, rect) else { return 0 }
      return (exit - enter) * hypot(segment.to.x - segment.from.x, segment.to.y - segment.from.y)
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

    /// Clockwise from north around the centre, 0…2π.
    static func clock(_ p: CGPoint) -> Double {
      let a = atan2(p.x - center.x, -(p.y - center.y))
      return a < 0 ? a + 2 * .pi : a
    }

    static func distance(_ p: CGPoint, _ rect: CGRect) -> CGFloat {
      hypot(max(rect.minX - p.x, 0, p.x - rect.maxX), max(rect.minY - p.y, 0, p.y - rect.maxY))
    }

    static func distance(_ station: TransitMap.Station) -> Double { hypot(station.x, station.y) }
  }
}
