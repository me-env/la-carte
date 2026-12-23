import SwiftUI

/// A city base's water and parks shaped for one zoom bucket (`GeoShape.cityBase`), as unit paths, and drawn the one
/// way every map draws them (spec 057 decision 3): the place map, the station map and the geo map's Paris.
struct CityBase {
  var water: [Path]
  var parks: [Path]
  /// The shore's clip in units (`GeoShape.shoreBox`).
  var shoreBox: CGRect

  /// `bound` is the base's clip, ±units: 1.6 on the network map, 1.14 on a station map's window.
  init(water: [[[Double]]], parks: [[[Double]]], bound: Double, unitsPerPt: Double) {
    let shaped = GeoShape.cityBase(water: water, parks: parks, unitsPerPt: unitsPerPt)
    self.water = shaped.water.map(Self.polygon)
    self.parks = shaped.parks.map(Self.polygon)
    shoreBox = GeoShape.shoreBox(bound: bound, unitsPerPt: unitsPerPt)
  }

  /// Parks, then the water's fill, then its shore, kept off the base's clip (N2).
  func draw(in context: inout GraphicsContext, transform: CGAffineTransform) {
    let even = FillStyle(eoFill: true)
    for park in parks {
      context.fill(park.applying(transform), with: .style(Theme.Station.mapPark), style: even)
    }
    let water = water.map { $0.applying(transform) }
    for ring in water {
      context.fill(ring, with: .style(Theme.Station.mapSea), style: even)
    }
    var shore = context
    shore.clip(to: Path(shoreBox.applying(transform)))
    let line = StrokeStyle(lineWidth: Theme.Station.geoShore, lineCap: .round, lineJoin: .round)
    for ring in water {
      shore.stroke(ring, with: .style(Theme.Station.mapCoast), style: line)
    }
  }

  private static func polygon(_ rings: [[Double]]) -> Path {
    Path { path in
      for ring in rings {
        path.addLines(stride(from: 0, to: ring.count - 1, by: 2).map { CGPoint(x: ring[$0], y: ring[$0 + 1]) })
        path.closeSubpath()
      }
    }
  }
}
