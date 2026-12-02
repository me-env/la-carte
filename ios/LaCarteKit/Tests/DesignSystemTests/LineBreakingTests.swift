import SwiftUI
import Testing
import UIKit

@testable import DesignSystem

/// Line breaking (docs/design-system.md): balanced centred text.
@MainActor
struct LineBreakingTests {
  @Test func balancedTextKeepsItsLinesButNarrows() throws {
    let text = Text("What is the largest planet in the Solar System?").font(.largeTitle)
    let column = ProposedViewSize(width: 354, height: nil)
    let plain = ImageRenderer(content: text)
    plain.proposedSize = column
    let balanced = ImageRenderer(content: text.balancedLines())
    balanced.proposedSize = column
    let plainSize = try #require(plain.uiImage).size
    let balancedSize = try #require(balanced.uiImage).size
    #expect(balancedSize.height == plainSize.height)  // same number of lines
    #expect(balancedSize.width < plainSize.width)  // lines evened out
  }

  @Test func oneLineIsUnchanged() throws {
    let text = Text("la mer").font(.largeTitle)
    let column = ProposedViewSize(width: 354, height: nil)
    let plain = ImageRenderer(content: text)
    plain.proposedSize = column
    let balanced = ImageRenderer(content: text.balancedLines())
    balanced.proposedSize = column
    #expect(try #require(balanced.uiImage).size == #require(plain.uiImage).size)
  }

  /// The cost guard: one bisection per proposed width (about a dozen text measurements), however often the screen
  /// lays out again. Without the cache `placeSubviews` bisected again and every later pass redid both, which made
  /// rating a card slow (1.0.3).
  @Test func balancingMeasuresOncePerWidth() {
    let screen = Screen()
    let window = Self.show(screen)
    defer { window.isHidden = true }
    let first = screen.measurements
    #expect(first > 2)  // it wrapped, so it bisected
    // Once, not twice: full, one line, ~10 halvings and the result is about 14; a second bisection of the same width
    // would double it. Loose on purpose (the halvings depend on the font's width); the `==` below is the real guard.
    #expect(first < 2 * 14)
    for height in 1...5 {
      screen.spacer = CGFloat(height * 10)  // the parent lays out again, the text's width is unchanged
      window.layoutIfNeeded()
    }
    #expect(screen.measurements == first)
  }

  /// A cached width is dropped when the text changes: the new text is balanced as a fresh one is.
  @Test func changedTextIsBalancedAgain() {
    let long = "Which treaty, signed in 1648 in Osnabrück and Münster, ended the Thirty Years' War in Europe?"
    let screen = Screen()
    let window = Self.show(screen)
    defer { window.isHidden = true }
    screen.text = long
    window.layoutIfNeeded()
    let fresh = Screen()
    fresh.text = long
    let freshWindow = Self.show(fresh)
    defer { freshWindow.isHidden = true }
    #expect(screen.textSize == fresh.textSize)
    #expect(screen.textSize.height > 100)  // the long text's lines, not the short one's
  }

  /// A cached width is dropped when the environment changes: a larger type size is balanced as a fresh one is.
  @Test func changedTypeSizeIsBalancedAgain() {
    let screen = Screen()
    let window = Self.show(screen)
    defer { window.isHidden = true }
    let before = screen.textSize
    screen.typeSize = .xxxLarge
    window.layoutIfNeeded()
    let fresh = Screen()
    fresh.typeSize = .xxxLarge
    let freshWindow = Self.show(fresh)
    defer { freshWindow.isHidden = true }
    #expect(screen.textSize == fresh.textSize)
    #expect(screen.textSize.height > before.height)  // the larger size's lines, not the cached ones
  }

  private static func show(_ screen: Screen) -> UIWindow {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    window.rootViewController = UIHostingController(rootView: ScreenView(screen: screen))
    window.makeKeyAndVisible()
    window.layoutIfNeeded()
    return window
  }
}

/// A balanced text under a spacer the tests resize, counting the text's measurements.
@Observable
private final class Screen {
  var text = "What is the largest planet in the Solar System?"
  var spacer: CGFloat = 0
  var typeSize = DynamicTypeSize.large
  @ObservationIgnored var measurements = 0
  @ObservationIgnored var textSize = CGSize.zero
}

private struct ScreenView: View {
  let screen: Screen

  var body: some View {
    VStack {
      Color.clear.frame(height: screen.spacer)
      Counting(screen: screen) {
        Text(screen.text).font(.largeTitle)
      }
      .onGeometryChange(for: CGSize.self, of: \.size) { screen.textSize = $0 }
      .balancedLines()
      .environment(\.dynamicTypeSize, screen.typeSize)
      .padding(.horizontal, 24)
    }
  }
}

/// Passes its one subview through, counting each measurement.
private struct Counting: Layout {
  let screen: Screen

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    screen.measurements += 1
    return subviews[0].sizeThatFits(proposal)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews[0].place(at: bounds.origin, proposal: proposal)
  }
}
