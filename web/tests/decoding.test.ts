// The web's DecodingTests (spec 034 decision 9): real API responses (tests/fixtures, captured from a local API)
// carry exactly the keys `lib/types.ts` declares. A contract change fails here until the types follow.
// The station fixtures: Paris metro lines 1, 3bis and 13 imported through POST /networks on a scratch API.
// station-map/: spec 049. The four cards are 049a's committed client fixtures (api/tests/fixtures/station-map/);
// networks-map.json and note-station-map.json are GET /networks and Châtelet's GET /notes/{id} after POST /networks
// Paris metro, lines 1, 4, 8, 9, on the 049a API.
// place/: spec 051, 051a's committed client fixtures (api/tests/fixtures/place/): Châtelet's and La Défense's place
// cards and the Paris GET /networks/{id}/map. Spec 052 refreshed station-map/'s cards (052a): `map.zoom` and `place`.
// anki/: spec 053, POST /import/anki answers of the 053a API, captured through its TestClient from packages built by
// api/tests/anki_fixture.py: the sample deck (dry run, import, the same file again), a two-note Basic deck already
// imported, a Cloze-only deck, and the 413 (LA_CARTE_IMPORT_MAX_MB=1) and three 422 details.
// geo/: spec 056, 056a's committed client fixtures (api/tests/fixtures/geo/): the five location cards and the three
// GET /maps/{id}; note-location.json is Lyon's GET /notes/{id} (both directions) on the 056a API.
import { describe, expect, it } from "vitest";
import type {
  AreaMap,
  AreaTrack,
  Geo,
  GeoStart,
  AnalyticsConfig,
  AnkiImportReport,
  Card,
  DeckStats,
  MapBase,
  MapEdge,
  MapPlace,
  MapStation,
  Me,
  Network,
  NetworkMap,
  NetworkMapStation,
  Note,
  NoteCard,
  PersonalToken,
  Report,
  Station,
  Transit,
  TransitMap,
  TransitMapZoom,
  TransitPlace,
} from "../src/lib/types";
import { isKnown, noteFields } from "../src/lib/types";
import geoCards from "./fixtures/geo/cards.json";
import franceMap from "./fixtures/geo/france.json";
import noteLocation from "./fixtures/geo/note-location.json";
import parisMap from "./fixtures/geo/paris.json";
import worldMap from "./fixtures/geo/world.json";
import analyticsConfig from "./fixtures/analytics-config.json";
import analyticsConfigOff from "./fixtures/analytics-config-off.json";
import ankiImportAgain from "./fixtures/anki/import-again.json";
import ankiImportDone from "./fixtures/anki/import-done.json";
import ankiImportDuplicates from "./fixtures/anki/import-duplicates.json";
import ankiImportPreview from "./fixtures/anki/import-preview.json";
import ankiImportUnimportable from "./fixtures/anki/import-unimportable.json";
import cardReviewed from "./fixtures/card-reviewed.json";
import cardsDue from "./fixtures/cards-due.json";
import cardsDueStation from "./fixtures/cards-due-station.json";
import me from "./fixtures/me.json";
import noteCreated from "./fixtures/note-created.json";
import noteFetched from "./fixtures/note-fetched.json";
import noteUpdated from "./fixtures/note-updated.json";
import noteBasic from "./fixtures/note-basic.json";
import notePerson from "./fixtures/note-person.json";
import networks from "./fixtures/networks.json";
import noteStation from "./fixtures/note-station.json";
import notes from "./fixtures/notes.json";
import chateletPlace from "./fixtures/place/chatelet-place.json";
import laDefensePlace from "./fixtures/place/la-defense-place.json";
import parisNetworkMap from "./fixtures/place/paris-network-map.json";
import report from "./fixtures/report.json";
import chateletLines from "./fixtures/station-map/chatelet-lines.json";
import chateletMap from "./fixtures/station-map/chatelet-map.json";
import networksMap from "./fixtures/station-map/networks-map.json";
import noteStationMap from "./fixtures/station-map/note-station-map.json";
import stats from "./fixtures/stats.json";
import tokenCreated from "./fixtures/token-created.json";
import tokens from "./fixtures/tokens.json";
import tokensWithStats from "./fixtures/tokens-with-stats.json";

/** What `response.json()` gives the client: untyped JSON, read as the declared type. */
const decode = <T>(json: unknown) => json as T;
const keys = <T>(...names: (keyof T)[]) => [...names].map(String).sort();
const sorted = (value: object) => Object.keys(value).sort();

const cardKeys = keys<Card>(
  "id",
  "note_id",
  "type",
  "prompt",
  "answer",
  "fields",
  "front",
  "back",
  "state",
  "due",
  "last_review",
  "created_at",
  "updated_at",
  "transit",
);
const noteKeys = keys<Note>("id", "type", "fields", "cards", "next", "created_at", "updated_at", "station");
const noteCardKeys = keys<NoteCard>("id", "prompt", "answer", "state", "due", "last_review");

describe("decoding real API responses", () => {
  it("GET /cards/due: [Card], basic and person", () => {
    const cards = decode<Card[]>(cardsDue);
    for (const card of cards) expect(sorted(card)).toEqual(cardKeys);
    expect(cards.map((card) => card.type)).toContain("person");
    expect(cards.every((card) => card.transit === null)).toBe(true);
    const person = cards.find((card) => card.prompt.includes("photo"))!;
    expect(person.answer).toEqual(["name", "description"]);
    expect(person.fields.photo).toMatch(/^https:/);
  });

  it("GET /cards/due: station cards of both angles, with their transit (spec 039 AC 26)", () => {
    const cards = decode<Card[]>(cardsDueStation);
    const transitKeys = keys<Transit>("angle", "network", "line", "stops", "hidden", "from", "to", "lines");
    for (const card of cards) {
      expect(sorted(card)).toEqual(cardKeys);
      expect(card.type).toBe("station");
      expect(sorted(card.transit!)).toEqual(transitKeys);
      expect(card.answer).toEqual([]);
    }
    const strip = cards.find((card) => card.transit!.angle === "neighbours")!;
    expect(strip.prompt).toEqual(["neighbours", "1"]);
    expect(sorted(strip.transit!.line!)).toEqual(["color", "line", "text_color"]);
    expect(strip.transit!.stops[strip.transit!.hidden!]).toBe(strip.back);
    const lines = cards.find((card) => card.transit!.angle === "lines")!;
    expect(lines.prompt).toEqual(["lines"]);
    expect([lines.transit!.line, lines.transit!.hidden, lines.transit!.stops]).toEqual([null, null, []]);
    expect(lines.transit!.lines.map((line) => line.line).join(" · ")).toBe(lines.back);
  });

  it("a station card of an unknown angle (a future one) is skipped like an unknown type (spec 039 AC 27)", () => {
    const cards = decode<Card[]>(cardsDueStation);
    expect(cards.every(isKnown)).toBe(true);
    const future = { ...cards[0]!, transit: { ...cards[0]!.transit!, angle: "zone" } };
    expect(isKnown(future)).toBe(false);
  });

  it("station map cards of both asks (Châtelet, spec 049 AC 28), shown, not skipped", () => {
    const mapKeys = keys<TransitMap>("ask", "stations", "edges", "lines", "base", "credit", "attribution", "zoom");
    const transitKeys = keys<Transit>(
      "angle",
      "network",
      "line",
      "stops",
      "hidden",
      "from",
      "to",
      "lines",
      "map",
      "place",
    );
    for (const [json, ask, prompt] of [
      [chateletMap, "station", ["map"]],
      [chateletLines, "lines", ["lines"]],
    ] as const) {
      const card = decode<Card>(json);
      expect(sorted(card)).toEqual(cardKeys);
      expect(sorted(card.transit!)).toEqual(transitKeys);
      expect([card.prompt, card.transit!.angle, isKnown(card)]).toEqual([prompt, "map", true]);
      const map = card.transit!.map!;
      expect(sorted(map)).toEqual(mapKeys);
      expect(map.ask).toBe(ask);
      expect(sorted(map.stations[0]!)).toEqual(keys<MapStation>("name", "x", "y", "inside"));
      expect(map.stations[0]).toEqual({ name: "Châtelet", x: 0, y: 0, inside: true });
      expect(sorted(map.edges[0]!)).toEqual(keys<MapEdge>("a", "b", "lines", "points"));
      expect(sorted(map.lines[0]!)).toEqual(["color", "line", "text_color"]);
      expect(sorted(map.base)).toEqual(keys<MapBase>("water", "parks", "roads", "places"));
      expect(sorted(map.base.places[0]!)).toEqual(keys<MapPlace>("name", "x", "y"));
      expect(map.base.water[0]![0]!.length % 2).toBe(0);
      expect(map.credit).toBe("© OpenStreetMap · IDFM");
      expect(map.attribution).toMatch(/^Map data © OpenStreetMap contributors \(ODbL\)/);
    }
    // The lines card keeps its lines (039); the station card names them only on the map.
    expect(decode<Card>(chateletLines).transit!.lines.map((line) => line.line)).toEqual(["1", "4", "7", "11", "14"]);
    expect(decode<Card>(chateletMap).transit!.lines).toEqual([]);
  });

  it("a station map card's zoom (spec 052 AC 13): on the network's map, null on a lines card", () => {
    const zoom = decode<Card>(chateletMap).transit!.map!.zoom!;
    expect(sorted(zoom)).toEqual(keys<TransitMapZoom>("network_id", "version", "half_width", "hidden_places"));
    expect(zoom.version).toBe(decode<NetworkMap>(parisNetworkMap).version);
    expect(zoom.network_id).toBe(decode<Card>(chateletPlace).transit!.place!.network_id);
    // 049's 1.2 km window on a 12.73 km/unit map.
    expect(zoom.half_width * decode<NetworkMap>(parisNetworkMap).km_per_unit).toBeCloseTo(1.2, 1);
    expect(zoom.hidden_places).toEqual([]);
    expect(decode<Card>(chateletLines).transit!.map!.zoom).toBeNull();
    expect(decode<Card>(chateletMap).transit!.place).toBeNull();
  });

  it("a station map card from a server before 052 has no `zoom` key and still decodes", () => {
    const json = structuredClone(chateletMap) as { transit: { map: Record<string, unknown> } };
    delete json.transit.map.zoom;
    const card = decode<Card>(json);
    expect(card.transit!.map!.zoom).toBeUndefined();
    expect(card.transit!.map!.stations[0]!.name).toBe("Châtelet");
  });

  it("a strip or lines card from a server before 049 has no `map` key and still decodes", () => {
    const cards = decode<Card[]>(cardsDueStation);
    expect(cards.every((card) => card.transit!.map === undefined)).toBe(true);
  });

  it("place cards (Châtelet, La Défense; spec 051 AC 25): shown, with their place", () => {
    const transitKeys = keys<Transit>(
      "angle",
      "network",
      "line",
      "stops",
      "hidden",
      "from",
      "to",
      "lines",
      "map",
      "place",
    );
    for (const [json, station] of [
      [chateletPlace, "Châtelet"],
      [laDefensePlace, "La Défense"],
    ] as const) {
      const card = decode<Card>(json);
      // Copied from the API after 056 (`geo: null` on every card that isn't a location).
      expect(sorted(card)).toEqual([...cardKeys, "geo"].sort());
      expect(sorted(card.transit!)).toEqual(transitKeys);
      expect([card.prompt, card.answer, card.transit!.angle, card.transit!.map, isKnown(card)]).toEqual([
        ["place"],
        [],
        "place",
        null,
        true,
      ]);
      const place = card.transit!.place!;
      expect(sorted(place)).toEqual(keys<TransitPlace>("network_id", "version", "station", "hidden_places"));
      expect([place.station, place.version]).toEqual([station, decode<NetworkMap>(parisNetworkMap).version]);
    }
    expect(decode<Card>(chateletPlace).transit!.lines.map((line) => line.line)).toEqual(["1", "4", "7", "11", "14"]);
    expect(decode<Card>(chateletPlace).transit!.place!.hidden_places).toEqual([]);
  });

  it("a station card from a server before 051 has no `place` key and still decodes", () => {
    const cards = decode<Card[]>(cardsDueStation);
    expect(cards.every((card) => card.transit!.place === undefined)).toBe(true);
  });

  it("GET /networks/{id}/map: NetworkMap (spec 051 AC 25)", () => {
    const map = decode<NetworkMap>(parisNetworkMap);
    expect(sorted(map)).toEqual(
      keys<NetworkMap>("version", "network", "km_per_unit", "stations", "edges", "lines", "base", "attribution"),
    );
    expect([map.network, map.stations.length, map.lines.length]).toEqual(["Paris metro", 321, 16]);
    expect(sorted(map.stations[0]!)).toEqual(keys<NetworkMapStation>("name", "x", "y"));
    expect(map.stations.every((s) => Math.max(Math.abs(s.x), Math.abs(s.y)) <= 1)).toBe(true);
    expect(sorted(map.edges[0]!)).toEqual(keys<MapEdge>("a", "b", "lines", "points"));
    expect(sorted(map.lines[0]!)).toEqual(["color", "line", "text_color"]);
    expect(sorted(map.base)).toEqual(keys<MapBase>("water", "parks", "roads", "places"));
    expect(sorted(map.base.places[0]!)).toEqual(keys<MapPlace>("name", "x", "y"));
    expect(map.km_per_unit).toBeGreaterThan(0);
    expect(map.attribution).toMatch(/^Map data © OpenStreetMap contributors \(ODbL\)/);
  });

  it("GET /notes/{id} of a mapped station lists its map card (spec 049)", () => {
    const note = decode<Note>(noteStationMap);
    expect(sorted(note)).toEqual(noteKeys);
    expect(note.cards.map((card) => card.prompt)).toEqual([["map"], ["lines"]]);
  });

  it("GET /notes/{id} of a station: fields name and network, and its station (spec 039 AC 26)", () => {
    const note = decode<Note>(noteStation);
    expect(sorted(note)).toEqual(noteKeys);
    for (const card of note.cards) expect(sorted(card)).toEqual(noteCardKeys);
    expect(sorted(note.fields)).toEqual(["name", "network"]);
    expect(sorted(note.station!)).toEqual(keys<Station>("network", "attribution", "lines", "position", "neighbours"));
    expect(sorted(note.station!.neighbours[0]!)).toEqual(["line", "station", "toward"]);
  });

  it("GET /networks: [Network] (spec 039 AC 26)", () => {
    const list = decode<Network[]>(networks);
    for (const network of list) {
      expect(sorted(network)).toEqual(
        keys<Network>(
          "id",
          "name",
          "city",
          "bundled",
          "in_deck",
          "source",
          "licence",
          "attribution",
          "stations",
          "lines",
          "angles",
          "lines_chosen",
          "cards",
        ),
      );
      for (const line of network.lines) expect(sorted(line)).toEqual(["color", "line", "stations", "text_color"]);
    }
    // Paris imported, the other bundled networks not.
    expect(list.map((network) => [network.name, network.in_deck]).filter(([, inDeck]) => inDeck)).toEqual([
      ["Paris metro", true],
    ]);
    expect(list.length).toBeGreaterThan(1);
    // Before 049 the server sent no `map`: absent reads as false.
    expect(list.every((network) => network.map === undefined)).toBe(true);
  });

  it("GET /networks with `map` (spec 049 AC 28): Paris is drawn on a map, the other bundles are not", () => {
    const list = decode<Network[]>(networksMap);
    for (const network of list) expect(sorted(network)).toContain("map");
    expect(list.filter((network) => network.map).map((network) => network.name)).toEqual(["Paris metro"]);
  });

  it("POST /cards/{id}/review: the rescheduled Card", () => {
    const card = decode<Card>(cardReviewed);
    expect(sorted(card)).toEqual(cardKeys);
    expect(card.last_review).not.toBeNull();
  });

  it("GET /stats: DeckStats", () => {
    const value = decode<DeckStats>(stats);
    expect(sorted(value)).toEqual(
      keys<DeckStats>(
        "total",
        "due",
        "new",
        "reviewed_today",
        "next_due",
        "new_today",
        "milestone",
        "streak",
        "streak_start",
        "history_start",
        "history",
        "due_new",
        "at_risk_total",
        "at_risk_done",
        "reviews_total",
        "reviews_done",
      ),
    );
    expect(Number.isNaN(Date.parse(value.next_due!))).toBe(false);
  });

  it("notes: Note with nested cards and next", () => {
    for (const note of decode<Note[]>([noteBasic, notePerson, ...notes])) {
      expect(sorted(note)).toEqual(noteKeys);
      expect(note.station).toBeNull();
      for (const card of note.cards) expect(sorted(card)).toEqual(noteCardKeys);
    }
    const person = decode<Note>(notePerson);
    expect(person.next?.card_id).toBe(person.cards[0]!.id);
  });

  it("POST /notes (both directions by default), PATCH and GET /notes/{id}: Note", () => {
    const created = decode<Note>(noteCreated);
    expect(created.cards.map((card) => [card.prompt, card.answer])).toEqual([
      [["front"], ["back"]],
      [["back"], ["front"]],
    ]);
    expect(created.next?.card_id).toBe(created.cards[0]!.id);
    const updated = decode<Note>(noteUpdated);
    expect(updated.id).toBe(created.id);
    expect(updated.fields).toEqual({ front: "la carte", back: "the menu" });
    expect(updated.cards).toHaveLength(1);
    for (const note of [created, updated, decode<Note>(noteFetched)]) {
      expect(sorted(note)).toEqual(noteKeys);
      for (const card of note.cards) expect(sorted(card)).toEqual(noteCardKeys);
    }
  });

  it("POST /cards/{id}/report: Report with its card", () => {
    const value = decode<Report>(report);
    expect(sorted(value)).toEqual(
      keys<Report>(
        "id",
        "card_id",
        "note_id",
        "reason",
        "comment",
        "status",
        "resolution",
        "created_at",
        "updated_at",
        "resolved_at",
        "card",
      ),
    );
    expect(sorted(value.card!)).toEqual(cardKeys);
  });

  it("GET /me and /me/tokens", () => {
    expect(sorted(decode<Me>(me))).toEqual(keys<Me>("id", "email", "provider", "created_at"));
    for (const token of [...tokens, ...tokensWithStats] as PersonalToken[]) {
      expect(sorted(token)).toEqual(
        keys<PersonalToken>("id", "name", "scope", "created_at", "expires_at", "last_used_at"),
      );
    }
    expect(tokensWithStats.map((token) => token.scope)).toEqual(["stats", "deck"]);
  });

  it("POST /me/tokens: the list's keys plus the value, once", () => {
    const created = decode<PersonalToken>(tokenCreated);
    expect(sorted(created)).toEqual(
      keys<PersonalToken>("id", "name", "scope", "created_at", "expires_at", "last_used_at", "token"),
    );
    expect(created.token).toMatch(/^lc_pat_/);
    expect(created.expires_at).not.toBeNull();
  });

  it("POST /import/anki: the report, the same keys for a dry run and an import (spec 053)", () => {
    for (const json of [
      ankiImportPreview,
      ankiImportDone,
      ankiImportAgain,
      ankiImportDuplicates,
      ankiImportUnimportable,
    ]) {
      const report = decode<AnkiImportReport>(json);
      expect(sorted(report)).toEqual(
        keys<AnkiImportReport>(
          "dry_run",
          "format",
          "scheduling_included",
          "notes",
          "cards",
          "skipped",
          "note_types",
          "dropped",
          "scheduling",
          "samples",
        ),
      );
      expect(sorted(report.notes)).toEqual(
        keys<AnkiImportReport["notes"]>("found", "imported", "duplicates", "skipped"),
      );
      expect(sorted(report.cards)).toEqual(
        keys<AnkiImportReport["cards"]>("found", "imported", "duplicates", "skipped"),
      );
      for (const counts of [report.notes, report.cards]) {
        expect(counts.found).toBe(counts.imported + counts.duplicates + counts.skipped);
      }
      expect(report.skipped.map((s) => s.reason)).toEqual([
        "cloze",
        "unsupported_note_type",
        "media_only",
        "empty_field",
        "suspended",
      ]);
      for (const skip of report.skipped) {
        expect(sorted(skip)).toEqual(keys<AnkiImportReport["skipped"][number]>("reason", "notes", "cards"));
      }
      for (const type of report.note_types) {
        expect(sorted(type)).toEqual(
          keys<AnkiImportReport["note_types"][number]>("name", "notes", "imported", "front", "back", "dropped_fields"),
        );
      }
      expect(sorted(report.dropped)).toEqual(
        keys<AnkiImportReport["dropped"]>("images", "audio", "math", "formatting", "fields", "tags", "decks"),
      );
      expect(sorted(report.scheduling)).toEqual(keys<AnkiImportReport["scheduling"]>("fsrs", "replayed", "sm2", "new"));
      for (const sample of report.samples) {
        expect(sorted(sample)).toEqual(keys<AnkiImportReport["samples"][number]>("front", "back", "directions"));
      }
    }
    expect(decode<AnkiImportReport>(ankiImportPreview).samples.length).toBeGreaterThan(0);
    expect(decode<AnkiImportReport>(ankiImportDone).samples).toEqual([]);
  });

  it("GET /analytics/config: a project or null (spec 036)", () => {
    const on = decode<AnalyticsConfig>(analyticsConfig);
    expect(sorted(on)).toEqual(keys<AnalyticsConfig>("posthog"));
    expect(sorted(on.posthog!)).toEqual(["host", "key"]);
    expect(decode<AnalyticsConfig>(analyticsConfigOff).posthog).toBeNull();
  });
});

describe("location cards and area maps (spec 056 AC 28)", () => {
  const areaMapKeys = keys<AreaMap>(
    "id",
    "version",
    "name",
    "lat0",
    "lon0",
    "deg_per_unit",
    "max_zoom",
    "start_km",
    "right_km",
    "close_km",
    "land",
    "water",
    "rivers",
    "borders",
    "parks",
    "roads",
    "tracks",
    "lines",
    "attribution",
  );

  it("GET /cards: location cards of both angles, with their geo", () => {
    const cards = decode<Card[]>(geoCards);
    for (const card of cards) {
      expect(sorted(card)).toEqual([...cardKeys, "geo"].sort());
      expect([card.type, card.transit, isKnown(card)]).toEqual(["location", null, true]);
      expect(sorted(card.geo!)).toEqual(keys<Geo>("angle", "map", "version", "lat", "lon", "start"));
      expect(sorted(card.geo!.start)).toEqual(keys<GeoStart>("x", "y", "half_width"));
      expect(Object.keys(card.fields)).toEqual(noteFields.location);
    }
    expect(cards.map((card) => [card.fields.name, card.geo!.angle, card.geo!.map])).toEqual([
      ["Lyon", "place", "france"],
      ["Brest", "name", "france"],
      ["Eiffel Tower", "place", "paris"],
      ["Arc de Triomphe", "name", "paris"],
      ["Tokyo", "place", "world"],
    ]);
    const [lyon, brest] = cards;
    expect([lyon!.prompt, lyon!.answer, lyon!.front]).toEqual([
      ["name"],
      ["position", "map"],
      "Place on the map (France): Lyon",
    ]);
    expect([brest!.prompt, brest!.answer, brest!.back]).toEqual([["position"], ["name", "map"], "Brest"]);
    expect(lyon!.geo!.version).toBe(decode<AreaMap>(franceMap).version);
  });

  it("a card without `geo` (an older server) still decodes; a future geo angle is skipped", () => {
    const cards = decode<Card[]>(cardsDue);
    expect(cards.every((card) => card.geo === undefined && isKnown(card))).toBe(true);
    const lyon = decode<Card[]>(geoCards)[0]!;
    expect(isKnown({ ...lyon, geo: { ...lyon.geo!, angle: "trace" as never } })).toBe(false);
  });

  it("GET /notes/{id} of a location: its fields and both cards", () => {
    const note = decode<Note>(noteLocation);
    expect(sorted(note)).toEqual(noteKeys);
    for (const card of note.cards) expect(sorted(card)).toEqual(noteCardKeys);
    expect([note.type, note.fields, note.station]).toEqual([
      "location",
      { name: "Lyon", position: "45.7640, 4.8357", map: "france" },
      null,
    ]);
    expect(note.cards.map((card) => card.prompt)).toEqual([["name"], ["position"]]);
  });

  it("GET /maps/france and /maps/world: land, sea and borders, no tracks", () => {
    for (const json of [franceMap, worldMap]) {
      const map = decode<AreaMap>(json);
      expect(sorted(map)).toEqual(areaMapKeys);
      expect(map.land.length).toBeGreaterThan(0);
      expect(map.borders.length).toBeGreaterThan(0);
      expect([map.tracks, map.lines, map.parks, map.roads]).toEqual([[], [], [], []]);
      expect(typeof map.land[0]![0]![0]).toBe("number");
    }
    const france = decode<AreaMap>(franceMap);
    expect([france.name, france.max_zoom, france.start_km, france.right_km, france.close_km]).toEqual([
      "France",
      24,
      200,
      20,
      60,
    ]);
    expect(france.rivers.length).toBeGreaterThanOrEqual(4);
    expect(decode<AreaMap>(worldMap).max_zoom).toBe(128);
  });

  it("GET /maps/paris: water, parks, roads and the metro tracks, no land and no names", () => {
    const map = decode<AreaMap>(parisMap);
    expect(sorted(map)).toEqual(areaMapKeys);
    expect([map.land, map.rivers, map.borders, map.max_zoom]).toEqual([[], [], [], 16]);
    expect(sorted(map.tracks[0]!)).toEqual(keys<AreaTrack>("lines", "points"));
    expect(map.lines).toHaveLength(16);
    expect(sorted(map.lines[0]!)).toEqual(["color", "line", "text_color"]);
    expect(JSON.stringify(map)).not.toMatch(/Châtelet|Eiffel/);
  });
});
