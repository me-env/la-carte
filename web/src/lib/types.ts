// The REST API's JSON, exactly as docs/architecture.md's table describes it (spec 034 decision 9). Hand-written, no
// runtime validation: the same origin serves both sides of one commit; tests/decoding.test.ts parses real responses.
// Dates stay ISO strings on the wire; `format.ts` reads them.

export type NoteType = "basic" | "person";
export type CardState = "new" | "learning" | "review" | "relearning";
export type Rating = "again" | "hard" | "good" | "easy";
/** `broken_photo` is filed by the app only, never offered in the menu (spec 015). */
export type ReportReason = "wrong" | "drop" | "doubt" | "rephrase" | "other" | "broken_photo";

/** Each type's fields in display order (spec 014). */
export const noteFields: Record<NoteType, string[]> = {
  basic: ["front", "back"],
  person: ["photo", "name", "description"],
};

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
