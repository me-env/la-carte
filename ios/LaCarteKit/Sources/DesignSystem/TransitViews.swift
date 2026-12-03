import APIClient
import SwiftUI

/// A line's roundel (spec 039): its label in `textColor` on its colour, a circle, or a capsule for a longer label
/// ("3bis"). The colours are the data's, unaltered in every theme. `size` is at the default text size and scales
/// with it; the label is never scaled down or cut.
public struct LineRoundel: View {
  let line: TransitLine
  let size: CGFloat
  let font: Font
  @ScaledMetric(relativeTo: .headline) private var unit: CGFloat = 1

  public init(line: TransitLine, size: CGFloat = Theme.Station.roundel, font: Font = Theme.Station.roundelFont) {
    self.line = line
    self.size = size
    self.font = font
  }

  public var body: some View {
    let diameter = size * unit
    let isCapsule = line.line.count > 2
    Text(line.line)
      .font(font)
      .foregroundStyle(Color(hex: line.textColor))
      .lineLimit(1)
      .fixedSize()
      .padding(.horizontal, isCapsule ? Theme.Station.capsulePadding * diameter / Theme.Station.roundel : 0)
      .frame(minWidth: diameter)
      .frame(height: diameter)
      // Its own width even in the strip's narrower dot column, which it overhangs centred.
      .fixedSize()
      .background(Color(hex: line.color), in: Capsule(style: .circular))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(line.line)
  }
}

/// A `neighbours` card (spec 039): the line's roundel heading one stroke in its colour through each stop's dot, the
/// stop names beside the dots and `stops[hidden]` as "?" until revealed, the termini as "↑"/"↓" rows at the stroke's
/// ends. Revealing changes that label only: its row is laid out for both the "?" and the name, so nothing moves.
public struct TransitStrip: View {
  let transit: Transit
  let revealed: Bool
  @ScaledMetric(relativeTo: .headline) private var column = Theme.Station.roundel
  @ScaledMetric(relativeTo: .title3) private var rowPitch = Theme.Station.rowPitch
  @ScaledMetric(relativeTo: .subheadline) private var terminusPitch = Theme.Station.terminusPitch

  public init(transit: Transit, revealed: Bool) {
    self.transit = transit
    self.revealed = revealed
  }

  public var body: some View {
    let layout = Layout(transit)
    VStack(alignment: .leading, spacing: 0) {
      if let line = transit.line {
        // With a `from` row, the stroke starts at the roundel's bottom edge; without, at the first dot.
        LineRoundel(line: line)
          .frame(width: column)
          .padding(.bottom, layout.from == nil ? Theme.Spacing.s : 0)
          .accessibilityIdentifier("study.strip.roundel")
      }
      if let from = layout.from {
        terminus("↑ \(from)", strokeAbove: true, strokeBelow: true)
          .accessibilityIdentifier("study.strip.from")
      }
      ForEach(layout.rows) { row in
        stop(row)
      }
      if let to = layout.to {
        terminus("↓ \(to)", strokeAbove: true, strokeBelow: false)
          .accessibilityIdentifier("study.strip.to")
      }
    }
    .frame(maxWidth: Theme.Station.maxWidth, alignment: .leading)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(layout.accessibilityLabel(revealed: revealed))
    .accessibilityIdentifier("study.strip")
  }

  private var color: Color { Color(hex: transit.line?.color ?? "") }

  private func stop(_ row: Layout.Row) -> some View {
    Group {
      if row.isHidden {
        // Laid out for both the "?" and the name, so nothing moves; only the one shown is drawn and in the tree.
        ZStack(alignment: .leading) {
          Text("?").font(Theme.Station.hiddenFont).hidden()
          Text(row.name).font(Theme.Station.revealedFont).hidden()
        }
        .overlay(alignment: .leading) {
          if revealed {
            Text(row.name)
              .font(Theme.Station.revealedFont)
              .transition(.opacity)
              .accessibilityIdentifier("study.back")
          } else {
            Text("?")
              .font(Theme.Station.hiddenFont)
              .transition(.opacity)
          }
        }
        // The row's frame is its elements' union: this one spans the slot, so it doesn't change on reveal either.
        .background { Color.clear.accessibilityElement().accessibilityHidden(true) }
        .foregroundStyle(Theme.ink)
        .animation(Theme.Motion.standard, value: revealed)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(revealed ? row.name : "?")
        .accessibilityIdentifier("study.strip.hidden")
      } else {
        Text(row.name)
          .font(Theme.Station.stopFont)
          .foregroundStyle(Theme.recededInk)
          .accessibilityIdentifier("study.strip.stop")
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(.vertical, Theme.Spacing.s)
    .frame(maxWidth: .infinity, minHeight: rowPitch, alignment: .leading)
    .padding(.leading, column + Theme.Spacing.m)
    .background(alignment: .leading) {
      stroke(above: row.strokeAbove, below: row.strokeBelow)
    }
    .overlay(alignment: .leading) {
      let size = row.isHidden ? Theme.Station.hiddenDot : Theme.Station.dot
      Circle()
        .fill(Theme.background)
        .overlay { Circle().strokeBorder(color, lineWidth: Theme.Station.dotRing) }
        .frame(width: size, height: size)
        .frame(width: column)
    }
  }

  private func terminus(_ text: String, strokeAbove: Bool, strokeBelow: Bool) -> some View {
    Text(text)
      .font(Theme.Station.terminusFont)
      .foregroundStyle(Theme.recededInk)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.vertical, Theme.Spacing.xs)
      .frame(maxWidth: .infinity, minHeight: terminusPitch, alignment: .leading)
      .padding(.leading, column + Theme.Spacing.m)
      .background(alignment: .leading) {
        stroke(above: strokeAbove, below: strokeBelow)
      }
  }

  /// The stroke through a row's middle: its upper and lower halves.
  private func stroke(above: Bool, below: Bool) -> some View {
    VStack(spacing: 0) {
      Rectangle().fill(above ? color : .clear)
      Rectangle().fill(below ? color : .clear)
    }
    .frame(width: Theme.Station.stroke)
    .frame(width: column)
  }

  /// What the strip draws, from the server's `Transit` (spec 039 AC 19): with no terminus beyond an end stop, the
  /// stroke stops at that stop's dot.
  struct Layout: Equatable {
    var rows: [Row]
    var from: String?
    var to: String?
    var line: String?

    struct Row: Equatable, Identifiable {
      var id: Int
      var name: String
      var isHidden: Bool
      var strokeAbove: Bool
      var strokeBelow: Bool
    }

    init(_ transit: Transit) {
      from = transit.from
      to = transit.to
      line = transit.line?.line
      let last = transit.stops.count - 1
      rows = transit.stops.enumerated().map { index, name in
        Row(
          id: index,
          name: name,
          isHidden: index == transit.hidden,
          strokeAbove: index > 0 || transit.from != nil,
          strokeBelow: index < last || transit.to != nil
        )
      }
    }

    /// "Line 1, toward Château de Vincennes: Palais Royal–Musée du Louvre, …, unknown station, …" (spec 039). Before
    /// reveal, a hidden last stop is never the direction: the label would name the answer.
    func accessibilityLabel(revealed: Bool) -> String {
      let toward = to ?? rows.last.flatMap { $0.isHidden && !revealed ? nil : $0.name }
      let stops = rows.map { $0.isHidden && !revealed ? "unknown station" : $0.name }
      let heading = ["Line \(line ?? "")", toward.map { "toward \($0)" }].compactMap(\.self).joined(separator: ", ")
      return "\(heading): \(stops.joined(separator: ", "))"
    }
  }
}

/// A station's roundels in a centred wrapping row (spec 039). On a lines card they start as same-size empty circles
/// with "?", centred in their slot, so a capsule ("3bis") isn't given away; each slot keeps its filled roundel's width,
/// so the row never moves on reveal.
public struct TransitLinesRow: View {
  let lines: [TransitLine]
  let revealed: Bool
  let size: CGFloat
  let font: Font
  let roundelIdentifier: String
  @ScaledMetric(relativeTo: .headline) private var unit: CGFloat = 1

  public init(
    lines: [TransitLine], revealed: Bool, size: CGFloat = Theme.Station.roundelLarge,
    font: Font = Theme.Station.roundelLargeFont, roundelIdentifier: String
  ) {
    self.lines = lines
    self.revealed = revealed
    self.size = size
    self.font = font
    self.roundelIdentifier = roundelIdentifier
  }

  public var body: some View {
    WrappingRow(spacing: Theme.Spacing.s) {
      ForEach(lines, id: \.self) { line in
        LineRoundel(line: line, size: size, font: font)
          .opacity(revealed ? 1 : 0)
          .overlay {
            Circle()
              .strokeBorder(Theme.recededInk, lineWidth: Theme.Station.emptyRing)
              .overlay {
                Text("?")
                  .font(font)
                  .foregroundStyle(Theme.recededInk)
              }
              .frame(width: size * unit, height: size * unit)
              .opacity(revealed ? 0 : 1)
          }
          .animation(Theme.Motion.standard, value: revealed)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(revealed ? line.line : "?")
          .accessibilityIdentifier(roundelIdentifier)
      }
    }
  }
}

/// Views in rows that wrap to the proposed width, each row centred.
struct WrappingRow: Layout {
  var spacing: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let rows = rows(subviews, width: proposal.width ?? .infinity)
    let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
    return CGSize(width: rows.map(\.width).max() ?? 0, height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var y = bounds.minY
    for row in rows(subviews, width: bounds.width) {
      var x = bounds.midX - row.width / 2
      for index in row.indices {
        let size = subviews[index].sizeThatFits(.unspecified)
        subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
        x += size.width + spacing
      }
      y += row.height + spacing
    }
  }

  private func rows(_ subviews: Subviews, width: CGFloat) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
    var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
    for (index, subview) in subviews.enumerated() {
      let size = subview.sizeThatFits(.unspecified)
      if let last = rows.indices.last, rows[last].width + spacing + size.width <= width {
        rows[last].indices.append(index)
        rows[last].width += spacing + size.width
        rows[last].height = max(rows[last].height, size.height)
      } else {
        rows.append(([index], size.width, size.height))
      }
    }
    return rows
  }
}

#Preview("Strips") {
  ScrollView {
    VStack(spacing: Theme.Spacing.xl) {
      ForEach([Card].transitFixtures.compactMap(\.transit).filter { $0.angle == .neighbours }, id: \.stops) {
        TransitStrip(transit: $0, revealed: false)
      }
    }
    .padding(Theme.Spacing.l)
  }
  .background(Theme.background)
}

#Preview("Lines") {
  VStack(spacing: Theme.Spacing.l) {
    let lines = [Card].transitFixtures.last?.transit?.lines ?? []
    TransitLinesRow(lines: lines, revealed: false, roundelIdentifier: "preview.roundel")
    TransitLinesRow(lines: lines, revealed: true, roundelIdentifier: "preview.roundel")
  }
  .padding(Theme.Spacing.l)
  .frame(maxWidth: .infinity, maxHeight: .infinity)
  .background(Theme.background)
}
