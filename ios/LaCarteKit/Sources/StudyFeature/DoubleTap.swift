import SwiftUI
import UIKit

/// A revealed card's double tap (spec 050 edit on its text, the quick report elsewhere), in UIKit. SwiftUI's
/// `TapGesture(count: 2)` held a touch that came down within its window, so a rating drag started right after a tap was
/// lost (QA 061 bug C). This one fails as soon as the touch moves beyond the tap slop and never holds back the rating
/// pan, which needs movement to begin. On the card's text, the text's own double tap (`isOnText`) wins over the card's.
struct DoubleTap: UIGestureRecognizerRepresentable {
  var isEnabled: Bool
  var isOnText = false
  var action: () -> Void

  func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(isOnText: isOnText) }

  func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
    let tap = UITapGestureRecognizer()
    tap.numberOfTapsRequired = 2
    tap.delegate = context.coordinator
    tap.isEnabled = isEnabled
    return tap
  }

  func updateUIGestureRecognizer(_ recognizer: UITapGestureRecognizer, context: Context) {
    recognizer.isEnabled = isEnabled
  }

  func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
    if recognizer.state == .ended { action() }
  }

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    let isOnText: Bool

    init(isOnText: Bool) { self.isOnText = isOnText }

    func gestureRecognizer(
      _ recognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
      other.delegate is RatingPan.Coordinator
    }

    func gestureRecognizer(
      _ recognizer: UIGestureRecognizer,
      shouldRequireFailureOf other: UIGestureRecognizer
    ) -> Bool {
      !isOnText && (other.delegate as? Coordinator)?.isOnText == true
    }
  }
}
