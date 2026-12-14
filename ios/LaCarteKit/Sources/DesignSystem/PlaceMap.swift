import APIClient
import SwiftUI
import UIKit

/// A place card's map (spec 051): the whole network as unnamed dots on its lines, to pan, pinch and tap. The 049 paper
/// map at network scale, with Maps' manners: strokes and dots constant in points while zooming (they step with
/// `Theme.Station.placeSize`), pinch at the fingers, momentum, rubber-banding. A tap sends the nearest station's name;
/// with an `answer` the map is revealed: framed on the answer and the pick, named, and frozen.
public struct PlaceMap: View {
  let map: NetworkMap
  /// The dot picked on the hidden card: it takes the solid mark, and the paper takes `placeTint`.
  let selected: String?
  /// A wrong pick, revealed.
  let pick: String?
  let answer: String?
  let hiddenPlaces: [String]
  let onTap: (String) -> Void
  @State private var viewport: Viewport
  @State private var cache = BaseCache()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  /// `zoom` and `center` set the view it starts from (the fitted view by default).
  public init(
    map: NetworkMap, selected: String? = nil, pick: String? = nil, answer: String? = nil, hiddenPlaces: [String] = [],
    zoom: CGFloat = 1, center: CGPoint = .zero, onTap: @escaping (String) -> Void = { _ in }
  ) {
    self.map = map
    self.selected = selected
    self.pick = pick
    self.answer = answer
    self.hiddenPlaces = hiddenPlaces
    self.onTap = onTap
    _viewport = State(initialValue: Viewport(size: .zero, zoom: zoom, center: center))
  }

  public var body: some View {
    let textSize = min(dynamicTypeSize, .xxxLarge)
    ZStack {
      Drawing(
        map: map, base: cache.paths(map), viewport: viewport, selected: index(selected), pick: index(pick),
        answer: index(answer), hiddenPlaces: hiddenPlaces,
        measure: .system(UIContentSizeCategory(textSize)), reduceMotion: reduceMotion
      )
      Gestures(viewport: $viewport, label: "Map of \(map.network)") { tap in
        if let index = viewport.station(at: tap, in: map.stations) { onTap(map.stations[index].name) }
      }
      .allowsHitTesting(answer == nil)
    }
    .onGeometryChange(for: CGSize.self, of: \.size) { size in
      viewport.size = size
      viewport = answer == nil ? viewport.clamped() : framed(viewport)
    }
    .onChange(of: answer) {
      withAnimation(reduceMotion ? nil : Theme.Motion.standard) { viewport = framed(viewport) }
    }
    .dynamicTypeSize(textSize)
  }

  private func index(_ name: String?) -> Int? {
    name.flatMap { name in map.stations.firstIndex { $0.name == name } }
  }

  private func framed(_ viewport: Viewport) -> Viewport {
    guard let answer = index(answer) else { return viewport }
    return viewport.framing(answer: map.stations[answer], pick: index(pick).map { map.stations[$0] })
  }
}

extension View {
  /// The place map's slot (spec 051 "Frame"): a hard, continuous rounded clip with a hairline on top, drawn around the
  /// map and around its loading and error states alike, so nothing jumps when the map arrives.
  public func placeMapFrame() -> some View {
    let shape = RoundedRectangle(cornerRadius: Theme.Station.placeFrameRadius, style: .continuous)
    return clipShape(shape).overlay { shape.strokeBorder(Theme.hairline, lineWidth: 1) }
  }
}

extension PlaceMap {
  /// Everything drawn, from one viewport: animatable, so the reveal framing moves the lines, dots and marks together.
  private struct Drawing: View, Animatable {
    let map: NetworkMap
    let base: BasePaths
    nonisolated var viewport: Viewport
    let selected: Int?
    let pick: Int?
    let answer: Int?
    let hiddenPlaces: [String]
    let measure: StationMap.Layout.Measure
    let reduceMotion: Bool

    /// `nonisolated`: `Animatable` isn't main-actor isolated, but `View` makes the struct `@MainActor`.
    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
      get { AnimatablePair(viewport.zoom, AnimatablePair(viewport.center.x, viewport.center.y)) }
      set {
        viewport.zoom = newValue.first
        viewport.center = CGPoint(x: newValue.second.first, y: newValue.second.second)
      }
    }

    /// The dots' fill, casings and halos: the card's paper, tinted while a dot is selected.
    private var paper: ThemeColor { selected == nil ? Theme.background : Theme.Station.placeTint }

    var body: some View {
      ZStack {
        Canvas { context, _ in
          drawBase(&context)
          drawLines(&context)
          drawDots(&context)
          drawPlaces(&context)
        }
        .accessibilityHidden(true)
        if let selected {
          selectedMark
            .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            .position(point(selected))
            .id(selected)
            .accessibilityElement()
            .accessibilityLabel("Selected station")
            .accessibilityIdentifier("study.place.selected")
        }
        if let answer {
          let labels = labelRects(answer: answer, pick: pick)
          Group {
            if let pick {
              label(map.stations[pick].name, color: Theme.secondaryInk, in: labels.pick)
              pickMark
                .position(point(pick))
                .accessibilityElement()
                .accessibilityLabel("Your pick: \(map.stations[pick].name)")
                .accessibilityIdentifier("study.place.pick")
            }
            label(map.stations[answer].name, color: Theme.ink, in: labels.answer)
            answerMark
              .position(point(answer))
              .accessibilityElement()
              .accessibilityLabel(map.stations[answer].name)
              .accessibilityIdentifier("study.place.answer")
          }
          .transition(.opacity)
        }
      }
      .animation(Theme.Motion.standard, value: selected)
      .animation(Theme.Motion.standard, value: answer)
    }

    private func point(_ index: Int) -> CGPoint {
      viewport.point(map.stations[index].x, map.stations[index].y)
    }

    private func size(_ range: ClosedRange<CGFloat>) -> CGFloat {
      Theme.Station.placeSize(range, zoom: viewport.zoom)
    }

    private func drawBase(_ context: inout GraphicsContext) {
      let scale = viewport.scale
      let transform = CGAffineTransform(
        a: scale, b: 0, c: 0, d: scale, tx: viewport.size.width / 2 - viewport.center.x * scale,
        ty: viewport.size.height / 2 - viewport.center.y * scale
      )
      let even = FillStyle(eoFill: true)
      for park in base.parks {
        context.fill(park.applying(transform), with: .style(Theme.Station.mapPark), style: even)
      }
      for water in base.water {
        context.fill(water.applying(transform), with: .style(Theme.Station.mapWater), style: even)
      }
      context.stroke(
        base.roads.applying(transform), with: .style(Theme.Station.mapRoadColor),
        style: StrokeStyle(lineWidth: size(Theme.Station.placeRoad), lineCap: .round, lineJoin: .round)
      )
    }

    /// Casings first, every edge in paper, then every line's stroke, one width apart on a shared edge (049's rule).
    private func drawLines(_ context: inout GraphicsContext) {
      let stroke = size(Theme.Station.placeStroke)
      let casing = size(Theme.Station.placeCasing)
      let colors = Dictionary(map.lines.map { ($0.line, $0.color) }, uniquingKeysWith: { first, _ in first })
      let tracks = map.edges.map { edge in
        let a = map.stations[edge.a], b = map.stations[edge.b]
        let flat = [a.x, a.y] + edge.points + [b.x, b.y]
        return stride(from: 0, to: flat.count - 1, by: 2).map { viewport.point(flat[$0], flat[$0 + 1]) }
      }
      for (edge, track) in zip(map.edges, tracks) {
        context.stroke(
          Path { $0.addLines(track) }, with: .style(paper),
          style: StrokeStyle(lineWidth: CGFloat(edge.lines.count) * stroke + 2 * casing, lineCap: .round, lineJoin: .round)
        )
      }
      for (edge, track) in zip(map.edges, tracks) {
        for (k, line) in edge.lines.enumerated() {
          let offset = (CGFloat(k) - CGFloat(edge.lines.count - 1) / 2) * stroke
          context.stroke(
            Path { $0.addLines(StationMap.Layout.offset(track, by: offset)) },
            with: .color(Color(hex: colors[line] ?? "#888888")),
            style: StrokeStyle(lineWidth: stroke, lineCap: edge.lines.count > 1 ? .butt : .round, lineJoin: .round)
          )
        }
      }
    }

    private func drawDots(_ context: inout GraphicsContext) {
      let diameter = size(Theme.Station.placeDot)
      let ring = size(Theme.Station.placeDotRing)
      for station in map.stations {
        let center = viewport.point(station.x, station.y)
        let rect = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
        context.fill(Path(ellipseIn: rect), with: .style(paper))
        context.stroke(
          Path(ellipseIn: rect.insetBy(dx: ring / 2, dy: ring / 2)), with: .style(Theme.secondaryInk), lineWidth: ring
        )
      }
    }

    /// Landmarks from `placeMinPlaceZoom`, in server order, each dropped if it would touch one already drawn.
    private func drawPlaces(_ context: inout GraphicsContext) {
      guard viewport.zoom >= Theme.Station.placeMinPlaceZoom else { return }
      let frame = CGRect(origin: .zero, size: viewport.size)
      var drawn: [CGRect] = []
      for place in map.base.places where !hiddenPlaces.contains(place.name) {
        let text = Text(place.name.uppercased()).font(Theme.Station.mapPlaceFont).kerning(Theme.Station.mapPlaceTracking)
        let ink = context.resolve(text.foregroundStyle(Theme.secondaryInk))
        let center = viewport.point(place.x, place.y)
        let size = ink.measure(in: CGSize(width: CGFloat.infinity, height: .infinity))
        let rect = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        guard frame.intersects(rect), !drawn.contains(where: { $0.intersects(rect) }) else { continue }
        drawn.append(rect)
        let halo = context.resolve(text.foregroundStyle(paper))
        for step in 0..<16 {
          let angle = Double(step) * .pi / 8
          let offset = CGPoint(x: Theme.Station.mapHalo * cos(angle), y: Theme.Station.mapHalo * sin(angle))
          context.draw(halo, at: CGPoint(x: center.x + offset.x, y: center.y + offset.y))
        }
        context.draw(ink, at: center)
      }
    }

    private var selectedMark: some View {
      ZStack {
        Circle().fill(paper)
          .frame(
            width: Theme.Station.placeSelected + 2 * Theme.Station.placeSelectedHalo,
            height: Theme.Station.placeSelected + 2 * Theme.Station.placeSelectedHalo
          )
        Circle().fill(Theme.ink).frame(width: Theme.Station.placeSelected, height: Theme.Station.placeSelected)
      }
    }

    /// The selected mark kept, receded, with a paper ×: never red, the rating is the user's judgement.
    private var pickMark: some View {
      let arm = Theme.Station.placePickCross / 2
      return ZStack {
        Circle().fill(paper)
          .frame(
            width: Theme.Station.placeSelected + 2 * Theme.Station.placeSelectedHalo,
            height: Theme.Station.placeSelected + 2 * Theme.Station.placeSelectedHalo
          )
        Circle().fill(Theme.recededInk).frame(width: Theme.Station.placeSelected, height: Theme.Station.placeSelected)
        Path { path in
          path.move(to: CGPoint(x: -arm, y: -arm))
          path.addLine(to: CGPoint(x: arm, y: arm))
          path.move(to: CGPoint(x: arm, y: -arm))
          path.addLine(to: CGPoint(x: -arm, y: arm))
        }
        .offsetBy(dx: arm, dy: arm)
        .stroke(paper, style: StrokeStyle(lineWidth: Theme.Station.placePickCrossWidth, lineCap: .round))
        .frame(width: Theme.Station.placePickCross, height: Theme.Station.placePickCross)
      }
    }

    /// 049's target: an `ink` ring on paper.
    private var answerMark: some View {
      Circle().fill(paper)
        .overlay { Circle().strokeBorder(Theme.ink, lineWidth: Theme.Station.mapTargetRing) }
        .frame(width: Theme.Station.mapTarget, height: Theme.Station.mapTarget)
    }

    private func label(_ name: String, color: ThemeColor, in rect: CGRect) -> some View {
      let text = Text(name).font(Theme.Station.mapLabelFont)
      return text
        .foregroundStyle(color)
        .lineLimit(1)
        .fixedSize()
        .background {
          ZStack {
            ForEach(0..<16, id: \.self) { step in
              let angle = Double(step) * .pi / 8
              text
                .foregroundStyle(paper)
                .lineLimit(1)
                .fixedSize()
                .offset(x: Theme.Station.mapHalo * cos(angle), y: Theme.Station.mapHalo * sin(angle))
            }
          }
        }
        .position(x: rect.midX, y: rect.midY)
        .accessibilityHidden(true)
    }

    /// The answer's name beside its dot: right, else left, else above, else below, the first inside the frame. The
    /// pick's on the side away from the answer first, clear of the answer's name.
    private func labelRects(answer: Int, pick: Int?) -> (answer: CGRect, pick: CGRect) {
      let frame = CGRect(origin: .zero, size: viewport.size).insetBy(dx: 2, dy: 2)
      func rect(_ index: Int, radius: CGFloat, leftFirst: Bool, avoiding: CGRect?) -> CGRect {
        let size = measure.label(map.stations[index].name)
        let center = point(index)
        let gap = radius + Theme.Station.mapLabelGap
        let right = CGRect(x: center.x + gap, y: center.y - size.height / 2, width: size.width, height: size.height)
        let left = right.offsetBy(dx: -2 * gap - size.width, dy: 0)
        let above = CGRect(
          x: center.x - size.width / 2, y: center.y - gap - size.height, width: size.width, height: size.height
        )
        let below = above.offsetBy(dx: 0, dy: 2 * gap + size.height)
        let sides = leftFirst ? [left, right, above, below] : [right, left, above, below]
        return sides.first { frame.contains($0) && !($0.intersects(avoiding ?? .null)) } ?? sides[0]
      }
      let answerRect = rect(
        answer, radius: Theme.Station.mapTarget / 2,
        leftFirst: pick.map { point($0).x > point(answer).x } ?? false, avoiding: nil
      )
      guard let pick else { return (answerRect, .null) }
      let pickRect = rect(
        pick, radius: Theme.Station.placeSelected / 2 + Theme.Station.placeSelectedHalo,
        leftFirst: point(pick).x < point(answer).x, avoiding: answerRect
      )
      return (answerRect, pickRect)
    }
  }

  /// The base layers in unit coordinates, built once per map: a frame only transforms them. One path per polygon, so
  /// two that overlap don't cut each other (even-odd).
  struct BasePaths {
    var water: [Path]
    var parks: [Path]
    var roads: Path

    init(_ base: TransitMap.Base) {
      func polygon(_ rings: [[Double]]) -> Path {
        Path { path in
          for ring in rings {
            path.addLines(Self.points(ring))
            path.closeSubpath()
          }
        }
      }
      water = base.water.map(polygon)
      parks = base.parks.map(polygon)
      roads = Path { path in
        for road in base.roads { path.addLines(Self.points(road)) }
      }
    }

    private static func points(_ flat: [Double]) -> [CGPoint] {
      stride(from: 0, to: flat.count - 1, by: 2).map { CGPoint(x: flat[$0], y: flat[$0 + 1]) }
    }
  }

  /// The last map's base paths: 1,700 shapes are too many to rebuild on every frame of a pan.
  @MainActor
  private final class BaseCache {
    private var last: (version: String, paths: BasePaths)?

    func paths(_ map: NetworkMap) -> BasePaths {
      if let last, last.version == map.version { return last.paths }
      let paths = BasePaths(map.base)
      last = (map.version, paths)
      return paths
    }
  }

  /// A scroll view's pinch, pan, momentum and rubber-banding, without its drawing: an empty content view zooms, and
  /// its zoom and offset come back as the viewport the `Drawing` draws, so strokes stay crisp and constant in width.
  /// The scroll view is the map's accessibility element (`study.place`) and reports the zoom as its value.
  private struct Gestures: UIViewRepresentable {
    @Binding var viewport: Viewport
    let label: String
    let onTap: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIScrollView {
      let scrollView = UIScrollView()
      scrollView.delegate = context.coordinator
      scrollView.minimumZoomScale = 1
      scrollView.maximumZoomScale = Theme.Station.placeMaxZoom
      scrollView.showsHorizontalScrollIndicator = false
      scrollView.showsVerticalScrollIndicator = false
      scrollView.contentInsetAdjustmentBehavior = .never
      scrollView.addSubview(context.coordinator.content)
      scrollView.addGestureRecognizer(
        UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
      )
      scrollView.isAccessibilityElement = true
      scrollView.accessibilityIdentifier = "study.place"
      return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
      context.coordinator.parent = self
      scrollView.accessibilityLabel = label
      scrollView.accessibilityValue = "Zoom \(Int((viewport.zoom * 100).rounded()))%"
      context.coordinator.apply(viewport, to: scrollView)
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate {
      var parent: Gestures
      let content = UIView()

      init(_ parent: Gestures) {
        self.parent = parent
      }

      func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

      func scrollViewDidScroll(_ scrollView: UIScrollView) { report(scrollView) }

      func scrollViewDidZoom(_ scrollView: UIScrollView) { report(scrollView) }

      /// Only the user's own pans and pinches (and their momentum and bounce) move the viewport; a layout pass that
      /// nudges the offset doesn't.
      private func report(_ scrollView: UIScrollView) {
        guard scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating || scrollView.isZooming
          || scrollView.isZoomBouncing
        else { return }
        let viewport = Self.viewport(of: scrollView, size: parent.viewport.size)
        if viewport != parent.viewport { parent.viewport = viewport }
      }

      @objc func tapped(_ recognizer: UITapGestureRecognizer) {
        guard let scrollView = recognizer.view as? UIScrollView else { return }
        let location = recognizer.location(in: scrollView)
        parent.onTap(CGPoint(x: location.x - scrollView.contentOffset.x, y: location.y - scrollView.contentOffset.y))
      }

      /// A viewport set from outside (the first layout, a framing) moves the scroll view to it, unless a finger or
      /// momentum is moving it.
      func apply(_ viewport: Viewport, to scrollView: UIScrollView) {
        guard viewport.size.width > 0, viewport.size.height > 0, !scrollView.isTracking, !scrollView.isDecelerating,
          !scrollView.isZooming, !scrollView.isZoomBouncing
        else { return }
        if content.bounds.size != viewport.size {
          scrollView.zoomScale = 1
          content.frame = CGRect(origin: .zero, size: viewport.size)
          scrollView.contentSize = viewport.size
        }
        let current = Self.viewport(of: scrollView, size: viewport.size)
        guard abs(current.zoom - viewport.zoom) > 0.001 || abs(current.center.x - viewport.center.x) > 0.0001
          || abs(current.center.y - viewport.center.y) > 0.0001
        else { return }
        scrollView.zoomScale = viewport.zoom
        let scale = viewport.scale
        scrollView.contentOffset = CGPoint(
          x: viewport.center.x * scale + viewport.size.width / 2 * (viewport.zoom - 1),
          y: viewport.center.y * scale + viewport.size.height / 2 * (viewport.zoom - 1)
        )
      }

      /// The scroll view's zoom and offset as a viewport: content offset `o` at zoom `z` shows unit point
      /// `(o + mid · (1 − z)) / scale` at the frame's middle; content smaller than the frame (a pinch rubber-banding
      /// below 1×) stays centred.
      static func viewport(of scrollView: UIScrollView, size: CGSize) -> Viewport {
        var viewport = Viewport(size: size, zoom: scrollView.zoomScale)
        let scale = viewport.scale
        let offset = scrollView.contentOffset
        func axis(_ offset: CGFloat, _ length: CGFloat) -> CGFloat {
          viewport.zoom < 1 ? 0 : (offset + length / 2 * (1 - viewport.zoom)) / scale
        }
        viewport.center = CGPoint(x: axis(offset.x, size.width), y: axis(offset.y, size.height))
        return viewport
      }
    }
  }
}

#Preview("Place map") {
  let map = NetworkMap.parisFixture
  let chatelet = CGPoint(x: -0.043, y: -0.1894)
  ScrollView {
    VStack(spacing: Theme.Spacing.l) {
      ForEach(
        [
          ("Fitted", PlaceMap(map: map)),
          ("Zoomed", PlaceMap(map: map, zoom: 6, center: chatelet)),
          ("Selected", PlaceMap(map: map, selected: "Châtelet", zoom: 6, center: chatelet)),
          ("Right", PlaceMap(map: map, answer: "Châtelet", zoom: 6, center: chatelet)),
          ("Wrong", PlaceMap(map: map, pick: "Les Halles", answer: "Châtelet", zoom: 6, center: chatelet)),
        ],
        id: \.0
      ) { title, placeMap in
        VStack(spacing: Theme.Spacing.s) {
          Text(title).font(.meta).foregroundStyle(Theme.secondaryInk)
          placeMap.frame(height: 420).placeMapFrame()
        }
      }
    }
    .padding(Theme.Spacing.m)
  }
  .background(Theme.background)
}
