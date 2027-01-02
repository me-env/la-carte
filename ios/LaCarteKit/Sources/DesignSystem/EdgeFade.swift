import SwiftUI

/// How a map's edges fade to clear, one source for the mask's gradients and for the opacity a landmark reads off them
/// (spec 066 decision 8): opacity stops along each axis, clear over `mapFeatherLip` at both ends.
enum EdgeFade: Equatable {
  /// A map card's slot (spec 061): opaque `fades` in from each side, linear from the lip.
  case card(EdgeInsets)
  /// `StationMap.featherMask`: opaque `mapFeather` in from every side, 25 % halfway (spec 049, 057 N7).
  case feather

  /// The opacity along an axis of `length` points: `(location 0…1, opacity)`, rising from each end.
  func stops(_ length: CGFloat, horizontal: Bool) -> [(location: CGFloat, opacity: CGFloat)] {
    let length = max(length, 1)
    switch self {
    case .card(let fades):
      let (start, end) = horizontal ? (fades.leading, fades.trailing) : (fades.top, fades.bottom)
      let lip = min(Theme.Station.mapFeatherLip / length, 0.5)
      let first = max(min(start / length, 0.5), lip)
      let last = max(1 - end / length, first)
      return [(0, 0), (lip, 0), (first, 1), (last, 1), (max(1 - lip, last), 0), (1, 0)]
    case .feather:
      let band = min(Theme.Station.mapFeather / length, 0.5)
      let lip = min(Theme.Station.mapFeatherLip / length, band / 2)
      return [
        (0, 0), (lip, 0), (band / 2, 0.25), (band, 1), (1 - band, 1), (1 - band / 2, 0.25), (1 - lip, 0), (1, 0),
      ]
    }
  }

  /// The opacity at `position` points along the axis (0 outside it), as the gradient interpolates its stops.
  func opacity(at position: CGFloat, of length: CGFloat, horizontal: Bool) -> CGFloat {
    let x = position / max(length, 1)
    guard x > 0, x < 1 else { return 0 }
    let stops = stops(length, horizontal: horizontal)
    for (a, b) in zip(stops, stops.dropFirst()) where x <= b.location {
      let span = b.location - a.location
      return span > 0 ? a.opacity + (b.opacity - a.opacity) * (x - a.location) / span : b.opacity
    }
    return 0
  }

  /// The lowest opacity over `box` in a `size` frame: the profile rises from each end, so on each axis it is the
  /// lower of the box's two edges; 0 once the box touches or crosses the frame's edge.
  func opacity(over box: CGRect, in size: CGSize) -> CGFloat {
    let (w, h) = (size.width, size.height)
    let x = min(opacity(at: box.minX, of: w, horizontal: true), opacity(at: box.maxX, of: w, horizontal: true))
    let y = min(opacity(at: box.minY, of: h, horizontal: false), opacity(at: box.maxY, of: h, horizontal: false))
    return x * y
  }

  /// The mask: clear where the map fades, opaque inside.
  var mask: some View {
    GeometryReader { proxy in
      gradient(proxy.size.width, horizontal: true).mask(gradient(proxy.size.height, horizontal: false))
    }
  }

  private func gradient(_ length: CGFloat, horizontal: Bool) -> LinearGradient {
    LinearGradient(
      stops: stops(length, horizontal: horizontal).map { .init(color: .black.opacity($0.opacity), location: $0.location) },
      startPoint: horizontal ? .leading : .top, endPoint: horizontal ? .trailing : .bottom
    )
  }
}
