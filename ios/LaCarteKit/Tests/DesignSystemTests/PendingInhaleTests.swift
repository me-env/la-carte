import CoreGraphics
import Testing

@testable import DesignSystem

/// The pending pick's re-measure (spec 061 QA bug 4): a rounding-error move is no move, so it can't loop.
@MainActor
struct PendingInhaleTests {
  typealias Pick = PendingInhale.Pick

  @Test func aRoundingErrorIsNoMove() {
    let size = CGSize(width: 402, height: 778)
    let pick = Pick(id: "a", point: CGPoint(x: 252.33333333333334, y: 412.3333333333333), size: size)
    #expect(pick.isSame(as: Pick(id: "a", point: CGPoint(x: 252.33333333333337, y: 412.3333333333333), size: size)))
    #expect(!pick.isSame(as: Pick(id: "a", point: CGPoint(x: 252.9, y: 412.3333333333333), size: size)))
    #expect(!pick.isSame(as: Pick(id: "b", point: pick.point, size: size)))
  }
}
