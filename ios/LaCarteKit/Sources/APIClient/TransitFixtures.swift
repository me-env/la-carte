import Foundation

extension [Card] {
  /// Paris metro station cards for `LA_CARTE_API=mock-transit` (spec 039), as `/cards/due` returns them: Châtelet on
  /// line 1 (and its `lines` card), La Défense (a terminus), Les Agnettes (line 13's long names), Pelleport (3bis,
  /// both termini on the strip) and République (`lines`). Keep it stable: UI screenshots depend on it.
  public static let transitFixtures: [Card] = {
    let json = #"""
      [
        {"id":"00000000-0000-0000-0000-000000000071","note_id":"00000000-0000-0000-0000-000000000061",
         "type":"station","prompt":["neighbours","1"],"answer":[],
         "fields":{"name":"Châtelet","network":"Paris metro"},
         "front":"Line 1: Louvre–Rivoli · ? · Hôtel de Ville","back":"Châtelet",
         "state":"new","due":"2026-01-01T00:00:00Z","last_review":null,
         "created_at":"2026-01-01T00:00:00.001Z","updated_at":"2026-01-01T00:00:00.001Z",
         "transit":{"angle":"neighbours","network":"Paris metro",
           "line":{"line":"1","color":"#FFBE00","text_color":"#000000"},
           "stops":["Palais Royal–Musée du Louvre","Louvre–Rivoli","Châtelet","Hôtel de Ville","Saint-Paul"],
           "hidden":2,"from":"La Défense","to":"Château de Vincennes","lines":[]}},
        {"id":"00000000-0000-0000-0000-000000000072","note_id":"00000000-0000-0000-0000-000000000061",
         "type":"station","prompt":["lines"],"answer":[],
         "fields":{"name":"Châtelet","network":"Paris metro"},
         "front":"Châtelet: which lines?","back":"1 · 4 · 7 · 11 · 14",
         "state":"new","due":"2026-01-01T00:00:00Z","last_review":null,
         "created_at":"2026-01-01T00:00:00.002Z","updated_at":"2026-01-01T00:00:00.002Z",
         "transit":{"angle":"lines","network":"Paris metro","line":null,"stops":[],"hidden":null,"from":null,"to":null,
           "lines":[{"line":"1","color":"#FFBE00","text_color":"#000000"},
                    {"line":"4","color":"#A0006E","text_color":"#FFFFFF"},
                    {"line":"7","color":"#FF82B4","text_color":"#000000"},
                    {"line":"11","color":"#6E491E","text_color":"#FFFFFF"},
                    {"line":"14","color":"#62259D","text_color":"#FFFFFF"}]}},
        {"id":"00000000-0000-0000-0000-000000000073","note_id":"00000000-0000-0000-0000-000000000062",
         "type":"station","prompt":["neighbours","1"],"answer":[],
         "fields":{"name":"La Défense","network":"Paris metro"},
         "front":"Line 1: ? · Esplanade de La Défense","back":"La Défense",
         "state":"new","due":"2026-01-01T00:00:00Z","last_review":null,
         "created_at":"2026-01-01T00:00:00.003Z","updated_at":"2026-01-01T00:00:00.003Z",
         "transit":{"angle":"neighbours","network":"Paris metro",
           "line":{"line":"1","color":"#FFBE00","text_color":"#000000"},
           "stops":["La Défense","Esplanade de La Défense","Pont de Neuilly"],
           "hidden":0,"from":null,"to":"Château de Vincennes","lines":[]}},
        {"id":"00000000-0000-0000-0000-000000000074","note_id":"00000000-0000-0000-0000-000000000063",
         "type":"station","prompt":["neighbours","13"],"answer":[],
         "fields":{"name":"Les Agnettes","network":"Paris metro"},
         "front":"Line 13: Gabriel Péri · ? · Asnières–Gennevilliers–Les Courtilles","back":"Les Agnettes",
         "state":"new","due":"2026-01-01T00:00:00Z","last_review":null,
         "created_at":"2026-01-01T00:00:00.004Z","updated_at":"2026-01-01T00:00:00.004Z",
         "transit":{"angle":"neighbours","network":"Paris metro",
           "line":{"line":"13","color":"#82C8E6","text_color":"#000000"},
           "stops":["Mairie de Clichy","Gabriel Péri","Les Agnettes","Asnières–Gennevilliers–Les Courtilles"],
           "hidden":2,"from":"Châtillon–Montrouge","to":null,"lines":[]}},
        {"id":"00000000-0000-0000-0000-000000000075","note_id":"00000000-0000-0000-0000-000000000064",
         "type":"station","prompt":["neighbours","3bis"],"answer":[],
         "fields":{"name":"Pelleport","network":"Paris metro"},
         "front":"Line 3bis: Gambetta · ? · Saint-Fargeau","back":"Pelleport",
         "state":"new","due":"2026-01-01T00:00:00Z","last_review":null,
         "created_at":"2026-01-01T00:00:00.005Z","updated_at":"2026-01-01T00:00:00.005Z",
         "transit":{"angle":"neighbours","network":"Paris metro",
           "line":{"line":"3bis","color":"#82C8E6","text_color":"#000000"},
           "stops":["Gambetta","Pelleport","Saint-Fargeau","Porte des Lilas"],
           "hidden":1,"from":null,"to":null,"lines":[]}},
        {"id":"00000000-0000-0000-0000-000000000076","note_id":"00000000-0000-0000-0000-000000000065",
         "type":"station","prompt":["lines"],"answer":[],
         "fields":{"name":"République","network":"Paris metro"},
         "front":"République: which lines?","back":"3 · 5 · 8 · 9 · 11",
         "state":"new","due":"2026-01-01T00:00:00Z","last_review":null,
         "created_at":"2026-01-01T00:00:00.006Z","updated_at":"2026-01-01T00:00:00.006Z",
         "transit":{"angle":"lines","network":"Paris metro","line":null,"stops":[],"hidden":null,"from":null,"to":null,
           "lines":[{"line":"3","color":"#6E6E00","text_color":"#FFFFFF"},
                    {"line":"5","color":"#FF5A00","text_color":"#000000"},
                    {"line":"8","color":"#D282BE","text_color":"#000000"},
                    {"line":"9","color":"#D2D200","text_color":"#000000"},
                    {"line":"11","color":"#6E491E","text_color":"#FFFFFF"}]}}
      ]
      """#
    // Fixture data: a decoding failure here is a programming error, caught by `InMemoryAPIClientTests`.
    return try! JSONDecoder.api.decode([Card].self, from: Data(json.utf8))
  }()
}

extension [Note] {
  /// `[Card].transitFixtures` as the station notes `/notes` returns, each with its lines and the data's credit.
  public static let transitFixtures = stationNotes([Card].transitFixtures)

  /// `[Card].stationMapFixtures` as `/notes` returns them, one note per card.
  public static let stationMapFixtures = stationNotes([Card].stationMapFixtures)

  /// `[Card].placeFixtures` as `/notes` returns them, one note per card.
  public static let placeFixtures = stationNotes([Card].placeFixtures)

  /// Station cards grouped into their notes, each with its lines (from its lines card, else its strips or map).
  private static func stationNotes(_ cards: [Card]) -> [Note] {
    let noteIDs = cards.map(\.noteId).reduce(into: [Note.ID]()) { ids, id in
      if !ids.contains(id) { ids.append(id) }
    }
    return noteIDs.map { id in
      let own = cards.filter { $0.noteId == id }
      let lines =
        own.first { !($0.transit?.lines ?? []).isEmpty }?.transit?.lines
        ?? own.first { $0.transit?.map != nil }?.transit?.map?.stationLines
        ?? own.compactMap(\.transit?.line)
      return Note(
        id: id,
        type: .station,
        fields: own[0].fields,
        cards: own.map { Note.Card(id: $0.id, prompt: $0.prompt, answer: $0.answer, state: $0.state, due: $0.due) },
        station: Note.Station(network: "Paris metro", lines: lines, attribution: parisAttribution),
        createdAt: own[0].createdAt,
        updatedAt: own[0].updatedAt
      )
    }
  }
}

/// The bundled Paris network's credit line (spec 039 "Data").
let parisAttribution = "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)"
