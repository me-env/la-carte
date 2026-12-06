// Spec 049 design prototype (design-lead): reference only, not compiled into the app. It rendered
// docs/design/renders/049/ from ios/LaCarteKit/Tests/ScreenColorTests with a temporary StudyCardView hook
// (`studyCardOverride`, reverted after rendering).
import APIClient
import ComposableArchitecture
import DesignSystem
import Foundation
import SwiftUI
import Testing
import UIKit

@testable import StudyFeature

// MARK: - Payload (the server's `transit.map`, spec 049 draft)

struct MapPayload: Decodable {
  struct Station: Decodable { let name: String?; let x: Double; let y: Double; let inside: Bool }
  struct Edge: Decodable { let from: Int; let to: Int; let lines: [String] }
  struct Line: Decodable { let line: String; let color: String; let text_color: String }
  let stations: [Station]
  let target: Int
  let edges: [Edge]
  let lines: [Line]
}

// MARK: - Geometry (pure: what iOS and web would both unit-test)

enum M {
  static let side: CGFloat = 340          // the map square = Theme.Station.maxWidth
  static let margin: CGFloat = 20         // the fade band; the window -1...1 maps inside it
  static var unit: CGFloat { (side - 2 * margin) / 2 }
  static let stroke: CGFloat = 5
  static let dot: CGFloat = 12, ring: CGFloat = 3
  static let interchange: CGFloat = 14
  static let target: CGFloat = 26, targetRing: CGFloat = 4
  static let roundel: CGFloat = 20
  static let labelGap: CGFloat = 6
  static let labelMaxWidth: CGFloat = 120

  static func point(_ s: MapPayload.Station) -> CGPoint {
    CGPoint(x: side / 2 + s.x * unit, y: side / 2 + s.y * unit)
  }
}

struct Placed: Identifiable { let id: String; let text: String; let rect: CGRect; let align: TextAlignment; let isTarget: Bool; var halo = false }
struct PlacedRoundel: Identifiable { let id: String; let line: MapPayload.Line; let center: CGPoint }

struct MapLayout {
  let p: MapPayload
  var placed: [Placed] = []
  var roundels: [PlacedRoundel] = []
  var linesAt: [Int: [String]] = [:]

  init(_ p: MapPayload, labelFont: UIFont, targetFont: UIFont?, roundelFont: UIFont) {
    self.p = p
    for e in p.edges {
      for i in [e.from, e.to] { for l in e.lines where !(linesAt[i] ?? []).contains(l) { linesAt[i, default: []].append(l) } }
    }
    let frame = CGRect(x: 0, y: 0, width: M.side, height: M.side)
    var obstacles: [CGRect] = p.stations.indices.filter { p.stations[$0].inside }.map { i in
      let r = radius(i) + 2
      let c = M.point(p.stations[i])
      return CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
    }
    let segments: [(CGPoint, CGPoint)] = p.edges.map { (M.point(p.stations[$0.from]), M.point(p.stations[$0.to])) }
    let centre = M.point(p.stations[p.target])

    // Roundels: one per line, on its stroke where the stroke meets the window edge, edges clockwise from north;
    // taken: slide inward along the stroke (0, 12, 24, 36 pt), then the next crossing. A line that never meets the
    // edge: its edges' midpoints. Never on a dot, a label or another roundel.
    for line in p.lines {
      var cands: [(CGPoint, Double)] = []   // (point, clock angle of its crossing)
      var mids: [CGPoint] = []
      for e in p.edges where e.lines.contains(line.line) {
        let a = p.stations[e.from], b = p.stations[e.to]
        let dx = b.x - a.x, dy = b.y - a.y
        var t0 = 0.0, t1 = 1.0
        var ok = true
        for (pv, qv) in [(-dx, a.x + 1), (dx, 1 - a.x), (-dy, a.y + 1), (dy, 1 - a.y)] {
          if pv == 0 { if qv < 0 { ok = false } ; continue }
          let r = qv / pv
          if pv < 0 { t0 = max(t0, r) } else { t1 = min(t1, r) }
        }
        guard ok, t0 < t1 else { continue }
        let len = hypot(dx, dy) * Double(M.unit)
        let k = e.lines.firstIndex(of: line.line)!, n = e.lines.count
        let off = (Double(k) - Double(n - 1) / 2) * Double(M.stroke)
        let nx = -dy / hypot(dx, dy), ny = dx / hypot(dx, dy)
        func at(_ t: Double) -> CGPoint {
          CGPoint(x: M.side / 2 + (a.x + dx * t) * M.unit + nx * off, y: M.side / 2 + (a.y + dy * t) * M.unit + ny * off)
        }
        if t0 == 0 && t1 == 1 { mids.append(at(0.5)); continue }
        for (tb, dir) in [(t0, 1.0), (t1, -1.0)] where (dir > 0 ? tb > 0 : tb < 1) {
          for step in [0.0, -10, 12, 24, 36] {
            let t = tb + dir * step / len
            guard t >= t0 - 12 / len && t <= t1 + 12 / len else { break }
            cands.append((at(t), clock(at(tb))))
          }
        }
      }
      cands.sort { $0.1 < $1.1 }   // stable enough for a prototype: steps stay in order per crossing
      for c in cands.map(\.0) {
        let r = CGRect(x: c.x - M.roundel / 2 - 3, y: c.y - M.roundel / 2, width: M.roundel + 6, height: M.roundel).insetBy(dx: -4, dy: -4)
        if obstacles.contains(where: { $0.intersects(r) }) { continue }
        roundels.append(PlacedRoundel(id: line.line, line: line, center: c))
        obstacles.append(r.insetBy(dx: -4, dy: -4))
        break
      }
    }

    // Labels: the target first (variant "on map"), then direct neighbours nearest first.
    var order: [Int] = p.stations.indices.filter { $0 != p.target && p.stations[$0].name != nil && p.stations[$0].inside }
    order.sort { hypot(p.stations[$0].x, p.stations[$0].y) < hypot(p.stations[$1].x, p.stations[$1].y) }
    if targetFont != nil { order.insert(p.target, at: 0) }
    for i in order {
      let isTarget = i == p.target
      let font = isTarget ? targetFont! : labelFont
      let text = isTarget ? "?" : p.stations[i].name!.replacingOccurrences(of: "–", with: "–\u{200B}").replacingOccurrences(of: "-", with: "-\u{200B}")
      let c = M.point(p.stations[i])
      let rad = radius(i) + M.labelGap
      // Prefer pointing away from the target; the target prefers east.
      let away = isTarget ? 0 : atan2(c.y - centre.y, c.x - centre.x)
      let dirs = (0..<8).map { Double($0) * .pi / 4 }
        .sorted { angDist($0, away) < angDist($1, away) || (angDist($0, away) == angDist($1, away) && $0 < $1) }
      // Rule (tiers, first hit wins): a candidate never leaves the square or touches a dot, a roundel or another
      // label. Tier 1: facing away from the target (within 90 degrees of "away"), 1 line, clear of every stroke;
      // tier 2: same on 2 lines; tier 3: away, 1 line, crossing strokes (its halo keeps it legible); tier 4: any
      // direction, 1 then 2 lines, clear; tier 5: anything that fits. Within a tier, the preference order.
      var best: (CGRect, Int, TextAlignment)?
      var cands: [(rect: CGRect, align: TextAlignment, lines: Int, away: Bool, clear: Bool)] = []
      for lines in [1, 2] {
        let size = measure(text, font, lines: lines)
        for d in dirs {
          let (rect, align) = candidate(c, rad, d, size)
          // Its own dot is not an obstacle (the candidate already clears it by the gap).
          let own = M.point(p.stations[i])
          guard frame.contains(rect), !obstacles.contains(where: { $0.intersects(rect) && !$0.contains(own) }) else { continue }
          let crossings = segments.filter { intersects($0.0, $0.1, rect.insetBy(dx: -2, dy: -2)) }.count
          let mine = dist(own, rect)
          let owned = p.stations.indices.allSatisfy { j in j == i || !p.stations[j].inside || dist(M.point(p.stations[j]), rect) > mine + (j == p.target ? 12 : 4) }
          guard owned else { continue }
          cands.append((rect, align, lines, isTarget || angDist(d, away) <= .pi / 2 + 0.01, crossings == 0))
        }
      }
      let tiers: [(Bool?, Int?, Bool?)] = [(true, 1, true), (true, 2, true), (nil, 1, true), (nil, 2, true), (true, 1, false), (nil, nil, nil)]
      for (aw, ln, cl) in tiers {
        if let c = cands.first(where: { (aw == nil || $0.away == aw!) && (ln == nil || $0.lines == ln!) && (cl == nil || $0.clear == cl!) }) {
          best = (c.rect, c.clear ? 0 : 1, c.align); break
        }
      }
      if let b = best {
        placed.append(Placed(id: "\(i)", text: text, rect: b.0, align: b.2, isTarget: isTarget, halo: b.1 > 0))
        obstacles.append(b.0.insetBy(dx: -4, dy: -4))
      }
    }

  }

  func dist(_ q: CGPoint, _ r: CGRect) -> CGFloat {
    hypot(max(r.minX - q.x, 0, q.x - r.maxX), max(r.minY - q.y, 0, q.y - r.maxY))
  }

  func radius(_ i: Int) -> CGFloat {
    if i == p.target { return M.target / 2 }
    return (linesAt[i]?.count ?? 0) > 1 ? M.interchange / 2 : M.dot / 2
  }

  func clock(_ c: CGPoint) -> Double {
    var a = atan2(c.x - M.side / 2, -(c.y - M.side / 2))
    if a < 0 { a += 2 * .pi }
    return a
  }

  func angDist(_ a: Double, _ b: Double) -> Double {
    let d = abs(a - b).truncatingRemainder(dividingBy: 2 * .pi)
    return min(d, 2 * .pi - d)
  }

  func candidate(_ c: CGPoint, _ r: CGFloat, _ d: Double, _ s: CGSize) -> (CGRect, TextAlignment) {
    let dx = cos(d), dy = sin(d)
    let ax = c.x + r * dx, ay = c.y + r * dy
    let x = abs(dx) < 0.1 ? ax - s.width / 2 : (dx > 0 ? ax : ax - s.width)
    let y = abs(dy) < 0.1 ? ay - s.height / 2 : (dy > 0 ? ay : ay - s.height)
    let align: TextAlignment = abs(dx) < 0.1 ? .center : (dx > 0 ? .leading : .trailing)
    return (CGRect(x: x, y: y, width: s.width, height: s.height), align)
  }

  func measure(_ text: String, _ font: UIFont, lines: Int) -> CGSize {
    let one = (text as NSString).size(withAttributes: [.font: font])
    if lines == 1 { return CGSize(width: ceil(one.width), height: ceil(font.lineHeight)) }
    let w = min(M.labelMaxWidth, ceil(one.width / 1.7))
    let r = (text as NSString).boundingRect(with: CGSize(width: w, height: .infinity), options: .usesLineFragmentOrigin,
                                            attributes: [.font: font], context: nil)
    return CGSize(width: ceil(r.width), height: ceil(r.height))
  }

  func intersects(_ a: CGPoint, _ b: CGPoint, _ r: CGRect) -> Bool {
    // Sampled is enough for a prototype; the real rule is an exact segment / rect test.
    (0...24).contains { t in r.contains(CGPoint(x: a.x + (b.x - a.x) * Double(t) / 24, y: a.y + (b.y - a.y) * Double(t) / 24)) }
  }
}

// MARK: - The view

struct PMap: View {
  let payload: MapPayload
  let name: String
  let revealed: Bool
  var onMap = false
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let layout = MapLayout(payload,
                           labelFont: .preferredFont(forTextStyle: .subheadline),
                           targetFont: onMap ? UIFont.systemFont(ofSize: 34, weight: .medium) : nil,
                           roundelFont: .preferredFont(forTextStyle: .caption1))
    VStack(spacing: Theme.Spacing.l) {
      ZStack(alignment: .topLeading) {
        strokes.mask(fade)
        dots(layout)
        ForEach(layout.roundels) { r in
          LineRoundel(line: TransitLine(line: r.line.line, color: r.line.color, textColor: r.line.text_color),
                      size: M.roundel, font: .caption.weight(.semibold))
            .position(r.center)
        }
        ForEach(layout.placed) { l in
          Group {
            if l.isTarget {
              ZStack(alignment: .leading) {
                Text("?").font(.cardFace).foregroundStyle(Theme.ink).opacity(revealed ? 0 : 1)
                Text(name).font(.cardFaceSmall).foregroundStyle(Theme.ink).opacity(revealed ? 1 : 0).fixedSize()
              }
            } else {
              Text(l.text).font(.subheadline).foregroundStyle(Theme.recededInk)
                .multilineTextAlignment(l.align).lineLimit(2)
                .background {
                  // Halo: the label's own glyphs in the paper colour, 1.5 pt around (web: SVG paint-order stroke).
                  ZStack {
                    ForEach(0..<(l.halo ? 16 : 0), id: \.self) { k in
                      Text(l.text).font(.subheadline).foregroundStyle(Theme.background)
                        .multilineTextAlignment(l.align).lineLimit(2)
                        .offset(x: 2 * cos(Double(k) * .pi / 8), y: 2 * sin(Double(k) * .pi / 8))
                    }
                  }
                }
            }
          }
          .frame(width: l.rect.width, height: l.rect.height,
                 alignment: l.align == .leading ? .leading : l.align == .trailing ? .trailing : .center)
          .position(x: l.rect.midX, y: l.rect.midY)
        }
      }
      .frame(width: M.side, height: M.side)
      if !onMap {
        ZStack {
          Text("?").font(.cardFace).foregroundStyle(Theme.ink).opacity(revealed ? 0 : 1)
          Text(name).font(.cardFaceSmall).foregroundStyle(Theme.ink).opacity(revealed ? 1 : 0)
            .multilineTextAlignment(.center)
        }
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 40)
  }

  private var fade: some View {
    let f = M.margin / M.side
    let stops: [Gradient.Stop] = [.init(color: .clear, location: 0), .init(color: .black, location: f),
                                  .init(color: .black, location: 1 - f), .init(color: .clear, location: 1)]
    return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
      .mask(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
  }

  private var strokes: some View {
    Canvas { ctx, _ in
      let p = payload
      for e in p.edges {
        var a = M.point(p.stations[e.from]), b = M.point(p.stations[e.to])
        // An end outside the window runs on, along the chord, past the square: it only ever fades out at the edge.
        let ext = { (o: CGPoint, q: CGPoint) -> CGPoint in
          let l = hypot(q.x - o.x, q.y - o.y); return CGPoint(x: q.x + (q.x - o.x) / l * M.side, y: q.y + (q.y - o.y) / l * M.side)
        }
        if !p.stations[e.to].inside { b = ext(a, b) }
        if !p.stations[e.from].inside { a = ext(b, a) }
        let dx = b.x - a.x, dy = b.y - a.y, len = hypot(dx, dy)
        let nx = -dy / len, ny = dx / len
        for (k, l) in e.lines.enumerated() {
          let off = (CGFloat(k) - CGFloat(e.lines.count - 1) / 2) * M.stroke
          var path = Path()
          path.move(to: CGPoint(x: a.x + nx * off, y: a.y + ny * off))
          path.addLine(to: CGPoint(x: b.x + nx * off, y: b.y + ny * off))
          let color = p.lines.first { $0.line == l }?.color ?? "#888888"
          ctx.stroke(path, with: .color(Color(hex: color)),
                     style: StrokeStyle(lineWidth: M.stroke, lineCap: e.lines.count > 1 ? .butt : .round))
        }
      }
    }
    .frame(width: M.side, height: M.side)
  }

  private func dots(_ layout: MapLayout) -> some View {
    let p = payload
    return ZStack(alignment: .topLeading) {
      ForEach(p.stations.indices.filter { p.stations[$0].inside }, id: \.self) { i in
        let lines = layout.linesAt[i] ?? []
        let isTarget = i == p.target
        let d = isTarget ? M.target : lines.count > 1 ? M.interchange : M.dot
        let ring = isTarget ? M.targetRing : M.ring
        Circle().fill(Theme.background)
          .overlay {
            if isTarget || lines.count > 1 {
              Circle().strokeBorder(Theme.ink, lineWidth: ring)
            } else {
              Circle().strokeBorder(Color(hex: p.lines.first { $0.line == lines.first }?.color ?? "#888888"), lineWidth: ring)
            }
          }
          .frame(width: d, height: d)
          .position(M.point(p.stations[i]))
      }
    }
    .frame(width: M.side, height: M.side)
  }
}

// MARK: - Renders

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"] != nil), .serialized)
struct MapPrototype049 {
  static let dir = "/private/tmp/claude-501/s/349144280734/scratchpad/design-lead-048/"
  static let light = Look(theme: .light, scheme: .light, palette: .light)
  static let dark = Look(theme: .dark, scheme: .dark, palette: .dark)
  static let forest = Look(theme: .forest, scheme: .dark, palette: .forest)

  static func load(_ file: String) throws -> MapPayload {
    try JSONDecoder().decode(MapPayload.self, from: Data(contentsOf: URL(fileURLWithPath: dir + file)))
  }

  static func state(revealed: Bool) -> StudyFeature.State {
    let date = Date(timeIntervalSince1970: 1_767_225_600)
    let card = Card(id: UUID(uuidString: "00000000-0000-0000-0000-000000000490")!, front: " ", back: " ",
                    due: date, createdAt: date, updatedAt: date)
    var s = StudyFeature.State()
    s.cards = IdentifiedArray(uniqueElements: [card])
    s.phase = .studying
    s.isRevealed = revealed
    return s
  }

  func shot(_ content: some View, _ name: String, revealed: Bool, _ look: Look) throws {
    let view = StudyView(store: Store(initialState: Self.state(revealed: revealed)) { EmptyReducer() })
      .environment(\.studyCardOverride, AnyView(content))
      .environment(\._accessibilityReduceMotion, true)
    _ = try Screen(view, look, name: "t049-\(name)")
  }

  @Test func maps() throws {
    let all = [Self.light, Self.dark, Self.forest]
    let cases: [(String, String, String, [Look])] = [
      ("chatelet", "map-Chtelet.json", "Châtelet", all),
      ("ladefense", "map-LaDfense.json", "La Défense", all),
      ("lille", "map-GareLilleFlandres.json", "Gare Lille Flandres", all),
      ("saintpaul", "map-SaintPaul.json", "Saint-Paul", all),
      ("italie", "map-PlacedItalie.json", "Place d'Italie", all),
    ]
    for (key, file, name, looks) in cases {
      let p = try Self.load(file)
      for look in looks {
        for revealed in [false, true] {
          try shot(PMap(payload: p, name: name, revealed: revealed), "r2-\(key)-\(revealed ? "revealed" : "front")",
                   revealed: revealed, look)
        }
      }
    }
  }
}
