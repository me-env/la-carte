import APIClient
import SwiftUI
import UIKit

/// A location card's map (spec 056): France, Paris or the world with no text on it, to pan, pinch and, on a place
/// card, pin. 051's place map manners (the scroll view's gestures, the pin, the pending inhale and the reveal framing)
/// on the server's area map; France and the world as a line map (design notes revision 2), Paris as 051's base. Names
/// appear only once revealed.
public struct GeoMap: View {
  let map: AreaMap
  let start: GeoStart
  /// The place, in the map's units: ringed on a name card, and on any card once revealed.
  let target: CGPoint
  /// The user's pin: the solid mark while hidden, the receded pick once revealed (nil when it was right).
  let pin: CGPoint?
  /// The place's name, once revealed: the map frames the answer, names it (unless `labelsAnswer` is off) and freezes.
  let answer: String?
  /// A place card names the ring; a name card shows the name only under the map (spec 056 decision 10).
  let labelsAnswer: Bool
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
    labelsAnswer: Bool = true, showsMarker: Bool = false, onTap: ((CGPoint) -> Void)? = nil,
    onPinTap: @escaping () -> Void = {}
  ) {
    self.map = map
    self.start = start
    self.target = target
    self.pin = pin
    self.answer = answer
    self.labelsAnswer = labelsAnswer
    self.showsMarker = showsMarker
    self.onTap = onTap
    self.onPinTap = onPinTap
  }

  public var body: some View {
    let textSize = min(dynamicTypeSize, .xxxLarge)
    ZStack {
      Drawing(
        map: map, cache: cache, viewport: viewport, target: target, pin: pin, answer: answer,
        labelsAnswer: labelsAnswer, showsMarker: showsMarker, highContrast: contrast == .increased,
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
    .revealFraming(isHeld: pin != nil && answer == nil, answer: answer) { viewport = framed(viewport) }
    .dynamicTypeSize(textSize)
  }

  /// The map's accessibility label: what it shows, never the answer.
  static func label(_ map: AreaMap) -> String {
    map.id == "world" ? "World map" : "Map of \(map.name)"
  }

  /// Decision 9: the answer and the pick framed, or the answer alone (right, or no pin).
  private func framed(_ viewport: PlaceMap.Viewport) -> PlaceMap.Viewport {
    guard answer != nil else { return viewport }
    return GeoMath.revealViewport(size: viewport.size, map: map, start: start, answer: target, pick: pin)
  }
}

extension View {
  /// A geo map's slot (spec 056 design notes revision 2), the one place its frame is decided: the screen's full width
  /// (out through the screen's `Spacing.m` margins), fading into the card on all four sides, so the map never reads as
  /// a box. Two nested masks, vertical around horizontal. Loading and error states sit in it too.
  public func mapCardFrame() -> some View {
    clipped()
      .mask {
        GeometryReader { proxy in
          mapCardFade(Theme.Station.mapCardFadeX(width: proxy.size.width), of: proxy.size.width, .leading, .trailing)
        }
      }
      .mask {
        GeometryReader { proxy in
          mapCardFade(Theme.Station.mapCardFadeY, of: proxy.size.height, .top, .bottom)
        }
      }
      .padding(.horizontal, -Theme.Spacing.m)
  }
}

/// Clear at both ends, opaque `band` in from each.
private func mapCardFade(_ band: CGFloat, of length: CGFloat, _ start: UnitPoint, _ end: UnitPoint) -> LinearGradient {
  let fraction = min(band / max(length, 1), 0.5)
  return LinearGradient(
    stops: [
      .init(color: .clear, location: 0), .init(color: .black, location: fraction),
      .init(color: .black, location: 1 - fraction), .init(color: .clear, location: 1),
    ],
    startPoint: start, endPoint: end
  )
}

/// A map's reveal and whether a pick was held just before it: the framing then waits for the inhale's release.
struct HeldReveal: Equatable {
  var isHeld: Bool
  var answer: String?
}

/// A place or geo map's reveal framing (`frame`, animated) as its answer changes; after a held pick it waits for the
/// inhale's release to peak. A task, so a newer change or the map going away cancels it.
private struct RevealFraming: ViewModifier {
  let reveal: HeldReveal
  let frame: () -> Void
  /// The last answer change, `isHeld` as it was just before it.
  @State private var change: HeldReveal?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content
      .onChange(of: reveal) { old, new in
        if old.answer != new.answer { change = HeldReveal(isHeld: old.isHeld, answer: new.answer) }
      }
      .task(id: change) {
        guard let change else { return }
        if change.isHeld && !reduceMotion {
          try? await Task.sleep(for: PendingInhale.reframeDelay)
          guard !Task.isCancelled else { return }
        }
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) { frame() }
      }
  }
}

extension View {
  /// Frames the revealed map once its answer changes (`HeldReveal`): `isHeld` while a pick waits for its confirming tap.
  func revealFraming(isHeld: Bool, answer: String?, frame: @escaping () -> Void) -> some View {
    modifier(RevealFraming(reveal: HeldReveal(isHeld: isHeld, answer: answer), frame: frame))
  }
}

extension GeoMap {
  /// Everything drawn, from one viewport: animatable, so the reveal framing moves the map and its marks together.
  private struct Drawing: View, Animatable {
    let map: AreaMap
    let cache: PathCache
    nonisolated var viewport: PlaceMap.Viewport
    let target: CGPoint
    let pin: CGPoint?
    let answer: String?
    let labelsAnswer: Bool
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

    /// The land, casings and halos: the card's paper, tinted while a pin waits for its confirming tap under Reduce
    /// Motion (else the screen inhales).
    private var paper: ThemeColor {
      pin != nil && answer == nil && reduceMotion ? Theme.Station.placeTint : Theme.background
    }
    private var paths: Paths { cache.paths(map) }
    private var marks: PlaceMarks { PlaceMarks(paper: paper) }

    var body: some View {
      ZStack {
        let shapes = paths.isArea && viewport.scale > 0 ? cache.shapes(map, unitsPerPt: unitsPerPt) : nil
        Canvas { context, _ in
          drawBase(&context, shapes: shapes)
          drawTracks(&context)
        }
        .accessibilityHidden(true)
        if let pin, answer == nil {
          let id = "\(pin.x),\(pin.y)"
          marks.selected
            .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            // On the mark itself: past `.position` its bounds are the whole map, and the ring went to the map's centre.
            .pendingInhalePick(id: id)
            .position(point(pin))
            .id(id)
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
            if labelsAnswer {
              PlaceMarks.drawn(at: nameBox(answer)) { marks.name(answer, color: Theme.ink) }
            }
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

    /// One screen point in map units at the zoom's half-octave bucket: what France and the world are shaped for.
    private var unitsPerPt: Double {
      Double(viewport.zoom / (viewport.scale * GeoShape.zoomBucket(Double(viewport.zoom))))
    }

    /// France and the world (design notes revision 2): the land's coast stroked at twice its width, the land filled
    /// with the paper over it, then borders, rivers and lakes. Paris (051's base): water, parks, roads.
    private func drawBase(_ context: inout GraphicsContext, shapes: Shapes?) {
      let scale = viewport.scale
      let transform = CGAffineTransform(
        a: scale, b: 0, c: 0, d: scale, tx: viewport.size.width / 2 - viewport.center.x * scale,
        ty: viewport.size.height / 2 - viewport.center.y * scale
      )
      let even = FillStyle(eoFill: true)
      func line(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
      if let shapes {
        for coast in shapes.land {
          context.stroke(
            coast.applying(transform), with: .style(Theme.Station.mapCoast),
            style: line(2 * Theme.Station.geoCoast)
          )
        }
        for land in shapes.land {
          context.fill(land.applying(transform), with: .style(paper), style: even)
        }
        // Kept to the land: the coast is snapped and smoothed, the lines that meet it aren't, so an end can overshoot.
        var inland = context
        inland.clip(to: shapes.landmass.applying(transform))
        inland.stroke(
          shapes.borders.applying(transform), with: .style(highContrast ? Theme.secondaryInk : Theme.Station.mapBorder),
          style: line(Theme.Station.geoBorder)
        )
        inland.stroke(
          shapes.rivers.applying(transform), with: .style(Theme.Station.mapRiver), style: line(Theme.Station.geoRiver)
        )
        for lake in shapes.lakes {
          let lake = lake.applying(transform)
          context.fill(lake, with: .style(Theme.Station.mapSea), style: even)
          context.stroke(
            lake, with: .style(Theme.Station.mapCoast),
            style: line(Theme.Station.geoShore)
          )
        }
        return
      }
      for water in paths.water {
        context.fill(water.applying(transform), with: .style(Theme.Station.mapWater), style: even)
      }
      for park in paths.parks {
        context.fill(park.applying(transform), with: .style(Theme.Station.mapPark), style: even)
      }
      context.stroke(
        paths.roads.applying(transform), with: .style(Theme.Station.mapRoadColor), style: line(size(Theme.Station.placeRoad))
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

  /// Paris's layers as unit paths, and France's and the world's borders and rivers joined into long lines, built
  /// once per map: a frame only transforms them. One path per polygon, so two that overlap don't cut each other
  /// (even-odd).
  struct Paths {
    /// France and the world have land; Paris is a city base.
    var isArea: Bool
    var water: [Path]
    var parks: [Path]
    var roads: Path
    var tracks: [(lines: [String], points: [CGPoint])]
    var borders: [[Double]]
    /// Each border's ends that run out to a coast or the map's edge.
    var freeEnds: [GeoShape.Ends]
    var rivers: [[Double]]

    init(_ map: AreaMap) {
      isArea = !map.land.isEmpty
      water = isArea ? [] : map.water.map { Path(rings: $0, closed: true) }
      parks = map.parks.map { Path(rings: $0, closed: true) }
      roads = Path(rings: map.roads, closed: false)
      tracks = map.tracks.map { ($0.lines, Path.points($0.points)) }
      // Joined once: smoothed as wholes, and a short piece between two long ones isn't dropped as a stub.
      borders = GeoShape.joinLines(map.borders)
      freeEnds = GeoShape.freeEnds(borders)
      rivers = GeoShape.joinLines(map.rivers)
    }
  }

  /// France's or the world's layers shaped for one zoom bucket (`GeoShape`), as unit paths.
  struct Shapes {
    /// Every land ring, stroked as the coast and filled with the paper.
    var land: [Path]
    /// All of it in one path, which borders and rivers are clipped to.
    var landmass: Path
    var borders: Path
    var rivers: Path
    var lakes: [Path]

    init(_ map: AreaMap, paths: Paths, unitsPerPt: Double) {
      land = map.land.map { Path(rings: GeoShape.land($0, unitsPerPt: unitsPerPt), closed: true) }
      landmass = land.reduce(into: Path()) { $0.addPath($1) }
      let reach = GeoShape.borderReach * unitsPerPt
      borders = Path(
        rings: zip(paths.borders, paths.freeEnds).flatMap { border, free in
          GeoShape.lines([border], unitsPerPt: unitsPerPt, minPt: 0).map { GeoShape.extended($0, free, by: reach) }
        },
        closed: false
      )
      rivers = Path(
        rings: GeoShape.lines(paths.rivers, unitsPerPt: unitsPerPt, minPt: GeoShape.minRiver), closed: false
      )
      lakes = map.water.map { Path(rings: GeoShape.lake($0, unitsPerPt: unitsPerPt), closed: true) }
    }
  }

  /// The last map's paths and shapes: thousands of shapes are too many to rebuild on every frame of a pan, so they're
  /// rebuilt per map and per zoom bucket.
  @MainActor
  final class PathCache {
    private var last: (version: String, paths: Paths)?
    private var shaped: (version: String, unitsPerPt: Double, shapes: Shapes)?

    func paths(_ map: AreaMap) -> Paths {
      if let last, last.version == map.version { return last.paths }
      let paths = Paths(map)
      last = (map.version, paths)
      return paths
    }

    func shapes(_ map: AreaMap, unitsPerPt: Double) -> Shapes {
      if let shaped, shaped.version == map.version, shaped.unitsPerPt == unitsPerPt { return shaped.shapes }
      let shapes = Shapes(map, paths: paths(map), unitsPerPt: unitsPerPt)
      shaped = (map.version, unitsPerPt, shapes)
      return shapes
    }
  }
}

extension Path {
  /// Flat `[x0, y0, x1, y1, …]` lines in one path, each closed or not.
  fileprivate init(rings: [[Double]], closed: Bool) {
    self.init()
    for ring in rings {
      addLines(Self.points(ring))
      if closed { closeSubpath() }
    }
  }

  fileprivate static func points(_ flat: [Double]) -> [CGPoint] {
    stride(from: 0, to: flat.count - 1, by: 2).map { CGPoint(x: flat[$0], y: flat[$0 + 1]) }
  }
}
