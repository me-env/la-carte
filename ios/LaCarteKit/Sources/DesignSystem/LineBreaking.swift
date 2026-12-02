import SwiftUI

// Line breaking (docs/design-system.md, "Line breaking"). SwiftUI `Text` already avoids a one-word last line (it
// behaves like TextKit's `.standard` strategy), never ends a line on "(" or starts one on ")" or "," (Unicode line
// breaking, UAX #14), and hyphenates a word too long for the line. What it lacks is balanced wrapping: no `textWrap`
// option, and `TextRenderer` only draws lines that are already broken. `BalancedLines` adds it.

/// Lays out one text at the narrowest width that keeps its line count, so a wrapped centred text has even lines
/// (CSS `text-wrap: balance`) instead of a full line over a stub. One line, or no width proposed: unchanged.
public struct BalancedLines: Layout {
  /// Off: the text lays out as without this layout (lets a view switch it, e.g. by alignment, keeping its identity).
  public var isEnabled: Bool

  public init(isEnabled: Bool = true) { self.isEnabled = isEnabled }

  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let text = subviews.first else { return .zero }
    guard isEnabled else { return text.sizeThatFits(proposal) }
    return Self.balanced(text, width: proposal.width).size
  }

  public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard let text = subviews.first else { return }
    guard isEnabled else { return text.place(at: bounds.origin, proposal: proposal) }
    let width = Self.balanced(text, width: proposal.width).width
    text.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
               proposal: ProposedViewSize(width: width, height: nil))
  }

  /// The width to propose to the text, and the size it then takes. Bisects between half the width (no balanced
  /// line is shorter: all lines but the last were nearly full) and the full width, to half a point.
  static func balanced(_ text: LayoutSubview, width: CGFloat?) -> (width: CGFloat?, size: CGSize) {
    let full = text.sizeThatFits(ProposedViewSize(width: width, height: nil))
    let oneLine = text.sizeThatFits(.unspecified)
    guard let width, width.isFinite, full.height > oneLine.height + 0.5 else { return (width, full) }
    var low = full.width / 2
    var high = full.width
    while high - low > 0.5 {
      let mid = (low + high) / 2
      if text.sizeThatFits(ProposedViewSize(width: mid, height: nil)).height <= full.height + 0.5 {
        high = mid
      } else {
        low = mid
      }
    }
    return (high, text.sizeThatFits(ProposedViewSize(width: high, height: nil)))
  }
}

extension View {
  /// Even lines for short centred text: card text, titles, empty and caught-up messages (`BalancedLines`).
  public func balancedLines(_ isEnabled: Bool = true) -> some View {
    BalancedLines(isEnabled: isEnabled) { self }
  }
}
