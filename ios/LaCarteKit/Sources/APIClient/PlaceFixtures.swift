import Foundation

extension [Card] {
  /// Paris place cards for `LA_CARTE_API=mock-station-map` (spec 051), copied from the API's fixtures
  /// (`api/tests/fixtures/place/`), due before the map cards so the mock serves them first: La Défense (isolated), then
  /// Châtelet (dense). Keep it stable: UI tests tap their dots.
  public static let placeFixtures: [Card] = {
    let json = #"""
      [
        {"id":"00000000-0000-4051-8000-000000000001","note_id":"00000000-0000-4051-8000-000000000101","type":"station",
        "prompt":["place"],"answer":[],"fields":{"name":"La Défense","network":"Paris metro"},
        "front":"Place on the map: La Défense (line 1)","back":"Next to Esplanade de La Défense","state":"new",
        "due":"2025-12-31T00:00:00Z","last_review":null,"created_at":"2025-12-31T00:00:00Z",
        "updated_at":"2025-12-31T00:00:00Z","transit":{"angle":"place","network":"Paris metro","line":null,"stops":[],
        "hidden":null,"from":null,"to":null,"lines":[{"line":"1","color":"#FFBE00","text_color":"#000000"}],"map":null,
        "place":{"network_id":"00000000-0000-4051-8000-000000000000","version":"1ed318636b85","station":"La Défense",
        "hidden_places":[]}}},
        {"id":"00000000-0000-4051-8000-000000000000","note_id":"00000000-0000-4051-8000-000000000100","type":"station",
        "prompt":["place"],"answer":[],"fields":{"name":"Châtelet","network":"Paris metro"},
        "front":"Place on the map: Châtelet (line 1 and other lines)",
        "back":"Next to Louvre–Rivoli, Hôtel de Ville, Les Halles, Cité, Pont Neuf, Pont Marie, Pyramides, Gare de Lyon; lines 1 · 4 · 7 · 11 · 14",
        "state":"new","due":"2025-12-31T00:00:00.001Z","last_review":null,"created_at":"2025-12-31T00:00:00.001Z",
        "updated_at":"2025-12-31T00:00:00.001Z","transit":{"angle":"place","network":"Paris metro","line":null,
        "stops":[],"hidden":null,"from":null,"to":null,"lines":[{"line":"1","color":"#FFBE00","text_color":"#000000"},
        {"line":"4","color":"#A0006E","text_color":"#FFFFFF"},{"line":"7","color":"#FF82B4","text_color":"#000000"},
        {"line":"11","color":"#6E491E","text_color":"#FFFFFF"},{"line":"14","color":"#640082","text_color":"#FFFFFF"}],
        "map":null,"place":{"network_id":"00000000-0000-4051-8000-000000000000","version":"1ed318636b85",
        "station":"Châtelet","hidden_places":[]}}}
      ]
      """#
    return try! JSONDecoder.api.decode([Card].self, from: Data(json.utf8))
  }()
}
