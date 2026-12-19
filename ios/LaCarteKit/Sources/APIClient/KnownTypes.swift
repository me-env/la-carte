/// A `/cards/due` or `/notes` list without the elements of a note type, `transit.angle` or `geo.angle` this build doesn't know
/// (spec 039 AC 27), so a type or angle added on the server later never breaks the whole list. Any other decoding error
/// still fails it.
struct KnownTypes<Element: Decodable>: Decodable {
  var elements: [Element]

  init(from decoder: any Decoder) throws {
    var container = try decoder.unkeyedContainer()
    var elements: [Element] = []
    while !container.isAtEnd {
      if let element = try container.decode(Known.self).element {
        elements.append(element)
      }
    }
    self.elements = elements
  }

  /// Always consumes its element, so the list moves on past a skipped one.
  private struct Known: Decodable {
    var element: Element?

    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: Keys.self)
      let type = try container.decodeIfPresent(String.self, forKey: .type)
      let angle = try container.decodeIfPresent(Angle.self, forKey: .transit)?.angle
      let geoAngle = try container.decodeIfPresent(Angle.self, forKey: .geo)?.angle
      if let type, NoteType(rawValue: type) == nil {
        element = nil
      } else if let angle, Transit.Angle(rawValue: angle) == nil {
        element = nil
      } else if let geoAngle, Geo.Angle(rawValue: geoAngle) == nil {
        element = nil
      } else {
        element = try Element(from: decoder)
      }
    }
  }

  private enum Keys: CodingKey {
    case type, transit, geo
  }

  private struct Angle: Decodable {
    var angle: String?
  }
}
