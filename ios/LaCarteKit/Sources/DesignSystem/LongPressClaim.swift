import SwiftUI
import UIKit

/// A long press that does nothing: the view keeps its own long press, so an enclosing one (Study's menu, spec 046)
/// waits for this one to fail and never opens from the view.
public struct LongPressClaim: UIGestureRecognizerRepresentable {
  public var isEnabled: Bool

  public init(isEnabled: Bool = true) {
    self.isEnabled = isEnabled
  }

  public func makeUIGestureRecognizer(context: Context) -> Recognizer {
    let press = Recognizer()
    press.isEnabled = isEnabled
    return press
  }

  public func updateUIGestureRecognizer(_ recognizer: Recognizer, context: Context) {
    recognizer.isEnabled = isEnabled
  }

  /// Its own class, so the enclosing long press can tell it apart.
  public final class Recognizer: UILongPressGestureRecognizer {}
}
