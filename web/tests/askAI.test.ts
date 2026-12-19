// Spec 016 / 016b: the prompt (AskText) and each app's web URL (AIApp.link).
import { describe, expect, it } from "vitest";
import { aiLink, askNotice, askText, storedAIApp } from "../src/lib/askAI";
import type { Card } from "../src/lib/types";
import cards from "./fixtures/cards-due.json";
import stationCards from "./fixtures/cards-due-station.json";
import geoCards from "./fixtures/geo/cards.json";

const basic = (cards as unknown as Card[]).find((card) => card.type === "basic")!;
const person = (cards as unknown as Card[]).find((card) => card.prompt.includes("photo"))!;

describe("askAI", () => {
  it("writes a basic card as bare text", () => {
    expect(askText(basic)).toBe(
      `This is the card ${basic.id} in the Alfred la Carte flashcard app.\n` +
        `Question: ${basic.front}\nAnswer: ${basic.back}\n\n`,
    );
  });

  it("writes a person card's fields with labels, the answer being every non-prompt field", () => {
    expect(askText(person)).toBe(
      `This is the card ${person.id} in the Alfred la Carte flashcard app.\n` +
        "Question: Photo: https://example.com/ada.jpg\nAnswer: Name: Ada Lovelace; Description: wrote the first program\n\n",
    );
  });

  it("links each app's web page; Claude and ChatGPT prefilled with RFC 3986 encoding", () => {
    expect(aiLink("claude", "a b!'()*~")).toBe("https://claude.ai/new?q=a%20b%21%27%28%29%2A~");
    expect(aiLink("chatgpt", "x")).toBe("https://chatgpt.com/?q=x");
    expect(aiLink("vibe", "x")).toBe("https://chat.mistral.ai/chat/");
    expect(aiLink("perplexity", "x")).toBe("https://www.perplexity.ai/search");
    expect(aiLink("grok", "x")).toBe("https://grok.com/");
    expect(aiLink("copyOnly", "x")).toBeNull();
  });

  it("says Copied, else Opened in Claude / ChatGPT whose URL holds the text, else Couldn't copy (AC 17)", () => {
    for (const app of ["vibe", "claude", "chatgpt", "perplexity", "grok", "copyOnly"] as const) {
      expect(askNotice(app, true)).toBe("Copied");
    }
    expect(askNotice("claude", false)).toBe("Opened in Claude");
    expect(askNotice("chatgpt", false)).toBe("Opened in ChatGPT");
    for (const app of ["vibe", "perplexity", "grok", "copyOnly"] as const) {
      expect(askNotice(app, false)).toBe("Couldn't copy");
    }
  });

  it("reads the stored app, Vibe by default", () => {
    expect(storedAIApp({ getItem: () => null })).toBe("vibe");
    expect(storedAIApp({ getItem: () => "claude" })).toBe("claude");
    expect(storedAIApp({ getItem: () => "nonsense" })).toBe("vibe");
  });

  it("writes a location card's sides as the server's plain text (spec 056 decision 14)", () => {
    const lyon = (geoCards as unknown as Card[])[0]!;
    expect(askText(lyon)).toBe(
      `This is the card ${lyon.id} in the Alfred la Carte flashcard app.\n` +
        `Question: Place on the map (France): Lyon\nAnswer: 45.7640, 4.8357\n\n`,
    );
  });

  it("writes a station card's sides as the server's plain text (spec 039)", () => {
    const station = (stationCards as unknown as Card[])[0]!;
    expect(askText(station)).toBe(
      `This is the card ${station.id} in the Alfred la Carte flashcard app.\n` +
        `Question: ${station.front}\nAnswer: ${station.back}\n\n`,
    );
  });
});
