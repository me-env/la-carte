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

  /// A revealed mark whose name is placed beside it: its centre and drawn diameter, and the name's size, in points.
  struct LabelMark: Equatable {
    var center: CGPoint
    var diameter: CGFloat
    var size: CGSize
  }

  enum LabelSide: CaseIterable {
    case right, left, above, below

    var opposite: LabelSide {
      switch self {
      case .right: .left
      case .left: .right
      case .above: .below
      case .below: .above
      }
    }
  }

  /// A name's box on one side of its mark.
  nonisolated static func labelRect(_ mark: LabelMark, _ side: LabelSide) -> CGRect {
    let gap = mark.diameter / 2 + Theme.Station.mapLabelGap
    let (c, size) = (mark.center, mark.size)
    let origin =
      switch side {
      case .right: CGPoint(x: c.x + gap, y: c.y - size.height / 2)
      case .left: CGPoint(x: c.x - gap - size.width, y: c.y - size.height / 2)
      case .above: CGPoint(x: c.x - size.width / 2, y: c.y - gap - size.height)
      case .below: CGPoint(x: c.x - size.width / 2, y: c.y + gap)
      }
    return CGRect(origin: origin, size: size)
  }

  /// The revealed names (design notes), as the web's `revealLabels`: the answer's beside its target (right, else left,
  /// else above, below, inside the frame); the pick's on the side away from the answer's label first, clear of it and
  /// of the target. Neither fits: the first choice.
  nonisolated static func revealLabels(frame: CGSize, answer: LabelMark, pick: LabelMark?) -> (answer: CGRect, pick: CGRect?) {
    let bounds = CGRect(origin: .zero, size: frame)
    let answerSide = LabelSide.allCases.first { bounds.contains(labelRect(answer, $0)) } ?? .right
    let answerRect = labelRect(answer, answerSide)
    guard let pick else { return (answerRect, nil) }
    let away = answerSide.opposite
    let order = [away] + LabelSide.allCases.filter { $0 != away }
    let r = answer.diameter / 2
    let avoid = [answerRect, CGRect(x: answer.center.x - r, y: answer.center.y - r, width: 2 * r, height: 2 * r)]
    let rects = order.map { labelRect(pick, $0) }
    let pickRect = rects.first { rect in bounds.contains(rect) && !avoid.contains { $0.intersects(rect) } } ?? rects[0]
    return (answerRect, pickRect)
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
