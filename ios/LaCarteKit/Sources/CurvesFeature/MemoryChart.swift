import Charts
import DesignSystem
import SwiftUI

/// The memory chart (spec 035, docs/design-system.md "Memory chart"): one retrievability line per card, Health-trend
/// quiet. Equatable so the morph's per-frame updates around it never redraw its lines. Show all's older lines are
/// stroked on one `Canvas` layer behind the plot: thousands of Swift Charts series miss AC 14's 500 ms first frame.
///
/// Animatable over its domains and the older layer's opacity, with Swift Charts' own animations off: on a domain
/// change Swift Charts eases a `RuleMark` but keeps vectorized `LinePlot`s in the old scale until the animation ends
/// (then they jump), and the `Canvas` reads the final scale at once. Easing the domains here redraws every layer in
/// the same scale on each frame.
struct MemoryChart: View, Equatable, Animatable {
  let plot: MemoryPlot
  /// Show all's older lines, kept after Show today so they fade out (`plot.older` is then empty).
  let older: [MemoryPlot.Line]
  /// False while the morph's overlay draws the lead line.
  let showsLead: Bool
  nonisolated var scale: Scale

  @Environment(\.colorScheme) private var colorScheme

  init(plot: MemoryPlot, older: [MemoryPlot.Line], showsLead: Bool) {
    self.plot = plot
    self.older = older
    self.showsLead = showsLead
    scale = Scale(plot)
  }

  /// What eases on Show all / Show today: the x domain, the y floor, the older layer's and the start label's opacity.
  struct Scale: Equatable {
    var start: Double
    var end: Double
    var low: Double
    var olderOpacity: Double
    /// The window's start date is labelled only when now is more than 25 % in, leaving room for "Now"; across that
    /// threshold the label fades with the toggle instead of popping.
    var startLabelOpacity: Double

    init(_ plot: MemoryPlot) {
      start = plot.start.timeIntervalSinceReferenceDate
      end = plot.end.timeIntervalSinceReferenceDate
      low = plot.low
      olderOpacity = plot.older.isEmpty ? 0 : 1
      startLabelOpacity = plot.now.timeIntervalSince(plot.start) / plot.end.timeIntervalSince(plot.start) > 0.25 ? 1 : 0
    }
  }

  nonisolated var animatableData:
    AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<AnimatablePair<Double, Double>, Double>>
  {
    get {
      AnimatablePair(
        AnimatablePair(scale.start, scale.end),
        AnimatablePair(AnimatablePair(scale.low, scale.olderOpacity), scale.startLabelOpacity)
      )
    }
    set {
      scale.start = newValue.first.first
      scale.end = newValue.first.second
      scale.low = newValue.second.first.first
      scale.olderOpacity = newValue.second.first.second
      scale.startLabelOpacity = newValue.second.second
    }
  }

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.plot == rhs.plot && lhs.older == rhs.older && lhs.showsLead == rhs.showsLead && lhs.scale == rhs.scale
  }

  var body: some View {
    Chart {
      // First: the prediction's opacity would otherwise carry over to the "Now" label.
      RuleMark(x: .value("Now", plot.now))
        .foregroundStyle(Theme.secondaryInk.opacity(Theme.Chart.nowOpacity))
        .lineStyle(StrokeStyle(lineWidth: Theme.Chart.nowWidth))
        // Fit to the plot: on a first day now sits on its left edge, and a centred label would be cut.
        .annotation(
          position: .bottom, alignment: .center, spacing: 4,
          overflowResolution: AnnotationOverflowResolution(x: .fit(to: .plot), y: .disabled)
        ) { label(Text("Now")) }
      lines(plot.today, style: Theme.ink.opacity(Theme.Chart.lineOpacity), width: Theme.Chart.lineWidth)
      if showsLead {
        lines([plot.lead], style: Theme.accent, width: Theme.Chart.leadWidth)
      }
    }
    .chartXScale(domain: start...end)
    .chartYScale(domain: scale.low...1, range: .plotDimension(startPadding: Theme.Chart.floorMargin))
    .chartXAxis {
      AxisMarks(values: dateLabels) { value in
        let date = value.as(Date.self)
        AxisValueLabel(
          anchor: date == end ? .topTrailing : .topLeading, collisionResolution: .disabled, horizontalSpacing: 0
        ) {
          if let date {
            label(Text(date, format: .dateTime.month(.abbreviated).day()))
              .opacity(date == end ? 1 : scale.startLabelOpacity)
          }
        }
      }
    }
    .chartYAxis {
      AxisMarks(position: .trailing, values: [scale.low, 1]) { value in
        AxisValueLabel {
          if let share = value.as(Double.self) {
            label(Text(share, format: .percent.precision(.fractionLength(0))))
          }
        }
      }
    }
    .chartLegend(.hidden)
    .chartPlotStyle { $0.background(.clear) }
    .chartBackground { proxy in
      if scale.olderOpacity > 0, !older.isEmpty {
        GeometryReader { geometry in
          olderLayer(proxy, geometry)
        }
      }
    }
    .chartOverlay { proxy in
      GeometryReader { geometry in
        Color.clear.preference(key: LeadTargets.self, value: LeadTargets.Value(plot.tooth, proxy, geometry))
      }
    }
    .transaction { $0.animation = nil }
    .accessibilityElement()
    .accessibilityLabel("Memory curves, \(plot.count) cards")
    .accessibilityIdentifier("curves.chart")
  }

  private var start: Date { Date(timeIntervalSinceReferenceDate: scale.start) }
  private var end: Date { Date(timeIntervalSinceReferenceDate: scale.end) }

  private var dateLabels: [Date] {
    scale.startLabelOpacity > 0 ? [start, end] : [end]
  }

  /// Older lines in one layer: each strand is faint inside it and the layer fades once, so overlaps stop darkening at
  /// the layer's tone instead of piling into black knots. The layer fades in from the plot's left edge and is clipped
  /// at the plot's bottom: after Show today it fades out in today's narrower range.
  private func olderLayer(_ proxy: ChartProxy, _ geometry: GeometryProxy) -> some View {
    let past = GraphicsContext.Shading.style(Theme.ink.opacity(Theme.Chart.olderStrandOpacity))
    let future = GraphicsContext.Shading.style(
      Theme.ink.opacity(Theme.Chart.olderStrandOpacity * Theme.Chart.predictionOpacity)
    )
    let stroke = StrokeStyle(lineWidth: Theme.Chart.olderWidth, lineCap: .round, lineJoin: .round)
    let paths = older.map { line in
      (past: Path { $0.addLines(proxy.positions(line.past, in: geometry)) },
       future: Path { $0.addLines(proxy.positions(line.future, in: geometry)) })
    }
    let opacity = Theme.Chart.olderLayerOpacity(isDark: colorScheme == .dark) * scale.olderOpacity
    let frame = proxy.plotFrame.map { geometry[$0] } ?? .zero
    let entry = GraphicsContext.Shading.linearGradient(
      Gradient(colors: [.clear, .black]),
      startPoint: CGPoint(x: frame.minX, y: 0),
      endPoint: CGPoint(x: frame.minX + frame.width * Theme.Chart.olderEntryFade, y: 0)
    )
    return Canvas { context, size in
      context.opacity = opacity
      context.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: frame.maxY)))
      context.drawLayer { layer in
        for path in paths {
          layer.stroke(path.past, with: past, style: stroke)
          layer.stroke(path.future, with: future, style: stroke)
        }
        layer.blendMode = .destinationIn
        layer.fill(Path(CGRect(origin: .zero, size: size)), with: entry)
      }
    }
    .allowsHitTesting(false)
  }

  private func label(_ text: Text) -> some View {
    text.font(.meta).foregroundStyle(Theme.secondaryInk)
  }

  /// Each line as two solid series split at now; the prediction is the same style, lighter.
  @ChartContentBuilder
  private func lines(_ lines: [MemoryPlot.Line], style: some ShapeStyle, width: CGFloat) -> some ChartContent {
    let stroke = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    // Series names are unique across the whole chart: plots sharing one would be joined into one line.
    let past = lines.flatMap { line in
      let series = "\(line.id) past"
      return line.past.map { SeriesPoint(series: series, point: $0) }
    }
    let future = lines.flatMap { line in
      let series = "\(line.id) future"
      return line.future.map { SeriesPoint(series: series, point: $0) }
    }
    LinePlot(past, x: .value("Date", \.date), y: .value("Memory", \.value), series: .value("Card", \.series))
      .foregroundStyle(style)
      .lineStyle(stroke)
    LinePlot(future, x: .value("Date", \.date), y: .value("Memory", \.value), series: .value("Card", \.series))
      .foregroundStyle(style)
      .lineStyle(stroke)
      .opacity(Theme.Chart.predictionOpacity)
  }
}

/// A line's point tagged with its line, so one vectorized plot draws many lines.
private struct SeriesPoint {
  var series: String
  var point: CurvePoint
  var date: Date { point.date }
  var value: Double { point.value }
}

/// Where the lead's tooth sits in the chart, in the chart's own coordinates: the morph's destination.
struct LeadTargets: PreferenceKey {
  struct Value: Equatable {
    var earlier: [CGPoint] = []
    var before: [CGPoint] = []
    var after: [CGPoint] = []
    /// `after[nowIndex]` is now: the prediction starts there.
    var nowIndex = 0
    /// The plot area: the morph never draws outside it.
    var plot: CGRect = .zero
  }

  static let defaultValue = Value()

  static func reduce(value: inout Value, nextValue: () -> Value) {
    let next = nextValue()
    if !next.after.isEmpty { value = next }
  }
}

extension LeadTargets.Value {
  @MainActor init(_ tooth: MemoryPlot.Tooth, _ proxy: ChartProxy, _ geometry: GeometryProxy) {
    plot = proxy.plotFrame.map { geometry[$0] } ?? .zero
    earlier = proxy.positions(tooth.earlier, in: geometry)
    before = proxy.positions(tooth.before, in: geometry)
    after = proxy.positions(tooth.after, in: geometry)
    nowIndex = tooth.nowIndex
  }
}

extension ChartProxy {
  /// `points` in the coordinates of `geometry`, the view hosting this proxy (the plot's origin added).
  @MainActor func positions(_ points: [CurvePoint], in geometry: GeometryProxy) -> [CGPoint] {
    let origin = plotFrame.map { geometry[$0].origin } ?? .zero
    return points.compactMap { point in
      position(for: (x: point.date, y: point.value)).map { CGPoint(x: $0.x + origin.x, y: $0.y + origin.y) }
    }
  }
}
