// The REST API's JSON, exactly as docs/architecture.md's table describes it (spec 034 decision 9). Hand-written, no
// runtime validation: the same origin serves both sides of one commit; tests/decoding.test.ts parses real responses.
// Dates stay ISO strings on the wire; `format.ts` reads them.

/** `station` notes come from a network (spec 039): read-only here, their cards are angles. */
export type NoteType = "basic" | "person" | "station";
export type CardState = "new" | "learning" | "review" | "relearning";
export type Rating = "again" | "hard" | "good" | "easy";
/** `broken_photo` is filed by the app only, never offered in the menu (spec 015). */
export type ReportReason = "wrong" | "drop" | "doubt" | "rephrase" | "other" | "broken_photo";

/** Each type's fields in display order (spec 014). */
export const noteFields: Record<NoteType, string[]> = {
  basic: ["front", "back"],
  person: ["photo", "name", "description"],
  station: ["name", "network"],
};

/** A type this client knows: an element of another type is skipped, not shown (spec 039 AC 27). */
export function isKnownType(type: string): type is NoteType {
  return Object.hasOwn(noteFields, type);
}

/** The station card angles this client draws; a card of another (future) angle is skipped like an unknown type. */
export const transitAngles = ["neighbours", "lines"] as const;

/** A card or note this client can show: a known type and, for a card with a `transit`, a known angle. */
export function isKnown(item: { type: string; transit?: { angle: string } | null }): boolean {
  return isKnownType(item.type) && (!item.transit || (transitAngles as readonly string[]).includes(item.transit.angle));
}

/** A line as the server sends it: the official colour and its text colour (content, not UI: spec 039 decision 12). */
export interface TransitLine {
  line: string;
  color: string;
  text_color: string;
}

/** What a station card shows, built by the server (spec 039 decision 9): a strip of `stops` with `hidden` as "?"
 *  (`neighbours`), or the station's `lines` (`lines`). `from` / `to` are the termini, null when one is in `stops`. */
export interface Transit {
  angle: (typeof transitAngles)[number];
  network: string;
  line: TransitLine | null;
  stops: string[];
  hidden: number | null;
  from: string | null;
  to: string | null;
  lines: TransitLine[];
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
  angles: Transit["angle"][] | null;
  lines_chosen: string[] | null;
  cards: number;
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
