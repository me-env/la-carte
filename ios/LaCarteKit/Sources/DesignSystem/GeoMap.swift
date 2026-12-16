import APIClient
import SwiftUI
import UIKit

/// A location card's map (spec 056): France, Paris or the world with no text on it, to pan, pinch and, on a place
/// card, pin. 051's place map manners (constant strokes along `placeSize`, the scroll view's gestures, the pin, its
/// tint and the reveal framing) on the server's area map; names appear only once revealed.
public struct GeoMap: View {
  let map: AreaMap
  let start: GeoStart
  /// The place, in the map's units: ringed on a name card, and on any card once revealed.
  let target: CGPoint
  /// The user's pin: the solid mark while hidden, the receded pick once revealed (nil when it was right).
  let pin: CGPoint?
  /// The place's name, once revealed: the map frames the answer, names it and freezes.
  let answer: String?
  /// A name card's marker: the target ring while hidden.
  let showsMarker: Bool
  /// A hidden place card's tap away from the pin, in units; nil = taps do nothing (a name card).
  let onTap: ((CGPoint) -> Void)?
  /// A tap within `hitRadius` of the pin.
  let onPinTap: () -> Void
  @State private var viewport = PlaceMap.Viewport(size: .zero)
  @State private var cache = PathCache()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  public init(
    map: AreaMap, start: GeoStart, target: CGPoint, pin: CGPoint? = nil, answer: String? = nil,
    showsMarker: Bool = false, onTap: ((CGPoint) -> Void)? = nil, onPinTap: @escaping () -> Void = {}
  ) {
    self.map = map
    self.start = start
    self.target = target
    self.pin = pin
    self.answer = answer
    self.showsMarker = showsMarker
    self.onTap = onTap
    self.onPinTap = onPinTap
  }

  public var body: some View {
    let textSize = min(dynamicTypeSize, .xxxLarge)
    ZStack {
      Drawing(
        map: map, paths: cache.paths(map), viewport: viewport, target: target, pin: pin, answer: answer,
        showsMarker: showsMarker, highContrast: contrast == .increased,
        measure: .system(UIContentSizeCategory(textSize)), reduceMotion: reduceMotion
      )
      PlaceMap.Gestures(viewport: $viewport, label: Self.label(map), identifier: "study.geo") { tap in
        guard let onTap else { return }
        if let pin, GeoMath.isOnPin(tap, pin: pin, viewport: viewport) {
          onPinTap()
        } else {
          onTap(viewport.unit(tap))
        }
      }
      .allowsHitTesting(answer == nil)
    }
    .onGeometryChange(for: CGSize.self, of: \.size) { size in
      let isFirst = viewport.size == .zero
      viewport.size = size
      if isFirst { viewport = GeoMath.startViewport(start, map: map, size: size) }
      viewport = answer == nil ? viewport.clamped() : framed(viewport)
    }
    .onChange(of: answer) {
      withAnimation(reduceMotion ? nil : Theme.Motion.standard) { viewport = framed(viewport) }
    }
    .dynamicTypeSize(textSize)
  }

  /// The map's accessibility label: what it shows, never the answer.
  static func label(_ map: AreaMap) -> String {
    map.id == "world" ? "World map" : "Map of \(map.name)"
  }

  /// Decision 9: the answer and the pick framed, or the answer alone (right, or no pin).
  private func framed(_ viewport: PlaceMap.Viewport) -> PlaceMap.Viewport {
    guard answer != nil else { return viewport }
    return GeoMath.revealFraming(viewport, start: start, answer: target, pick: pin)
  }
}

extension View {
  /// 054's borderless map slot: the edges of `axes` fade into the card over `placeFeather` (both: the corners round),
  /// so the map reads as more map past its edge. Loading and error states sit in the same slot.
  public func placeMapFeather(_ axes: Axis.Set = [.horizontal, .vertical]) -> some View {
    clipped().mask {
      GeometryReader { proxy in
        let size = proxy.size
        let band = (
          x: axes.contains(.horizontal) ? Theme.Station.placeFeather / max(size.width, 1) : 0,
          y: axes.contains(.vertical) ? Theme.Station.placeFeather / max(size.height, 1) : 0
        )
        Self.feather(band.x, startPoint: .leading, endPoint: .trailing)
          .mask(Self.feather(band.y, startPoint: .top, endPoint: .bottom))
      }
    }
  }

  /// Opaque in the middle, fading to clear over `band` (a fraction of the length) at both ends: 0 → 0.35 → 0.8 → 1.
  private static func feather(_ band: CGFloat, startPoint: UnitPoint, endPoint: UnitPoint) -> LinearGradient {
    let ramp: [(CGFloat, Double)] = [(0, 0), (1.0 / 3, 0.35), (2.0 / 3, 0.8), (1, 1)]
    let stops =
      ramp.map { Gradient.Stop(color: .black.opacity($0.1), location: $0.0 * band) }
      + ramp.reversed().map { Gradient.Stop(color: .black.opacity($0.1), location: 1 - $0.0 * band) }
    return LinearGradient(stops: stops, startPoint: startPoint, endPoint: endPoint)
  }
}

extension GeoMap {
  /// Everything drawn, from one viewport: animatable, so the reveal framing moves the map and its marks together.
  private struct Drawing: View, Animatable {
    let map: AreaMap
    let paths: Paths
    nonisolated var viewport: PlaceMap.Viewport
    let target: CGPoint
    let pin: CGPoint?
    let answer: String?
    let showsMarker: Bool
    let highContrast: Bool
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

    /// The land, casings and halos: the card's paper, tinted while a pin waits for its confirming tap.
    private var paper: ThemeColor { pin != nil && answer == nil ? Theme.Station.placeTint : Theme.background }
    private var marks: PlaceMarks { PlaceMarks(paper: paper) }

    var body: some View {
      ZStack {
        Canvas { context, size in
          drawBase(&context, size: size)
          drawTracks(&context)
        }
        .accessibilityHidden(true)
        if let pin, answer == nil {
          marks.selected
            .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            .position(point(pin))
            .id("\(pin.x),\(pin.y)")
            .accessibilityElement()
            .accessibilityLabel("Your pin")
            .accessibilityIdentifier("study.geo.pin")
        }
        if let answer {
          Group {
            if let pin {
              marks.pick
                .position(point(pin))
                .accessibilityElement()
                .accessibilityLabel("Your pin")
                .accessibilityIdentifier("study.geo.pick")
            }
            PlaceMarks.drawn(at: nameBox(answer)) { marks.name(answer, color: Theme.ink) }
          }
          .transition(.opacity)
        }
        if showsMarker || answer != nil {
          marks.target
            .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            .position(point(target))
            .accessibilityElement()
            .accessibilityLabel(answer ?? "Marked place")
            .accessibilityIdentifier(answer == nil ? "study.geo.marker" : "study.geo.answer")
        }
      }
      .animation(Theme.Motion.standard, value: pin)
      .animation(Theme.Motion.standard, value: answer)
    }

    private func point(_ unit: CGPoint) -> CGPoint {
      viewport.point(unit.x, unit.y)
    }

    private func size(_ range: ClosedRange<CGFloat>) -> CGFloat {
      Theme.Station.placeSize(range, zoom: viewport.zoom, maxZoom: map.maxZoom)
    }

    /// Sea, land, lakes, parks, roads, rivers, borders (the design notes' order). A map with land is an island in the
    /// sea; Paris (no land) is 051's base on the paper.
    private func drawBase(_ context: inout GraphicsContext, size frame: CGSize) {
      let scale = viewport.scale
      let transform = CGAffineTransform(
        a: scale, b: 0, c: 0, d: scale, tx: viewport.size.width / 2 - viewport.center.x * scale,
        ty: viewport.size.height / 2 - viewport.center.y * scale
      )
      let even = FillStyle(eoFill: true)
      let hasLand = !paths.land.isEmpty
      if hasLand {
        context.fill(Path(CGRect(origin: .zero, size: frame)), with: .style(Theme.Station.mapSea))
        for land in paths.land {
          context.fill(land.applying(transform), with: .style(paper), style: even)
        }
      }
      for water in paths.water {
        context.fill(
          water.applying(transform), with: .style(hasLand ? Theme.Station.mapSea : Theme.Station.mapWater), style: even
        )
      }
      for park in paths.parks {
        context.fill(park.applying(transform), with: .style(Theme.Station.mapPark), style: even)
      }
      func line(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
      context.stroke(
        paths.roads.applying(transform), with: .style(Theme.Station.mapRoadColor), style: line(size(Theme.Station.placeRoad))
      )
      context.stroke(
        paths.rivers.applying(transform), with: .style(Theme.Station.mapRiver), style: line(size(Theme.Station.placeRiver))
      )
      context.stroke(
        paths.borders.applying(transform), with: .style(highContrast ? Theme.ink : Theme.secondaryInk),
        style: line(size(Theme.Station.placeBorder))
      )
    }

    /// 051's lines without stations: casings first, every track in paper, then every line's stroke, one width apart
    /// on a shared track.
    private func drawTracks(_ context: inout GraphicsContext) {
      let stroke = size(Theme.Station.placeStroke)
      let casing = size(Theme.Station.placeCasing)
      let colors = Dictionary(map.lines.map { ($0.line, $0.color) }, uniquingKeysWith: { first, _ in first })
      let tracks = paths.tracks.map { $0.points.map(point) }
      for (track, points) in zip(paths.tracks, tracks) {
        context.stroke(
          Path { $0.addLines(points) }, with: .style(paper),
          style: StrokeStyle(lineWidth: CGFloat(track.lines.count) * stroke + 2 * casing, lineCap: .round, lineJoin: .round)
        )
      }
      for (track, points) in zip(paths.tracks, tracks) {
        for (k, line) in track.lines.enumerated() {
          let offset = (CGFloat(k) - CGFloat(track.lines.count - 1) / 2) * stroke
          context.stroke(
            Path { $0.addLines(StationMap.Layout.offset(points, by: offset)) },
            with: .color(Color(hex: colors[line] ?? "#888888")),
            style: StrokeStyle(lineWidth: stroke, lineCap: track.lines.count > 1 ? .butt : .round, lineJoin: .round)
          )
        }
      }
    }

    /// The revealed name's box by 051's side order, clear of the pick and of the tracks.
    private func nameBox(_ name: String) -> CGRect {
      let stroke = size(Theme.Station.placeStroke)
      let casing = size(Theme.Station.placeCasing)
      let segments = paths.tracks.flatMap { track in
        let points = track.points.map(point)
        let halfWidth = (CGFloat(track.lines.count) * stroke + 2 * casing) / 2
        return zip(points, points.dropFirst()).map { PlaceMap.TrackSegment(a: $0, b: $1, halfWidth: halfWidth) }
      }
      let pickDiameter = Theme.Station.placeSelected + 2 * Theme.Station.placeSelectedHalo
      return PlaceMap.revealLabels(
        frame: viewport.size,
        answer: PlaceMap.LabelMark(center: point(target), diameter: Theme.Station.mapTarget, size: measure.label(name)),
        pick: pin.map { PlaceMap.LabelMark(center: point($0), diameter: pickDiameter, size: .zero) },
        tracks: segments
      ).answer
    }
  }

  /// The area map's layers as unit paths, built once per map: a frame only transforms them. One path per polygon, so
  /// two that overlap don't cut each other (even-odd).
  struct Paths {
    var land: [Path]
    var water: [Path]
    var parks: [Path]
    var roads: Path
    var rivers: Path
    var borders: Path
    var tracks: [(lines: [String], points: [CGPoint])]

    init(_ map: AreaMap) {
      func polygon(_ rings: [[Double]]) -> Path {
        Path { path in
          for ring in rings {
            path.addLines(Self.points(ring))
            path.closeSubpath()
          }
        }
      }
      func polylines(_ lines: [[Double]]) -> Path {
        Path { path in
          for line in lines { path.addLines(Self.points(line)) }
        }
      }
      land = map.land.map(polygon)
      water = map.water.map(polygon)
      parks = map.parks.map(polygon)
      roads = polylines(map.roads)
      rivers = polylines(map.rivers)
      borders = polylines(map.borders)
      tracks = map.tracks.map { ($0.lines, Self.points($0.points)) }
    }

    private static func points(_ flat: [Double]) -> [CGPoint] {
      stride(from: 0, to: flat.count - 1, by: 2).map { CGPoint(x: flat[$0], y: flat[$0 + 1]) }
    }
  }

  /// The last map's paths: thousands of shapes are too many to rebuild on every frame of a pan.
  @MainActor
  private final class PathCache {
    private var last: (version: String, paths: Paths)?

    func paths(_ map: AreaMap) -> Paths {
      if let last, last.version == map.version { return last.paths }
      let paths = Paths(map)
      last = (map.version, paths)
      return paths
    }
  }
}
