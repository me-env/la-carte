import SwiftUI
import UIKit

/// Marks a view that keeps its own long press: an enclosing one (Study's menu, spec 046) doesn't begin on a touch this
/// recognizer receives. It does nothing and recognizes alongside everything, so a tap, a drag or a scroll after a hold
/// still works.
public struct LongPressClaim: UIGestureRecognizerRepresentable {
  public var isEnabled: Bool

  public init(isEnabled: Bool = true) {
    self.isEnabled = isEnabled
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
