import DesignSystem
import SwiftUI
import UIKit

/// The long press that opens the Study menu (spec 046), with the light tap a system long-press menu gives. UIKit's,
/// firing on `.began`, so the menu opens while the finger is still down, as a system context menu does. System
/// defaults (0.5 s, 10 pt): a touch that moves first is a drag, a scroll or an edge swipe. Once it begins, UIKit fails
/// the card's tap and rating pan, so lifting doesn't reveal and moving doesn't rate.
struct MenuLongPress: ViewModifier {
  let isEnabled: Bool
  let action: () -> Void
  @State private var presses = 0

  func body(content: Content) -> some View {
    content
      .gesture(
        Recognizer(isEnabled: isEnabled) {
          presses += 1
          action()
        }
      )
      .sensoryFeedback(.impact(weight: .light), trigger: presses)
  }

  struct Recognizer: UIGestureRecognizerRepresentable {
    var isEnabled: Bool
    var onBegan: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
      let press = UILongPressGestureRecognizer()
      press.delegate = context.coordinator
      press.isEnabled = isEnabled
      return press
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
      recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
      if recognizer.state == .began { onBegan() }
    }

    /// A view that claims its own long press (editable text, the caught-up logo) keeps it: the menu doesn't begin on a
    /// touch a `LongPressClaim` receives. Checked at 0.5 s, when the touch's recognizers are settled, so it never races.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
      private weak var touch: UITouch?

      func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        self.touch = touch
        return true
      }

      func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        !(touch?.gestureRecognizers ?? []).contains { $0 is LongPressClaim.Recognizer }
      }
    }
  }
}
