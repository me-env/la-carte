import SwiftUI

/// A city base's water and parks shaped for one zoom bucket (`GeoShape.cityBase`), as unit paths, and drawn the one
/// way every map draws them (spec 057 decision 3, N6): the place map, the station map and the geo map's Paris. Parks
/// go under the roads, flat water over them, so no road crosses a river.
struct CityBase {
  var water: [Path]
  var parks: [Path]

  init(water: [[[Double]]], parks: [[[Double]]], unitsPerPt: Double) {
    let shaped = GeoShape.cityBase(water: water, parks: parks, unitsPerPt: unitsPerPt)
    self.water = shaped.water.map(Self.polygon)
    self.parks = shaped.parks.map(Self.polygon)
  }

  func drawParks(in context: inout GraphicsContext, transform: CGAffineTransform) {
    for park in parks {
      context.fill(park.applying(transform), with: .style(Theme.Station.mapPark), style: FillStyle(eoFill: true))
    }
  }

  func drawWater(in context: inout GraphicsContext, transform: CGAffineTransform) {
    for ring in water {
      context.fill(ring.applying(transform), with: .style(Theme.Station.mapSea), style: FillStyle(eoFill: true))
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
