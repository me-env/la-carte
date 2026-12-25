import APIClient
import SwiftUI

/// The location cards' maps (spec 056) on their own screen: the coast and rivers are blue, which the design-system
/// gallery's palette check forbids, and six full-width maps would make it too tall. Launch with `LA_CARTE_SCREEN=geo-map`.
public struct GeoMapGallery: View {
  public init() {}

  public var body: some View {
    ScrollView {
      VStack(spacing: Theme.Spacing.xl) {
        Text("Geo map")
          .font(.screenTitle)
          .foregroundStyle(Theme.ink)
          .frame(maxWidth: .infinity, alignment: .leading)
        ForEach(Self.entries.indices, id: \.self) { index in
          let entry = Self.entries[index]
          VStack(spacing: Theme.Spacing.s) {
            Text(entry.name)
              .font(.meta)
              .foregroundStyle(Theme.secondaryInk)
            entry.map
              .frame(height: Theme.Station.mapCardHeight)
              .mapCardFrame()
          }
        }
      }
      .padding(Theme.Spacing.l)
    }
    .background(Theme.background)
  }

  /// Lyon's place card (front, pinned 39 km off, revealed "Close"), the Arc de Triomphe's name card (hidden and
  /// revealed) and Tokyo's place card, from `[Card].geoFixtures`.
  static let entries: [(name: String, map: GeoMap)] = {
    let cards = [Card].geoFixtures.compactMap(\.geo)
    let (lyon, arc, tokyo) = (cards[0], cards[3], cards[4])
    let (france, paris, world) = (AreaMap.franceFixture, AreaMap.parisFixture, AreaMap.worldFixture)
    let lyonPoint = GeoMath.project(france, lat: lyon.lat, lon: lyon.lon)
    let arcPoint = GeoMath.project(paris, lat: arc.lat, lon: arc.lon)
    let pin = CGPoint(x: 0.389379, y: 0.122876)
    return [
      ("France, front", GeoMap(map: france, start: lyon.start, target: lyonPoint)),
      ("France, pinned", GeoMap(map: france, start: lyon.start, target: lyonPoint, pin: pin)),
      ("France, close", GeoMap(map: france, start: lyon.start, target: lyonPoint, pin: pin, answer: "Lyon")),
      ("Paris, name", GeoMap(map: paris, start: arc.start, target: arcPoint, showsMarker: true)),
      (
        "Paris, name revealed",
        GeoMap(
          map: paris, start: arc.start, target: arcPoint, answer: "Arc de Triomphe", labelsAnswer: false,
          showsMarker: true
        )
      ),
      ("World, front", GeoMap(map: world, start: tokyo.start, target: GeoMath.project(world, lat: tokyo.lat, lon: tokyo.lon))),
    ]
  }()
}

#Preview {
  GeoMapGallery()
}

#Preview("Forest") {
  GeoMapGallery()
    .appTheme(.forest)
}
