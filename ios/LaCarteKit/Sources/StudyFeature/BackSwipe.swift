import DesignSystem
import SwiftUI
import UIKit

/// A back or forward step between two of Study's screens, drawn as UIKit's navigation pop (spec 038). Positions are
/// `history` indices, `history.count` being the live screen. `progress` is how far the newer screen has slid off to the
/// right: 0 = it covers the older one, 1 = the older one is uncovered.
struct PopStep: Equatable {
  var older: Int
  var newer: Int
  var progress: CGFloat

  /// A release this fast (points per second) commits whatever the distance.
  static let flickVelocity: CGFloat = 300

  /// A back swipe's progress: its rightward translation as a share of the width, within 0...1.
  static func backProgress(_ translation: CGFloat, width: CGFloat) -> CGFloat {
    guard width > 0 else { return 0 }
    return min(max(translation / width, 0), 1)
  }

  /// A forward swipe's progress: from 1, less its leftward translation (negative) as a share of the width.
  static func forwardProgress(_ translation: CGFloat, width: CGFloat) -> CGFloat {
    1 - backProgress(-translation, width: width)
  }

  /// Where Study is: the screen shown and how many past cards there are.
  struct Place: Equatable {
    var position: Int
    var count: Int
  }
}

/// One of Study's screens in the pop: opaque, edge to edge, its own margins inside, so the one above hides it.
struct PopLayer: ViewModifier {
  enum Role: Equatable {
    case shown
    /// The newer screen, slid `progress` of the width to the right, its shadow on its left edge.
    case newer(CGFloat)
    /// The older screen, coming in from `Theme.Pop.parallax` to the left under a dim that fades as it arrives.
    case older(CGFloat)
  }

  var role: Role
  var width: CGFloat
  /// A pick waiting for its confirming tap shifts the paper one step deeper under Reduce Motion (spec 051), a fade.
  var isTinted = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content
      .environment(\.isPopLayerShown, role == .shown)
      // On every edge, so a scroll view inside never reaches the safe area and scrolls under the top bar.
      .padding(Theme.Spacing.m)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      // Background, dim and shadow run under the top bar and the home indicator: no seam where the safe area starts.
      .background {
        ZStack {
          ScreenFill(Theme.background)
          ScreenFill(Theme.Station.placeTint)
            .opacity(isTinted ? 1 : 0)
            .animation(Theme.Motion.standard, value: isTinted)
        }
      }
      .overlay {
        ScreenFill(Theme.Pop.dim).opacity(dim).allowsHitTesting(false)
      }
      .background(alignment: .leading) {
        Rectangle().fill(Theme.Pop.shadow)
          .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing))
          .frame(width: Theme.Pop.shadowWidth)
          .offset(x: -Theme.Pop.shadowWidth)
          .ignoresSafeArea()
          .opacity(shadow)
          .allowsHitTesting(false)
      }
      .offset(x: offset * width)
      .opacity(opacity)
      .allowsHitTesting(role == .shown)
      .accessibilityHidden(role != .shown)
  }

  /// Reduce Motion: the two screens cross-fade with the finger instead of sliding.
  private var opacity: Double {
    switch role {
    case .shown: 1
    case let .newer(progress): reduceMotion ? 1 - progress : 1
    case let .older(progress): reduceMotion ? progress : 1
    }
  }

  private var offset: CGFloat {
    guard !reduceMotion else { return 0 }
    switch role {
    case .shown: return 0
    case let .newer(progress): return progress
    case let .older(progress): return -Theme.Pop.parallax * (1 - progress)
    }
  }

  private var dim: Double {
    guard !reduceMotion, case let .older(progress) = role else { return 0 }
    return 1 - progress
  }

  private var shadow: Double {
    guard !reduceMotion, case let .newer(progress) = role else { return 0 }
    return 1 - progress
  }
}

extension EnvironmentValues {
  /// False while the screen is one of a pop's two layers, hidden from accessibility.
  @Entry var isPopLayerShown = true
}

/// A pan from one screen edge, as UIKit's back swipe, but from anywhere within `Theme.Pop.edge` of it: a thumb lands a
/// few points in, where a screen-edge pan doesn't start (spec 038, 061 AC 8a). Reports the horizontal translation, then
/// the release velocity (points per second), or nil when the system cancels the pan. The rating drag waits for it to
/// fail (`RatingPan`).
struct EdgePan: UIGestureRecognizerRepresentable {
  var edge: UIRectEdge
  var isEnabled: Bool
  var onChange: (_ translation: CGFloat) -> Void
  var onEnd: (_ velocity: CGFloat?) -> Void

  /// Begins when the touch went down within `Theme.Pop.edge` of the `edge` of a `width`-wide window and moves mostly
  /// away from it.
  static func shouldBegin(edge: UIRectEdge, start: CGFloat, translation: CGPoint, width: CGFloat) -> Bool {
    let fromEdge = edge == .left ? start : width - start
    let away = edge == .left ? translation.x : -translation.x
    return fromEdge < Theme.Pop.edge && away > abs(translation.y)
  }

  func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(edge: edge) }

  func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
    let pan = UIPanGestureRecognizer()
    pan.maximumNumberOfTouches = 1
    pan.delegate = context.coordinator
    context.coordinator.isEnabled = isEnabled
    return pan
  }

  func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
    context.coordinator.isEnabled = isEnabled
  }

  func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
    switch recognizer.state {
    case .began, .changed:
      onChange(recognizer.translation(in: recognizer.view).x)
    case .ended:
      onEnd(recognizer.velocity(in: recognizer.view).x)
    case .cancelled, .failed:
      onEnd(nil)
    default:
      break
    }
  }

  /// Off through `shouldBegin`, not `isEnabled`: a pan that fails at once lets the rating drag that waits for it go.
  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    let edge: UIRectEdge
    var isEnabled = false
    /// Where the first touch went down, in the window: when the pan asks to begin, its translation doesn't reach back
    /// there. A later finger (a pinch's second) doesn't move it.
    private var start: CGFloat = 0

    init(edge: UIRectEdge) { self.edge = edge }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      if recognizer.numberOfTouches == 0 { start = touch.location(in: touch.window).x }
      return true
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
      guard isEnabled, let pan = recognizer as? UIPanGestureRecognizer, let window = pan.view?.window else { return false }
      return EdgePan.shouldBegin(edge: edge, start: start, translation: pan.translation(in: window), width: window.bounds.width)
    }
  }
}
