import APIClient
import SwiftUI

/// The station maps of `[Card].stationMapFixtures` (spec 049), on their own screen: eight 340 pt squares would make
/// the design-system gallery too tall to render in one image. Launch with `LA_CARTE_SCREEN=station-map`.
public struct StationMapGallery: View {
  public init() {}

  public var body: some View {
    ScrollView {
      StationMapGalleryContent()
    }
    .background(Theme.background)
  }
}

/// The gallery without its scroll view, so `ImageRenderer` can draw it (`RenderTests.stationMaps`).
struct StationMapGalleryContent: View {
  /// Châtelet's map and lines map, front and revealed; La Défense (a terminus); Grands Boulevards (8 + 9 shared);
  /// République (eight neighbours); Sentier (long names, one line).
  static let entries: [(name: String, map: TransitMap, revealed: Bool)] = {
    let maps = [Card].stationMapFixtures.compactMap(\.transit?.map)
    return [
      ("Châtelet", maps[0], false), ("Châtelet, revealed", maps[0], true),
      ("Châtelet lines", maps[1], false), ("Châtelet lines, revealed", maps[1], true),
      ("La Défense", maps[2], false), ("Grands Boulevards", maps[3], false),
      ("République", maps[4], false), ("Sentier", maps[5], false),
    ]
  }()

  var body: some View {
    VStack(spacing: Theme.Spacing.xl) {
      Text("Station map")
        .font(.screenTitle)
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
      ForEach(Self.entries.indices, id: \.self) { index in
        let entry = Self.entries[index]
        VStack(spacing: Theme.Spacing.s) {
          Text(entry.name)
            .font(.meta)
            .foregroundStyle(Theme.secondaryInk)
          StationMap(map: entry.map, revealed: entry.revealed)
        }
      }
    }
    .padding(Theme.Spacing.l)
  }
}

#Preview {
  StationMapGallery()
}
