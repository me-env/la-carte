// Spec 049 final design mockup (design-lead, 2026-12-06): base-map tints, line casing, station vs place label styles,
// one-line label placement with priorities. Reference only, not compiled into the app. Rendered from
// ios/LaCarteKit/Tests/ScreenColorTests with a temporary StudyCardView hook `studyCardOverride` (reverted).
// Payloads: window-basemap.py output (`json/`).
import APIClient
import ComposableArchitecture
import Foundation
import SwiftUI
import Testing
import UIKit

@testable import DesignSystem
@testable import StudyFeature

struct MPayload: Decodable {
  struct Station: Decodable { let name: String?; let x: Double; let y: Double; let inside: Bool }
  struct Edge: Decodable { let a: Int; let b: Int; let lines: [String]; let points: [Double] }
  struct Line: Decodable { let line: String; let color: String; let text_color: String }
  struct Place: Decodable { let name: String; let x: Double; let y: Double }
  struct Base: Decodable { let water: [[[Double]]]; let parks: [[[Double]]]; let roads: [[Double]]; let places: [Place] }
  let ask: String
  let stations: [Station]
  let edges: [Edge]
  let lines: [Line]
  let serving: [String]
  let base: Base
}

/// The proposed `Theme.Station` map tokens.
enum MT {
  static let side: CGFloat = 340, fade: CGFloat = 20
  static var unit: CGFloat { (side - 2 * fade) / 2 }
  static let stroke: CGFloat = 5, casing: CGFloat = 1.5
  static let dot: CGFloat = 12, ring: CGFloat = 3, interchange: CGFloat = 14
  static let target: CGFloat = 26, targetRing: CGFloat = 4, roundel: CGFloat = 20
  static let labelGap: CGFloat = 4, labelClearance: CGFloat = 4, halo: CGFloat = 2
  static let placeLimit = 3, placeShift: CGFloat = 12
  static let road: CGFloat = 3, credit: CGFloat = 9
  static let offLineDot = 0.3
  static let waterColor = ThemeColor(light: 0xD5E3EB, dark: 0x22303A, forest: 0x112828)
  static let parkColor = ThemeColor(light: 0xE3EBD9, dark: 0x202A20, forest: 0x132A1C)
  static let roadColor = ThemeColor(light: 0xECECE6, dark: 0x2A2A2A, forest: 0x1A2A21)
  static func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: side / 2 + x * unit, y: side / 2 + y * unit) }

  // Label styles. Station = a name to read (upright, sentence case, ink); place = map furniture (small caps-like
  // uppercase, tracked, receded). Measured with the same fonts at the default Dynamic Type size.
  static let traits = UITraitCollection(preferredContentSizeCategory: .large)
  static let stationUIFont = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits)
  static let placeUIFont: UIFont = {
    let base = UIFont.preferredFont(forTextStyle: .caption2, compatibleWith: traits)
    return UIFont.systemFont(ofSize: base.pointSize, weight: .semibold)
  }()
  static let placeKerning: CGFloat = 0.6
  static let stationFont = Font.footnote
  static let placeFont = Font.caption2.weight(.semibold)
}

func mPolyline(_ p: MPayload, _ e: MPayload.Edge) -> [CGPoint] {
  var pts = [MT.pt(p.stations[e.a].x, p.stations[e.a].y)]
  for i in stride(from: 0, to: e.points.count, by: 2) { pts.append(MT.pt(e.points[i], e.points[i + 1])) }
  pts.append(MT.pt(p.stations[e.b].x, p.stations[e.b].y))
  func ext(_ o: CGPoint, _ q: CGPoint) -> CGPoint {
    let l = max(hypot(q.x - o.x, q.y - o.y), 0.001)
    return CGPoint(x: q.x + (q.x - o.x) / l * MT.side, y: q.y + (q.y - o.y) / l * MT.side)
  }
  if !p.stations[e.b].inside { pts.append(ext(pts[pts.count - 2], pts[pts.count - 1])) }
  if !p.stations[e.a].inside { pts.insert(ext(pts[1], pts[0]), at: 0) }
  return pts
}

func mOffset(_ pts: [CGPoint], _ d: CGFloat) -> [CGPoint] {
  guard d != 0 else { return pts }
  return pts.indices.map { i in
    let a = pts[max(i - 1, 0)], b = pts[min(i + 1, pts.count - 1)]
    let l = max(hypot(b.x - a.x, b.y - a.y), 0.001)
    return CGPoint(x: pts[i].x - (b.y - a.y) / l * d, y: pts[i].y + (b.x - a.x) / l * d)
  }
}

struct MLabel: Identifiable { let id: String; let text: String; let rect: CGRect; let place: Bool }
struct MRoundel: Identifiable { let id: String; let line: MPayload.Line; let center: CGPoint }

/// Placement, in priority order: credit (reserved), target, roundels, neighbour labels (nearest the target first),
/// places (nearest the target first, at most `placeLimit`). Every label one line; a label that fits nowhere is dropped.
struct MLayout {
  let p: MPayload
  var labels: [MLabel] = []
  var roundels: [MRoundel] = []
  var linesAt: [Int: [String]] = [:]
  var dropped: [String] = []
  var askLines: Bool { p.ask == "lines" }

  init(_ p: MPayload) {
    self.p = p
    for e in p.edges { for i in [e.a, e.b] { for l in e.lines where !(linesAt[i] ?? []).contains(l) { linesAt[i, default: []].append(l) } } }
    let frame = CGRect(x: 0, y: 0, width: MT.side, height: MT.side).insetBy(dx: 2, dy: 2)
    let inner = CGRect(x: MT.fade, y: MT.fade, width: MT.side - 2 * MT.fade, height: MT.side - 2 * MT.fade)
    let credit = Self.size("© OpenStreetMap · IDFM", UIFont.systemFont(ofSize: MT.credit), kern: 0)
    let creditRect = CGRect(x: MT.side - 2 - credit.width, y: MT.side - 2 - credit.height, width: credit.width, height: credit.height)
    // Dots keyed by station index, so a label can ignore only its own dot.
    var dotRects: [Int: CGRect] = [:]
    for i in p.stations.indices where p.stations[i].inside {
      let r = radius(i), c = MT.pt(p.stations[i].x, p.stations[i].y)
      dotRects[i] = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
    }
    var taken: [CGRect] = [creditRect]  // roundels and labels, unpadded
    var segments: [(CGPoint, CGPoint, Int, Int)] = []  // with the edge's a, b
    for e in p.edges {
      let n = e.lines.count
      for k in 0..<n {
        let pl = mOffset(mPolyline(p, e), (CGFloat(k) - CGFloat(n - 1) / 2) * MT.stroke)
        for s in 1..<pl.count { segments.append((pl[s - 1], pl[s], e.a, e.b)) }
      }
    }
    func hitsDot(_ r: CGRect, except own: Int?, pad: CGFloat) -> Bool {
      dotRects.contains { $0.key != own && $0.value.insetBy(dx: -pad, dy: -pad).intersects(r) }
    }
    func hitsTaken(_ r: CGRect, pad: CGFloat) -> Bool { taken.contains { $0.insetBy(dx: -pad, dy: -pad).intersects(r) } }
    /// Length (pt) of other stations' strokes inside the rect: a line crossing a label is ≈ its height, one lying along it far more.
    func foreignCover(_ r: CGRect, own: Int) -> CGFloat {
      segments.reduce(0) { sum, sg in
        guard sg.2 != own && sg.3 != own else { return sum }
        let n = max(Int(hypot(sg.1.x - sg.0.x, sg.1.y - sg.0.y)), 1), step = hypot(sg.1.x - sg.0.x, sg.1.y - sg.0.y) / CGFloat(n)
        return sum + CGFloat((0..<n).filter { t in r.contains(CGPoint(x: sg.0.x + (sg.1.x - sg.0.x) * CGFloat(t) / CGFloat(n), y: sg.0.y + (sg.1.y - sg.0.y) * CGFloat(t) / CGFloat(n))) }.count) * step
      }
    }
    func crossesStroke(_ r: CGRect, ownedBy own: Int? = nil) -> Bool {
      segments.contains { ($0.2 != own && $0.3 != own) && Self.intersects($0.0, $0.1, r) }
    }

    // Roundels: unchanged rule (edge crossing clockwise from north, slide inward if taken).
    for line in p.lines {
      var cands: [(CGPoint, Double)] = []
      for e in p.edges where e.lines.contains(line.line) {
        let k = e.lines.firstIndex(of: line.line)!, n = e.lines.count
        let pl = mOffset(mPolyline(p, e), (CGFloat(k) - CGFloat(n - 1) / 2) * MT.stroke)
        for s in 1..<pl.count {
          let a = pl[s - 1], b = pl[s]
          let ain = inner.contains(a), bin = inner.contains(b)
          guard ain != bin else { continue }
          var lo: CGFloat = 0, hi: CGFloat = 1
          for _ in 0..<30 {
            let m = (lo + hi) / 2, q = CGPoint(x: a.x + (b.x - a.x) * m, y: a.y + (b.y - a.y) * m)
            if inner.contains(q) == ain { lo = m } else { hi = m }
          }
          let cross = CGPoint(x: a.x + (b.x - a.x) * lo, y: a.y + (b.y - a.y) * lo)
          let len = hypot(b.x - a.x, b.y - a.y), ux = (ain ? a.x - b.x : b.x - a.x) / len, uy = (ain ? a.y - b.y : b.y - a.y) / len
          for (rank, step) in [0.0, -10, 12, 24, 36].enumerated() {
            cands.append((CGPoint(x: cross.x + ux * step, y: cross.y + uy * step), Double(rank >= 2 ? rank : 0) * 10 + Self.clock(cross)))
          }
        }
      }
      cands.sort { $0.1 < $1.1 }
      for c in cands.map(\.0) {
        let w = MT.roundel + (line.line.count > 2 ? 6 : 0)
        let r = CGRect(x: c.x - w / 2, y: c.y - MT.roundel / 2, width: w, height: MT.roundel)
        if hitsDot(r, except: nil, pad: 4) || hitsTaken(r, pad: 6) || !frame.contains(r) { continue }
        roundels.append(MRoundel(id: line.line, line: line, center: c))
        taken.append(r)
        break
      }
    }

    // Neighbour labels: nearest the target first; 8 slots around the dot, one line, never wrapped.
    let centre = MT.pt(0, 0)
    var order = p.stations.indices.filter { $0 != 0 && p.stations[$0].name != nil && p.stations[$0].inside }
    order.sort { hypot(p.stations[$0].x, p.stations[$0].y) < hypot(p.stations[$1].x, p.stations[$1].y) }
    for i in order {
      let text = p.stations[i].name!
      let size = Self.size(text, MT.stationUIFont, kern: 0)
      let c = MT.pt(p.stations[i].x, p.stations[i].y), rad = radius(i) + MT.labelGap
      let away = atan2(c.y - centre.y, c.x - centre.x)
      // Away half first (within 90° of "away from the target"); inside each half, beside the dot (E/W) before the
      // diagonals before above/below (N/S); then the angle to "away".
      let dirs = (0..<8).map { Double($0) * .pi / 4 }.sorted {
        func key(_ d: Double) -> (Int, Int, Double) {
          let a = Self.angDist(d, away)
          return (a <= .pi / 2 + 0.01 ? 0 : 1, abs(sin(d)) < 0.1 ? 0 : abs(cos(d)) < 0.1 ? 2 : 1, a)
        }
        return key($0) < key($1)
      }
      var cands: [(rect: CGRect, away: Bool, clear: Bool, ownOnly: Bool, cover: CGFloat)] = []
      var why = ""
      // Beside the dot (E/W): centred on it, then raised or lowered by half a line (still reads as that dot's).
      for d in dirs { for shift in (abs(sin(d)) < 0.1 ? [0, -size.height / 3, size.height / 3] : [CGFloat(0)]) {
        let rect = Self.candidate(c, rad, d, size).offsetBy(dx: 0, dy: shift)
        if !frame.contains(rect) { why += "F"; continue }
        if hitsDot(rect, except: i, pad: MT.labelClearance) { why += "D"; continue }
        if hitsTaken(rect, pad: MT.labelClearance) { why += "T"; continue }
        let mine = Self.dist(c, rect)
        let owned = dotRects.keys.allSatisfy { j in
          j == i || Self.dist(MT.pt(p.stations[j].x, p.stations[j].y), rect) > mine + (j == 0 ? 12 : 4)
        }
        guard owned else { why += "O"; continue }
        cands.append((rect, Self.angDist(d, away) <= .pi / 2 + 0.01, !crossesStroke(rect), !crossesStroke(rect, ownedBy: i), foreignCover(rect, own: i)))
      } }
      // Clear first; then crossing only its own lines (the strokes leaving its dot), with the halo; never another line.
      let tiers: [(Bool?, Bool, Bool)] = [(true, true, true), (nil, true, true), (true, false, true), (nil, false, true)]
      // Last: crossed (not followed) by other lines: the least covered slot whose cover is at most its height.
      let crossed = cands.filter { $0.cover <= $0.rect.height }.min { $0.cover < $1.cover }
      if let b = tiers.lazy.compactMap({ t in cands.first { (t.0 == nil || $0.away) && (!t.1 || $0.clear) && $0.ownOnly } }).first {
        labels.append(MLabel(id: "s\(i)", text: text, rect: b.rect, place: false))
        taken.append(b.rect)
      } else {
        dropped.append(text + "(" + why + ")")
      }
    }

    // Places: nearest the target first, at most `placeLimit`; centred on the point, else just above or below it;
    // inside the unfaded window; may cross strokes (halo), never a dot, roundel or label.
    let places = p.base.places.sorted { hypot($0.x, $0.y) < hypot($1.x, $1.y) }
    var shown = 0
    for pl in places {
      guard shown < MT.placeLimit else { dropped.append(pl.name); continue }
      let text = pl.name.uppercased()
      let size = Self.size(text, MT.placeUIFont, kern: MT.placeKerning)
      let c = MT.pt(pl.x, pl.y)
      let side = size.width / 2 + 6, v = MT.placeShift
      let offsets: [(CGFloat, CGFloat)] = [(0, 0), (0, -v), (0, v), (side, 0), (-side, 0), (side, -v), (-side, -v), (side, v), (-side, v)]
      var why = ""
      // Clear of strokes by 3 pt first; else the first slot a line only crosses (cover ≤ its height), with the halo.
      var ok: [(CGRect, Bool)] = []
      for (dx, dy) in offsets {
        let rect = CGRect(x: c.x + dx - size.width / 2, y: c.y + dy - size.height / 2, width: size.width, height: size.height)
        if !inner.contains(rect) { why += "F"; continue }
        if hitsDot(rect, except: nil, pad: 2) { why += "D"; continue }
        if hitsTaken(rect, pad: MT.labelClearance) { why += "T"; continue }
        if foreignCover(rect, own: -1) > rect.height { why += "S"; continue }
        ok.append((rect, !crossesStroke(rect.insetBy(dx: -3, dy: -3))))
      }
      let pick = ok.first { $0.1 } ?? ok.first
      if let pick {
        labels.append(MLabel(id: "p\(pl.name)", text: text, rect: pick.0, place: true))
        taken.append(pick.0)
        shown += 1
      }
      let hit = pick != nil
      if !hit { dropped.append(pl.name + "(" + why + ")") }
    }
  }

  func radius(_ i: Int) -> CGFloat {
    if i == 0 { return MT.target / 2 }
    if askLines { return MT.dot / 2 }
    return (linesAt[i]?.count ?? 0) > 1 ? MT.interchange / 2 : MT.dot / 2
  }
  static func size(_ text: String, _ font: UIFont, kern: CGFloat) -> CGSize {
    let s = (text as NSString).size(withAttributes: [.font: font, .kern: kern])
    return CGSize(width: ceil(s.width), height: ceil(font.lineHeight))
  }
  static func dist(_ q: CGPoint, _ r: CGRect) -> CGFloat { hypot(max(r.minX - q.x, 0, q.x - r.maxX), max(r.minY - q.y, 0, q.y - r.maxY)) }
  static func clock(_ c: CGPoint) -> Double { var a = atan2(c.x - MT.side / 2, -(c.y - MT.side / 2)); if a < 0 { a += 2 * .pi }; return a }
  static func angDist(_ a: Double, _ b: Double) -> Double { let d = abs(a - b).truncatingRemainder(dividingBy: 2 * .pi); return min(d, 2 * .pi - d) }
  static func candidate(_ c: CGPoint, _ r: CGFloat, _ d: Double, _ s: CGSize) -> CGRect {
    let dx = cos(d), dy = sin(d), ax = c.x + r * dx, ay = c.y + r * dy
    let x = abs(dx) < 0.1 ? ax - s.width / 2 : (dx > 0 ? ax : ax - s.width)
    let y = abs(dy) < 0.1 ? ay - s.height / 2 : (dy > 0 ? ay : ay - s.height)
    return CGRect(x: x, y: y, width: s.width, height: s.height)
  }
  static func intersects(_ a: CGPoint, _ b: CGPoint, _ r: CGRect) -> Bool {
    let n = max(Int(hypot(b.x - a.x, b.y - a.y) / 2), 1)
    return (0...n).contains { t in r.contains(CGPoint(x: a.x + (b.x - a.x) * Double(t) / Double(n), y: a.y + (b.y - a.y) * Double(t) / Double(n))) }
  }
}

struct MMap: View {
  let payload: MPayload
  let name: String
  let revealed: Bool
  var body: some View {
    let layout = MLayout(payload)
    let askLines = payload.ask == "lines"
    VStack(spacing: Theme.Spacing.l) {
      ZStack(alignment: .topLeading) {
        base.mask(fade)
        strokes.mask(fade).opacity(askLines && !revealed ? 0 : 1)
        dots(layout)
        ForEach(layout.roundels) { r in
          LineRoundel(line: TransitLine(line: r.line.line, color: r.line.color, textColor: r.line.text_color), size: MT.roundel, font: .caption.weight(.semibold))
            .position(r.center)
        }
        .opacity(askLines && !revealed ? 0 : 1)
        ForEach(layout.labels) { l in
          label(l).fixedSize().frame(width: l.rect.width, height: l.rect.height).position(x: l.rect.midX, y: l.rect.midY)
        }
        Text("© OpenStreetMap · IDFM").font(.system(size: MT.credit)).foregroundStyle(Theme.secondaryInk)
          .frame(width: MT.side - 4, height: MT.side - 2, alignment: .bottomTrailing)
      }
      .frame(width: MT.side, height: MT.side)
      if askLines {
        VStack(spacing: Theme.Station.linesGap) {
          Text(name).font(.cardFace).foregroundStyle(revealed ? Theme.recededInk : Theme.ink).multilineTextAlignment(.center)
          TransitLinesRow(lines: payload.serving.map { s in
            let l = payload.lines.first { $0.line == s }
            return TransitLine(line: s, color: l?.color ?? "#888888", textColor: l?.text_color ?? "#FFFFFF")
          }, revealed: revealed, roundelIdentifier: "x").frame(maxWidth: MT.side)
        }
      } else {
        ZStack {
          Text("?").font(.cardFace).foregroundStyle(Theme.ink).opacity(revealed ? 0 : 1)
          Text(name).font(.cardFaceSmall).foregroundStyle(Theme.ink).opacity(revealed ? 1 : 0).multilineTextAlignment(.center)
        }
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 8)
  }

  private func styled(_ l: MLabel) -> Text {
    l.place
      ? Text(l.text).font(MT.placeFont).kerning(MT.placeKerning)
      : Text(l.text).font(MT.stationFont)
  }

  @ViewBuilder private func label(_ l: MLabel) -> some View {
    styled(l).foregroundStyle(l.place ? Theme.recededInk : Theme.ink).lineLimit(1)
      .background {
        ZStack {
          ForEach(0..<16, id: \.self) { k in
            styled(l).foregroundStyle(Theme.background).lineLimit(1)
              .offset(x: MT.halo * cos(Double(k) * .pi / 8), y: MT.halo * sin(Double(k) * .pi / 8))
          }
        }
      }
  }

  private var fade: some View {
    let f = MT.fade / MT.side
    let stops: [Gradient.Stop] = [.init(color: .clear, location: 0), .init(color: .black, location: f), .init(color: .black, location: 1 - f), .init(color: .clear, location: 1)]
    return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing).mask(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
  }

  private func path(_ flat: [Double], closed: Bool) -> Path {
    var p = Path()
    for i in stride(from: 0, to: flat.count, by: 2) {
      let q = MT.pt(flat[i], flat[i + 1])
      if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
    }
    if closed { p.closeSubpath() }
    return p
  }

  private var base: some View {
    ZStack {
      ForEach(payload.base.parks.indices, id: \.self) { i in
        payload.base.parks[i].reduce(Path()) { acc, r in var a = acc; a.addPath(path(r, closed: true)); return a }
          .fill(MT.parkColor, style: FillStyle(eoFill: true))
      }
      ForEach(payload.base.water.indices, id: \.self) { i in
        payload.base.water[i].reduce(Path()) { acc, r in var a = acc; a.addPath(path(r, closed: true)); return a }
          .fill(MT.waterColor, style: FillStyle(eoFill: true))
      }
      ForEach(payload.base.roads.indices, id: \.self) { i in
        path(payload.base.roads[i], closed: false).stroke(MT.roadColor, style: StrokeStyle(lineWidth: MT.road, lineCap: .round, lineJoin: .round))
      }
    }
    .frame(width: MT.side, height: MT.side)
  }

  /// Casing first (every edge, paper colour, `casing` wider on each side), then the colours: lines lift off the base.
  private var strokes: some View {
    Canvas { ctx, _ in
      let p = payload
      for e in p.edges {
        var path = Path(); path.addLines(mPolyline(p, e))
        let w = CGFloat(e.lines.count) * MT.stroke + 2 * MT.casing
        ctx.stroke(path, with: .style(Theme.background), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
      }
      for e in p.edges {
        let pl = mPolyline(p, e)
        for (k, l) in e.lines.enumerated() {
          let o = mOffset(pl, (CGFloat(k) - CGFloat(e.lines.count - 1) / 2) * MT.stroke)
          var path = Path(); path.addLines(o)
          ctx.stroke(path, with: .color(Color(hex: p.lines.first { $0.line == l }?.color ?? "#888888")),
                     style: StrokeStyle(lineWidth: MT.stroke, lineCap: e.lines.count > 1 ? .butt : .round, lineJoin: .round))
        }
      }
    }
    .frame(width: MT.side, height: MT.side)
  }

  private func dots(_ layout: MLayout) -> some View {
    let p = payload
    return ZStack(alignment: .topLeading) {
      ForEach(p.stations.indices.filter { p.stations[$0].inside }, id: \.self) { i in
        let lines = layout.linesAt[i] ?? []
        let isTarget = i == 0
        let d = isTarget ? MT.target : (!layout.askLines && lines.count > 1) ? MT.interchange : MT.dot
        Circle().fill(Theme.background)
          .overlay {
            if isTarget || (!layout.askLines && lines.count > 1) {
              Circle().strokeBorder(Theme.ink, lineWidth: isTarget ? MT.targetRing : MT.ring)
            } else if layout.askLines {
              Circle().strokeBorder(Theme.secondaryInk, lineWidth: 2.5)
            } else {
              Circle().strokeBorder(Color(hex: p.lines.first { $0.line == lines.first }?.color ?? "#888888"), lineWidth: MT.ring)
            }
          }
          .frame(width: d, height: d)
          .position(MT.pt(p.stations[i].x, p.stations[i].y))
          // Lines card revealed: a dot on none of the drawn lines recedes, so no dot floats off a line.
          .opacity(layout.askLines && revealed && lines.isEmpty && !isTarget ? MT.offLineDot : 1)
      }
    }
    .frame(width: MT.side, height: MT.side)
  }
}

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"] != nil), .serialized)
struct MapDesign049 {
  static let dir = "json/"  // window-basemap.py output
  static let light = Look(theme: .light, scheme: .light, palette: .light)
  static let dark = Look(theme: .dark, scheme: .dark, palette: .dark)
  static let forest = Look(theme: .forest, scheme: .dark, palette: .forest)

  static func state(revealed: Bool) -> StudyFeature.State {
    let date = Date(timeIntervalSince1970: 1_767_225_600)
    let card = Card(id: UUID(uuidString: "00000000-0000-0000-0000-000000000491")!, front: " ", back: " ", due: date, createdAt: date, updatedAt: date)
    var s = StudyFeature.State()
    s.cards = IdentifiedArray(uniqueElements: [card])
    s.phase = .studying
    s.isRevealed = revealed
    return s
  }

  @Test func maps() throws {
    let all = [Self.light, Self.dark, Self.forest]
    let cases: [(String, String, [Look])] = [
      ("chatelet-station", "Châtelet", all), ("chatelet-lines", "Châtelet", all),
      ("birhakeim-station", "Bir-Hakeim", [Self.light]), ("republique-lines", "République", [Self.light]),
    ]
    var report = ""
    for (key, name, looks) in cases {
      let p = try JSONDecoder().decode(MPayload.self, from: Data(contentsOf: URL(fileURLWithPath: Self.dir + key + ".json")))
      let layout = MLayout(p)
      report += "\(key): labels \(layout.labels.map(\.text)); dropped \(layout.dropped); roundels \(layout.roundels.map(\.id))\n"
      for look in looks {
        for revealed in [false, true] {
          let view = StudyView(store: Store(initialState: Self.state(revealed: revealed)) { EmptyReducer() })
            .environment(\.studyCardOverride, AnyView(MMap(payload: p, name: name, revealed: revealed)))
            .environment(\._accessibilityReduceMotion, true)
          _ = try Screen(view, look, name: "m049-\(key)-\(revealed ? "revealed" : "front")")
        }
      }
    }
    let out = ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"]! + "/m049-layout.txt"
    try report.write(toFile: out, atomically: true, encoding: .utf8)
  }
}
