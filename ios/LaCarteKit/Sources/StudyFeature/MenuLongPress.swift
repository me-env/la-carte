import SwiftUI

/// The long press that opens the Study menu (spec 046), with the light tap a system long-press menu gives. The system
/// defaults (0.5 s, 10 pt): a touch that moves first is a drag, a scroll or an edge swipe.
struct MenuLongPress: ViewModifier {
  let isEnabled: Bool
  let action: () -> Void
  @State private var presses = 0

  func body(content: Content) -> some View {
    content
      .gesture(
        LongPressGesture().onEnded { _ in
          presses += 1
          action()
        },
        isEnabled: isEnabled
      )
      .sensoryFeedback(.impact(weight: .light), trigger: presses)
  }
}
