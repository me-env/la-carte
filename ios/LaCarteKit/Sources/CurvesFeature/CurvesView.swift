import APIClient
import ComposableArchitecture
import DesignSystem
import SwiftUI

/// The caught-up mark, and once tapped the memory chart in its place (spec 035), around Study's caught-up `message`,
/// which gets whether the chart shows so its texts change within the morph. The store is nil until Study creates
/// the curves state: the mark then shows as it always did.
public struct CurvesView<Message: View>: View {
  let store: StoreOf<CurvesFeature>?
  let message: (_ isChartShown: Bool) -> Message

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Once the chart has opened, the mark it closes back to is the still logo, not a second draw-in.
  @State private var hasOpened = false

  public init(store: StoreOf<CurvesFeature>?, @ViewBuilder message: @escaping (_ isChartShown: Bool) -> Message) {
    self.store = store
    self.message = message
  }

  public var body: some View {
    CurvesMorph(
      progress: store?.isChartShown == true ? 1 : 0,
      plot: store?.plot,
      canOpen: store?.canOpen == true,
      drawsMarkIn: !hasOpened,
      reduceMotion: reduceMotion,
      message: message,
      logoTapped: {
        if store?.canOpen == true { hasOpened = true }
        withAnimation(morph) { _ = store?.send(.logoTapped) }
      },
      chartTapped: {
        withAnimation(morph) { _ = store?.send(.chartTapped) }
      }
    )
    .task { _ = store?.send(.task) }
  }

  /// Closing runs the same animation as opening, so the morph plays in reverse.
  private var morph: Animation {
    reduceMotion ? Theme.Motion.standard : Theme.Motion.curvesMorph
  }
}

/// One frame of the mark becoming the chart, a pure function of `progress` (0 = the mark, 1 = the chart), so renders
/// can draw any frame and closing plays it backwards. Normal motion: release (0–0.3), morph (0.3–0.75), reveal
/// (0.65–1), with the frame growing and the group lifting until the morph ends. Reduce Motion: the mark fades out, the
/// layout jumps to the chart's while nothing shows, then the chart fades in. The texts fade out in the first half and
/// back in, swapped, in the second, so the two never overlap.
struct CurvesMorph<Message: View>: View, Animatable {
  nonisolated var progress: Double
  let plot: MemoryPlot?
  let canOpen: Bool
  /// The mark at rest draws itself in (as on launch) until the chart has opened once.
  var drawsMarkIn = true
  let reduceMotion: Bool
  let message: (_ isChartShown: Bool) -> Message
  var logoTapped: () -> Void = {}
  var chartTapped: () -> Void = {}

  nonisolated var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }

  static var release: ClosedRange<Double> { 0...0.3 }
  static var morph: ClosedRange<Double> { 0.3...0.75 }
  static var reveal: ClosedRange<Double> { 0.65...1 }
  /// Reduce Motion: the mark fades out, then the chart fades in, so the mark never sits on the lines.
  static var markFade: ClosedRange<Double> { 0...0.5 }
  static var chartFade: ClosedRange<Double> { 0.5...1 }

  var body: some View {
    let progress = min(max(progress, 0), 1)
    let layout = reduceMotion ? (progress > 0.5 ? 1 : 0) : Self.phase(progress, 0...Self.morph.upperBound)
    let chart = Self.phase(progress, reduceMotion ? Self.chartFade : Self.reveal)
    let texts = progress < 0.5 ? 1 - Self.phase(progress, 0...0.5) : Self.phase(progress, 0.5...1)
    VStack(spacing: Theme.Spacing.s) {
      MorphFrame(progress: layout) {
        if let plot, progress > 0 {
          MemoryChart(plot: plot, showsLead: reduceMotion || progress >= 1)
            .equatable()
            .opacity(chart)
            .contentShape(.rect)
            .onTapGesture(perform: chartTapped)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows the logo again")
            .accessibilityAction { chartTapped() }
            .overlayPreferenceValue(LeadTargets.self) { targets in
              if !reduceMotion, progress >= Self.morph.lowerBound, progress < 1 {
                GeometryReader { geometry in
                  MorphOverlay(targets: targets, size: geometry.size, progress: progress)
                }
              }
            }
        }
        if reduceMotion, progress < Self.markFade.upperBound {
          mark(release: 0).opacity(1 - Self.phase(progress, Self.markFade))
        } else if !reduceMotion, progress < Self.morph.lowerBound {
          mark(release: Self.phase(progress, Self.release))
        }
      }
      // While it grows, the chart (laid out at its final size) may overflow into the space above, never onto the text.
      .clipShape(OpenAbove())
      .padding(.horizontal, Theme.Spacing.s)
      .padding(.bottom, Theme.Spacing.m)
      message(progress >= 0.5)
        .opacity(texts)
    }
    .multilineTextAlignment(.center)
    .padding(.bottom, Theme.Chart.liftAbove * layout)
  }

  /// The launch mark at rest (it draws itself in), the releasing logo once the morph starts or after a close. A
  /// button once curves are loaded; until then the tap gesture stays (so the mark keeps its identity) but VoiceOver
  /// sees an image (AC 9), and the reducer ignores the tap.
  private func mark(release: Double) -> some View {
    Group {
      if release > 0 || !drawsMarkIn {
        LaCarteLogo(release: release)
      } else {
        LaCarteLaunchMark()
      }
    }
    .frame(width: MorphFrame.mark, height: MorphFrame.mark)
    .contentShape(.rect)
    .onTapGesture(perform: logoTapped)
    // A long press on the logo is the logo's too, so Study's menu (spec 046) never opens from it.
    .simultaneousGesture(LongPressGesture())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(canOpen ? "Memory curves" : "Alfred la Carte")
    .accessibilityAction { if canOpen { logoTapped() } }
    .accessibilityRemoveTraits(canOpen ? [] : .isButton)
    .accessibilityAddTraits(canOpen ? .isButton : .isImage)
    .accessibilityIdentifier("study.logo")
  }

  /// Smoothstep of `progress` over `range`.
  static func phase(_ progress: Double, _ range: ClosedRange<Double>) -> Double {
    let t = min(max((progress - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
    return t * t * (3 - 2 * t)
  }
}

/// Grows from the 64 pt mark to the chart (full width, 4:3) with `progress`; every subview is centred, the chart
/// laid out at its final size from the start so its points never move under the morph.
private struct MorphFrame: Layout {
  static let mark: CGFloat = 64

  var progress: Double

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? 320
    return CGSize(width: width, height: Self.mark + (width * Theme.Chart.aspect - Self.mark) * progress)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let chart = ProposedViewSize(width: bounds.width, height: bounds.width * Theme.Chart.aspect)
    for subview in subviews {
      subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: chart)
    }
  }
}

/// Its rect, open above and a little to the sides (round line caps): clips only what would fall below it.
private struct OpenAbove: Shape {
  func path(in rect: CGRect) -> Path {
    let side = Theme.Spacing.s
    let top = rect.minY - rect.width
    return Path(CGRect(x: rect.minX - side, y: top, width: rect.width + 2 * side, height: rect.maxY - top))
  }
}

/// The logo's line moving onto the lead line (in the chart's coordinates), then the lead's earlier teeth drawing in
/// leftward. At its start it is exactly the released logo; at its end, the chart's own lead line.
private struct MorphOverlay: View {
  let targets: LeadTargets.Value
  let size: CGSize
  let progress: Double

  var body: some View {
    let morph = CurvesMorph<EmptyView>.phase(progress, CurvesMorph<EmptyView>.morph)
    let reveal = CurvesMorph<EmptyView>.phase(progress, CurvesMorph<EmptyView>.reveal)
    let line = morphedLine(morph)
    let split = min(line.count - 1, line.count - targets.after.count + targets.nowIndex)
    let width = LaCarteLogo.lineWidth * MorphFrame.mark * (1 - morph) + Theme.Chart.leadWidth * morph
    let stroke = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    ZStack {
      if reveal > 0 {
        Path { $0.addLines(targets.earlier) }
          .trim(from: 1 - reveal, to: 1)
          .stroke(Theme.accent, style: StrokeStyle(lineWidth: Theme.Chart.leadWidth, lineCap: .round, lineJoin: .round))
      }
      if split >= 0 {
        Path { $0.addLines(Array(line[...split])) }
          .stroke(Theme.accent, style: stroke)
        Path { $0.addLines(Array(line[split...])) }
          .stroke(Theme.accent, style: stroke)
          .opacity(1 - (1 - Theme.Chart.predictionOpacity) * morph)
      }
    }
    .mask { Path(targets.plot.insetBy(dx: -Theme.Chart.leadWidth, dy: -Theme.Chart.leadWidth)) }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// The logo's centreline, point by point towards the lead's last tooth: decay 1 → the decay before the last review
  /// (or the top of the last rise when there is none), the plateau and decay 2 → the last decay.
  private func morphedLine(_ t: Double) -> [CGPoint] {
    guard let top = targets.after.first else { return [] }
    let side = MorphFrame.mark
    let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
    let logo = LaCarteLogo.centreline.map { CGPoint(x: origin.x + $0.x * side, y: origin.y + $0.y * side) }
    let decay1 = Array(logo[..<LaCarteLogo.resetIndex])
    let decay2 = Array(logo[LaCarteLogo.resetIndex...])
    let from =
      (targets.before.isEmpty ? decay1 : Self.resample(decay1, like: targets.before))
      + Self.resample(decay2, like: targets.after)
    let to = (targets.before.isEmpty ? Array(repeating: top, count: decay1.count) : targets.before) + targets.after
    return zip(from, to).map { from, to in
      CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
    }
  }

  /// `polyline` sampled at the same relative x as each of `targets`, so both sides have the same count and spacing.
  static func resample(_ polyline: [CGPoint], like targets: [CGPoint]) -> [CGPoint] {
    guard let first = targets.first, let last = targets.last, polyline.count > 1 else {
      return targets.map { _ in polyline.first ?? .zero }
    }
    let lengths = zip(polyline, polyline.dropFirst()).map { abs($1.x - $0.x) }
    let total = lengths.reduce(0, +)
    let span = last.x - first.x
    return targets.enumerated().map { index, target in
      let share = span > 0 ? (target.x - first.x) / span : CGFloat(index) / CGFloat(max(targets.count - 1, 1))
      var remaining = share * total
      for (index, length) in lengths.enumerated() {
        if remaining <= length || index == lengths.count - 1 {
          let t = length > 0 ? min(remaining / length, 1) : 0
          let a = polyline[index]
          let b = polyline[index + 1]
          return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        remaining -= length
      }
      return polyline[polyline.count - 1]
    }
  }
}

#Preview("Curves") {
  CurvesView(
    store: Store(initialState: CurvesFeature.State()) { CurvesFeature() } withDependencies: {
      $0.apiClient.curves = { _, _ in .preview }
    }
  ) { isChartShown in
    Text(isChartShown ? "Forgetting curves" : "All caught up").font(.cardFace).foregroundStyle(Theme.ink)
  }
  .background(Theme.background)
}

extension Curves {
  /// A lead with a sawtooth and five other cards reviewed today, for previews and renders. The others
  /// dip no deeper than the lead, so the eye stays on it.
  static var preview: Curves {
    let now = Date.now
    let day: TimeInterval = 86_400
    func id(_ n: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0000-00000000000\(n)")! }
    return Curves(
      decay: 0.1542,
      cards: [
        CardCurve(
          id: id(1), stability: 3.4, lastReview: now - 600,
          reviews: [
            CurveReview(reviewedAt: now - 9 * day, rating: .good),
            CurveReview(reviewedAt: now - 6.5 * day, rating: .good, stabilityBefore: 2.3, lastReviewBefore: now - 9 * day),
            CurveReview(
              reviewedAt: now - 2.2 * day, rating: .again, stabilityBefore: 4.9, lastReviewBefore: now - 6.5 * day
            ),
            CurveReview(reviewedAt: now - 600, rating: .good, stabilityBefore: 1.1, lastReviewBefore: now - 2.2 * day),
          ]
        ),
        CardCurve(
          id: id(2), stability: 2.3, lastReview: now - 1200, reviews: [CurveReview(reviewedAt: now - 1200, rating: .good)]
        ),
        CardCurve(
          id: id(3), stability: 19.5, lastReview: now - 3000,
          reviews: [
            CurveReview(reviewedAt: now - 14 * day, rating: .good),
            CurveReview(reviewedAt: now - 3000, rating: .easy, stabilityBefore: 8.1, lastReviewBefore: now - 14 * day),
          ]
        ),
        CardCurve(
          id: id(4), stability: 14, lastReview: now - 4200,
          reviews: [
            CurveReview(reviewedAt: now - 11 * day, rating: .good),
            CurveReview(
              reviewedAt: now - 6 * day, rating: .good, stabilityBefore: 3.2, lastReviewBefore: now - 11 * day
            ),
            CurveReview(reviewedAt: now - 4200, rating: .good, stabilityBefore: 6.5, lastReviewBefore: now - 6 * day),
          ]
        ),
        CardCurve(
          id: id(5), stability: 5.5, lastReview: now - 5400,
          reviews: [
            CurveReview(reviewedAt: now - 4.5 * day, rating: .good),
            CurveReview(reviewedAt: now - 5400, rating: .hard, stabilityBefore: 2.6, lastReviewBefore: now - 4.5 * day),
          ]
        ),
        CardCurve(
          id: id(6), stability: 45, lastReview: now - 7000, reviews: [CurveReview(reviewedAt: now - 7000, rating: .easy)]
        ),
      ]
    )
  }
}
