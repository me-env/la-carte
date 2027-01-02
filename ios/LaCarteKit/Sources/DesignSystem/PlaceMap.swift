import APIClient
import SwiftUI
import UIKit

/// A place card's map (spec 051): the whole network as unnamed dots on its lines, to pan, pinch and tap. The 049 paper
/// map at network scale, with Maps' manners: strokes and dots constant in points while zooming (they step with
/// `Theme.Station.placeSize`), pinch at the fingers, momentum, rubber-banding. A tap sends the nearest station's name;
/// with an `answer` the map is revealed: framed on the answer and the pick, named, and frozen. A station map card
/// (spec 052) draws on it too: started on its window, with its target, offered names and roundels.
public struct PlaceMap: View {
  let map: NetworkMap
  /// A wrong pick, revealed.
  let pick: String?
  let answer: String?
  let hiddenPlaces: [String]
  /// The slot's fades (spec 057 decision 2); none on a station map card.
  let insets: EdgeInsets
  /// A station map card's payload (spec 052); nil on a place card.
  let card: TransitMap?
  /// Revealed station map card: the map keeps its view and lets every touch through to the card.
  let frozen: Bool
  let onTap: (String) -> Void
  let onMapTap: () -> Void
  @State private var viewport: Viewport
  /// The map left its start view: a station map card's roundels are gone for the rest of the card, and a new frame
  /// size no longer restarts it.
  @State private var hasMoved: Bool
  /// The start view at the current frame size and fades, from `start(_:)`: a place card's sorts every station.
  @State private var startView: Viewport?
  @State private var reveal = RevealStart()
  @State private var cache = BaseCache()
  @State private var roundelCache = RoundelCache()
  @State private var labelCache = LabelCache()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  /// `zoom` and `center` set the view it starts from (`Viewport.placeStart` by default); `insets` are the slot's fades
  /// (`Theme.Station.mapCardFades`), which the fit and the reveal framing keep clear of.
  public init(
    map: NetworkMap, pick: String? = nil, answer: String? = nil, hiddenPlaces: [String] = [],
    insets: EdgeInsets = EdgeInsets(), zoom: CGFloat? = nil, center: CGPoint = .zero,
    onTap: @escaping (String) -> Void = { _ in }
  ) {
    self.map = map
    self.pick = pick
    self.answer = answer
    self.hiddenPlaces = hiddenPlaces
    self.insets = insets
    self.card = nil
    self.frozen = false
    self.onTap = onTap
    self.onMapTap = {}
    _viewport = State(initialValue: Viewport(size: .zero, insets: insets, zoom: zoom ?? 1, center: center))
    _hasMoved = State(initialValue: zoom != nil)
  }

  /// A station map card (spec 052): `card`'s window on the network map, its target, its offered names and, until the
  /// map first moves, its roundels. `frozen` once revealed; any tap on the hidden map calls `onMapTap`. A `zoom` starts it
  /// elsewhere, as if already moved (previews).
  public init(
    map: NetworkMap, card: TransitMap, frozen: Bool, zoom: CGFloat? = nil, center: CGPoint = .zero,
    onMapTap: @escaping () -> Void = {}
  ) {
    self.map = map
    self.pick = nil
    self.answer = nil
    self.hiddenPlaces = card.zoom?.hiddenPlaces ?? []
    self.insets = EdgeInsets()
    self.card = card
    self.frozen = frozen
    self.onTap = { _ in }
    self.onMapTap = onMapTap
    _viewport = State(initialValue: Viewport(size: .zero, zoom: zoom ?? 1, center: center))
    _hasMoved = State(initialValue: zoom != nil)
  }

  public var body: some View {
    let textSize = min(dynamicTypeSize, .xxxLarge)
    let target = index(card?.stations.first?.name)
    let measure = StationMap.Layout.Measure.system(UIContentSizeCategory(textSize))
    let roundels = roundels(textSize, measure: measure)
    let labels = labels(textSize, target: target, roundels: roundels.avoided, measure: measure)
    ZStack {
      Drawing(
        map: map, cache: cache, viewport: viewport, pick: index(pick), answer: index(answer), target: target,
        labels: labels, roundels: roundels.roundels, roundelView: roundels.view, reduceMotion: reduceMotion,
        fade: card != nil ? .feather : insets == EdgeInsets() ? nil : .card(insets)
      )
      Gestures(
        viewport: $viewport, label: card.map { StationMap.accessibilityLabel($0, revealed: frozen) } ?? "Map of \(map.network)",
        identifier: card == nil ? "study.place" : "study.map"
      ) { tap in
        if card != nil {
          onMapTap()
        } else if let index = viewport.station(at: tap, in: map.stations) {
          onTap(map.stations[index].name)
        }
      }
      .allowsHitTesting(answer == nil && !frozen)
    }
    .onGeometryChange(for: CGSize.self, of: \.size) { size in
      viewport.size = size
      relayout()
    }
    .onChange(of: insets) { relayout() }
    .revealFraming(isHeld: false, answer: answer) {
      reveal = RevealStart()
      frameReveal(from: viewport)
    }
    .onChange(of: viewport) {
      reveal.track(viewport)
      guard !hasMoved, let startView, viewport.hasMoved(from: startView) else { return }
      withAnimation(reduceMotion ? nil : Theme.Motion.standard) { hasMoved = true }
    }
    .dynamicTypeSize(textSize)
  }

  /// The view for the current frame and fades: the start view until the map moves, else the same view clamped; once
  /// revealed, the reveal framing (of the start view if the map never moved, as a card shown revealed) until the map
  /// leaves it.
  private func relayout() {
    viewport.insets = insets
    startView = start(viewport.size)
    let start = hasMoved ? nil : startView
    if answer == nil, let start {
      viewport = start
    } else if answer == nil || reveal.hasMoved {
      viewport = viewport.clamped()
    } else {
      frameReveal(from: start ?? viewport)
    }
  }

  /// Frames the revealed map from `from`, and places the roundels on that view.
  private func frameReveal(from: Viewport) {
    viewport = framed(from)
    reveal.settle(on: viewport, revealed: answer != nil)
  }

  private func index(_ name: String?) -> Int? {
    name.flatMap { name in map.stations.firstIndex { $0.name == name } }
  }

  private func framed(_ viewport: Viewport) -> Viewport {
    guard let answer = index(answer) else { return viewport }
    return viewport.framing(answer: map.stations[answer], pick: index(pick).map { map.stations[$0] })
  }

  /// The start view in a frame of `size`: a station map card's start framing, a place card's `placeStart`; nil before
  /// the first layout.
  private func start(_ size: CGSize) -> Viewport? {
    guard size.width > 0, size.height > 0 else { return nil }
    guard let card else { return .placeStart(size: size, insets: insets, stations: map.stations) }
    guard let zoom = card.zoom, let target = index(card.stations.first?.name) else { return nil }
    let station = map.stations[target]
    return .window(center: CGPoint(x: station.x, y: station.y), halfWidth: zoom.halfWidth, size: size)
  }

  /// The card's offered names (its named neighbours, nearest first) as network stations.
  private var names: [Int] {
    (card?.stations.dropFirst() ?? []).compactMap { index($0.name) }
  }

  /// The labels of the view's zoom bucket (spec 065), laid out once per bucket: a pan never moves them off their points.
  /// Once revealed, the reveal framing's bucket is laid out at its zoom, as the start's is before.
  private func labels(
    _ textSize: DynamicTypeSize, target: Int?, roundels: [PlaceLabel], measure: StationMap.Layout.Measure
  ) -> Labels {
    guard viewport.fittedScale > 0 else { return Labels() }
    let key = LabelCache.Key(
      map: map, viewport: viewport, start: reveal.settled ?? startView, textSize: textSize, target: target,
      names: names, answer: index(answer), pick: index(pick), hidden: hiddenPlaces, roundels: roundels
    )
    return labelCache.labels(key) {
      PlaceMap.drawnLabels(
        map, layout: key.layout, target: target, names: names, answer: index(answer), pick: index(pick),
        hidden: hiddenPlaces, roundels: roundels, measure: measure
      )
    }
  }

  /// The edge roundels (spec 057 N11): a station map card's, placed at its start framing, until the map first moves,
  /// with the served ones its names and landmarks keep clear of while the zoom stays in the start's bucket (spec 065
  /// decision 4); a revealed place card's, placed at its reveal framing (N13), until the map leaves it, with that view:
  /// they show once the framing settles.
  private func roundels(
    _ textSize: DynamicTypeSize, measure: StationMap.Layout.Measure
  ) -> (roundels: [StationMap.Layout.Roundel], avoided: [PlaceLabel], view: Viewport?) {
    if let card {
      guard let start = startView, let target = index(card.stations.first?.name) else { return ([], [], nil) }
      let (served, others) = roundelCache.roundels(start, textSize: textSize) {
        PlaceMap.cardRoundels(
          map, card: card, target: target, names: names, hidden: hiddenPlaces, viewport: start, measure: measure
        )
      }
      let avoided =
        start.labelLayout(start: start) == viewport.labelLayout(start: start)
        ? served.map { PlaceLabel(name: $0.line.line, box: $0.rect, in: start) } : []
      return (hasMoved ? [] : served + others, avoided, nil)
    }
    guard let answer = index(answer), let settled = reveal.view else { return ([], [], nil) }
    let roundels = roundelCache.roundels(settled, textSize: textSize, pick: index(pick)) {
      PlaceMap.revealRoundels(
        map, viewport: settled, answer: answer, pick: index(pick), hidden: hiddenPlaces, measure: measure
      )
    }
    return (roundels.served + roundels.others, [], settled)
  }
}

extension PlaceMap {
  /// A revealed place card's settled framing, which its roundels are placed on (spec 057 N13), and whether the map has
  /// left it since: then they are gone for the rest of the card, as a station map card's.
  struct RevealStart: Equatable {
    /// The settled framing, whose zoom bucket the labels are laid out at its zoom (spec 065).
    private(set) var settled: Viewport?
    private(set) var hasMoved = false

    /// The view to place the roundels on: none once the map has left it.
    var view: Viewport? { hasMoved ? nil : settled }

    /// The reveal framing settled on `viewport` (none before the first layout, or without an answer).
    mutating func settle(on viewport: Viewport, revealed: Bool) {
      settled = revealed && viewport.fittedScale > 0 ? viewport : nil
    }

    mutating func track(_ viewport: Viewport) {
      guard !hasMoved, let settled, viewport.hasMoved(from: settled) else { return }
      hasMoved = true
    }
  }
}

/// A place card's map slot (spec 057 decision 1, N8): the space it is given, out to the screen's edges, as a geo map's
/// `mapCardFrame`. `content` gets the fades, the map's `insets`, and draws them itself: its landmarks fade apart from
/// the rest (spec 066 decision 8).
public struct PlaceMapSlot<Content: View>: View {
  let content: (EdgeInsets) -> Content

  public init(@ViewBuilder content: @escaping (EdgeInsets) -> Content) {
    self.content = content
  }

  public var body: some View {
    content(Theme.Station.mapCardFades).clipped().padding(.horizontal, -Theme.Spacing.m)
  }
}

extension PlaceMap {
  /// Everything drawn, from one viewport: animatable, so the reveal framing moves the lines, dots and marks together.
  private struct Drawing: View, Animatable {
    let map: NetworkMap
    let cache: BaseCache
    nonisolated var viewport: Viewport
    let pick: Int?
    let answer: Int?
    /// A station map card's asked station (spec 052).
    let target: Int?
    /// Laid out per zoom bucket, drawn at their points on this frame's viewport (spec 065).
    let labels: Labels
    /// The edge roundels (spec 057 N11): a station map card's, or a revealed place card's, drawn once the drawing
    /// reaches `roundelView` (the reveal framing has settled).
    let roundels: [StationMap.Layout.Roundel]
    let roundelView: Viewport?
    let reduceMotion: Bool
    /// How the edges fade, over everything drawn (spec 061 N4): a place card's slot or a station map card's feather;
    /// `nil` on a map without fades. Landmarks are left out of the mask, each drawn whole at the lowest fade over its
    /// marker and name (spec 066 decision 8).
    let fade: EdgeFade?

    /// `nonisolated`: `Animatable` isn't main-actor isolated, but `View` makes the struct `@MainActor`.
    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
      get { AnimatablePair(viewport.zoom, AnimatablePair(viewport.center.x, viewport.center.y)) }
      set {
        viewport.zoom = newValue.first
        viewport.center = CGPoint(x: newValue.second.first, y: newValue.second.second)
      }
    }

    /// The dots' fill, casings and halos: the card's paper.
    private var paper: ThemeColor { Theme.background }

    var body: some View {
      let shownRoundels = roundelView.map { viewport.hasMoved(from: $0) } == true ? [] : roundels
      let city = viewport.fittedScale > 0 ? cache.city(map, unitsPerPt: viewport.unitsPerPt) : nil
      let drawing = ZStack {
        Canvas { context, _ in
          drawBase(&context, city: city)
          drawLines(&context)
          drawDots(&context)
        }
        .accessibilityHidden(true)
        if let answer, let answerRect = labels.answer?.box(in: viewport) {
          Group {
            if let pick, let pickRect = labels.pick?.box(in: viewport) {
              label(map.stations[pick].name, color: Theme.secondaryInk, in: pickRect)
              pickMark
                .position(point(pick))
                .accessibilityElement()
                .accessibilityLabel("Your pick: \(map.stations[pick].name)")
                .accessibilityIdentifier("study.place.pick")
            }
            label(map.stations[answer].name, color: Theme.ink, in: answerRect)
            answerMark
              .position(point(answer))
              .accessibilityElement()
              .accessibilityLabel(map.stations[answer].name)
              .accessibilityIdentifier("study.place.answer")
          }
          .transition(.opacity)
        }
        if let target {
          answerMark
            .position(point(target))
            .accessibilityElement()
            .accessibilityLabel("Asked station")
            .accessibilityIdentifier("study.map.target")
        }
        ForEach(labels.names, id: \.name) { name in
          drawn(at: name.box(in: viewport)) { halo(name.name, color: Theme.ink) }
            .transition(reduceMotion ? .identity : .opacity.animation(Theme.Motion.standard))
        }
        PlaceMarks.roundels(shownRoundels, reduceMotion: reduceMotion)
      }
      .animation(Theme.Motion.standard, value: answer)
      ZStack {
        if let fade {
          drawing.mask(fade.mask)
        } else {
          drawing
        }
        Canvas { context, _ in drawLandmarks(&context) }
          .accessibilityHidden(true)
      }
    }

    private func point(_ index: Int) -> CGPoint {
      viewport.point(map.stations[index].x, map.stations[index].y)
    }

    private func size(_ range: ClosedRange<CGFloat>) -> CGFloat {
      Theme.Station.placeSize(range, zoom: viewport.zoom)
    }

    /// Parks, roads, flat water (spec 057 N6), then the base fade over its clip (N8).
    private func drawBase(_ context: inout GraphicsContext, city: CityBase?) {
      let scale = viewport.scale
      let transform = CGAffineTransform(
        a: scale, b: 0, c: 0, d: scale, tx: viewport.mid.x - viewport.center.x * scale,
        ty: viewport.mid.y - viewport.center.y * scale
      )
      city?.drawParks(in: &context, transform: transform)
      context.stroke(
        cache.roads(map).applying(transform), with: .style(Theme.Station.mapRoadColor),
        style: StrokeStyle(lineWidth: size(Theme.Station.placeRoad), lineCap: .round, lineJoin: .round)
      )
      city?.drawWater(in: &context, transform: transform)
      let color = paper.resolve(in: context.environment)
      let gradient = Gradient(colors: [color, color.opacity(0)])
      for band in PlaceMap.baseFade {
        context.fill(
          Path(band.rect).applying(transform),
          with: .linearGradient(
            gradient, startPoint: band.paper.applying(transform), endPoint: band.clear.applying(transform)
          )
        )
      }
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

    /// Each landmark, its marker then its name beside it, as one layer at its fade's opacity. Over every other layer:
    /// a badge keeps clear of the dots and marks, a name of the other names, so none overlaps one.
    private func drawLandmarks(_ context: inout GraphicsContext) {
      for place in labels.places {
        var unit = context
        unit.opacity = place.opacity(in: viewport, fade: fade)
        unit.drawLayer { layer in
          PlaceMarks.drawLandmarks(&layer, [place.marker(in: viewport)], paper: paper)
          drawName(&layer, place)
        }
      }
    }

    /// The name in its box beside its marker, on a paper halo.
    private func drawName(_ context: inout GraphicsContext, _ place: Landmark) {
      let box = place.label(in: viewport)
      let text = Text(place.name).font(Theme.Station.mapLandmarkFont)
      let ink = context.resolve(text.foregroundStyle(Theme.Station.mapLandmark))
      let halo = context.resolve(text.foregroundStyle(paper))
      let center = CGPoint(x: box.midX, y: box.midY)
      for step in 0..<16 {
        let angle = Double(step) * .pi / 8
        let offset = CGPoint(x: Theme.Station.mapHalo * cos(angle), y: Theme.Station.mapHalo * sin(angle))
        context.draw(halo, at: CGPoint(x: center.x + offset.x, y: center.y + offset.y))
      }
      context.draw(ink, at: center)
    }

    private var pickMark: some View { PlaceMarks(paper: paper).pick }

    private var answerMark: some View { PlaceMarks(paper: paper).target }

    private func label(_ name: String, color: ThemeColor, in rect: CGRect) -> some View {
      halo(name, color: color)
        .position(x: rect.midX, y: rect.midY)
        .accessibilityHidden(true)
    }

    private func halo(_ name: String, color: ThemeColor) -> some View {
      PlaceMarks(paper: paper).name(name, color: color)
    }

    private func drawn<Content: View>(at rect: CGRect, @ViewBuilder _ content: () -> Content) -> some View {
      PlaceMarks.drawn(at: rect, content)
    }
  }

  /// The last map's base in unit paths: its roads built once per map, its water and parks once per zoom bucket
  /// (spec 057 AC 9); 1,700 shapes are too many to rebuild on every frame of a pan.
  @MainActor
  final class BaseCache {
    private var roads: (version: String, path: Path)?
    private var city: (version: String, unitsPerPt: Double, base: CityBase)?
    /// How many times it shaped the water and parks, for AC 9's test.
    private(set) var shapings = 0

    func roads(_ map: NetworkMap) -> Path {
      if let roads, roads.version == map.version { return roads.path }
      let path = Path { path in
        for road in map.base.roads {
          path.addLines(stride(from: 0, to: road.count - 1, by: 2).map { CGPoint(x: road[$0], y: road[$0 + 1]) })
        }
      }
      roads = (map.version, path)
      return path
    }

    func city(_ map: NetworkMap, unitsPerPt: Double) -> CityBase {
      if let city, city.version == map.version, city.unitsPerPt == unitsPerPt { return city.base }
      let base = CityBase(water: map.base.water, parks: map.base.parks, unitsPerPt: unitsPerPt)
      city = (map.version, unitsPerPt, base)
      shapings += 1
      return base
    }
  }

  /// The last roundels placed and the view they were placed on: placing walks every line near the frame, too slow
  /// for every body evaluation of a map that pans.
  @MainActor
  final class RoundelCache {
    typealias Roundels = (served: [StationMap.Layout.Roundel], others: [StationMap.Layout.Roundel])

    private var last: (key: Key, roundels: Roundels)?

    private struct Key: Equatable {
      var viewport: Viewport
      var textSize: DynamicTypeSize
      var pick: Int?
    }

    func roundels(
      _ viewport: Viewport, textSize: DynamicTypeSize, pick: Int? = nil, place: () -> Roundels
    ) -> Roundels {
      let key = Key(viewport: viewport, textSize: textSize, pick: pick)
      if let last, last.key == key { return last.roundels }
      let roundels = place()
      last = (key, roundels)
      return roundels
    }
  }

  /// The last labels laid out and what they were laid out for: a layout walks every dot and track, too slow for every
  /// frame of a pan; keyed on the zoom bucket's layout view, never the centre (spec 065 AC 10).
  @MainActor
  final class LabelCache {
    struct Key: Equatable {
      var version: String
      var layout: Viewport
      var textSize: DynamicTypeSize
      var target: Int?
      var names: [Int]
      var answer: Int?
      var pick: Int?
      var hidden: [String]
      var roundels: [PlaceLabel]
    }

    private var last: (key: Key, labels: Labels)?
    /// How many times it laid labels out, for AC 10's test.
    private(set) var layouts = 0

    func labels(_ key: Key, layOut: () -> Labels) -> Labels {
      if let last, last.key == key { return last.labels }
      let labels = layOut()
      last = (key, labels)
      layouts += 1
      return labels
    }
  }
}

extension PlaceMap.LabelCache.Key {
  /// The key at `viewport`: its zoom bucket's layout view (`start`'s bucket at `start`'s zoom), never its centre.
  init(
    map: NetworkMap, viewport: PlaceMap.Viewport, start: PlaceMap.Viewport?, textSize: DynamicTypeSize, target: Int?,
    names: [Int], answer: Int?, pick: Int?, hidden: [String], roundels: [PlaceMap.PlaceLabel]
  ) {
    self.init(
      version: map.version, layout: viewport.labelLayout(start: start), textSize: textSize, target: target,
      names: names, answer: answer, pick: pick, hidden: hidden, roundels: roundels
    )
  }
}

extension PlaceMap {

  /// A scroll view's pinch, pan, momentum and rubber-banding, without its drawing: an empty content view zooms, and
  /// its zoom and offset come back as the viewport the `Drawing` draws, so strokes stay crisp and constant in width.
  /// The scroll view is the map's accessibility element (`study.place`, `study.map`, `study.geo`) and reports the zoom
  /// as its value.
  struct Gestures: UIViewRepresentable {
    @Binding var viewport: Viewport
    let label: String
    let identifier: String
    let onTap: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIScrollView {
      let scrollView = EdgeScrollView()
      scrollView.delegate = context.coordinator
      scrollView.minimumZoomScale = 1
      scrollView.showsHorizontalScrollIndicator = false
      scrollView.showsVerticalScrollIndicator = false
      scrollView.contentInsetAdjustmentBehavior = .never
      scrollView.addSubview(context.coordinator.content)
      scrollView.addGestureRecognizer(
        UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
      )
      scrollView.isAccessibilityElement = true
      return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
      context.coordinator.parent = self
      scrollView.accessibilityIdentifier = identifier
      scrollView.accessibilityLabel = label
      scrollView.accessibilityValue = "Zoom \(Int((viewport.zoom * 100).rounded()))%"
      scrollView.maximumZoomScale = viewport.maxZoom
      context.coordinator.apply(viewport, to: scrollView)
    }

    /// The screen's left edge stays the back swipe's (spec 038, 061 AC 8a): a touch within `Theme.Pop.edge` of it
    /// misses the map, so it reaches the study screen's edge pan however far the map is zoomed. A SwiftUI pan over the
    /// map, or a scroll view that only refuses to pan there, never gets that touch.
    final class EdgeScrollView: UIScrollView {
      override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard let window, convert(point, to: window).x < Theme.Pop.edge else { return super.point(inside: point, with: event) }
        return false
      }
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

      func scrollViewDidZoom(_ scrollView: UIScrollView) {
        inset(scrollView)
        report(scrollView)
      }

      /// A `center` clamp's pan range (spec 056): insets that let the offset reach a centre of exactly ±1 at this zoom,
      /// `s·z − L/2·(z − 1)` on each side of an axis of length `L` (negative once the content alone would go farther).
      private func inset(_ scrollView: UIScrollView) {
        let viewport = parent.viewport
        guard viewport.clamp == .center else { return }
        let s = viewport.fittedScale
        let z = scrollView.zoomScale
        let x = s * z - viewport.mid.x * (z - 1)
        let y = s * z - viewport.mid.y * (z - 1)
        let insets = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if scrollView.contentInset != insets { scrollView.contentInset = insets }
      }

      /// Only the user's own pans and pinches (and their momentum and bounce) move the viewport; a layout pass that
      /// nudges the offset doesn't.
      private func report(_ scrollView: UIScrollView) {
        guard scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating || scrollView.isZooming
          || scrollView.isZoomBouncing
        else { return }
        let viewport = Self.viewport(of: scrollView, like: parent.viewport)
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
        let current = Self.viewport(of: scrollView, like: viewport)
        guard abs(current.zoom - viewport.zoom) > 0.001 || abs(current.center.x - viewport.center.x) > 0.0001
          || abs(current.center.y - viewport.center.y) > 0.0001
        else { return }
        scrollView.zoomScale = viewport.zoom
        inset(scrollView)
        let scale = viewport.scale
        scrollView.contentOffset = CGPoint(
          x: viewport.center.x * scale + viewport.mid.x * (viewport.zoom - 1),
          y: viewport.center.y * scale + viewport.mid.y * (viewport.zoom - 1)
        )
      }

      /// The scroll view's zoom and offset as a viewport: content offset `o` at zoom `z` shows unit point
      /// `(o + mid · (1 − z)) / scale` at the clear area's middle; content smaller than the frame (a pinch
      /// rubber-banding below 1×) stays centred, unless the insets of a `center` clamp place it.
      static func viewport(of scrollView: UIScrollView, like base: Viewport) -> Viewport {
        let mid = base.mid
        var viewport = base
        viewport.zoom = scrollView.zoomScale
        let scale = viewport.scale
        let offset = scrollView.contentOffset
        func axis(_ offset: CGFloat, _ mid: CGFloat) -> CGFloat {
          viewport.zoom < 1 && base.clamp == .cover ? 0 : (offset + mid * (1 - viewport.zoom)) / scale
        }
        viewport.center = CGPoint(x: axis(offset.x, mid.x), y: axis(offset.y, mid.y))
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
          ("Fitted", 1, nil, nil),
          ("Zoomed", 6, nil, nil),
          ("Right", 6, nil, "Châtelet"),
          ("Wrong", 6, "Les Halles", "Châtelet"),
        ] as [(String, CGFloat, String?, String?)],
        id: \.0
      ) { title, zoom, pick, answer in
        VStack(spacing: Theme.Spacing.s) {
          Text(title).font(.meta).foregroundStyle(Theme.secondaryInk)
          PlaceMapSlot { insets in
            PlaceMap(map: map, pick: pick, answer: answer, insets: insets, zoom: zoom, center: zoom > 1 ? chatelet : .zero)
          }
          .frame(height: 420)
        }
      }
    }
    .padding(Theme.Spacing.m)
  }
  .background(Theme.background)
}

#Preview("Station map") {
  let map = NetworkMap.parisFixture
  let cards = [Card].stationMapFixtures.compactMap(\.transit?.map)
  ScrollView {
    VStack(spacing: Theme.Spacing.l) {
      ForEach(
        [
          ("Châtelet, start", PlaceMap(map: map, card: cards[0], frozen: false)),
          ("Châtelet, zoomed out", PlaceMap(map: map, card: cards[0], frozen: false, zoom: 1)),
          ("Châtelet, panned", PlaceMap(map: map, card: cards[0], frozen: false, zoom: 3, center: CGPoint(x: 0.1, y: -0.1))),
          ("La Défense, start", PlaceMap(map: map, card: cards[2], frozen: false)),
        ],
        id: \.0
      ) { title, placeMap in
        VStack(spacing: Theme.Spacing.s) {
          Text(title).font(.meta).foregroundStyle(Theme.secondaryInk)
          placeMap.frame(width: Theme.Station.maxWidth, height: Theme.Station.maxWidth)
        }
      }
    }
    .padding(Theme.Spacing.m)
  }
  .background(Theme.background)
}
