import APIClient

/// A place card's badge row (spec 064): hidden, the station's first line and only whether it has others, so the
/// card can't be solved by looking where its lines cross; revealed, every line.
struct PlaceLines: Equatable {
  let shown: [TransitLine]
  let more: Bool

  init(_ lines: [TransitLine], revealed: Bool) {
    shown = revealed ? lines : Array(lines.prefix(1))
    more = !revealed && lines.count > 1
  }
}
