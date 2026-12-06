// Spec 049 revision mockup (architect, 2026-12-06): base map (OSM water, parks, major roads, curated landmarks),
// real track shapes, and the lines-map card. Reference only, not compiled into the app. Rendered from
// ios/LaCarteKit/Tests/ScreenColorTests with the temporary StudyCardView hook `studyCardOverride` (reverted).
// Payloads: tools/build.py in the architect scratch folder (the server's window rule, prototype).
import APIClient
import ComposableArchitecture
import Foundation
import SwiftUI
import Testing
import UIKit

@testable import DesignSystem
@testable import StudyFeature

struct BPayload: Decodable {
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

enum BM {
  static let side: CGFloat = 340, margin: CGFloat = 20
  static var unit: CGFloat { (side - 2 * margin) / 2 }
  static let stroke: CGFloat = 5, dot: CGFloat = 12, ring: CGFloat = 3, interchange: CGFloat = 14
  static let target: CGFloat = 26, targetRing: CGFloat = 4, roundel: CGFloat = 20, labelGap: CGFloat = 6
  static let labelMaxWidth: CGFloat = 120
  static func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: side / 2 + x * unit, y: side / 2 + y * unit) }
  static let water = ThemeColor(light: 0xCFE0EA, dark: 0x22313C, forest: 0x153036)
  static let park = ThemeColor(light: 0xDFE9D2, dark: 0x222C20, forest: 0x183020)
  static let road = ThemeColor(light: 0xE4E4DD, dark: 0x2E2E2E, forest: 0x1E2E24)
}

/// Every edge as a polyline in points: a, the track's points, b; an `inside: false` end runs on past the square.
func polyline(_ p: BPayload, _ e: BPayload.Edge) -> [CGPoint] {
  var pts = [BM.pt(p.stations[e.a].x, p.stations[e.a].y)]
  for i in stride(from: 0, to: e.points.count, by: 2) { pts.append(BM.pt(e.points[i], e.points[i + 1])) }
  pts.append(BM.pt(p.stations[e.b].x, p.stations[e.b].y))
  func ext(_ o: CGPoint, _ q: CGPoint) -> CGPoint {
    let l = max(hypot(q.x - o.x, q.y - o.y), 0.001)
    return CGPoint(x: q.x + (q.x - o.x) / l * BM.side, y: q.y + (q.y - o.y) / l * BM.side)
  }
  if !p.stations[e.b].inside { pts.append(ext(pts[pts.count - 2], pts[pts.count - 1])) }
  if !p.stations[e.a].inside { pts.insert(ext(pts[1], pts[0]), at: 0) }
  return pts
}

/// Offsets a polyline sideways (parallel strokes of a shared edge).
func offsetLine(_ pts: [CGPoint], _ d: CGFloat) -> [CGPoint] {
  guard d != 0 else { return pts }
  return pts.indices.map { i in
    let a = pts[max(i - 1, 0)], b = pts[min(i + 1, pts.count - 1)]
    let l = max(hypot(b.x - a.x, b.y - a.y), 0.001)
    return CGPoint(x: pts[i].x - (b.y - a.y) / l * d, y: pts[i].y + (b.x - a.x) / l * d)
  }
}

struct BPlaced: Identifiable { let id: String; let text: String; let rect: CGRect; let align: TextAlignment; var halo = false; var landmark = false }
struct BRoundel: Identifiable { let id: String; let line: BPayload.Line; let center: CGPoint }

struct BLayout {
  let p: BPayload
  var placed: [BPlaced] = []
  var roundels: [BRoundel] = []
  var linesAt: [Int: [String]] = [:]
  var askLines: Bool { p.ask == "lines" }

  init(_ p: BPayload) {
    self.p = p
    for e in p.edges { for i in [e.a, e.b] { for l in e.lines where !(linesAt[i] ?? []).contains(l) { linesAt[i, default: []].append(l) } } }
    let frame = CGRect(x: 0, y: 0, width: BM.side, height: BM.side)
    let labelFont = UIFont.preferredFont(forTextStyle: .subheadline)
    let landmarkFont = UIFont.italicSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize)
    var obstacles: [CGRect] = p.stations.indices.filter { p.stations[$0].inside }.map { i in
      let r = radius(i) + 2, c = BM.pt(p.stations[i].x, p.stations[i].y)
      return CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
    }
    var segments: [(CGPoint, CGPoint)] = []
    for e in p.edges { let pl = polyline(p, e); for k in 1..<pl.count { segments.append((pl[k - 1], pl[k])) } }
    let win = CGRect(x: BM.margin, y: BM.margin, width: BM.side - 2 * BM.margin, height: BM.side - 2 * BM.margin)

    // Roundels: where a line's stroke first crosses the window edge, clockwise from north; slide inward if taken.
    for line in p.lines {
      var cands: [(CGPoint, Double)] = []
      for e in p.edges where e.lines.contains(line.line) {
        let k = e.lines.firstIndex(of: line.line)!, n = e.lines.count
        let pl = offsetLine(polyline(p, e), (CGFloat(k) - CGFloat(n - 1) / 2) * BM.stroke)
        for s in 1..<pl.count {
          let a = pl[s - 1], b = pl[s]
          let ain = win.contains(a), bin = win.contains(b)
          guard ain != bin else { continue }
          var lo: CGFloat = 0, hi: CGFloat = 1
          for _ in 0..<30 {
            let m = (lo + hi) / 2, q = CGPoint(x: a.x + (b.x - a.x) * m, y: a.y + (b.y - a.y) * m)
            if win.contains(q) == ain { lo = m } else { hi = m }
          }
          let cross = CGPoint(x: a.x + (b.x - a.x) * lo, y: a.y + (b.y - a.y) * lo)
          let len = hypot(b.x - a.x, b.y - a.y), ux = (ain ? a.x - b.x : b.x - a.x) / len, uy = (ain ? a.y - b.y : b.y - a.y) / len
          for step in [0.0, -10, 12, 24, 36] { cands.append((CGPoint(x: cross.x + ux * step, y: cross.y + uy * step), clock(cross))) }
        }
      }
      cands.sort { $0.1 < $1.1 }
      for c in cands.map(\.0) {
        let r = CGRect(x: c.x - BM.roundel / 2 - 3, y: c.y - BM.roundel / 2, width: BM.roundel + 6, height: BM.roundel).insetBy(dx: -4, dy: -4)
        if obstacles.contains(where: { $0.intersects(r) }) || !frame.contains(r.insetBy(dx: 4, dy: 4)) { continue }
        roundels.append(BRoundel(id: line.line, line: line, center: c))
        obstacles.append(r.insetBy(dx: -4, dy: -4))
        break
      }
    }

    // Neighbour labels (server-named stations), nearest first, tiers as in the design notes.
    let centre = BM.pt(0, 0)
    var order = p.stations.indices.filter { $0 != 0 && p.stations[$0].name != nil && p.stations[$0].inside }
    order.sort { hypot(p.stations[$0].x, p.stations[$0].y) < hypot(p.stations[$1].x, p.stations[$1].y) }
    for i in order {
      let text = p.stations[i].name!.replacingOccurrences(of: "–", with: "\u{2060}–\u{200B}").replacingOccurrences(of: "-", with: "\u{2060}-\u{200B}")
      let c = BM.pt(p.stations[i].x, p.stations[i].y), rad = radius(i) + BM.labelGap
      let away = atan2(c.y - centre.y, c.x - centre.x)
      let dirs = (0..<8).map { Double($0) * .pi / 4 }.sorted { angDist($0, away) < angDist($1, away) }
      var cands: [(rect: CGRect, align: TextAlignment, lines: Int, away: Bool, clear: Bool)] = []
      for lines in [1, 2] {
        let size = measure(text, labelFont, lines: lines)
        for d in dirs {
          let (rect, align) = candidate(c, rad, d, size)
          guard frame.contains(rect), !obstacles.contains(where: { $0.intersects(rect) && !$0.contains(c) }) else { continue }
          let crossings = askLines ? 0 : segments.filter { intersects($0.0, $0.1, rect.insetBy(dx: -2, dy: -2)) }.count
          let mine = dist(c, rect)
          let owned = p.stations.indices.allSatisfy { j in j == i || !p.stations[j].inside || dist(BM.pt(p.stations[j].x, p.stations[j].y), rect) > mine + (j == 0 ? 12 : 4) }
          guard owned else { continue }
          cands.append((rect, align, lines, angDist(d, away) <= .pi / 2 + 0.01, crossings == 0))
        }
      }
      let tiers: [(Bool?, Int?, Bool?)] = [(true, 1, true), (true, 2, true), (nil, 1, true), (nil, 2, true), (true, 1, false), (nil, nil, nil)]
      for (aw, ln, cl) in tiers {
        if let b = cands.first(where: { (aw == nil || $0.away == aw!) && (ln == nil || $0.lines == ln!) && (cl == nil || $0.clear == cl!) }) {
          placed.append(BPlaced(id: "s\(i)", text: text, rect: b.rect, align: b.align, halo: !b.clear))
          obstacles.append(b.rect.insetBy(dx: -4, dy: -4))
          break
        }
      }
    }
    // Landmarks last: centred on their point, else just above / below; skipped when nothing is free.
    for pl in p.base.places {
      let c = BM.pt(pl.x, pl.y), size = measure(pl.name, landmarkFont, lines: 1)
      for (dx, dy) in [(0.0, 0.0), (0, -14), (0, 14), (-30, 0), (30, 0), (0, -26), (0, 26), (-30, -14), (30, 14), (-30, 14), (30, -14)] {
        let rect = CGRect(x: c.x + dx - size.width / 2, y: c.y + dy - size.height / 2, width: size.width, height: size.height)
        guard frame.contains(rect), !obstacles.contains(where: { $0.intersects(rect.insetBy(dx: -2, dy: -2)) }) else { continue }
        placed.append(BPlaced(id: "l\(pl.name)", text: pl.name, rect: rect, align: .center, halo: true, landmark: true))
        obstacles.append(rect.insetBy(dx: -4, dy: -4))
        break
      }
    }
  }

  func radius(_ i: Int) -> CGFloat {
    if i == 0 { return BM.target / 2 }
    if askLines { return BM.dot / 2 }
    return (linesAt[i]?.count ?? 0) > 1 ? BM.interchange / 2 : BM.dot / 2
  }
  func dist(_ q: CGPoint, _ r: CGRect) -> CGFloat { hypot(max(r.minX - q.x, 0, q.x - r.maxX), max(r.minY - q.y, 0, q.y - r.maxY)) }
  func clock(_ c: CGPoint) -> Double { var a = atan2(c.x - BM.side / 2, -(c.y - BM.side / 2)); if a < 0 { a += 2 * .pi }; return a }
  func angDist(_ a: Double, _ b: Double) -> Double { let d = abs(a - b).truncatingRemainder(dividingBy: 2 * .pi); return min(d, 2 * .pi - d) }
  func candidate(_ c: CGPoint, _ r: CGFloat, _ d: Double, _ s: CGSize) -> (CGRect, TextAlignment) {
    let dx = cos(d), dy = sin(d), ax = c.x + r * dx, ay = c.y + r * dy
    let x = abs(dx) < 0.1 ? ax - s.width / 2 : (dx > 0 ? ax : ax - s.width)
    let y = abs(dy) < 0.1 ? ay - s.height / 2 : (dy > 0 ? ay : ay - s.height)
    return (CGRect(x: x, y: y, width: s.width, height: s.height), abs(dx) < 0.1 ? .center : (dx > 0 ? .leading : .trailing))
  }
  func measure(_ text: String, _ font: UIFont, lines: Int) -> CGSize {
    let one = (text as NSString).size(withAttributes: [.font: font])
    if lines == 1 { return CGSize(width: ceil(one.width), height: ceil(font.lineHeight)) }
    let w = min(BM.labelMaxWidth, ceil(one.width / 1.7))
    let r = (text as NSString).boundingRect(with: CGSize(width: w, height: .infinity), options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil)
    return CGSize(width: ceil(r.width), height: ceil(r.height))
  }
  func intersects(_ a: CGPoint, _ b: CGPoint, _ r: CGRect) -> Bool {
    (0...24).contains { t in r.contains(CGPoint(x: a.x + (b.x - a.x) * Double(t) / 24, y: a.y + (b.y - a.y) * Double(t) / 24)) }
  }
}

struct BMap: View {
  let payload: BPayload
  let name: String
  let revealed: Bool
  var body: some View {
    let layout = BLayout(payload)
    let askLines = payload.ask == "lines"
    VStack(spacing: Theme.Spacing.l) {
      ZStack(alignment: .topLeading) {
        base.mask(fade)
        strokes.mask(fade).opacity(askLines && !revealed ? 0 : 1)
        dots(layout)
        ForEach(layout.roundels) { r in
          LineRoundel(line: TransitLine(line: r.line.line, color: r.line.color, textColor: r.line.text_color), size: BM.roundel, font: .caption.weight(.semibold))
            .position(r.center)
        }
        .opacity(askLines && !revealed ? 0 : 1)
        ForEach(layout.placed) { l in
          label(l)
            .frame(width: l.rect.width, height: l.rect.height, alignment: l.align == .leading ? .leading : l.align == .trailing ? .trailing : .center)
            .position(x: l.rect.midX, y: l.rect.midY)
        }
        // The short credit (ODbL 4.3 / OSMF): always visible, bottom-trailing corner, inside the fade band.
        Text("© OpenStreetMap · IDFM").font(.system(size: 9)).foregroundStyle(Theme.secondaryInk)
          .frame(width: BM.side - 4, height: BM.side - 2, alignment: .bottomTrailing)
      }
      .frame(width: BM.side, height: BM.side)
      if askLines {
        VStack(spacing: Theme.Station.linesGap) {
          Text(name).font(.cardFace).foregroundStyle(revealed ? Theme.recededInk : Theme.ink).multilineTextAlignment(.center)
          TransitLinesRow(lines: payload.serving.map { s in
            let l = payload.lines.first { $0.line == s }
            return TransitLine(line: s, color: l?.color ?? "#888888", textColor: l?.text_color ?? "#FFFFFF")
          }, revealed: revealed, roundelIdentifier: "x").frame(maxWidth: BM.side)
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

  @ViewBuilder private func label(_ l: BPlaced) -> some View {
    let font: Font = l.landmark ? .caption.italic() : .subheadline
    let color: ThemeColor = l.landmark ? Theme.secondaryInk : Theme.recededInk
    Text(l.text).font(font).foregroundStyle(color).multilineTextAlignment(l.align).lineLimit(2)
      .background {
        ZStack {
          ForEach(0..<(l.halo ? 16 : 0), id: \.self) { k in
            Text(l.text).font(font).foregroundStyle(Theme.background).multilineTextAlignment(l.align).lineLimit(2)
              .offset(x: 2 * cos(Double(k) * .pi / 8), y: 2 * sin(Double(k) * .pi / 8))
          }
        }
      }
  }

  private var fade: some View {
    let f = BM.margin / BM.side
    let stops: [Gradient.Stop] = [.init(color: .clear, location: 0), .init(color: .black, location: f), .init(color: .black, location: 1 - f), .init(color: .clear, location: 1)]
    return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing).mask(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
  }

  private func path(_ flat: [Double], closed: Bool) -> Path {
    var p = Path()
    for i in stride(from: 0, to: flat.count, by: 2) {
      let q = BM.pt(flat[i], flat[i + 1])
      if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
    }
    if closed { p.closeSubpath() }
    return p
  }

  private var base: some View {
    ZStack {
      ForEach(payload.base.parks.indices, id: \.self) { i in
        payload.base.parks[i].reduce(Path()) { acc, r in var a = acc; a.addPath(path(r, closed: true)); return a }
          .fill(BM.park, style: FillStyle(eoFill: true))
      }
      ForEach(payload.base.water.indices, id: \.self) { i in
        payload.base.water[i].reduce(Path()) { acc, r in var a = acc; a.addPath(path(r, closed: true)); return a }
          .fill(BM.water, style: FillStyle(eoFill: true))
      }
      ForEach(payload.base.roads.indices, id: \.self) { i in
        path(payload.base.roads[i], closed: false).stroke(BM.road, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
      }
    }
    .frame(width: BM.side, height: BM.side)
  }

  private var strokes: some View {
    Canvas { ctx, _ in
      let p = payload
      for e in p.edges {
        let pl = polyline(p, e)
        for (k, l) in e.lines.enumerated() {
          let o = offsetLine(pl, (CGFloat(k) - CGFloat(e.lines.count - 1) / 2) * BM.stroke)
          var path = Path(); path.addLines(o)
          ctx.stroke(path, with: .color(Color(hex: p.lines.first { $0.line == l }?.color ?? "#888888")),
                     style: StrokeStyle(lineWidth: BM.stroke, lineCap: e.lines.count > 1 ? .butt : .round, lineJoin: .round))
        }
      }
    }
    .frame(width: BM.side, height: BM.side)
  }

  private func dots(_ layout: BLayout) -> some View {
    let p = payload
    return ZStack(alignment: .topLeading) {
      ForEach(p.stations.indices.filter { p.stations[$0].inside }, id: \.self) { i in
        let lines = layout.linesAt[i] ?? []
        let isTarget = i == 0
        let d = isTarget ? BM.target : (!layout.askLines && lines.count > 1) ? BM.interchange : BM.dot
        Circle().fill(Theme.background)
          .overlay {
            if isTarget || (!layout.askLines && lines.count > 1) {
              Circle().strokeBorder(Theme.ink, lineWidth: isTarget ? BM.targetRing : BM.ring)
            } else if layout.askLines {
              Circle().strokeBorder(Theme.secondaryInk, lineWidth: 2.5)
            } else {
              Circle().strokeBorder(Color(hex: p.lines.first { $0.line == lines.first }?.color ?? "#888888"), lineWidth: BM.ring)
            }
          }
          .frame(width: d, height: d)
          .position(BM.pt(p.stations[i].x, p.stations[i].y))
      }
    }
    .frame(width: BM.side, height: BM.side)
  }
}

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"] != nil), .serialized)
struct MapPrototype049b {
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
    for (key, name, looks) in cases {
      let p = try JSONDecoder().decode(BPayload.self, from: Data(contentsOf: URL(fileURLWithPath: Self.dir + key + ".json")))
      for look in looks {
        for revealed in [false, true] {
          let view = StudyView(store: Store(initialState: Self.state(revealed: revealed)) { EmptyReducer() })
            .environment(\.studyCardOverride, AnyView(BMap(payload: p, name: name, revealed: revealed)))
            .environment(\._accessibilityReduceMotion, true)
          _ = try Screen(view, look, name: "b049-\(key)-\(revealed ? "revealed" : "front")")
        }
      }
    }
  }
}
