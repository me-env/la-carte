import DesignSystem
import SwiftUI

/// Every map card's stage (spec 061): its three subviews, title, map and answer, stacked so that the map has one frame
/// and one centre on every map card, whatever the title and answer hold. The map is `mapCardHeight` tall, centred in
/// the stage and lifted `placeOpticalLift`; the title hangs `placeMapGap` above it, the answer `placeAnswerGap` under
/// it. An empty (zero-height) title or answer takes no gap.
struct MapCardStage: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard subviews.count == 3 else { return }
    let width = ProposedViewSize(width: bounds.width, height: nil)
    let (title, map, answer) = (subviews[0], subviews[1], subviews[2])
    let titleHeight = title.sizeThatFits(width).height
    let frame = Self.mapFrame(
      stage: bounds.height,
      title: Self.slot(titleHeight, gap: Theme.Station.placeMapGap),
      answer: Self.slot(answer.sizeThatFits(width).height, gap: Theme.Station.placeAnswerGap)
    )
    let top = bounds.minY + frame.top
    let titleGap = titleHeight > 0 ? Theme.Station.placeMapGap : 0
    title.place(at: CGPoint(x: bounds.midX, y: top - titleGap), anchor: .bottom, proposal: width)
    map.place(
      at: CGPoint(x: bounds.midX, y: top), anchor: .top,
      proposal: ProposedViewSize(width: bounds.width, height: frame.height)
    )
    answer.place(
      at: CGPoint(x: bounds.midX, y: top + frame.height + Theme.Station.placeAnswerGap), anchor: .top, proposal: width
    )
  }

  /// A slot's height: its content and the gap to the map, or nothing.
  static func slot(_ content: CGFloat, gap: CGFloat) -> CGFloat {
    content > 0 ? content + gap : 0
  }

  /// The map's top in the stage and its height. Both slots get the taller one's height, so the map sits at the stage's
  /// centre lifted by `placeOpticalLift`. A short stage shrinks the map to keep both slots whole, never under
  /// `mapCardMinHeight`; past that the three stack from `Spacing.m` under the stage's top.
  static func mapFrame(stage: CGFloat, title: CGFloat, answer: CGFloat) -> (top: CGFloat, height: CGFloat) {
    let lift = Theme.Station.placeOpticalLift
    let slot = max(title, answer)
    let height = min(max(stage - 2 * slot - 2 * lift, Theme.Station.mapCardMinHeight), Theme.Station.mapCardHeight)
    // Decided on the clamp, not on the centred top: in the shrink band that top equals `slot` up to rounding.
    let fits = stage - 2 * slot - 2 * lift >= Theme.Station.mapCardMinHeight
    return fits ? ((stage - height) / 2 - lift, height) : (Theme.Spacing.m + title, height)
  }
}
