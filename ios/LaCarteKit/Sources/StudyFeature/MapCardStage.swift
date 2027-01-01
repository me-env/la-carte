import DesignSystem
import SwiftUI

/// Every map card's stage (spec 061 N1): one block, the title box, `placeMapGap`, the map, `placeAnswerGap`, the answer
/// box, centred in the stage, at least `placeTitleHeadroom` under its top. Both boxes have
/// fixed heights (their worst case, N2, N3), so the map's band and the result line sit at the same y on every map card
/// (N10). A map shorter than its band (049's square) sits at the band's bottom and the title follows it down, so the
/// title still hugs the map (N14); unless `pinsMapTop`: a 052 card's fallback square sits at the band's top, so nothing
/// moves when the network map arrives.
struct MapCardStage: Layout {
  var pinsMapTop = false

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard subviews.count == 3 else { return }
    let width = ProposedViewSize(width: bounds.width, height: nil)
    let (title, map, answer) = (subviews[0], subviews[1], subviews[2])
    let titleHeight = title.sizeThatFits(width).height
    let block = Self.block(stage: bounds.height, title: titleHeight, answer: answer.sizeThatFits(width).height)
    let band = ProposedViewSize(width: bounds.width, height: block.map)
    let mapHeight = min(map.sizeThatFits(band).height, block.map)
    let bandTop = bounds.minY + block.top + titleHeight + Theme.Station.placeMapGap
    let mapTop = bandTop + Self.mapOffset(band: block.map, map: mapHeight, pinnedTop: pinsMapTop)
    title.place(
      at: CGPoint(x: bounds.midX, y: mapTop - Theme.Station.placeMapGap - titleHeight), anchor: .top, proposal: width
    )
    map.place(
      at: CGPoint(x: bounds.midX, y: mapTop), anchor: .top, proposal: ProposedViewSize(width: bounds.width, height: mapHeight)
    )
    answer.place(
      at: CGPoint(x: bounds.midX, y: bandTop + block.map + Theme.Station.placeAnswerGap), anchor: .top, proposal: width
    )
  }

  /// The map's offset in its band (and the title's with it): 0 when pinned to the top, else bottom-aligned.
  static func mapOffset(band: CGFloat, map: CGFloat, pinnedTop: Bool) -> CGFloat {
    pinnedTop ? 0 : band - map
  }

  /// The block's top in the stage and the map band's height: what the stage leaves once both boxes, both gaps and
  /// `placeTitleHeadroom` over the title are whole, between `mapCardMinHeight` and `mapCardHeight` (spec 061 N12:
  /// 455.3 on an iPhone 17 Pro). The block is centred, never closer than the headroom to the stage's top; when only
  /// the minimum map fits, the headroom gives way first so the block stays whole; under it, it starts `Spacing.m` down.
  static func block(stage: CGFloat, title: CGFloat, answer: CGFloat) -> (top: CGFloat, map: CGFloat) {
    let headroom = Theme.Station.placeTitleHeadroom
    let room = stage - title - answer - Theme.Station.placeMapGap - Theme.Station.placeAnswerGap
    let map = min(max(room - headroom, Theme.Station.mapCardMinHeight), Theme.Station.mapCardHeight)
    guard room >= Theme.Station.mapCardMinHeight else { return (Theme.Spacing.m, map) }
    return (max((room - map) / 2, min(headroom, room - map)), map)
  }
}
