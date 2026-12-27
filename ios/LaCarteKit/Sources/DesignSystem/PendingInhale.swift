import SwiftUI

/// Spec 051 "Pending: Inhale" (and 056 "Pending on a location card"): while a pick waits for its confirming tap, the
/// whole screen draws in toward it on black, like the screen behind a sheet, and breathes; the confirming tap lets it
/// go with a small overshoot. The study screen's root applies it; the map holding the pick marks the pick with
/// `pendingInhalePick(id:)`. Under Reduce Motion it only rings the pick (the screen takes `placeTint` instead).
struct PendingInhale: ViewModifier {
  let isOn: Bool
  let isConfirmed: Bool
  @State private var scale: CGFloat = 1
  /// The pick's point in the screen, as the scale's anchor: it never moves while the screen draws in.
  @State private var anchor: UnitPoint = .center
  @State private var pick: Pick?
  /// The build has run for this pick (it waits for the pick's point, so it never starts from elsewhere).
  @State private var isHeld = false
  /// Bumped on every hold and release: an older release's overshoot doesn't settle a newer hold.
  @State private var generation = 0
  @State private var retarget: Task<Void, Never>?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isInhaleStill) private var isStill
  /// The reveal framing waits for the release's overshoot peak.
  static let reframeDelay = Duration.milliseconds(260)

  fileprivate static let deep = Theme.Station.pendingInhaleScale.lowerBound
  fileprivate static let shallow = Theme.Station.pendingInhaleScale.upperBound
  /// The drawn-in screen's outline.
  static let screen = RoundedRectangle(cornerRadius: Theme.Station.pendingScreenCorner, style: .continuous)
  private static let retargetSpring = Animation.spring(duration: 0.35, bounce: 0)

  /// The pick on screen, resolved in the screen's frame.
  struct Pick: Equatable {
    var id: String
    var point: CGPoint
    var size: CGSize

    func isSame(as other: Pick) -> Bool {
      id == other.id && size == other.size && hypot(point.x - other.point.x, point.y - other.point.y) < 0.5
    }

    var unit: UnitPoint {
      UnitPoint(x: point.x / max(size.width, 1), y: point.y / max(size.height, 1))
    }
  }

  func body(content: Content) -> some View {
    content
      .backgroundPreferenceValue(PendingPickKey.self) { marked in
        GeometryReader { proxy in
          Color.clear.onChange(
            of: marked.map { Pick(id: $0.id, point: proxy[$0.center], size: proxy.size) }, initial: true
          ) { _, new in
            picked(new)
          }
        }
      }
      .modifier(
        Drawn(
          scale: scale, anchor: anchor, ring: isOn ? pick?.point : nil, reduceMotion: reduceMotion,
          isStill: isStill
        )
      )
      .onChange(of: isOn, initial: true) { _, isOn in
        if isOn { hold() } else { letGo() }
      }
      .task(id: isHeld) { await breathe() }
  }

  /// A pick moved re-targets at once; one carried by a pan or pinch re-targets once it stops moving, so the screen
  /// never jitters under the finger. Under half a point is no move: the anchor it sets shifts the measured point by a
  /// rounding error, which re-measured forever and hung the screen (spec 061 QA).
  private func picked(_ new: Pick?) {
    let old = pick
    if let old, let new, old.isSame(as: new) { return }
    pick = new
    guard let new else { return }
    retarget?.cancel()
    if !isHeld {
      anchor = new.unit
      hold()
    } else if old?.id != new.id || isStill {
      withAnimation(isStill ? nil : Self.retargetSpring) { anchor = new.unit }
    } else {
      retarget = Task {
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        withAnimation(Self.retargetSpring) { anchor = new.unit }
      }
    }
  }

  /// Draws in to the breath's deepest point; `breathe()` takes it from there.
  private func hold() {
    guard isOn, !isHeld, pick != nil, !reduceMotion else { return }
    isHeld = true
    generation += 1
    withAnimation(isStill ? nil : .spring(duration: 0.35, bounce: 0)) { scale = Self.deep }
  }

  /// Resting breaths while held, 3.6 s there and back, eased; a task of the hold, so it ends with it or with the view.
  private func breathe() async {
    guard isHeld, !isStill else { return }
    try? await Task.sleep(for: .milliseconds(350))
    var target = Self.shallow
    while !Task.isCancelled, isHeld {
      withAnimation(.easeInOut(duration: 1.8)) { scale = target }
      try? await Task.sleep(for: .seconds(1.8))
      target = target == Self.deep ? Self.shallow : Self.deep
    }
  }

  /// Confirmed: past 1 to 1.004, then settled at 1. Cancelled: back to 1, no overshoot.
  private func letGo() {
    retarget?.cancel()
    let wasHeld = isHeld
    isHeld = false
    generation += 1
    let current = generation
    guard wasHeld, !isStill else {
      withTransaction(Transaction(animation: nil)) { scale = 1 }
      return
    }
    guard isConfirmed else {
      withAnimation(Theme.Motion.standard) { scale = 1 }
      return
    }
    withAnimation(.timingCurve(0.45, 0, 0.55, 1, duration: 0.26)) {
      scale = 1.004
    } completion: {
      guard current == generation else { return }
      withAnimation(.spring(duration: 0.3, bounce: 0)) { scale = 1 }
    }
  }

  /// The scale, frame by frame, and what follows it: the screen's paper takes the display corners (`ScreenFill`) on
  /// a black backdrop only while drawn in, so a release or cancel never flashes black; the rim and the pick's ring.
  private struct Drawn: ViewModifier, Animatable {
    var scale: CGFloat
    var anchor: UnitPoint
    /// The pick's point while held.
    let ring: CGPoint?
    let reduceMotion: Bool
    let isStill: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    nonisolated var animatableData: AnimatablePair<CGFloat, UnitPoint.AnimatableData> {
      get { AnimatablePair(scale, anchor.animatableData) }
      set {
        scale = newValue.first
        anchor.animatableData = newValue.second
      }
    }

    /// 0 at rest, 1 drawn in; the rim and the ring come in over its first third.
    private var depth: CGFloat { min(max((1 - scale) / (1 - PendingInhale.deep) * 3, 0), 1) }
    /// 0 at the breath's deepest point, 1 at its shallowest.
    private var breath: CGFloat {
      min(max((scale - PendingInhale.deep) / (PendingInhale.shallow - PendingInhale.deep), 0), 1)
    }

    func body(content: Content) -> some View {
      content
        .environment(\.isInhaled, scale != 1)
        .overlay {
          if let ring {
            let still = reduceMotion || isStill
            Circle()
              .stroke(Theme.ink, lineWidth: Theme.Station.pendingRingWidth)
              .frame(width: Theme.Station.pendingRing, height: Theme.Station.pendingRing)
              .scaleEffect(still ? 1 : 1 + 0.06 * breath)
              .opacity(still ? 0.55 : (0.55 - 0.15 * breath) * depth)
              .position(ring)
              .transition(isStill ? .identity : .opacity.animation(.easeOut(duration: 0.15)))
              .allowsHitTesting(false)
              .accessibilityHidden(true)
          }
        }
        .scaleEffect(scale, anchor: anchor)
        // The display's paper and rim drawn in the same way, outside the scaled content: a scaled view clips what runs
        // past its frame, so the content alone drew in only its safe area.
        .background { if scale != 1 { display(PendingInhale.screen.fill(Theme.background)) } }
        .overlay { if scale != 1 { display(rim).allowsHitTesting(false).accessibilityHidden(true) } }
        .background {
          Rectangle().fill(Theme.Station.placeBackdrop).opacity(scale == 1 ? 0 : 1).ignoresSafeArea()
        }
    }

    /// `shape` on the whole display, scaled about the anchor as the content is.
    private func display(_ shape: some View) -> some View {
      GeometryReader { proxy in
        let insets = proxy.safeAreaInsets
        let size = CGSize(
          width: proxy.size.width + insets.leading + insets.trailing,
          height: proxy.size.height + insets.top + insets.bottom
        )
        let pick = CGPoint(x: anchor.x * proxy.size.width, y: anchor.y * proxy.size.height)
        let center = CGPoint(x: size.width / 2 - insets.leading, y: size.height / 2 - insets.top)
        shape
          .frame(width: size.width * scale, height: size.height * scale)
          .position(x: pick.x + (center.x - pick.x) * scale, y: pick.y + (center.y - pick.y) * scale)
      }
    }

    /// A 1 pt rim just inside the display-corner silhouette.
    private var rim: some View {
      PendingInhale.screen
        .strokeBorder(contrast == .increased ? Theme.Station.placeRimHighContrast : Theme.Station.placeRim, lineWidth: 1)
        .opacity(depth)
    }
  }
}

/// A full-screen fill (paper, tint, dim) for the screen a pending inhale draws in: square at rest, the display's
/// corners while drawn in, so the black backdrop shows round them. A shape, not a mask or blend mode: window renders
/// (`CALayer.render`) draw neither.
public struct ScreenFill<Style: ShapeStyle>: View {
  let style: Style
  @Environment(\.isInhaled) private var isInhaled

  public init(_ style: Style) {
    self.style = style
  }

  public var body: some View {
    Group {
      if isInhaled {
        PendingInhale.screen.fill(style)
      } else {
        Rectangle().fill(style)
      }
    }
    .ignoresSafeArea()
  }
}

extension EnvironmentValues {
  /// The screen is drawn in by a pending inhale (its scale isn't 1).
  @Entry var isInhaled = false
  /// A pending inhale takes its held state at once, without build, breath or springs: UI tests (launched with
  /// `-uiTesting`) and renders take their screenshots settled.
  @Entry var isInhaleStill = ProcessInfo.processInfo.arguments.contains("-uiTesting")
}

/// The pick a pending card waits on: its id and its centre, from the map that holds it.
struct PendingPickKey: PreferenceKey {
  struct Mark {
    var id: String
    var center: Anchor<CGPoint>
  }

  static var defaultValue: Mark? { nil }

  static func reduce(value: inout Mark?, nextValue: () -> Mark?) {
    value = value ?? nextValue()
  }
}

extension View {
  /// The whole screen draws in toward the pending pick while `isOn`; it lets go with an overshoot when the pick is
  /// confirmed (`isConfirmed` as `isOn` ends), or settles back when cancelled.
  public func pendingInhale(isOn: Bool, isConfirmed: Bool) -> some View {
    modifier(PendingInhale(isOn: isOn, isConfirmed: isConfirmed))
  }

  /// Marks this view's centre as the pick a pending inhale draws in toward; `id` tells a moved pick from one carried
  /// by a pan.
  func pendingInhalePick(id: String) -> some View {
    anchorPreference(key: PendingPickKey.self, value: .center) { PendingPickKey.Mark(id: id, center: $0) }
  }
}
