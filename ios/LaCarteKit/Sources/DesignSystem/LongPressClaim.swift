import SwiftUI
import UIKit

/// Marks a view that keeps its own long press: an enclosing one (Study's menu, spec 046) doesn't begin on a touch this
/// recognizer receives. It calls `onBegan` (if any) when the hold begins, and recognizes alongside everything, so
/// without `onBegan` a tap, a drag or a scroll after a hold still works; with it, the hold's own action decides (Study's
/// text starts an edit, which turns the rating drag off).
public struct LongPressClaim: UIGestureRecognizerRepresentable {
  public var isEnabled: Bool
  public var onBegan: (() -> Void)?

  public init(isEnabled: Bool = true, onBegan: (() -> Void)? = nil) {
    self.isEnabled = isEnabled
    self.onBegan = onBegan
  }

  public func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

  public func makeUIGestureRecognizer(context: Context) -> Recognizer {
    let press = Recognizer()
    press.delegate = context.coordinator
    press.isEnabled = isEnabled
    return press
  }

  public func updateUIGestureRecognizer(_ recognizer: Recognizer, context: Context) {
    recognizer.isEnabled = isEnabled
  }

  public func handleUIGestureRecognizerAction(_ recognizer: Recognizer, context: Context) {
    if recognizer.state == .began { onBegan?() }
  }

  public final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    public func gestureRecognizer(
      _ recognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
      true
    }
  }

  /// Its own class, so the enclosing long press can tell it apart.
  public final class Recognizer: UILongPressGestureRecognizer {}
}
