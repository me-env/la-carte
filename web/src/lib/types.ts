// The REST API's JSON, exactly as docs/architecture.md's table describes it (spec 034 decision 9). Hand-written, no
// runtime validation: the same origin serves both sides of one commit; tests/decoding.test.ts parses real responses.
// Dates stay ISO strings on the wire; `format.ts` reads them.

/** `station` notes come from a network (spec 039): read-only here, their cards are angles. `location` notes (spec
 *  056) are added by agents: read-only here too. */
export type NoteType = "basic" | "person" | "station" | "location";
export type CardState = "new" | "learning" | "review" | "relearning";
export type Rating = "again" | "hard" | "good" | "easy";
/** `broken_photo` is filed by the app only, never offered in the menu (spec 015). */
export type ReportReason = "wrong" | "drop" | "doubt" | "rephrase" | "other" | "broken_photo";

/** Each type's fields in display order (spec 014). */
export const noteFields: Record<NoteType, string[]> = {
  basic: ["front", "back"],
  person: ["photo", "name", "description"],
  station: ["name", "network"],
  location: ["name", "position", "map"],
};

/** A type this client knows: an element of another type is skipped, not shown (spec 039 AC 27). */
export function isKnownType(type: string): type is NoteType {
  return Object.hasOwn(noteFields, type);
}

/** The station card angles this client draws; a card of another (future) angle is skipped like an unknown type.
 *  `map`: either question drawn on a map of the area (spec 049); `place`: find the station on the network's map
 *  (spec 051). */
export const transitAngles = ["neighbours", "lines", "map", "place"] as const;

/** A location card's angles (spec 056): `place` (tap the spot on the map) and `name` (name the marked spot). */
export const geoAngles = ["place", "name"] as const;

/** A card or note this client can show: a known type and, for a card with a `transit` or a `geo`, a known angle. */
export function isKnown(item: {
  type: string;
  transit?: { angle: string } | null;
  geo?: { angle: string } | null;
}): boolean {
  return (
    isKnownType(item.type) &&
    (!item.transit || (transitAngles as readonly string[]).includes(item.transit.angle)) &&
    (!item.geo || (geoAngles as readonly string[]).includes(item.geo.angle))
  );
}

/** A line as the server sends it: the official colour and its text colour (content, not UI: spec 039 decision 12). */
export interface TransitLine {
  line: string;
  color: string;
  text_color: string;
}

/** What a station card shows, built by the server (spec 039 decision 9): a strip of `stops` with `hidden` as "?"
 *  (`neighbours`), the station's `lines` (`lines`), or a map of the area (`map`, spec 049). `from` / `to` are the
 *  termini, null when one is in `stops`. */
export interface Transit {
  angle: (typeof transitAngles)[number];
  network: string;
  line: TransitLine | null;
  stops: string[];
  hidden: number | null;
  from: string | null;
  to: string | null;
  lines: TransitLine[];
  /** The window around the station, `angle` `map` only (null otherwise, absent from an older server). */
  map?: TransitMap | null;
  /** The station to find on its network's map, `angle` `place` only (null otherwise, absent before spec 051). */
  place?: TransitPlace | null;
}

/** A place card's question (spec 051 decision 4): the map is the network's (`GET /networks/{network_id}/map`, cached
 *  by `version`), the same for every card; `hidden_places` are landmarks not drawn on this card. */
export interface TransitPlace {
  network_id: string;
  version: string;
  station: string;
  hidden_places: string[];
}

/** A map window's station (spec 049 decision 6): `x` east, `y` down, the square is −1…1. `name` only on the asked
 *  station (`stations[0]`, at 0, 0) and its labelled neighbours; `inside: false` is an edge's end past the square. */
export interface MapStation {
  name: string | null;
  x: number;
  y: number;
  inside: boolean;
}

/** Two consecutive stations (`a`, `b` index `stations`), the lines running them in network order, and `points`, the
 *  track between them as flat `x, y` pairs (`[]`: a straight chord). */
export interface MapEdge {
  a: number;
  b: number;
  lines: string[];
  points: number[];
}

export interface MapPlace {
  name: string;
  x: number;
  y: number;
}

/** OpenStreetMap layers (decision 15): polygons as lists of rings (flat `x, y`, filled even-odd), roads as flat lines. */
export interface MapBase {
  water: number[][][];
  parks: number[][][];
  roads: number[][];
  places: MapPlace[];
}

/** A small north-up map around a station, cut by the server (spec 049 "API changes"). `ask`: name the ringed station
 *  (`station`) or say which lines serve it (`lines`, `edges` then hold only its lines). */
export interface TransitMap {
  ask: "station" | "lines";
  stations: MapStation[];
  edges: MapEdge[];
  lines: TransitLine[];
  base: MapBase;
  /** A short credit, not drawn on the map; `attribution` is the full notice (Study menu). */
  credit: string;
  attribution: string;
  /** How to draw this window on the network's whole map (spec 052): `ask` station on a mapped network only (null for
   *  `lines`, absent from an older server). */
  zoom?: TransitMapZoom | null;
}

/** A station map card on its network's map (spec 052 decision 2): the map is `GET /networks/{network_id}/map` (cached by
 *  `version`, as a place card's); `half_width` is the window's half-width in network units; `hidden_places` are
 *  landmarks not drawn on this card. */
export interface TransitMapZoom {
  network_id: string;
  version: string;
  half_width: number;
  hidden_places: string[];
}

/** A network map's station: `x` east, `y` down, every station within −1…1 (spec 051 decision 5). */
export interface NetworkMapStation {
  name: string;
  x: number;
  y: number;
}

/** `GET /networks/{id}/map` (spec 051): the whole network on 049's base map, one frame for every place card.
 *  `version` is a content hash; `km_per_unit` turns a unit distance into km. */
export interface NetworkMap {
  version: string;
  network: string;
  km_per_unit: number;
  stations: NetworkMapStation[];
  edges: MapEdge[];
  lines: TransitLine[];
  base: MapBase;
  attribution: string;
}

/** Where a location card's map starts (spec 056 decision 7), in the map's frame units: the centre, and half the view
 *  on the frame's shorter axis (start zoom = `1 / half_width`). */
export interface GeoStart {
  x: number;
  y: number;
  half_width: number;
}

/** What a location card asks (spec 056): `place` shows the name and the user taps the spot, `name` marks the spot and
 *  the user names it. The map is `GET /maps/{map}`, cached by `version`. */
export interface Geo {
  angle: (typeof geoAngles)[number];
  map: string;
  version: string;
  lat: number;
  lon: number;
  start: GeoStart;
}

/** A metro track on the Paris area map: the lines running it (side by side, network order), flat `x, y` points. */
export interface AreaTrack {
  lines: string[];
  points: number[];
}

/** `GET /maps/{id}` (spec 056): a fixed base map with no name on it. Equirectangular: `x = (lon − lon0)·cos(lat0) /
 *  deg_per_unit`, `y = (lat0 − lat) / deg_per_unit` (east, down). Polygons are rings of flat `x, y` (even-odd),
 *  polylines flat `x, y`; `land` is empty on Paris (no sea there). */
export interface AreaMap {
  id: string;
  version: string;
  name: string;
  lat0: number;
  lon0: number;
  deg_per_unit: number;
  max_zoom: number;
  start_km: number;
  right_km: number;
  close_km: number;
  land: number[][][];
  water: number[][][];
  rivers: number[][];
  borders: number[][];
  parks: number[][][];
  roads: number[][];
  tracks: AreaTrack[];
  lines: TransitLine[];
  attribution: string;
}

/** A station note's place in its network, derived by the server (spec 039 decision 3). */
export interface Station {
  network: string;
  /** The network data's credit, shown with the station (AC 25). */
  attribution: string;
  lines: TransitLine[];
  position: { lat: number; lon: number };
  neighbours: { line: string; toward: string; station: string }[];
}

/** `GET /networks`: a bundled network or one in the deck (spec 039). */
export interface Network {
  id: string | null;
  name: string;
  city: string;
  bundled: boolean;
  in_deck: boolean;
  source: string;
  licence: string;
  attribution: string;
  stations: number;
  lines: (TransitLine & { stations: number })[];
  angles: Exclude<Transit["angle"], "map">[] | null;
  lines_chosen: string[] | null;
  cards: number;
  /** Both angles are drawn on a map (spec 049); absent from an older server. */
  map?: boolean;
}

/** One direction of a note, as `/cards` returns it. */
export interface Card {
  id: string;
  note_id: string;
  type: NoteType;
  prompt: string[];
  answer: string[];
  /** The whole note's fields, not only the ones this card shows. */
  fields: Record<string, string>;
  front: string;
  back: string;
  state: CardState;
  due: string;
  last_review: string | null;
  created_at: string;
  updated_at: string;
  /** A station card's strip or lines; null for basic and person. */
  transit: Transit | null;
  /** A location card's question (spec 056); null for every other type, absent from an older server. */
  geo?: Geo | null;
}

/** A card as nested in a `Note`. */
export interface NoteCard {
  id: string;
  prompt: string[];
  answer: string[];
  state: CardState;
  due: string;
  last_review: string | null;
}

export interface Direction {
  prompt: string[];
  answer?: string[];
}

export interface Note {
  id: string;
  type: NoteType;
  fields: Record<string, string>;
  cards: NoteCard[];
  /** The card Study serves first and when (spec 028); null when every card is held by a report. */
  next: { card_id: string; ready_at: string } | null;
  created_at: string;
  updated_at: string;
  /** A station note's lines and neighbours; null for basic and person. */
  station: Station | null;
}

/** What the note editor saves: `POST /notes` whole, `PATCH /notes/{id}` its fields and directions. */
export interface NoteDraft {
  type: NoteType;
  fields: Record<string, string>;
  directions: Direction[];
}

export interface DeckStats {
  total: number;
  due: number;
  new: number;
  reviewed_today: number;
  next_due: string | null;
  new_today: number;
  milestone: number;
  streak: number;
  streak_start: string | null;
  history_start: string;
  history: string;
  due_new: number;
  at_risk_total: number;
  at_risk_done: number;
  reviews_total: number;
  reviews_done: number;
}

export interface Report {
  id: string;
  card_id: string;
  note_id: string;
  reason: ReportReason;
  comment: string | null;
  status: string;
  resolution: string | null;
  created_at: string;
  updated_at: string;
  resolved_at: string | null;
  card: Card | null;
}

export interface Me {
  id: string;
  email: string;
  provider: "apple" | "google" | "fake" | null;
  created_at: string;
}

export interface PersonalToken {
  id: string;
  name: string;
  scope: "deck" | "stats";
  created_at: string;
  expires_at: string | null;
  last_used_at: string | null;
  /** Only in the `POST /me/tokens` answer, once. */
  token?: string;
}

/** `POST /oauth/session` and `/oauth/session/refresh` (spec 034 decision 5): never a refresh token. */
export interface SessionToken {
  access_token: string;
  token_type: "Bearer";
  expires_in: number;
  scope: string;
}

/** `GET /analytics/config` (spec 036, public): PostHog's project key and host, or null when analytics are off. */
export interface AnalyticsConfig {
  posthog: { key: string; host: string } | null;
}

/** Why notes or cards of an Anki file don't come over (spec 053). Every reason is listed, 0 when none. */
export type AnkiSkipReason = "cloze" | "unsupported_note_type" | "media_only" | "empty_field" | "suspended";

/** `POST /import/anki?dry_run=…` (spec 053): what an Anki export brings, or brought. Nothing is written on a dry run;
 *  `samples` is empty when it isn't. `note_types` and `samples` hold the user's text. */
export interface AnkiImportReport {
  dry_run: boolean;
  format: "anki2" | "anki21" | "anki21b";
  /** False when the file has no review history and every card is new: exported without scheduling. */
  scheduling_included: boolean;
  notes: { found: number; imported: number; duplicates: number; skipped: number };
  cards: { found: number; imported: number; duplicates: number; skipped: number };
  skipped: { reason: AnkiSkipReason; notes: number; cards: number }[];
  note_types: {
    name: string;
    notes: number;
    imported: boolean;
    front: string | null;
    back: string | null;
    dropped_fields: string[];
  }[];
  dropped: {
    images: number;
    audio: number;
    math: number;
    formatting: number;
    fields: number;
    tags: number;
    decks: number;
  };
  scheduling: { fsrs: number; replayed: number; sm2: number; new: number };
  samples: { front: string; back: string; directions: string[] }[];
}
