import APIClient
import CoreGraphics
import Foundation

extension PlaceMap {
  /// What part of the network a place map shows (spec 051 decision 6), pure so the web's `placeMap.ts` can match it
  /// case for case (AC 22). Unit point `p` is drawn at `mid + (p − center) · scale`, `scale = min(width, height) / 2 ·
  /// zoom`: at 1× and `center` (0, 0) the whole network fits the frame (the fitted view).
  public struct Viewport: Equatable, Sendable {
    /// The map's frame, in points.
    public var size: CGSize
    public var zoom: CGFloat
    /// The unit point at the frame's middle.
    public var center: CGPoint

    public init(size: CGSize, zoom: CGFloat = 1, center: CGPoint = .zero) {
      self.size = size
      self.zoom = zoom
      self.center = center
    }

    /// A tap selects the nearest dot this close: half a 44 pt target, whatever the dot's drawn size.
    static let hitRadius: CGFloat = 22
    /// What the reveal framing keeps clear around the answer and the pick.
    static let framingMargin: CGFloat = 44

    /// Points per unit at 1×.
    var fittedScale: CGFloat { min(size.width, size.height) / 2 }
    var scale: CGFloat { fittedScale * zoom }

    func point(_ x: Double, _ y: Double) -> CGPoint {
      CGPoint(x: size.width / 2 + (x - center.x) * scale, y: size.height / 2 + (y - center.y) * scale)
    }

    func unit(_ point: CGPoint) -> CGPoint {
      CGPoint(x: center.x + (point.x - size.width / 2) / scale, y: center.y + (point.y - size.height / 2) / scale)
    }

    /// Zoomed by `factor`, the unit point under `anchor` staying under it (a pinch's fingers, the web's pointer).
    func zoomed(by factor: CGFloat, at anchor: CGPoint) -> Viewport {
      let fixed = unit(anchor)
      var next = self
      next.zoom = min(max(zoom * factor, 1), Theme.Station.placeMaxZoom)
      next.center = CGPoint(
        x: fixed.x - (anchor.x - size.width / 2) / next.scale, y: fixed.y - (anchor.y - size.height / 2) / next.scale
      )
      return next.clamped()
    }

    /// Moved with a drag of `translation` points: the map follows the finger.
    func panned(by translation: CGSize) -> Viewport {
      var next = self
      next.center.x -= translation.width / scale
      next.center.y -= translation.height / scale
      return next.clamped()
    }

    /// Zoom within 1…`placeMaxZoom`, and the fitted view's frame always covers the frame, so the map never leaves it
    /// (as a scroll view's content): at 1× nothing pans, at 16× every station can be brought to the middle.
    func clamped() -> Viewport {
      var next = self
      next.zoom = min(max(zoom, 1), Theme.Station.placeMaxZoom)
      guard fittedScale > 0 else { return next }
      let slack = 1 - 1 / next.zoom
      let limitX = size.width / 2 / fittedScale * slack
      let limitY = size.height / 2 / fittedScale * slack
      next.center = CGPoint(x: min(max(center.x, -limitX), limitX), y: min(max(center.y, -limitY), limitY))
      return next
    }

    /// The index of the station whose dot is nearest `tap`, within `hitRadius`; the first one on a tie.
    func station(at tap: CGPoint, in stations: [NetworkMapStation]) -> Int? {
      var best: (index: Int, distance: CGFloat)?
      for (index, station) in stations.enumerated() {
        let dot = point(station.x, station.y)
        let distance = hypot(dot.x - tap.x, dot.y - tap.y)
        if distance <= Self.hitRadius, distance < best?.distance ?? .infinity { best = (index, distance) }
      }
      return best?.index
    }

    /// The revealed view (spec 051 decision 7, as the manager amended it): centred on the answer and the pick, at the
    /// largest zoom that keeps both `framingMargin` inside the frame, so a near miss zooms in until the two marks stand
    /// apart; the answer alone (no pick, or right) keeps the current zoom. Then clamped.
    func framing(answer: NetworkMapStation, pick: NetworkMapStation?) -> Viewport {
      let other = pick ?? answer
      let middle = CGPoint(x: (answer.x + other.x) / 2, y: (answer.y + other.y) / 2)
      func fit(_ half: CGFloat, _ offset: Double) -> CGFloat {
        offset == 0 ? .infinity : (half - Self.framingMargin) / (abs(offset) * fittedScale)
      }
      var next = self
      let fitted = min(fit(size.width / 2, answer.x - middle.x), fit(size.height / 2, answer.y - middle.y))
      next.zoom = fitted.isInfinite ? zoom : fitted
      next.center = middle
      return next.clamped()
    }
  }

  // The label rule, the same as the web's `placeLabels` (all in frame points; a box "clears" another when they don't
  // overlap):
  // 1. Landmarks (from `placeMinPlaceZoom`, minus the card's hidden ones), in server order, each centred on its point:
  //    kept only if its box lies inside the frame inset by `placeLabelInset`, clears every station dot's box grown by
  //    `placeDotClearance`, and, grown by `placeLabelClearance`, clears every drawn mark and every landmark kept before.
  // 2. Revealed names, the answer's then the pick's, on the first side (right, left, above, below, then the diagonals)
  //    that is inside the frame and clear of the other marks (and, the pick, the answer's name), of the tracks and of
  //    the landmarks; else inside, clear of the marks and with the least track length under it (first on ties); else
  //    inside; else the first side.
  // 3. A landmark whose box, grown by `placeLabelClearance`, overlaps a name is dropped.

  /// A revealed mark whose name is placed beside it: its centre and drawn diameter, and the name's size, in points.
  struct LabelMark: Equatable {
    var center: CGPoint
    var diameter: CGFloat
    var size: CGSize

    var box: CGRect { PlaceMap.markRect(center: center, diameter: diameter) }
  }

  enum LabelSide: CaseIterable {
    case right, left, above, below, upperRight, upperLeft, lowerRight, lowerLeft

    var opposite: LabelSide {
      switch self {
      case .right: .left
      case .left: .right
      case .above: .below
      case .below: .above
      case .upperRight: .lowerLeft
      case .upperLeft: .lowerRight
      case .lowerRight: .upperLeft
      case .lowerLeft: .upperRight
      }
    }
  }

  /// One straight piece of an edge's track, in frame points, and half its casing's width.
  struct TrackSegment: Equatable {
    var a: CGPoint
    var b: CGPoint
    var halfWidth: CGFloat
  }

  /// A landmark drawn at this view, centred in `box`.
  struct PlaceLabel: Equatable {
    var name: String
    var box: CGRect
  }

  nonisolated static func markRect(center: CGPoint, diameter: CGFloat) -> CGRect {
    CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
  }

  /// A name's box on one side of its mark: `placeLabelGap` from the mark's outer edge, centred on the other axis; on a
  /// diagonal, that gap from the outer edge on both axes.
  nonisolated static func labelRect(_ mark: LabelMark, _ side: LabelSide) -> CGRect {
    let gap = mark.diameter / 2 + Theme.Station.placeLabelGap
    let (c, size) = (mark.center, mark.size)
    let origin =
      switch side {
      case .right: CGPoint(x: c.x + gap, y: c.y - size.height / 2)
      case .left: CGPoint(x: c.x - gap - size.width, y: c.y - size.height / 2)
      case .above: CGPoint(x: c.x - size.width / 2, y: c.y - gap - size.height)
      case .below: CGPoint(x: c.x - size.width / 2, y: c.y + gap)
      case .upperRight: CGPoint(x: c.x + gap, y: c.y - gap - size.height)
      case .upperLeft: CGPoint(x: c.x - gap - size.width, y: c.y - gap - size.height)
      case .lowerRight: CGPoint(x: c.x + gap, y: c.y + gap)
      case .lowerLeft: CGPoint(x: c.x - gap - size.width, y: c.y + gap)
      }
    return CGRect(origin: origin, size: size)
  }

  /// Whether the segment `a`–`b` crosses or touches the box.
  nonisolated static func segmentHitsRect(_ a: CGPoint, _ b: CGPoint, _ r: CGRect) -> Bool {
    clip(a, b, r) != nil
  }

  /// The length of the segment `a`–`b` inside the box (0 when it only touches or misses it).
  nonisolated static func lengthInRect(_ a: CGPoint, _ b: CGPoint, _ r: CGRect) -> CGFloat {
    guard let (t0, t1) = clip(a, b, r) else { return 0 }
    return (t1 - t0) * hypot(b.x - a.x, b.y - a.y)
  }

  /// The part of the segment `a`–`b` inside the box, as its start and end fractions (Liang–Barsky clipping).
  private nonisolated static func clip(_ a: CGPoint, _ b: CGPoint, _ r: CGRect) -> (CGFloat, CGFloat)? {
    let dx = b.x - a.x, dy = b.y - a.y
    var t0: CGFloat = 0, t1: CGFloat = 1
    for (p, q) in [(-dx, a.x - r.minX), (dx, r.maxX - a.x), (-dy, a.y - r.minY), (dy, r.maxY - a.y)] {
      if p == 0 {
        if q < 0 { return nil }
        continue
      }
      let t = q / p
      if p < 0 {
        if t > t1 { return nil }
        t0 = max(t0, t)
      } else {
        if t < t0 { return nil }
        t1 = min(t1, t)
      }
    }
    return (t0, t1)
  }

  /// Every edge's track as frame point segments, with half the edge's casing width (its lines and their casing).
  nonisolated static func trackSegments(_ map: NetworkMap, _ viewport: Viewport) -> [TrackSegment] {
    let stroke = Theme.Station.placeSize(Theme.Station.placeStroke, zoom: viewport.zoom)
    let casing = Theme.Station.placeSize(Theme.Station.placeCasing, zoom: viewport.zoom)
    return map.edges.flatMap { edge in
      let a = map.stations[edge.a], b = map.stations[edge.b]
      let flat = [a.x, a.y] + edge.points + [b.x, b.y]
      let points = stride(from: 0, to: flat.count - 1, by: 2).map { viewport.point(flat[$0], flat[$0 + 1]) }
      let halfWidth = (CGFloat(edge.lines.count) * stroke + 2 * casing) / 2
      return zip(points, points.dropFirst()).map { TrackSegment(a: $0, b: $1, halfWidth: halfWidth) }
    }
  }

  /// Step 1: the landmarks drawn at this view, clear of the dots and of the drawn `marks` (their boxes).
  nonisolated static func visiblePlaces(
    _ map: NetworkMap, hidden: [String], viewport: Viewport, measure: (String) -> CGSize, marks: [CGRect] = []
  ) -> [PlaceLabel] {
    guard viewport.zoom >= Theme.Station.placeMinPlaceZoom else { return [] }
    let dot = Theme.Station.placeSize(Theme.Station.placeDot, zoom: viewport.zoom) + 2 * Theme.Station.placeDotClearance
    let dots = map.stations.map { markRect(center: viewport.point($0.x, $0.y), diameter: dot) }
    var kept: [PlaceLabel] = []
    for place in map.base.places where !hidden.contains(place.name) {
      let c = viewport.point(place.x, place.y)
      let size = measure(place.name)
      let box = CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
      guard isInside(box, viewport.size, inset: Theme.Station.placeLabelInset),
        !dots.contains(where: { overlaps(box, $0) }),
        isClear(box, of: marks + kept.map(\.box))
      else { continue }
      kept.append(PlaceLabel(name: place.name, box: box))
    }
    return kept
  }

  /// Step 2: the revealed names (the answer's, and a wrong pick's), each beside its mark.
  nonisolated static func revealLabels(
    frame: CGSize, answer: LabelMark, pick: LabelMark?, tracks: [TrackSegment] = [], landmarks: [CGRect] = []
  ) -> (answer: CGRect, pick: CGRect?) {
    let a = chooseSide(answer, LabelSide.allCases, frame, avoid: pick.map { [$0.box] } ?? [], tracks, landmarks)
    guard let pick else { return (a.box, nil) }
    let away = a.side.opposite
    let order = [away] + LabelSide.allCases.filter { $0 != away }
    let p = chooseSide(pick, order, frame, avoid: [answer.box, a.box], tracks, landmarks)
    return (a.box, p.box)
  }

  /// Steps 1–3: the landmarks and the revealed names (`answer` nil while hidden).
  nonisolated static func placeLabels(
    _ map: NetworkMap, hidden: [String], viewport: Viewport, measure: (String) -> CGSize, selected: CGRect?,
    answer: LabelMark?, pick: LabelMark?
  ) -> (places: [PlaceLabel], answer: CGRect?, pick: CGRect?) {
    let marks = [selected, answer?.box, pick?.box].compactMap(\.self)
    let candidates = visiblePlaces(map, hidden: hidden, viewport: viewport, measure: measure, marks: marks)
    guard let answer else { return (candidates, nil, nil) }
    let names = revealLabels(
      frame: viewport.size, answer: answer, pick: pick, tracks: trackSegments(map, viewport),
      landmarks: candidates.map(\.box)
    )
    let nameBoxes = [names.answer] + (names.pick.map { [$0] } ?? [])
    return (candidates.filter { isClear($0.box, of: nameBoxes) }, names.answer, names.pick)
  }

  /// Step 2 for one name: the first side by the tiers of the rule.
  private nonisolated static func chooseSide(
    _ mark: LabelMark, _ order: [LabelSide], _ frame: CGSize, avoid: [CGRect], _ tracks: [TrackSegment],
    _ landmarks: [CGRect]
  ) -> (side: LabelSide, box: CGRect) {
    let options = order.map { (side: $0, box: labelRect(mark, $0)) }
    let fits = options.filter { isInside($0.box, frame) }
    let clear = fits.filter { isClear($0.box, of: avoid) }
    let open = clear.filter { option in
      isClear(option.box, of: landmarks)
        && !tracks.contains { segmentHitsRect($0.a, $0.b, option.box.insetBy(dx: -$0.halfWidth, dy: -$0.halfWidth)) }
    }
    func trackUnder(_ box: CGRect) -> CGFloat {
      tracks.reduce(0) { $0 + lengthInRect($1.a, $1.b, box.insetBy(dx: -$1.halfWidth, dy: -$1.halfWidth)) }
    }
    // Lengths within a thousandth of a point tie (clipping rounds differently per box): the first side in order wins.
    var least: (option: (side: LabelSide, box: CGRect), length: CGFloat)?
    for option in clear {
      let length = trackUnder(option.box)
      if length < (least?.length ?? .infinity) - 0.001 { least = (option, length) }
    }
    return open.first ?? least?.option ?? fits.first ?? options[0]
  }

  /// Strict overlap: boxes that only touch don't overlap.
  private nonisolated static func overlaps(_ r: CGRect, _ s: CGRect) -> Bool {
    r.minX < s.maxX && s.minX < r.maxX && r.minY < s.maxY && s.minY < r.maxY
  }

  private nonisolated static func isInside(_ r: CGRect, _ frame: CGSize, inset: CGFloat = 0) -> Bool {
    r.minX >= inset && r.minY >= inset && r.maxX <= frame.width - inset && r.maxY <= frame.height - inset
  }

  /// Clear of every box, with `placeLabelClearance` between.
  private nonisolated static func isClear(_ r: CGRect, of boxes: [CGRect]) -> Bool {
    let grown = r.insetBy(dx: -Theme.Station.placeLabelClearance, dy: -Theme.Station.placeLabelClearance)
    return !boxes.contains { overlaps(grown, $0) }
  }

  /// The line under a revealed map: "Right", "You picked Les Halles · 0.4 km away" (straight-line distance, one
  /// decimal), or nil when the user gave up without a pick.
  nonisolated public static func result(_ map: NetworkMap, answer: String, pick: String?) -> String? {
    guard let pick else { return nil }
    guard pick != answer else { return "Right" }
    guard let a = map.stations.first(where: { $0.name == answer }), let b = map.stations.first(where: { $0.name == pick })
    else { return "You picked \(pick)" }
    let km = hypot(a.x - b.x, a.y - b.y) * map.kmPerUnit
    return "You picked \(pick) · \(String(format: "%.1f", km)) km away"
  }
}
