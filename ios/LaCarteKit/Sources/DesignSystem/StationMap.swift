import APIClient
import SwiftUI
import UIKit

/// A map card's square (spec 049): our own drawing of the server's window, the base map (water, parks, streets), the
/// lines along their tracks, the station dots with the asked one ringed at the centre, the line roundels at the
/// window's edge, the neighbours' and landmarks' labels, and the corner credit. A `lines` ask draws no line until
/// revealed. Everything is placed by one `Layout`, so revealing changes what is drawn, never where.
public struct StationMap: View {
  let map: TransitMap
  let revealed: Bool
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var cache = LayoutCache()

  public init(map: TransitMap, revealed: Bool) {
    self.map = map
    self.revealed = revealed
  }

  public var body: some View {
    let textSize = min(dynamicTypeSize, .xxxLarge)
    let layout = cache.layout(map, textSize: textSize)
    let showsLines = map.ask == .station || revealed
    ZStack(alignment: .topLeading) {
      ZStack(alignment: .topLeading) {
        base.mask(fade)
        strokes(layout).mask(fade).opacity(showsLines ? 1 : 0)
        dots(layout.dots.filter(\.isOnLine))
        dots(layout.dots.filter { !$0.isOnLine })
          .opacity(map.ask == .lines && revealed ? Theme.Station.mapOffLineDot : 1)
        drawn(layout.roundels, at: \.rect) { roundel in
          LineRoundel(line: roundel.line, size: Theme.Station.mapRoundel, font: Theme.Station.mapRoundelFont)
            .dynamicTypeSize(.large)
        }
        .opacity(showsLines ? 1 : 0)
        drawn(layout.labels, at: \.rect, label)
        drawn([layout.credit], at: \.self) { _ in halo(credit) }
      }
      .frame(width: Layout.side, height: Layout.side)
      .animation(Theme.Motion.standard, value: revealed)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Self.accessibilityLabel(map, revealed: revealed))
      .accessibilityIdentifier("study.map")
      credit
        .foregroundStyle(Theme.secondaryInk)
        .lineLimit(1)
        .fixedSize()
        .position(x: layout.credit.midX, y: layout.credit.midY)
        .accessibilityIdentifier("study.map.credit")
    }
    .frame(width: Layout.side, height: Layout.side)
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

  private var base: some View {
    Canvas { context, _ in
      for park in map.base.parks {
        context.fill(Self.polygon(park), with: .style(Theme.Station.mapPark), style: FillStyle(eoFill: true))
      }
      for water in map.base.water {
        context.fill(Self.polygon(water), with: .style(Theme.Station.mapWater), style: FillStyle(eoFill: true))
      }
      let road = StrokeStyle(lineWidth: Theme.Station.mapRoad, lineCap: .round, lineJoin: .round)
      for line in map.base.roads {
        context.stroke(Path { $0.addLines(Layout.points(line)) }, with: .style(Theme.Station.mapRoadColor), style: road)
      }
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

  private var credit: Text {
    Text(map.credit).font(.system(size: Theme.Station.mapCredit))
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
    let text =
      label.isPlace
      ? Text(label.text).font(Theme.Station.mapPlaceFont).kerning(Theme.Station.mapPlaceTracking)
      : Text(label.text).font(Theme.Station.mapLabelFont)
    return text
      .foregroundStyle(label.isPlace ? Theme.recededInk : Theme.ink)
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

  /// Fades its content to clear over the outer `mapFade` of the square.
  private var fade: some View {
    let band = Theme.Station.mapFade / Layout.side
    let stops: [Gradient.Stop] = [
      .init(color: .clear, location: 0), .init(color: .black, location: band),
      .init(color: .black, location: 1 - band), .init(color: .clear, location: 1),
    ]
    return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
      .mask(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
  }

  private static func polygon(_ rings: [[Double]]) -> Path {
    Path { path in
      for ring in rings {
        path.addLines(Layout.points(ring))
        path.closeSubpath()
      }
    }
  }
}

/// The last layout a map was drawn with: placement samples every stroke against every slot, too slow to redo on each
/// body evaluation (a reveal re-evaluates it), and a reference so the view can fill it while drawing.
@MainActor
private final class LayoutCache {
  private var last: (map: TransitMap, textSize: DynamicTypeSize, layout: StationMap.Layout)?

  func layout(_ map: TransitMap, textSize: DynamicTypeSize) -> StationMap.Layout {
    if let last, last.map == map, last.textSize == textSize { return last.layout }
    let layout = StationMap.Layout(map, measure: .system(UIContentSizeCategory(textSize)))
    last = (map, textSize, layout)
    return layout
  }
}
