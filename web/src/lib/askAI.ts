// "Ask about this card" (specs 016, 016b): ports of iOS `AskText` and `AIApp.link`. The web opens each AI app's web
// page in a new tab; Claude and ChatGPT get the text prefilled.

import { noteFields, type Card } from "./types";

export type AIApp = "vibe" | "claude" | "chatgpt" | "perplexity" | "grok" | "copyOnly";

export const aiApps: { id: AIApp; title: string }[] = [
  { id: "vibe", title: "Vibe" },
  { id: "claude", title: "Claude" },
  { id: "chatgpt", title: "ChatGPT" },
  { id: "perplexity", title: "Perplexity" },
  { id: "grok", title: "Grok" },
  { id: "copyOnly", title: "Copy only" },
];

export const aiAppStorageKey = "aiApp";

/** The stored choice (Settings, phase 3); Vibe by default, as on iOS. */
export function storedAIApp(storage: Pick<Storage, "getItem">): AIApp {
  const value = storage.getItem(aiAppStorageKey);
  return aiApps.some((app) => app.id === value) ? (value as AIApp) : "vibe";
}

/** The card written out for an AI app: its id, so an agent can look it up, and both sides as shown. */
export function askText(card: Card): string {
  const header = `This is the card ${card.id.toLowerCase()} in the Alfred la Carte flashcard app.\n`;
  // A station or location card's sides are the server's plain text (spec 039 decision 9, spec 056 decision 14).
  if (card.type === "station" || card.type === "location")
    return `${header}Question: ${card.front}\nAnswer: ${card.back}\n\n`;
  const fields = noteFields[card.type];
  const answer = card.type === "person" ? fields.filter((name) => !card.prompt.includes(name)) : card.answer;
  const side = (names: string[]) =>
    fields
      .filter((name) => names.includes(name) && card.fields[name])
      .map((name) => {
        const value = card.fields[name];
        return card.type === "person" ? `${name.charAt(0).toUpperCase()}${name.slice(1)}: ${value}` : value;
      })
      .join("; ");
  return `${header}Question: ${side(card.prompt)}\nAnswer: ${side(answer)}\n\n`;
}

/** The notice after "Ask about this card" (web-app.md §5). A web page always opens, so only the copy can fail; then
 *  Claude and ChatGPT still have the text, in their URL. */
export function askNotice(app: AIApp, copied: boolean): string {
  if (copied) return "Copied";
  if (app === "claude" || app === "chatgpt") return `Opened in ${aiApps.find((a) => a.id === app)!.title}`;
  return "Couldn't copy";
}

/** Only RFC 3986 unreserved characters stay literal. */
function encoded(text: string): string {
  return encodeURIComponent(text).replace(/[!'()*]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);
}

/** The page "Ask about this card" opens; null for "Copy only". */
export function aiLink(app: AIApp, text: string): string | null {
  switch (app) {
    case "vibe":
      return "https://chat.mistral.ai/chat/";
    case "claude":
      return `https://claude.ai/new?q=${encoded(text)}`;
    case "chatgpt":
      return `https://chatgpt.com/?q=${encoded(text)}`;
    case "perplexity":
      return "https://www.perplexity.ai/search";
    case "grok":
      return "https://grok.com/";
    case "copyOnly":
      return null;
  }
}
