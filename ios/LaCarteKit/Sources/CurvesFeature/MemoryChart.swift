import Charts
import DesignSystem
import SwiftUI

/// The memory chart (spec 035, docs/design-system.md "Memory chart"): one retrievability line per card, Health-trend
/// quiet. Equatable so the morph's per-frame updates around it never redraw its lines.
struct MemoryChart: View, Equatable {
  let plot: MemoryPlot
  /// False while the morph's overlay draws the lead line.
  let showsLead: Bool

  @Environment(\.colorScheme) private var colorScheme

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.plot == rhs.plot && lhs.showsLead == rhs.showsLead
  }

  var body: some View {
    let olderStyle = Theme.ink.opacity(Theme.Chart.olderOpacity(count: plot.older.count, isDark: colorScheme == .dark))
    Chart {
      // First: the prediction's opacity would otherwise carry over to the "Now" label.
      RuleMark(x: .value("Now", plot.now))
        .foregroundStyle(Theme.secondaryInk.opacity(Theme.Chart.nowOpacity))
        .lineStyle(StrokeStyle(lineWidth: Theme.Chart.nowWidth))
        .annotation(position: .bottom, alignment: .center, spacing: 4) { label(Text("Now")) }
      lines(plot.older, style: olderStyle, width: Theme.Chart.olderWidth)
      lines(plot.today, style: Theme.ink.opacity(Theme.Chart.lineOpacity), width: Theme.Chart.lineWidth)
      if showsLead {
        lines([plot.lead], style: Theme.accent, width: Theme.Chart.leadWidth)
      }
    }
    .chartXScale(domain: plot.start...plot.end)
    .chartYScale(domain: plot.low...1)
    .chartXAxis {
      AxisMarks(values: dateLabels) { value in
        let date = value.as(Date.self)
        AxisValueLabel(
          anchor: date == plot.end ? .topTrailing : .topLeading, collisionResolution: .disabled, horizontalSpacing: 0
        ) {
          if let date {
            label(Text(date, format: .dateTime.month(.abbreviated).day()))
          }
        }
      }
    }
    .chartYAxis {
      AxisMarks(position: .trailing, values: [plot.low, 1]) { value in
        AxisValueLabel {
          if let share = value.as(Double.self) {
            label(Text(share, format: .percent.precision(.fractionLength(0))))
          }
        }
      }
    }
    .chartLegend(.hidden)
    .chartPlotStyle { $0.background(.clear) }
    .chartOverlay { proxy in
      GeometryReader { geometry in
        Color.clear.preference(key: LeadTargets.self, value: LeadTargets.Value(plot.tooth, proxy, geometry))
      }
    }
    .accessibilityElement()
    .accessibilityLabel("Memory curves, \(plot.count) cards")
    .accessibilityIdentifier("curves.chart")
  }

  /// The end date always; the start date only when now is far enough in to leave room for "Now".
  private var dateLabels: [Date] {
    let nowShare = plot.now.timeIntervalSince(plot.start) / plot.end.timeIntervalSince(plot.start)
    return nowShare > 0.25 ? [plot.start, plot.end] : [plot.end]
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
  }

  static let defaultValue = Value()

  static func reduce(value: inout Value, nextValue: () -> Value) {
    let next = nextValue()
    if !next.after.isEmpty { value = next }
  }
}

extension LeadTargets.Value {
  @MainActor init(_ tooth: MemoryPlot.Tooth, _ proxy: ChartProxy, _ geometry: GeometryProxy) {
    let origin = proxy.plotFrame.map { geometry[$0].origin } ?? .zero
    func positions(_ points: [CurvePoint]) -> [CGPoint] {
      points.compactMap { point in
        proxy.position(for: (x: point.date, y: point.value)).map { CGPoint(x: $0.x + origin.x, y: $0.y + origin.y) }
      }
    }
    earlier = positions(tooth.earlier)
    before = positions(tooth.before)
    after = positions(tooth.after)
    nowIndex = tooth.nowIndex
  }
}
