// The web's DecodingTests (spec 034 decision 9): real API responses (tests/fixtures, captured from a local API)
// carry exactly the keys `lib/types.ts` declares. A contract change fails here until the types follow.
// The station fixtures: Paris metro lines 1, 3bis and 13 imported through POST /networks on a scratch API.
import { describe, expect, it } from "vitest";
import type {
  AnalyticsConfig,
  Card,
  DeckStats,
  Me,
  Network,
  Note,
  NoteCard,
  PersonalToken,
  Report,
  Station,
  Transit,
} from "../src/lib/types";
import { isKnown } from "../src/lib/types";
import analyticsConfig from "./fixtures/analytics-config.json";
import analyticsConfigOff from "./fixtures/analytics-config-off.json";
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
import report from "./fixtures/report.json";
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

  it("a station card of an unknown angle (a future `map`) is skipped like an unknown type (spec 039 AC 27)", () => {
    const cards = decode<Card[]>(cardsDueStation);
    expect(cards.every(isKnown)).toBe(true);
    const map = { ...cards[0]!, transit: { ...cards[0]!.transit!, angle: "map" } };
    expect(isKnown(map)).toBe(false);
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

  it("GET /analytics/config: a project or null (spec 036)", () => {
    const on = decode<AnalyticsConfig>(analyticsConfig);
    expect(sorted(on)).toEqual(keys<AnalyticsConfig>("posthog"));
    expect(sorted(on.posthog!)).toEqual(["host", "key"]);
    expect(decode<AnalyticsConfig>(analyticsConfigOff).posthog).toBeNull();
  });
});
