import SwiftUI

/// The loading cue (spec 067): nothing for a fast load, a system spinner once the wait passes 2 s. The delay is
/// purely visual, so it lives here rather than in a reducer.
public struct DelayedProgress: View {
  static let delay = Duration.seconds(2)

  @State private var isShown = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  public init() {}

  public var body: some View {
    Color.clear
      .overlay {
        if isShown {
          ProgressView()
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
  DelayedProgress()
    .background(Theme.background)
}
