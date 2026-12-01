import SwiftUI
import Testing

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
}
