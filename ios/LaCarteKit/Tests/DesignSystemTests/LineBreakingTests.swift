import SwiftUI
import Testing

@testable import DesignSystem

/// Line breaking (docs/design-system.md): soft hyphens in long words only, and balanced centred text.
@MainActor
struct LineBreakingTests {
  let softHyphen: Character = "\u{00AD}"

  @Test func shortWordsAreLeftAlone() {
    #expect("What is the largest planet in the Solar System?".hyphenated() == "What is the largest planet in the Solar System?")
    #expect("serendipity".hyphenated(minLength: 12) == "serendipity")
  }

  @Test func longWordsGetSoftHyphensAndReadTheSame() {
    for word in ["internationalization", "Donaudampfschifffahrtsgesellschaft"] {
      let hyphenated = word.hyphenated()
      #expect(hyphenated.contains(softHyphen))
      #expect(hyphenated.filter { $0 != softHyphen } == word)
      // At least `keep` (4) characters stay on each side of every break.
      let pieces = hyphenated.split(separator: softHyphen)
      #expect(pieces.first!.count >= 4 && pieces.last!.count >= 4)
    }
  }

  @Test func onlyTheLongWordInASentenceChanges() {
    let hyphenated = "The internationalization team".hyphenated()
    #expect(hyphenated.hasPrefix("The inter"))
    #expect(hyphenated.hasSuffix("tion team"))
    #expect(hyphenated.filter { $0 != softHyphen } == "The internationalization team")
  }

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
