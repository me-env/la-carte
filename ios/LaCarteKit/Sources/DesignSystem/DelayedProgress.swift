import SwiftUI

/// The loading cue (spec 067): nothing for a fast load, a system spinner once the wait passes 2 s. The delay is
/// purely visual, so it lives here rather than in a reducer.
public struct DelayedProgress: View {
  static let delay = Duration.seconds(2)

  @State private var isShown = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private let accessibilityIdentifier: String

  /// The identifier goes on the spinner only, so a UI test sees it exactly when the spinner shows.
  public init(accessibilityIdentifier: String) {
    self.accessibilityIdentifier = accessibilityIdentifier
  }

  public var body: some View {
    Color.clear
      .overlay {
        if isShown {
          ProgressView()
            .accessibilityIdentifier(accessibilityIdentifier)
            .transition(.opacity)
        }
      }
      .task {
        guard (try? await Task.sleep(for: Self.delay)) != nil else { return }
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) { isShown = true }
      }
  }
}

#Preview {
  DelayedProgress(accessibilityIdentifier: "preview.loading")
    .background(Theme.background)
}
