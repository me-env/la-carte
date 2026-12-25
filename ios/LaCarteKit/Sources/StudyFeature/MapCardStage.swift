import DesignSystem
import SwiftUI

/// Every map card's stage (spec 061 N1): one block, the title box, `placeMapGap`, the map, `placeAnswerGap`, the answer
/// box, centred in the stage and lifted `placeOpticalLift`. Both boxes have fixed heights (their worst case, N2, N3), so
/// the name, the badges, the map and the result line sit at the same y on every map card.
struct MapCardStage: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard subviews.count == 3 else { return }
    let width = ProposedViewSize(width: bounds.width, height: nil)
    let (title, map, answer) = (subviews[0], subviews[1], subviews[2])
    let titleHeight = title.sizeThatFits(width).height
    let block = Self.block(stage: bounds.height, title: titleHeight, answer: answer.sizeThatFits(width).height)
    let mapTop = bounds.minY + block.top + titleHeight + Theme.Station.placeMapGap
    title.place(at: CGPoint(x: bounds.midX, y: bounds.minY + block.top), anchor: .top, proposal: width)
    map.place(
      at: CGPoint(x: bounds.midX, y: mapTop), anchor: .top, proposal: ProposedViewSize(width: bounds.width, height: block.map)
    )
    answer.place(
      at: CGPoint(x: bounds.midX, y: mapTop + block.map + Theme.Station.placeAnswerGap), anchor: .top, proposal: width
    )
  }

  /// The block's top in the stage and the map's height: `mapCardHeight`, or what the stage leaves once both boxes and
  /// both gaps are whole, never under `mapCardMinHeight`. The block is centred and lifted, never above the stage's top;
  /// past the minimum it starts `Spacing.m` under it.
  static func block(stage: CGFloat, title: CGFloat, answer: CGFloat) -> (top: CGFloat, map: CGFloat) {
    let room = stage - title - answer - Theme.Station.placeMapGap - Theme.Station.placeAnswerGap
    let map = min(max(room, Theme.Station.mapCardMinHeight), Theme.Station.mapCardHeight)
    guard room >= Theme.Station.mapCardMinHeight else { return (Theme.Spacing.m, map) }
    return (max((room - map) / 2 - Theme.Station.placeOpticalLift, 0), map)
  }
}
