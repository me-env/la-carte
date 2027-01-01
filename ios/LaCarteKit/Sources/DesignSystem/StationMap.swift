import APIClient
import SwiftUI
import UIKit

/// A map card's square (spec 049): our own drawing of the server's window, the base map (water, parks, streets), the
/// lines along their tracks, the station dots with the asked one ringed at the centre, the line roundels at the
/// window's edge, and the neighbours' and landmarks' labels. A `lines` ask draws no line until revealed. Everything is placed by one `Layout`, so revealing changes what is drawn, never where.
public struct StationMap: View {
  let map: TransitMap
  let revealed: Bool
  let side: CGFloat
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var cache = LayoutCache()
  @State private var cityCache = CityCache()

  /// `side` is the square's: its geometry scales, its labels, dots and strokes keep their size (spec 061 N14).
  public init(map: TransitMap, revealed: Bool, side: CGFloat = Theme.Station.maxWidth) {
    self.map = map
    self.revealed = revealed
    self.side = side
  }

  public var body: some View {
    let textSize = min(dynamicTypeSize, .xxxLarge)
    let layout = cache.layout(map, textSize: textSize, side: side)
    let showsLines = map.ask == .station || revealed
    ZStack(alignment: .topLeading) {
      ZStack {
        base(layout)
        strokes(layout).opacity(showsLines ? 1 : 0)
        markers(layout.markers)
        dots(layout.dots.filter(\.isOnLine))
        dots(layout.dots.filter { !$0.isOnLine })
          .opacity(map.ask == .lines && revealed ? Theme.Station.mapOffLineDot : 1)
      }
      .mask(Self.featherMask)
      drawn(layout.roundels, at: \.rect) { roundel in
        LineRoundel(line: roundel.line, size: Theme.Station.mapRoundel, font: Theme.Station.mapRoundelFont)
          .dynamicTypeSize(.large)
      }
      .opacity(showsLines ? 1 : 0)
      drawn(layout.labels, at: \.rect, label)
    }
    .frame(width: side, height: side)
    .animation(Theme.Motion.standard, value: revealed)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Self.accessibilityLabel(map, revealed: revealed))
    .accessibilityIdentifier("study.map")
    .dynamicTypeSize(textSize)
  }

  /// "Map around the hidden station. Lines 1, 4. Next to: Les Halles, Cité. Near: Notre-Dame": every labelled
  /// neighbour and place of the payload, drawn or dropped; a `lines` ask names its lines only once revealed.
  static func accessibilityLabel(_ map: TransitMap, revealed: Bool) -> String {
    let name = map.ask == .station && !revealed ? "the hidden station" : map.stations.first?.name ?? ""
    let lines = map.ask == .station || revealed ? map.stationLines.map(\.line) : []
    let neighbours = map.stations.dropFirst().compactMap(\.name)
    let places = map.base.places.map(\.name)
    return [
      "Map around \(name)",
      lines.isEmpty ? nil : "Lines \(lines.joined(separator: ", "))",
      neighbours.isEmpty ? nil : "Next to: \(neighbours.joined(separator: ", "))",
      places.isEmpty ? nil : "Near: \(places.joined(separator: ", "))",
    ]
    .compactMap(\.self).joined(separator: ". ")
  }

  /// Parks, roads, then flat water in the metro language (spec 057 N6), shaped once at the window's scale.
  private func base(_ layout: Layout) -> some View {
    let city = cityCache.base(map, unit: layout.unit)
    return Canvas { context, _ in
      let transform = CGAffineTransform(
        a: layout.unit, b: 0, c: 0, d: layout.unit, tx: layout.center.x, ty: layout.center.y
      )
      city.drawParks(in: &context, transform: transform)
      let road = StrokeStyle(lineWidth: Theme.Station.mapRoad, lineCap: .round, lineJoin: .round)
      for line in map.base.roads {
        context.stroke(Path { $0.addLines(layout.points(line)) }, with: .style(Theme.Station.mapRoadColor), style: road)
      }
      city.drawWater(in: &context, transform: transform)
    }
  }

  /// Casings first, every edge in `background`, then every line's stroke: a line always meets paper.
  private func strokes(_ layout: Layout) -> some View {
    Canvas { context, _ in
      for casing in layout.casings {
        context.stroke(
          Path { $0.addLines(casing.points) }, with: .style(Theme.background),
          style: StrokeStyle(lineWidth: casing.width, lineCap: .round, lineJoin: .round)
        )
      }
      for stroke in layout.strokes {
        context.stroke(
          Path { $0.addLines(stroke.points) }, with: .color(Color(hex: stroke.line.color)),
          style: StrokeStyle(lineWidth: Theme.Station.mapStroke, lineCap: stroke.isShared ? .butt : .round, lineJoin: .round)
        )
      }
    }
  }

  private func dots(_ dots: [Layout.Dot]) -> some View {
    Canvas { context, _ in
      for dot in dots {
        let rect = CGRect(
          x: dot.center.x - dot.diameter / 2, y: dot.center.y - dot.diameter / 2, width: dot.diameter, height: dot.diameter
        )
        context.fill(Path(ellipseIn: rect), with: .style(Theme.background))
        let (ring, width): (GraphicsContext.Shading, CGFloat) =
          switch dot.ring {
          case .target: (.style(Theme.ink), Theme.Station.mapTargetRing)
          case .interchange: (.style(Theme.ink), Theme.Station.mapRing)
          case .line(let line): (.color(Color(hex: line.color)), Theme.Station.mapRing)
          case .neutral: (.style(Theme.secondaryInk), Theme.Station.mapNeutralRing)
          }
        context.stroke(Path(ellipseIn: rect.insetBy(dx: width / 2, dy: width / 2)), with: ring, lineWidth: width)
      }
    }
  }

  /// The landmarks' markers (spec 066), as the place map draws them.
  private func markers(_ boxes: [CGRect]) -> some View {
    Canvas { context, _ in PlaceMarks.drawLandmarks(&context, boxes, paper: Theme.background) }
  }

  /// Draws each item's view centred on its rect, as pixels: a `Canvas` has no accessibility children, so the map's
  /// texts and their halo copies stay out of the tree (XCUITest still saw them under `accessibilityHidden`).
  private func drawn<Item, Content: View>(
    _ items: [Item], at rect: @escaping (Item) -> CGRect, @ViewBuilder _ content: @escaping (Item) -> Content
  ) -> some View {
    Canvas { context, _ in
      for index in items.indices {
        guard let symbol = context.resolveSymbol(id: index) else { continue }
        let rect = rect(items[index])
        context.draw(symbol, at: CGPoint(x: rect.midX, y: rect.midY))
      }
    } symbols: {
      ForEach(items.indices, id: \.self) { index in
        content(items[index]).tag(index)
      }
    }
  }

  private func label(_ label: Layout.Label) -> some View {
    let text = Text(label.text).font(label.isPlace ? Theme.Station.mapLandmarkFont : Theme.Station.mapLabelFont)
    return text
      .foregroundStyle(label.isPlace ? Theme.Station.mapLandmark : Theme.ink)
      .lineLimit(1)
      .fixedSize()
      .background { halo(text) }
  }

  /// A `background` halo for one line of text: the text drawn 16 times on a circle, to go under it.
  private func halo(_ text: Text) -> some View {
    ZStack {
      ForEach(0..<16, id: \.self) { step in
        let angle = Double(step) * .pi / 8
        text
          .foregroundStyle(Theme.background)
          .lineLimit(1)
          .fixedSize()
          .offset(x: Theme.Station.mapHalo * cos(angle), y: Theme.Station.mapHalo * sin(angle))
      }
    }
  }

  /// Fades its content to clear over the outer `mapFeather` of any frame, on every edge alike: clear (over its outer
  /// `mapFeatherLip`), 25 % halfway in, opaque (spec 049, 057 N7, N14, 061; the zoomable map card's drawing too, N3).
  static var featherMask: some View {
    GeometryReader { proxy in
      LinearGradient(stops: featherStops(proxy.size.width), startPoint: .leading, endPoint: .trailing)
        .mask(LinearGradient(stops: featherStops(proxy.size.height), startPoint: .top, endPoint: .bottom))
    }
  }

  private static func featherStops(_ length: CGFloat) -> [Gradient.Stop] {
    let band = min(Theme.Station.mapFeather / max(length, 1), 0.5)
    let lip = min(Theme.Station.mapFeatherLip / max(length, 1), band / 2)
    return [
      .init(color: .clear, location: 0), .init(color: .clear, location: lip),
      .init(color: .black.opacity(0.25), location: band / 2), .init(color: .black, location: band),
      .init(color: .black, location: 1 - band), .init(color: .black.opacity(0.25), location: 1 - band / 2),
      .init(color: .clear, location: 1 - lip), .init(color: .clear, location: 1),
    ]
  }
}

/// The last window's shaped water and parks: shaping on every body evaluation (a reveal re-evaluates it) would waste
/// the frame.
@MainActor
private final class CityCache {
  private var last: (base: TransitMap.Base, unit: CGFloat, city: CityBase)?

  /// The window's base at the square's scale, `unit` points per window unit.
  func base(_ map: TransitMap, unit: CGFloat) -> CityBase {
    if let last, last.base == map.base, last.unit == unit { return last.city }
    let city = CityBase(water: map.base.water, parks: map.base.parks, unitsPerPt: Double(1 / unit))
    last = (map.base, unit, city)
    return city
  }
}

/// The last layout a map was drawn with: placement samples every stroke against every slot, too slow to redo on each
/// body evaluation (a reveal re-evaluates it), and a reference so the view can fill it while drawing.
@MainActor
final class LayoutCache {
  private var last: (map: TransitMap, textSize: DynamicTypeSize, layout: StationMap.Layout)?

  func layout(_ map: TransitMap, textSize: DynamicTypeSize, side: CGFloat) -> StationMap.Layout {
    if let last, last.map == map, last.textSize == textSize, last.layout.side == side { return last.layout }
    let layout = StationMap.Layout(map, measure: .system(UIContentSizeCategory(textSize)), side: side)
    last = (map, textSize, layout)
    return layout
  }
}
