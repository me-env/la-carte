/// A `/cards/due` or `/notes` list without the elements of a note type this build doesn't know (spec 039 AC 27), so a
/// type added on the server later never breaks the whole list. Any other decoding error still fails it.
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
      let type = try decoder.container(keyedBy: TypeKey.self).decodeIfPresent(String.self, forKey: .type)
      if let type, NoteType(rawValue: type) == nil {
        element = nil
      } else {
        element = try Element(from: decoder)
      }
    }
  }

  private enum TypeKey: CodingKey {
    case type
  }
}
