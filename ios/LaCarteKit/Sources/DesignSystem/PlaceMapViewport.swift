import APIClient
import SwiftUI

extension PlaceMap {
  /// How far the network map's base layers reach, ±units (spec 051 decision 5's clip).
  nonisolated static let baseBound = 1.6

  /// One side of the base fade (spec 057 N8), in units: `rect` shades from paper at `paper` to clear at `clear`.
  struct BaseFadeBand {
    var rect: CGRect
    var paper: CGPoint
    var clear: CGPoint
  }

  /// Four paper gradients that hide the base's straight clip in map space, clear at 1.2 units, paper at `baseBound`:
  /// drawn over the water, under the tracks (every station is within ±1), they move with the map at no cost per frame.
  nonisolated static let baseFade: [BaseFadeBand] = {
    let (edge, start) = (baseBound, 1.2)
    let (band, full) = (edge - start, 2 * edge)
    return [
      BaseFadeBand(
        rect: CGRect(x: -edge, y: -edge, width: band, height: full), paper: CGPoint(x: -edge, y: 0),
        clear: CGPoint(x: -start, y: 0)
      ),
      BaseFadeBand(
        rect: CGRect(x: start, y: -edge, width: band, height: full), paper: CGPoint(x: edge, y: 0),
        clear: CGPoint(x: start, y: 0)
      ),
      BaseFadeBand(
        rect: CGRect(x: -edge, y: -edge, width: full, height: band), paper: CGPoint(x: 0, y: -edge),
        clear: CGPoint(x: 0, y: -start)
      ),
      BaseFadeBand(
        rect: CGRect(x: -edge, y: start, width: full, height: band), paper: CGPoint(x: 0, y: edge),
        clear: CGPoint(x: 0, y: start)
      ),
    ]
  }()

  /// What part of the network a place map shows (spec 051 decision 6), pure so the web's `placeMap.ts` can match it
  /// case for case (AC 22). Unit point `p` is drawn at `mid + (p − center) · scale`, `mid` the clear area's centre,
  /// `scale = min(clear width, clear height) / 2 · zoom`: at 1× and `center` (0, 0) the whole network fits the clear
  /// area (the fitted view). The clear area is the frame inset by its fades (spec 057 decision 2), the whole frame
  /// without them.
  public struct Viewport: Equatable, Sendable {
    /// The map's frame, in points.
    public var size: CGSize
    /// The frame's fades: drawing and hit testing use the whole frame, the fit and every framing the clear area.
    public var insets: EdgeInsets
    public var zoom: CGFloat
    /// The unit point at the frame's middle.
    public var center: CGPoint
    public var maxZoom: CGFloat
    public var clamp: Clamp

    /// How far the map pans.
    public enum Clamp: Sendable {
      /// The fitted view always covers the frame (051): at 1× nothing pans.
      case cover
      /// The centre stays within −1…1 on both axes at any zoom (a geo map, spec 056 decision 7): its base layers reach
      /// ±1.6, so the frame never runs out of map.
      case center
    }

    public init(
      size: CGSize, insets: EdgeInsets = EdgeInsets(), zoom: CGFloat = 1, center: CGPoint = .zero,
      maxZoom: CGFloat = Theme.Station.placeMaxZoom, clamp: Clamp = .cover
    ) {
      self.size = size
      self.insets = insets
      self.zoom = zoom
      self.center = center
      self.maxZoom = maxZoom
      self.clamp = clamp
    }

    /// A tap selects the nearest dot this close: half a 44 pt target, whatever the dot's drawn size.
    static let hitRadius: CGFloat = 22
    /// What the reveal framing keeps clear around the answer and the pick, at most.
    static let framingMargin: CGFloat = 44

    /// The frame inset by its fades.
    var clear: CGRect {
      CGRect(
        x: insets.leading, y: insets.top, width: max(size.width - insets.leading - insets.trailing, 0),
        height: max(size.height - insets.top - insets.bottom, 0)
      )
    }
    /// Where `center` is drawn: the clear area's centre.
    var mid: CGPoint { CGPoint(x: clear.midX, y: clear.midY) }
    /// Points per unit at 1×.
    var fittedScale: CGFloat { min(clear.width, clear.height) / 2 }
    var scale: CGFloat { fittedScale * zoom }
    /// One screen point in units at the zoom's half-octave bucket: what base layers are shaped for (spec 056, 057), so
    /// they're rebuilt as the map zooms, never per frame.
    var unitsPerPt: Double { 1 / (fittedScale * GeoShape.zoomBucket(zoom)) }
    /// The reveal framing's margin (spec 057 N4): `framingMargin`, less in a small clear area, so the room left around
    /// the centre is never negative.
    var revealMargin: CGFloat { min(Self.framingMargin, min(clear.width, clear.height) / 4) }
    /// The view labels are laid out on (spec 065 decision 1): this frame, centred, at the lowest zoom of this zoom's
    /// half-octave bucket, where the bucket's labels are tightest; in the bucket of the card's `start` view, at the
    /// start's zoom, so the start keeps every name it has room for. A pan, or a pinch within the bucket, keeps it.
    func labelLayout(start: Viewport? = nil) -> Viewport {
      let bucket = GeoShape.zoomBucket(zoom)
      let startZoom = start.flatMap { GeoShape.zoomBucket($0.zoom) == bucket ? $0.zoom : nil }
      return Viewport(
        size: size, insets: insets, zoom: startZoom ?? bucket * pow(2, -0.25), maxZoom: maxZoom, clamp: clamp
      )
    }

    func point(_ x: Double, _ y: Double) -> CGPoint {
      CGPoint(x: mid.x + (x - center.x) * scale, y: mid.y + (y - center.y) * scale)
    }

    func unit(_ point: CGPoint) -> CGPoint {
      CGPoint(x: center.x + (point.x - mid.x) / scale, y: center.y + (point.y - mid.y) / scale)
    }

    /// Zoomed by `factor`, the unit point under `anchor` staying under it (a pinch's fingers, the web's pointer).
    func zoomed(by factor: CGFloat, at anchor: CGPoint) -> Viewport {
      let fixed = unit(anchor)
      var next = self
      next.zoom = min(max(zoom * factor, 1), maxZoom)
      next.center = CGPoint(x: fixed.x - (anchor.x - mid.x) / next.scale, y: fixed.y - (anchor.y - mid.y) / next.scale)
      return next.clamped()
    }

    /// Moved with a drag of `translation` points: the map follows the finger.
    func panned(by translation: CGSize) -> Viewport {
      var next = self
      next.center.x -= translation.width / scale
      next.center.y -= translation.height / scale
      return next.clamped()
    }

    /// Zoom within 1…`maxZoom`; then `cover`: the frame never shows what the fitted view doesn't (as a scroll view's
    /// content): at 1× nothing pans, at 16× every station can be brought to the
    /// middle; or `center`: the centre within −1…1.
    func clamped() -> Viewport {
      var next = self
      next.zoom = min(max(zoom, 1), maxZoom)
      if clamp == .center {
        next.center = CGPoint(x: min(max(center.x, -1), 1), y: min(max(center.y, -1), 1))
        return next
      }
      guard fittedScale > 0 else { return next }
      let slack = 1 - 1 / next.zoom
      func limit(_ value: CGFloat, _ mid: CGFloat, _ length: CGFloat) -> CGFloat {
        min(max(value, -mid / fittedScale * slack), (length - mid) / fittedScale * slack)
      }
      next.center = CGPoint(x: limit(center.x, mid.x, size.width), y: limit(center.y, mid.y, size.height))
      return next
    }

    /// A place card's start view (spec 061 N13): framed on the stations' central box, the 5th–95th percentile of their
    /// x and of their y (`sorted[round((n − 1) · p)]`), so outlying tails run into the fade instead of shrinking the
    /// core. Centred on the box, at the largest zoom that fits it in the clear area less `mapFeather / 2` each side
    /// (an axis without spread doesn't limit it), then clamped. Fewer than 2 stations: the fitted view. The same for every card of a network.
    static func placeStart(size: CGSize, insets: EdgeInsets, stations: [NetworkMapStation]) -> Viewport {
      let fitted = Viewport(size: size, insets: insets)
      guard stations.count > 1, fitted.fittedScale > 0 else { return fitted }
      func band(_ values: [Double]) -> (low: CGFloat, high: CGFloat) {
        let sorted = values.sorted()
        let at = { (p: Double) in CGFloat(sorted[Int((Double(sorted.count - 1) * p).rounded())]) }
        return (at(0.05), at(0.95))
      }
      let (x, y) = (band(stations.map(\.x)), band(stations.map(\.y)))
      let margin = Theme.Station.mapFeather
      func fit(_ room: CGFloat, _ spread: CGFloat) -> CGFloat {
        spread > 0 ? (room - margin) / (spread * fitted.fittedScale) : .infinity
      }
      let zoom = min(fit(fitted.clear.width, x.high - x.low), fit(fitted.clear.height, y.high - y.low))
      return Viewport(
        size: size, insets: insets, zoom: zoom, center: CGPoint(x: (x.low + x.high) / 2, y: (y.low + y.high) / 2)
      ).clamped()
    }

    /// A station map card's start framing (spec 052 decision 4): centred on the asked station, at the zoom that puts
    /// the card's window (`halfWidth` units each side of the centre) 049's fade band (20 pt) inside half the frame's
    /// shorter side, `z0 = (s − 20) / (halfWidth · s)`; then clamped, so a terminus at the network's edge starts
    /// slightly off-centre.
    static func window(center: CGPoint, halfWidth: CGFloat, size: CGSize) -> Viewport {
      let s = min(size.width, size.height) / 2
      guard s > Theme.Station.mapFade, halfWidth > 0 else { return Viewport(size: size, center: center).clamped() }
      return Viewport(size: size, zoom: (s - Theme.Station.mapFade) / (halfWidth * s), center: center).clamped()
    }

    /// The user moved the map off `start` (spec 052 "Roundels"): its centre by more than 2 pt, or its zoom by more
    /// than 2 %.
    func hasMoved(from start: Viewport) -> Bool {
      abs(zoom / start.zoom - 1) > 0.02
        || hypot(center.x - start.center.x, center.y - start.center.y) * scale > 2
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
    /// largest zoom that keeps both `revealMargin` inside the clear area, so a near miss zooms in until the two marks
    /// stand apart; the answer alone (no pick, or right) keeps the current zoom. Then clamped.
    func framing(answer: NetworkMapStation, pick: NetworkMapStation?) -> Viewport {
      let other = pick ?? answer
      let middle = CGPoint(x: (answer.x + other.x) / 2, y: (answer.y + other.y) / 2)
      func fit(_ half: CGFloat, _ offset: Double) -> CGFloat {
        offset == 0 ? .infinity : (half - revealMargin) / (abs(offset) * fittedScale)
      }
      var next = self
      let fitted = min(fit(clear.width / 2, answer.x - middle.x), fit(clear.height / 2, answer.y - middle.y))
      next.zoom = fitted.isInfinite ? zoom : fitted
      next.center = middle
      return next.clamped()
    }
  }

  // The label rule, the same as the web's `placeLabels` (all in points on the layout view; a box "clears" another when
  // they don't overlap). A zoomable map lays its labels out once per zoom bucket, on `Viewport.labelLayout`, and draws
  // each at its point plus a fixed offset: a pan moves them with the map, and no rule looks at the frame (spec 065); a
  // label over the edge is cut by the frame and muted by its fade (a landmark as one unit: `Landmark.opacity`).
  // 1. A station map card's offered names, first: a landmark never moves one (`offeredNames`).
  // 2. Landmarks (spec 066), one unit each, a marker and its name, from `placeMinPlaceZoom`, minus the card's hidden
  //    ones, in server order (the basemap's rank). The marker, a `placeLandmark` box always centred on the point, is
  //    tested as its badge (the box grown by `placeLandmarkHalo`): `placeLandmarkDotMargin` off every dot's box; a
  //    track may pass under it. Its box, grown by `placeLabelClearance`, also clears every drawn mark (the asked ring
  //    grown by `placeLandmarkRingMargin` more), every offered name and every landmark kept before (marker and name).
  //    Its name goes beside it (`labelRect`, the marker as the mark), on the first of right, left, below, above, lower
  //    right, upper right, lower left, upper left (with an asked ring, the sides facing away from it first) that is
  //    valid: clear of every dot's box grown by `placeDotClearance`, of the same marks, names and earlier landmarks,
  //    and with an empty gap (`landmarkGap`: no dot's box, no track with its casing, between name and marker). The
  //    first valid side `placeLandmarkTrackMargin` off every track's casing wins, else the valid side with the least
  //    track under it. A marker that fails, or no valid side, and the landmark is not drawn at all (it blocks nothing
  //    after it).
  // 3. Revealed names, the answer's then the pick's, on the first side (right, left, above, below, then the diagonals)
  //    clear of the other marks (and, the pick, the answer's name), of the tracks and of the landmarks (markers and
  //    names); else clear of the marks with the least track length under it (first on ties); else the first side.
  //    Chosen once per zoom bucket, as the landmarks are: the reveal framing's bucket at its zoom. The 056 geo map's
  //    name also keeps inside the clear area (the frame inset by its fades): `revealLabels`.
  // 4. A landmark whose marker or name, grown by `placeLabelClearance`, overlaps a revealed name is dropped whole.

  /// A revealed mark whose name is placed beside it: its centre and drawn diameter, and the name's size, in points.
  struct LabelMark: Equatable {
    var center: CGPoint
    var diameter: CGFloat
    var size: CGSize

    var box: CGRect { PlaceMap.markRect(center: center, diameter: diameter) }
  }

  enum LabelSide: CaseIterable {
    case right, left, above, below, upperRight, upperLeft, lowerRight, lowerLeft

    /// Within 90° of `direction` (frame axes, `y` down), 90° included with a hundredth of a radian to spare, so a side
    /// square to it stays "away" despite rounding (as the web: `dot(side, away) >= -sin(0.01)`, both unit vectors).
    func faces(_ direction: CGPoint) -> Bool {
      let length = hypot(direction.x, direction.y)
      guard length > 0 else { return true }
      let d = 1 / CGFloat(2).squareRoot()
      let (x, y): (CGFloat, CGFloat) =
        switch self {
        case .right: (1, 0)
        case .left: (-1, 0)
        case .above: (0, -1)
        case .below: (0, 1)
        case .upperRight: (d, -d)
        case .upperLeft: (-d, -d)
        case .lowerRight: (d, d)
        case .lowerLeft: (-d, d)
        }
      return (x * direction.x + y * direction.y) / length >= -sin(0.01)
    }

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

  /// A label of one layout (spec 065): its box sits at a fixed offset from its unit point, so it moves with the map.
  struct PlaceLabel: Equatable {
    var name: String
    /// The unit point it belongs to.
    var anchor: CGPoint
    /// Its box with the anchor's point at the origin.
    var offset: CGRect

    init(name: String, anchor: CGPoint, offset: CGRect) {
      self.name = name
      self.anchor = anchor
      self.offset = offset
    }

    /// A box drawn at `viewport` (a roundel), anchored at its centre.
    init(name: String, box: CGRect, in viewport: Viewport) {
      self.init(
        name: name, anchor: viewport.unit(CGPoint(x: box.midX, y: box.midY)),
        offset: CGRect(x: -box.width / 2, y: -box.height / 2, width: box.width, height: box.height)
      )
    }

    func box(in viewport: Viewport) -> CGRect {
      let point = viewport.point(anchor.x, anchor.y)
      return offset.offsetBy(dx: point.x, dy: point.y)
    }
  }

  /// A landmark of one layout (spec 066): its marker centred on its unit point, its name at a fixed offset beside it;
  /// both or neither.
  struct Landmark: Equatable {
    var name: String
    var anchor: CGPoint
    /// The name's box with the anchor's point at the origin.
    var labelOffset: CGRect

    func marker(in viewport: Viewport) -> CGRect {
      PlaceMap.markRect(center: viewport.point(anchor.x, anchor.y), diameter: Theme.Station.placeLandmark)
    }

    func label(in viewport: Viewport) -> CGRect {
      let point = viewport.point(anchor.x, anchor.y)
      return labelOffset.offsetBy(dx: point.x, dy: point.y)
    }

    /// The marker's box, then the name's.
    func boxes(in viewport: Viewport) -> [CGRect] {
      [marker(in: viewport), label(in: viewport)]
    }

    /// Marker and name's one opacity (spec 066 decision 8): the lowest of `fade` over both boxes, 1 on a map without
    /// fades. Read at the drawn view, so a pan changes it and nothing else.
    func opacity(in viewport: Viewport, fade: EdgeFade?) -> CGFloat {
      guard let fade else { return 1 }
      return boxes(in: viewport).map { fade.opacity(over: $0, in: viewport.size) }.min() ?? 1
    }
  }

  /// A map's labels for one zoom bucket (spec 065): its landmarks, a revealed place card's answer and pick names, a
  /// station map card's offered names.
  struct Labels: Equatable {
    var places: [Landmark] = []
    var answer: PlaceLabel?
    var pick: PlaceLabel?
    var names: [PlaceLabel] = []
  }

  nonisolated static func markRect(center: CGPoint, diameter: CGFloat) -> CGRect {
    CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
  }

  /// A name's box on one side of its mark: `placeLabelGap` from the mark's outer edge, centred on the other axis; on a
  /// diagonal, that gap from the outer edge on both axes.
  nonisolated static func labelRect(_ mark: LabelMark, _ side: LabelSide) -> CGRect {
    labelOffset(diameter: mark.diameter, size: mark.size, side).offsetBy(dx: mark.center.x, dy: mark.center.y)
  }

  /// `labelRect` around a mark centred at the origin.
  nonisolated static func labelOffset(diameter: CGFloat, size: CGSize, _ side: LabelSide) -> CGRect {
    let gap = diameter / 2 + Theme.Station.placeLabelGap
    let origin =
      switch side {
      case .right: CGPoint(x: gap, y: -size.height / 2)
      case .left: CGPoint(x: -gap - size.width, y: -size.height / 2)
      case .above: CGPoint(x: -size.width / 2, y: -gap - size.height)
      case .below: CGPoint(x: -size.width / 2, y: gap)
      case .upperRight: CGPoint(x: gap, y: -gap - size.height)
      case .upperLeft: CGPoint(x: -gap - size.width, y: -gap - size.height)
      case .lowerRight: CGPoint(x: gap, y: gap)
      case .lowerLeft: CGPoint(x: -gap - size.width, y: gap)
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

  /// The order a landmark's name tries its sides in (step 2).
  nonisolated static let landmarkSides: [LabelSide] = [
    .right, .left, .below, .above, .lowerRight, .upperRight, .lowerLeft, .upperLeft,
  ]

  /// Step 2 in points on one view, for every map that draws landmarks: which of `centers` (in server order) are drawn,
  /// each with its name's box. `ring` is the asked station's ring, `marks` the other marks and the offered names,
  /// `dots` every station dot's box; marker and name also lie inside `bounds` when given (049's square).
  nonisolated static func placeLandmarks(
    _ centers: [(name: String, point: CGPoint)], measure: (String) -> CGSize, ring: CGRect?, marks: [CGRect],
    dots: [CGRect], tracks: [TrackSegment], inside bounds: CGRect? = nil
  ) -> [(index: Int, label: CGRect)] {
    let margin = Theme.Station.placeLandmarkRingMargin
    let clearance = Theme.Station.placeDotClearance
    let badgeRoom = Theme.Station.placeLandmarkHalo + Theme.Station.placeLandmarkDotMargin
    let fits = { (box: CGRect) in bounds.map { isInside(box, $0) } ?? true }
    let clearOfDots = { (box: CGRect, room: CGFloat) in !dots.contains { overlaps(box.insetBy(dx: -room, dy: -room), $0) } }
    let clearOfTracks = { (box: CGRect, room: CGFloat) in
      !tracks.contains { segmentHitsRect($0.a, $0.b, box.insetBy(dx: -$0.halfWidth - room, dy: -$0.halfWidth - room)) }
    }
    var taken = marks + [ring?.insetBy(dx: -margin, dy: -margin)].compactMap(\.self)
    var placed: [(index: Int, label: CGRect)] = []
    for (index, center) in centers.enumerated() {
      let marker = markRect(center: center.point, diameter: Theme.Station.placeLandmark)
      guard fits(marker), clearOfDots(marker, badgeRoom), isClear(marker, of: taken) else { continue }
      let mark = LabelMark(center: center.point, diameter: Theme.Station.placeLandmark, size: measure(center.name))
      let sides = ring.map { ring in
        let away = CGPoint(x: center.point.x - ring.midX, y: center.point.y - ring.midY)
        return landmarkSides.filter { $0.faces(away) } + landmarkSides.filter { !$0.faces(away) }
      } ?? landmarkSides
      let valid = sides.map { ($0, labelRect(mark, $0)) }.filter { side, box in
        let gap = landmarkGap(marker, box, side)
        return fits(box) && clearOfDots(box, clearance) && isClear(box, of: taken) && clearOfDots(gap, 0)
          && clearOfTracks(gap, 0)
      }.map(\.1)
      let open = valid.first { clearOfTracks($0, Theme.Station.placeLandmarkTrackMargin) }
      guard let label = open ?? leastTrack(valid, tracks).map({ valid[$0] }) else { continue }
      placed.append((index, label))
      taken += [marker, label]
    }
    return placed
  }

  /// The strip between a landmark's marker and its name on `side` (spec 066 decision 6): on the right and left, between
  /// their facing vertical edges over the marker's height only; on every other side, between their facing horizontal
  /// edges over both their widths.
  nonisolated static func landmarkGap(_ marker: CGRect, _ label: CGRect, _ side: LabelSide) -> CGRect {
    let across = side == .right || side == .left
    let x =
      across
      ? (min(marker.maxX, label.maxX), max(marker.minX, label.minX))
      : (min(marker.minX, label.minX), max(marker.maxX, label.maxX))
    let y = across ? (marker.minY, marker.maxY) : (min(marker.maxY, label.maxY), max(marker.minY, label.minY))
    return CGRect(x: x.0, y: y.0, width: x.1 - x.0, height: y.1 - y.0)
  }

  /// Step 2 on a layout: its landmarks (from `placeMinPlaceZoom`, minus the card's `hidden` ones), anchored at
  /// their points; `ring` and `marks` as `placeLandmarks`'.
  nonisolated static func visiblePlaces(
    _ map: NetworkMap, hidden: [String], viewport: Viewport, measure: (String) -> CGSize, ring: CGRect? = nil,
    marks: [CGRect] = []
  ) -> [Landmark] {
    guard viewport.zoom >= Theme.Station.placeMinPlaceZoom else { return [] }
    let places = map.base.places.filter { !hidden.contains($0.name) }
    let dot = Theme.Station.placeSize(Theme.Station.placeDot, zoom: viewport.zoom)
    let placed = placeLandmarks(
      places.map { ($0.name, viewport.point($0.x, $0.y)) }, measure: measure, ring: ring, marks: marks,
      dots: map.stations.map { markRect(center: viewport.point($0.x, $0.y), diameter: dot) },
      tracks: trackSegments(map, viewport)
    )
    return placed.map { index, label in
      let place = places[index]
      let point = viewport.point(place.x, place.y)
      return Landmark(
        name: place.name, anchor: CGPoint(x: place.x, y: place.y),
        labelOffset: label.offsetBy(dx: -point.x, dy: -point.y)
      )
    }
  }

  /// The sides the revealed names took (step 3).
  struct RevealSides: Equatable {
    var answer: LabelSide
    var pick: LabelSide?
  }

  /// Step 3: the sides of the revealed names (the answer's, and a wrong pick's), each beside its mark, inside `bounds`
  /// when given.
  nonisolated static func revealSides(
    answer: LabelMark, pick: LabelMark?, in bounds: CGRect?, tracks: [TrackSegment] = [], landmarks: [CGRect] = []
  ) -> RevealSides {
    let a = chooseSide(answer, LabelSide.allCases, bounds, avoid: pick.map { [$0.box] } ?? [], tracks, landmarks)
    guard let pick else { return RevealSides(answer: a) }
    let away = a.opposite
    let order = [away] + LabelSide.allCases.filter { $0 != away }
    let p = chooseSide(pick, order, bounds, avoid: [answer.box, labelRect(answer, a)], tracks, landmarks)
    return RevealSides(answer: a, pick: p)
  }

  /// Step 3 inside the clear area of a `frame` with these fades: the 056 geo map's name, which never pans.
  nonisolated static func revealLabels(
    frame: CGSize, insets: EdgeInsets = EdgeInsets(), answer: LabelMark, pick: LabelMark?,
    tracks: [TrackSegment] = [], landmarks: [CGRect] = []
  ) -> (answer: CGRect, pick: CGRect?) {
    let sides = revealSides(
      answer: answer, pick: pick, in: Viewport(size: frame, insets: insets).clear, tracks: tracks, landmarks: landmarks
    )
    return (labelRect(answer, sides.answer), pick.flatMap { mark in sides.pick.map { labelRect(mark, $0) } })
  }

  /// Steps 2–4 at one view, without a frame test: the landmarks and the revealed names (`answer` nil while hidden).
  /// The asked `ring` is a station map card's target, else the answer's mark; landmarks also clear the `drawn` boxes
  /// (a station map card's roundels and offered names).
  nonisolated static func placeLabels(
    _ map: NetworkMap, hidden: [String], viewport: Viewport, measure: (String) -> CGSize,
    answer: LabelMark?, pick: LabelMark?, ring: CGRect? = nil, marks drawn: [CGRect] = []
  ) -> (places: [Landmark], sides: RevealSides?) {
    let marks = [answer?.box, pick?.box].compactMap(\.self) + drawn
    let candidates = visiblePlaces(
      map, hidden: hidden, viewport: viewport, measure: measure, ring: ring ?? answer?.box, marks: marks
    )
    guard let answer else { return (candidates, nil) }
    let sides = revealSides(
      answer: answer, pick: pick, in: nil, tracks: trackSegments(map, viewport),
      landmarks: candidates.flatMap { $0.boxes(in: viewport) }
    )
    let answerBox = labelRect(answer, sides.answer)
    let pickBox = pick.flatMap { mark in sides.pick.map { labelRect(mark, $0) } }
    let nameBoxes = [answerBox] + (pickBox.map { [$0] } ?? [])
    return (clearing(candidates, of: nameBoxes, in: viewport), sides)
  }

  /// Step 4: the landmarks clear of the revealed `names`, marker and name both.
  nonisolated static func clearing(_ places: [Landmark], of names: [CGRect], in viewport: Viewport) -> [Landmark] {
    places.filter { place in place.boxes(in: viewport).allSatisfy { isClear($0, of: names) } }
  }

  /// Step 3 for one name: the first side by the tiers of the rule.
  private nonisolated static func chooseSide(
    _ mark: LabelMark, _ order: [LabelSide], _ bounds: CGRect?, avoid: [CGRect], _ tracks: [TrackSegment],
    _ landmarks: [CGRect]
  ) -> LabelSide {
    let options = order.map { (side: $0, box: labelRect(mark, $0)) }
    let fits = bounds.map { bounds in options.filter { isInside($0.box, bounds) } } ?? options
    let clear = fits.filter { isClear($0.box, of: avoid) }
    let open = clear.filter { option in
      isClear(option.box, of: landmarks)
        && !tracks.contains { segmentHitsRect($0.a, $0.b, option.box.insetBy(dx: -$0.halfWidth, dy: -$0.halfWidth)) }
    }
    let chosen = open.first ?? leastTrack(clear.map(\.box), tracks).map { clear[$0] } ?? fits.first ?? options[0]
    return chosen.side
  }

  /// The index of the box with the least track length under it (each segment grown by its half width); lengths within
  /// a thousandth of a point tie (clipping rounds differently per box), and the first box wins.
  private nonisolated static func leastTrack(_ boxes: [CGRect], _ tracks: [TrackSegment]) -> Int? {
    var least: (index: Int, length: CGFloat)?
    for (index, box) in boxes.enumerated() {
      let length = tracks.reduce(0) { $0 + lengthInRect($1.a, $1.b, box.insetBy(dx: -$1.halfWidth, dy: -$1.halfWidth)) }
      if length < (least?.length ?? .infinity) - 0.001 { least = (index, length) }
    }
    return least?.index
  }

  // The station map card's names (spec 052 "Design notes", the same as the web's), all in points on the layout view
  // (spec 065: no frame test, they pan with the map), from `placeMinPlaceZoom` on, nearest the target first. A name's dot
  // must lie `placeLabelClearance` off the target's box. Its sides are 051's eight boxes, those facing away from the
  // target first (within 90°), each half in 051's order. A side is valid when it is (a) `placeLabelClearance` clear of
  // the target's box, every other dot, the roundels and the names placed before; (b) every other dot's ring is at least
  // 1 pt farther from it than its own dot's ring; (c) the target's ring at least `mapNameTargetMargin` farther. The first
  // valid side clear of the tracks (grown by `mapHalo`) wins, else the valid side with the least track under it; no
  // valid side, no name.

  /// A station map card's offered names in a layout, in `names` order (nearest first); `names` and `target` index the
  /// map's stations, `roundels` are the roundels' boxes.
  nonisolated static func offeredNames(
    _ map: NetworkMap, names: [Int], target: Int, viewport: Viewport, roundels: [CGRect],
    measure: (String) -> CGSize
  ) -> [PlaceLabel] {
    guard viewport.zoom >= Theme.Station.placeMinPlaceZoom else { return [] }
    let diameter = Theme.Station.placeSize(Theme.Station.placeDot, zoom: viewport.zoom)
    let dots = map.stations.map { viewport.point($0.x, $0.y) }
    let targetDot = dots[target]
    let targetBox = markRect(center: targetDot, diameter: Theme.Station.mapTarget)
    let tracks = trackSegments(map, viewport)
    var placed: [(label: PlaceLabel, box: CGRect)] = []
    for name in names {
      let own = dots[name]
      guard isClear(markRect(center: own, diameter: diameter), of: [targetBox]) else { continue }
      let others = dots.indices.filter { $0 != name }.map { dots[$0] }
      let marks = [targetBox] + roundels + placed.map(\.box) + others.map { markRect(center: $0, diameter: diameter) }
      let size = measure(map.stations[name].name)
      let away = CGPoint(x: own.x - targetDot.x, y: own.y - targetDot.y)
      let sides = LabelSide.allCases.filter { $0.faces(away) } + LabelSide.allCases.filter { !$0.faces(away) }
      let valid = sides.map { labelOffset(diameter: diameter, size: size, $0) }.filter { offset in
        let box = offset.offsetBy(dx: own.x, dy: own.y)
        let ownRing = distance(own, box) - diameter / 2
        return isClear(box, of: marks)
          && others.allSatisfy { distance($0, box) - diameter / 2 >= ownRing + 1 }
          && distance(targetDot, box) - Theme.Station.mapTarget / 2 >= ownRing + Theme.Station.mapNameTargetMargin
      }
      let boxes = valid.map { $0.offsetBy(dx: own.x, dy: own.y) }
      let open = boxes.firstIndex { box in
        !tracks.contains { track in
          let grown = track.halfWidth + Theme.Station.mapHalo
          return segmentHitsRect(track.a, track.b, box.insetBy(dx: -grown, dy: -grown))
        }
      }
      if let index = open ?? leastTrack(boxes, tracks) {
        let station = map.stations[name]
        let label = PlaceLabel(name: station.name, anchor: CGPoint(x: station.x, y: station.y), offset: valid[index])
        placed.append((label, boxes[index]))
      }
    }
    return placed.map(\.label)
  }

  /// The network's map as drawn at this view, for `StationMap.edgeRoundels` (spec 057 N11): every edge's lines at the
  /// drawn width (049's offsets), every station's dot and the target's ring; a station is drawn when its point lies in
  /// the frame.
  nonisolated static func roundelScene(
    _ map: NetworkMap, viewport: Viewport, target: Int, inner: CGRect
  ) -> StationMap.RoundelScene {
    let stroke = Theme.Station.placeSize(Theme.Station.placeStroke, zoom: viewport.zoom)
    let dot = Theme.Station.placeSize(Theme.Station.placeDot, zoom: viewport.zoom)
    let frame = CGRect(origin: .zero, size: viewport.size)
    let colors = Dictionary(map.lines.map { ($0.line, $0) }, uniquingKeysWith: { first, _ in first })
    let dots = map.stations.map { viewport.point($0.x, $0.y) }
    var strokes: [StationMap.Layout.Stroke] = []
    for (index, edge) in map.edges.enumerated() {
      let a = map.stations[edge.a], b = map.stations[edge.b]
      let flat = [a.x, a.y] + edge.points + [b.x, b.y]
      let track = stride(from: 0, to: flat.count - 1, by: 2).map { viewport.point(flat[$0], flat[$0 + 1]) }
      for (k, line) in edge.lines.enumerated() {
        strokes.append(
          StationMap.Layout.Stroke(
            line: colors[line] ?? TransitLine(line: line, color: "#888888", textColor: "#FFFFFF"), edge: index,
            points: StationMap.Layout.offset(track, by: (CGFloat(k) - CGFloat(edge.lines.count - 1) / 2) * stroke),
            isShared: edge.lines.count > 1
          )
        )
      }
    }
    let rings = dots.map { markRect(center: $0, diameter: dot) }
    return StationMap.RoundelScene(
      inner: inner, strokes: strokes, edges: map.edges,
      dots: rings + [markRect(center: dots[target], diameter: Theme.Station.mapTarget)], target: dots[target],
      isInside: { frame.contains(dots[$0]) }
    )
  }

  /// The lines of the edges at `station`, in `lines` order.
  private nonisolated static func lines(at station: Int, _ map: NetworkMap, _ lines: [TransitLine]) -> [TransitLine] {
    let at = Set(map.edges.filter { $0.a == station || $0.b == station }.flatMap(\.lines))
    return lines.filter { at.contains($0.line) }
  }

  /// A station map card's roundels at its start framing (spec 057 N11), in placement order: `served`, the asked
  /// station's lines (in the card's `lines` order), then, clear of its offered names and landmarks (placed clear of the
  /// served ones), the card's `others`. They sit where the lines cross the frame actually drawn inset by `mapFeather`
  /// (spec 061 N5).
  nonisolated static func cardRoundels(
    _ map: NetworkMap, card: TransitMap, target: Int, names: [Int], hidden: [String], viewport: Viewport,
    measure: StationMap.Layout.Measure
  ) -> (served: [StationMap.Layout.Roundel], others: [StationMap.Layout.Roundel]) {
    let inner = CGRect(origin: .zero, size: viewport.size).insetBy(dx: Theme.Station.mapFeather, dy: Theme.Station.mapFeather)
    let scene = roundelScene(map, viewport: viewport, target: target, inner: inner)
    let own = lines(at: target, map, card.lines)
    let served = StationMap.edgeRoundels(scene, lines: own, isServed: true, taken: [])
    let labels = drawnLabels(
      map, layout: viewport.labelLayout(start: viewport), target: target, names: names, answer: nil, pick: nil,
      hidden: hidden,
      roundels: served.map { PlaceLabel(name: $0.line.line, box: $0.rect, in: viewport) }, measure: measure
    )
    let others = StationMap.edgeRoundels(
      scene, lines: card.lines.filter { !own.contains($0) }, isServed: false,
      taken: served.map(\.rect) + labels.names.map { $0.box(in: viewport) }
        + labels.places.flatMap { $0.boxes(in: viewport) }
    )
    return (served, others)
  }

  /// A revealed place card's roundels (spec 057 N11, N13) at its settled framing, which its bucket's labels are laid out
  /// on: where lines run out of the clear area, the answer's lines (`served`) first, all clear of its labels
  /// and marks, which keep their places, and inside the clear area, out of the fades (spec 061 N5). None at 1×: no line
  /// crosses the clear area's edge there.
  nonisolated static func revealRoundels(
    _ map: NetworkMap, viewport: Viewport, answer: Int, pick: Int?, hidden: [String],
    measure: StationMap.Layout.Measure
  ) -> (served: [StationMap.Layout.Roundel], others: [StationMap.Layout.Roundel]) {
    let scene = roundelScene(map, viewport: viewport, target: answer, inner: viewport.clear)
    let labels = drawnLabels(
      map, layout: viewport.labelLayout(start: viewport), target: nil, names: [], answer: answer, pick: pick,
      hidden: hidden, roundels: [], measure: measure
    )
    let pickMark = pick.map {
      markRect(center: viewport.point(map.stations[$0].x, map.stations[$0].y), diameter: pickDiameter)
    }
    let names = [labels.answer, labels.pick].compactMap { $0?.box(in: viewport) }
    let taken = names + [pickMark].compactMap(\.self) + labels.places.flatMap { $0.boxes(in: viewport) }
    let own = lines(at: answer, map, map.lines)
    let served = StationMap.edgeRoundels(scene, lines: own, isServed: true, taken: taken)
    let others = StationMap.edgeRoundels(
      scene, lines: map.lines.filter { !own.contains($0) }, isServed: false, taken: taken + served.map(\.rect)
    )
    return (served, others)
  }

  /// A wrong pick's mark, its halo included.
  nonisolated static var pickDiameter: CGFloat { Theme.Station.placeSelected + 2 * Theme.Station.placeSelectedHalo }

  /// What a map draws in one zoom bucket, laid out on its `layout` (`Viewport.labelLayout`), by the label rules: its
  /// landmarks, a revealed place card's answer and pick names, a station map card's offered names. A station map card's
  /// target, `roundels` and names go first; landmarks keep clear of them, and of the target by its ring margin.
  nonisolated static func drawnLabels(
    _ map: NetworkMap, layout: Viewport, target: Int?, names: [Int], answer: Int?,
    pick: Int?, hidden: [String], roundels: [PlaceLabel], measure: StationMap.Layout.Measure
  ) -> Labels {
    func mark(_ index: Int, _ diameter: CGFloat) -> LabelMark {
      let station = map.stations[index]
      return LabelMark(
        center: layout.point(station.x, station.y), diameter: diameter, size: measure.label(station.name)
      )
    }
    let roundelBoxes = roundels.map { $0.box(in: layout) }
    let offered =
      target.map {
        offeredNames(map, names: names, target: $0, viewport: layout, roundels: roundelBoxes, measure: measure.label)
      } ?? []
    let targetBox = target.map { index in
      markRect(center: layout.point(map.stations[index].x, map.stations[index].y), diameter: Theme.Station.mapTarget)
    }
    let labels = placeLabels(
      map, hidden: hidden, viewport: layout, measure: measure.place,
      answer: answer.map { mark($0, Theme.Station.mapTarget) }, pick: pick.map { mark($0, pickDiameter) },
      ring: targetBox, marks: [targetBox].compactMap(\.self) + roundelBoxes + offered.map { $0.box(in: layout) }
    )
    func name(_ index: Int?, _ diameter: CGFloat, _ side: LabelSide?) -> PlaceLabel? {
      guard let index, let side else { return nil }
      let station = map.stations[index]
      return PlaceLabel(
        name: station.name, anchor: CGPoint(x: station.x, y: station.y),
        offset: labelOffset(diameter: diameter, size: measure.label(station.name), side)
      )
    }
    return Labels(
      places: labels.places, answer: name(answer, Theme.Station.mapTarget, labels.sides?.answer),
      pick: name(pick, pickDiameter, labels.sides?.pick), names: offered
    )
  }

  /// From `p` to the nearest point of the box (0 inside it).
  private nonisolated static func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
    hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
  }

  /// Strict overlap: boxes that only touch don't overlap.
  private nonisolated static func overlaps(_ r: CGRect, _ s: CGRect) -> Bool {
    r.minX < s.maxX && s.minX < r.maxX && r.minY < s.maxY && s.minY < r.maxY
  }

  private nonisolated static func isInside(_ r: CGRect, _ bounds: CGRect, inset: CGFloat = 0) -> Bool {
    r.minX >= bounds.minX + inset && r.minY >= bounds.minY + inset && r.maxX <= bounds.maxX - inset
      && r.maxY <= bounds.maxY - inset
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
