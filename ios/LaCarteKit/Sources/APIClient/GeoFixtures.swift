import Foundation

extension [Card] {
  /// Location cards for `LA_CARTE_API=mock-geo` (spec 056), an exact copy of the API's
  /// `api/tests/fixtures/geo/cards.json`, in its order: Lyon (place it, France), Brest (name it, France), Eiffel Tower
  /// (place it, Paris), Arc de Triomphe (name it, Paris), Tokyo (place it, World). Keep it stable: UI tests tap them.
  public static let geoFixtures: [Card] = {
    let json = #"""
      [{"id":"00000000-0000-4056-8000-000000000000","note_id":"00000000-0000-4056-8000-000000000100",
      "type":"location","prompt":["name"],"answer":["position","map"],"fields":{"name":"Lyon",
      "position":"45.7640, 4.8357","map":"france"},"front":"Place on the map (France): Lyon","back":"45.7640, 4.8357",
      "state":"new","due":"2026-12-16T09:00:00Z","last_review":null,"created_at":"2026-12-16T09:00:00Z",
      "updated_at":"2026-12-16T09:00:00Z","transit":null,"geo":{"angle":"place","map":"france",
      "version":"1c7a728281cb","lat":45.764,"lon":4.8357,"start":{"x":0.442906,"y":-0.053967,"half_width":0.334444}}},
      {"id":"00000000-0000-4056-8000-000000000001","note_id":"00000000-0000-4056-8000-000000000101","type":"location",
      "prompt":["position"],"answer":["name","map"],"fields":{"name":"Brest","position":"48.3904, -4.4861",
      "map":"france"},"front":"Name the place at 48.3904, -4.4861 (France)","back":"Brest","state":"new",
      "due":"2026-12-16T09:00:00Z","last_review":null,"created_at":"2026-12-16T09:00:00Z",
      "updated_at":"2026-12-16T09:00:00Z","transit":null,"geo":{"angle":"name","map":"france",
      "version":"1c7a728281cb","lat":48.3904,"lon":-4.4861,"start":{"x":-0.860494,"y":-0.407289,
      "half_width":0.334444}}},{"id":"00000000-0000-4056-8000-000000000002",
      "note_id":"00000000-0000-4056-8000-000000000102","type":"location","prompt":["name"],"answer":["position",
      "map"],"fields":{"name":"Eiffel Tower","position":"48.8584, 2.2945","map":"paris"},
      "front":"Place on the map (Paris): Eiffel Tower","back":"48.8584, 2.2945","state":"new",
      "due":"2026-12-16T09:00:00Z","last_review":null,"created_at":"2026-12-16T09:00:00Z",
      "updated_at":"2026-12-16T09:00:00Z","transit":null,"geo":{"angle":"place","map":"paris",
      "version":"e453dacd6074","lat":48.8584,"lon":2.2945,"start":{"x":-0.217779,"y":-0.184655,
      "half_width":0.23596}}},{"id":"00000000-0000-4056-8000-000000000003",
      "note_id":"00000000-0000-4056-8000-000000000103","type":"location","prompt":["position"],"answer":["name",
      "map"],"fields":{"name":"Arc de Triomphe","position":"48.8738, 2.2950","map":"paris"},
      "front":"Name the place at 48.8738, 2.2950 (Paris)","back":"Arc de Triomphe","state":"new",
      "due":"2026-12-16T09:00:00Z","last_review":null,"created_at":"2026-12-16T09:00:00Z",
      "updated_at":"2026-12-16T09:00:00Z","transit":null,"geo":{"angle":"name","map":"paris","version":"e453dacd6074",
      "lat":48.8738,"lon":2.295,"start":{"x":-0.342659,"y":-0.322066,"half_width":0.23596}}},
      {"id":"00000000-0000-4056-8000-000000000004","note_id":"00000000-0000-4056-8000-000000000104","type":"location",
      "prompt":["name"],"answer":["position","map"],"fields":{"name":"Tokyo","position":"35.6762, 139.6503",
      "map":"world"},"front":"Place on the map (World): Tokyo","back":"35.6762, 139.6503","state":"new",
      "due":"2026-12-16T09:00:00Z","last_review":null,"created_at":"2026-12-16T09:00:00Z",
      "updated_at":"2026-12-16T09:00:00Z","transit":null,"geo":{"angle":"place","map":"world",
      "version":"f174d6dcf434","lat":35.6762,"lon":139.6503,"start":{"x":0.74764,"y":-0.161777,
      "half_width":0.099925}}}]
      """#
    return try! JSONDecoder.api.decode([Card].self, from: Data(json.utf8))
  }()
}

extension [Note] {
  /// `[Card].geoFixtures` as `/notes` returns them, one note per card.
  public static let geoFixtures: [Note] = [Card].geoFixtures.map { card in
    Note(
      id: card.noteId,
      type: .location,
      fields: card.fields,
      cards: [Note.Card(id: card.id, prompt: card.prompt, answer: card.answer, state: card.state, due: card.due)],
      createdAt: card.createdAt,
      updatedAt: card.updatedAt
    )
  }
}

extension AreaMap {
  /// The API's `paris` map (`api/tests/fixtures/geo/paris.json`): the Paris network map's water, parks, roads and
  /// tracks, without stations or landmarks, built from `NetworkMap.parisFixture` as the API builds it.
  /// `DecodingTests` checks it still equals the API's file.
  public static let parisFixture: AreaMap = {
    let network = NetworkMap.parisFixture
    let at = network.stations
    return AreaMap(
      id: "paris", version: "e453dacd6074", name: "Paris", lat0: 48.836974999999995, lon0: 2.354525,
      degPerUnit: 0.11433975000000043,
      maxZoom: 16, startKm: 3, rightKm: 0.3, closeKm: 0.9, land: [], water: network.base.water,
      rivers: [], borders: [], parks: network.base.parks, roads: network.base.roads,
      tracks: network.edges.map { edge in
        AreaTrack(lines: edge.lines, points: [at[edge.a].x, at[edge.a].y] + edge.points + [at[edge.b].x, at[edge.b].y])
      },
      lines: network.lines, attribution: network.attribution
    )
  }()

  /// The mock's maps by id (spec 056): the API's fixtures.
  static func fixture(_ id: String) -> AreaMap? {
    switch id {
    case "paris": .parisFixture
    case "france": .franceFixture
    case "world": .worldFixture
    default: nil
    }
  }
}
