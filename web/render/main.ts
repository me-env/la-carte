// Render harness (never in dist/): mounts one screen in one state with a fake api, for scripts/web-render.sh.
//   vite build --mode render && vite preview --mode render --outDir dist-render
//   http://127.0.0.1:<port>/app/render.html#<screen>[.forest][.typewriter][.firstletter]   (a trailing "/" is ignored)
// .typewriter and .firstletter turn on the card font options (spec 041) for the study-* and settings screens.
// Screens: signin-idle, signin-error, study-front, study-revealed, study-long, study-phrase, study-planet, study-compound,
// study-person-front, study-person-revealed, study-person-caption, study-person-question, study-person-chain,
// long answers (spec 042): study-basic-long-answer, study-basic-long-answer-layoutD, study-person-nophoto-description-long,
// study-person-nophoto-description-short, study-person-photo-description; person descriptions shaped (spec 063):
// study-063-<dash|list>-<desc-q|name-rev|nophoto-rev>; study-milestones, study-report, study-report-other, study-edit,
// study-caughtup, study-empty, study-offline, study-shortcuts; deck-list, deck-search, deck-nomatch, deck-menu,
// deck-empty, deck-offline, editor-new-basic, editor-new-person, editor-edit-person, editor-invalid, editor-discard,
// editor-notfound; station cards (spec 039): study-strip-front, study-strip-revealed, study-strip-terminus,
// study-strip-longnames, study-strip-bis, study-lines-front, study-lines-revealed, deck-stations, editor-station;
// station maps (spec 049, zoomable from 052): study-map-front, study-map-revealed (after zooming out to ≈3×),
// study-map-zoomedout, study-map-panned, study-map-static (049's map while the network map loads), study-map-terminus, study-map-shared, study-map-republique, study-map-sentier,
// study-linesmap-front, study-linesmap-revealed, study-map-menu, editor-station-map;
// place cards (spec 051): study-place-front, study-place-zoomed, study-place-central (≈ 3.8× on Châtelet, spec 066),
// study-place-central-6x (≈ 6×), study-place-central-6-8x (≈ 6.8×), study-place-central-panned (≈ 3.8×, panned: a
// landmark across the fade),
// study-place-selected, study-place-right,
// study-place-wrong, study-place-gaveup, study-place-single-front, study-place-single-revealed (La Défense, spec 064),
// study-place-loading, study-place-error, editor-station-place;
// location cards (spec 056): study-geo-place-front (Lyon), study-geo-place-pinned, study-geo-place-right,
// study-geo-place-close, study-geo-place-far, study-geo-place-gaveup, study-geo-name-front, study-geo-name-revealed
// (Brest), study-geo-paris-place-front (Eiffel Tower), study-geo-paris-name-revealed (Arc de Triomphe),
// study-geo-world-front, study-geo-world-right (Tokyo), study-geo-loading, study-geo-error, editor-location,
// study-geo-coast-pinned, study-geo-coast-close (Brest as a place card), study-geo-world-pinned, deck-places,
// deck-filter-places (the Places filter on), deck-filter-places-menu (its menu open), app-study-geo, app-study-geo-world, app-study-geo-coast-pinned,
// app-study-geo-close, app-study-geo-name;
// settings, settings-forest, settings-delete, settings-error, tokens-list, tokens-empty, tokens-revoke, tokens-create,
// tokens-created; Import from Anki (spec 053): import-empty, import-reading, import-preview, import-noschedule,
// import-nothing (every note already in the deck), import-unimportable (nothing importable), import-importing, import-done, import-error, import-importerror.
// The whole app at a route (the desktop shell from 1024 px, web-app.md §14): app-study, app-revealed, app-cards,
// app-basic, app-person, app-dirty, app-new, app-menu, app-settings, app-tokens, app-import-<state> (each import state
// above); each card type in the shell (§15):
// app-study-person, app-study-person-revealed, app-study-map, app-study-map-revealed, app-study-linesmap-revealed,
// app-study-long-revealed, app-study-report, app-study-place, app-study-place-selected, app-study-place-wrong.
import { mount, tick } from "svelte";
import "../src/app.css";
import App from "../src/App.svelte";
import AccessTokens from "../src/components/AccessTokens.svelte";
import AnkiImport from "../src/components/AnkiImport.svelte";
import Deck from "../src/components/Deck.svelte";
import NoteEditor from "../src/components/NoteEditor.svelte";
import Settings from "../src/components/Settings.svelte";
import SignIn from "../src/components/SignIn.svelte";
import Study from "../src/components/Study.svelte";
import { ApiError, type Api } from "../src/lib/api";
import { navigate } from "../src/lib/router";
import type { Session } from "../src/lib/session";
import { kmPerUnit, project, startViewport } from "../src/lib/geoMap";
import { fittedViewport, placeFades, startViewport as placeStart, stationNamed, toScreen } from "../src/lib/placeMap";
import type { AnkiImportReport, AreaMap, Card, DeckStats, NetworkMap, Note, PersonalToken } from "../src/lib/types";
import geoCards from "../tests/fixtures/geo/cards.json";
import franceAreaMap from "../tests/fixtures/geo/france.json";
import noteLocation from "../tests/fixtures/geo/note-location.json";
import parisAreaMap from "../tests/fixtures/geo/paris.json";
import worldAreaMap from "../tests/fixtures/geo/world.json";
import { AnkiImportStore } from "../src/state/ankiImport.svelte";
import { CardStyle, cardStyleKey } from "../src/state/cardStyle.svelte";
import { DeckStore } from "../src/state/deck.svelte";
import { EditorStore } from "../src/state/editor.svelte";
import { SettingsStore } from "../src/state/settings.svelte";
import { StudyStore } from "../src/state/study.svelte";
import { TokensStore } from "../src/state/tokens.svelte";

import stationCards from "../tests/fixtures/cards-due-station.json";
import noteStation from "../tests/fixtures/note-station.json";
import chateletLinesMap from "../tests/fixtures/station-map/chatelet-lines.json";
import chateletMap from "../tests/fixtures/station-map/chatelet-map.json";
import grandsBoulevardsMap from "../tests/fixtures/station-map/grands-boulevards-map.json";
import laDefenseMap from "../tests/fixtures/station-map/la-defense-map.json";
import noteStationMap from "../tests/fixtures/station-map/note-station-map.json";
import republiqueMap from "../tests/fixtures/station-map/republique-map.json";
import sentierMap from "../tests/fixtures/station-map/sentier-map.json";
import chateletPlace from "../tests/fixtures/place/chatelet-place.json";
import laDefensePlace from "../tests/fixtures/place/la-defense-place.json";
import parisNetworkMap from "../tests/fixtures/place/paris-network-map.json";
import ankiDone from "./anki/done.json";
import ankiDuplicates from "./anki/duplicates.json";
import ankiPreview from "./anki/preview.json";
import ankiUnimportable from "./anki/unimportable.json";
import portrait from "./portrait.svg";

const [screen = "", ...options] = location.hash.slice(1).replace(/\/$/, "").split(".");
// The renderer captures two frames after load: a script-driven animation (the place map's reveal framing, 250 ms) would
// be caught at its start. Scripts see Reduce Motion, so it jumps to its end; CSS keeps the renderer's own setting.
const realMatchMedia = window.matchMedia.bind(window);
window.matchMedia = (query: string) => realMatchMedia(/prefers-reduced-motion:\s*reduce/.test(query) ? "all" : query); // "all" always matches
if (options.includes("forest")) document.documentElement.dataset.theme = "forest";
const cardOptions = new Map<string, string>([
  ["cardFont", options.includes("typewriter") ? "americanTypewriter" : "system"],
  ["cardFirstLetter", String(options.includes("firstletter"))],
]);
const cardStyle = new CardStyle(
  { getItem: (key) => cardOptions.get(key) ?? null, setItem: (key, value) => void cardOptions.set(key, value) },
  document.documentElement,
);
cardStyle.setTypeface(cardStyle.typeface); // sets data-card-font, as public/theme.js does in the app
const context = new Map([[cardStyleKey, cardStyle]]);

function card(id: string, front: string, back: string): Card {
  return {
    id,
    note_id: `n-${id}`,
    type: "basic",
    prompt: ["front"],
    answer: ["back"],
    fields: { front, back },
    front,
    back,
    state: "review",
    due: "2026-11-30T12:00:00Z",
    last_review: null,
    created_at: "2026-11-30T12:00:00Z",
    updated_at: "2026-11-30T12:00:00Z",
    transit: null,
  };
}

// A long synthetic description for the line-breaking rule (design-system.md "Line breaking"): dashes, a date range.
const longDescription =
  "Solutions Engineer, Field Engineering EMEA, Lyon. — SE staffed full-time on the Harbor Freight Assistant project " +
  "(Jul 2026–Feb 2027); joined Acme in Jun 2026.";
/** A dash chain too long to join: it wraps normally, no overflow and no lone word. */
const chainDescription = "Board member 2019 – 2020 – 2021 – 2022 – 2023 – 2024 – 2025 – 2026 – 2027, +33 6 12 34 56 78";

function person(prompt: string[], description = "Wrote the first program"): Card {
  const fields = { photo: portrait, name: "Ada Lovelace", description };
  const answer = ["photo", "name", "description"].filter((name) => !prompt.includes(name));
  return { ...card("p", "", ""), type: "person", prompt, answer, fields };
}

/** Spec 063: the iOS `personDescriptionShapes` fixtures, as the question, revealed under a photo, without a photo. */
const shapes: Record<string, string> = {
  dash:
    "Head of Platform Partnerships, Northern Europe, Copenhagen. — Previously ran developer relations at " +
    "Contoso (2019–2024) and co-founded a small analytics studio; joined Fabrikam in Sep 2025.",
  list:
    "Staff Engineer, Payments, Oslo. — Works on the ledger: refunds, payouts and reconciliation; runs the " +
    "on-call rota; also mentors two new hires.",
};
const shapeScreens = Object.fromEntries(
  Object.entries(shapes).flatMap(([name, text]) => [
    [`study-063-${name}-desc-q`, () => study(store([person(["description"], text)]))],
    [`study-063-${name}-name-rev`, () => study(store([person(["name"], text)]), (s) => s.reveal())],
    [`study-063-${name}-nophoto-rev`, () => study(store([personNoPhoto(text)]), (s) => s.reveal())],
  ]),
);

/** A person card without a photo (spec 042): name → description. */
function personNoPhoto(description: string): Card {
  const fields = { name: "Lise Moreau", description };
  return { ...card("np", "", ""), type: "person", prompt: ["name"], answer: ["description"], fields };
}

// Long answers (spec 042), synthetic texts B and P and the layout D question.
const backB =
  "The shared configuration repository and build system that owns service routes, releases, and cluster settings.";
const descriptionP =
  "PRX (radio side). Head of audio/video distribution projects, North Radio group. Main scoping contact: ingest " +
  "workflow, SFTP drop to the partner portal; entry point for the named radio tech contact (compliance referent " +
  "still TBD).";
const longAnswer = card("b", "Platform repo?", backB);
const longAnswerLayoutD = card("bd", "Which internal tool owns the service routes and the release settings?", backB);

/** A station map card (spec 049) from 049a's fixtures. */
const mapCard = (json: unknown) => json as Card;
/** Châtelet's place card (spec 051), on 051a's Paris map. */
const placeCard = chateletPlace as unknown as Card;
/** La Défense (line 1 only) as a place card (spec 064): the single-line row, no "+". */
const singlePlaceCard = laDefensePlace as unknown as Card;
const [lyonCard, brestCard, eiffelCard, arcCard, tokyoCard] = geoCards as unknown as Card[];
/** Brest as a place card (the fixture's is a name card): a coast, started 0.45 half-widths east and 0.2 south of it,
 *  as the API's start rule would. */
const brestPlaceCard = ((): Card => {
  const geo = brestCard!.geo!;
  const half = geo.start.half_width;
  return {
    ...brestCard!,
    id: "brest-place",
    prompt: ["name"],
    answer: ["position", "map"],
    geo: {
      ...geo,
      angle: "place",
      start: { x: geo.start.x + 0.45 * half, y: geo.start.y + 0.2 * half, half_width: half },
    },
  };
})();
const areaMaps: Record<string, AreaMap> = {
  france: franceAreaMap as AreaMap,
  paris: parisAreaMap as AreaMap,
  world: worldAreaMap as AreaMap,
};

/** A station card from the contract's fixtures (spec 039), by station name and angle. */
function station(name: string, angle = "neighbours"): Card {
  return (stationCards as Card[]).find((c) => c.fields.name === name && c.transit!.angle === angle)!;
}

const short = card("a", "serendipity", "finding something good without looking for it");
const long = card(
  "l",
  "In the forgetting curve, what happens to how quickly you forget a fact each time you successfully review it " +
    "just before you would have lost it?",
  "You forget it more slowly: each well-timed review makes the memory more stable, so the next interval can be longer.",
);

// Line breaking (design-system.md "Line breaking"): a 2-line phrase (balanced), a 3+ line question (pretty), and a
// German compound longer than the column (hyphenates instead of clipping).
const phrase = card("ph", "How tall is the Eiffel Tower, including its antennas?", "330 m (1,083 ft)");
const planet = card(
  "pl",
  "Which planet in our solar system has the shortest day, spinning once on its axis in under ten hours?",
  "Jupiter",
);
const compound = card("de", "Donaudampfschifffahrtsgesellschaftskapitän", "Danube steamship company captain");

const ladder: DeckStats = {
  total: 120,
  due: 64,
  new: 40,
  reviewed_today: 52,
  next_due: null,
  new_today: 9,
  milestone: 15,
  streak: 4,
  streak_start: "2026-11-27",
  history_start: "2026-11-01",
  history: "ssss",
  due_new: 40,
  at_risk_total: 14,
  at_risk_done: 14,
  reviews_total: 52,
  reviews_done: 30,
};

function store(
  cards: Card[] | ApiError,
  stats: Partial<DeckStats> = {},
  networkMap: unknown = parisNetworkMap,
  areaMap: "loaded" | "loading" | ApiError = "loaded",
) {
  const answer = <T>(value: T | ApiError) =>
    value instanceof ApiError ? Promise.reject(value) : Promise.resolve(value);
  const api = {
    dueCards: () => answer(cards),
    stats: () => answer({ ...ladder, ...stats }),
    review: () => answer(short),
    updateCard: () => answer(short),
    reportCard: () => answer({}),
    networkMap: () => (networkMap === null ? new Promise(() => {}) : answer(networkMap)),
    areaMap: (id: string) =>
      areaMap === "loading" ? new Promise(() => {}) : answer(areaMap === "loaded" ? areaMaps[id] : areaMap),
  };
  const env = { onSignedOut() {}, aiApp: () => "vibe" as const, copy: async () => {}, open() {} };
  return new StudyStore(api as never, env);
}

async function study(s: StudyStore, then?: (s: StudyStore) => unknown) {
  mount(Study, {
    target: document.getElementById("app")!,
    props: { store: s, onDeck() {}, onAdd() {}, onSettings() {} },
    context,
  });
  for (let i = 0; i < 5; i++) await tick();
  await then?.(s);
  await tick();
}

// ---------- Cards and the note editor (phase 2) ----------

const day = 86_400_000;
function note(id: string, fields: Record<string, string>, cards: number, readyIn = 0, state = "new"): Note {
  const type = "name" in fields ? "person" : "basic";
  const ready = new Date(Date.now() + readyIn * day).toISOString();
  const all = (type === "person" ? ["photo", "name", "description"] : ["front", "back"]).filter((f) => fields[f]);
  const list = all.slice(0, cards).map((prompt, index) => ({
    id: `${id}-${index}`,
    prompt: [prompt],
    answer: all.filter((f) => f !== prompt),
    state: state as Note["cards"][number]["state"],
    due: ready,
    last_review: null,
  }));
  const at = "2026-11-30T12:00:00Z";
  return {
    id,
    type,
    fields,
    cards: list,
    next: { card_id: `${id}-0`, ready_at: ready },
    created_at: at,
    updated_at: at,
    station: null,
  };
}

const photo = new URL(portrait, location.href).href;
const ada = note("ada", { photo, name: "Ada Lovelace", description: "Wrote the first program" }, 2, 3, "review");
const notes: Note[] = [
  note("n1", { front: "serendipity", back: "finding something good without looking for it" }, 2),
  ada,
  note("n2", { front: "la carte", back: "the menu" }, 1, 0, "review"),
  note("n3", { front: "What is the capital of Australia?", back: "Canberra" }, 1, 1, "review"),
  note(
    "n4",
    { front: "forgetting curve", back: "how memory of a fact decays over time when it is not reviewed or used again" },
    2,
    20,
    "review",
  ),
  note("n5", { front: "Mise en place", back: "everything in its place before cooking" }, 2, 125, "review"),
  { ...note("n6", { front: "ephemeral", back: "lasting a very short time" }, 1), next: null },
];

function deckStore(answer: Note[] | ApiError, query = "") {
  const api = {
    notes: (_query?: string, type?: string) =>
      answer instanceof ApiError
        ? Promise.reject(answer)
        : Promise.resolve(answer.filter((note) => !type || note.type === type)),
    deleteNote: () => Promise.resolve(),
  };
  const store = new DeckStore(api, { onSignedOut() {}, onChanged() {} });
  store.query = query;
  store.load();
  return store;
}

async function deck(deckStore: DeckStore, then?: () => void) {
  await study(store([short]));
  mount(Deck, {
    target: document.body,
    props: { store: deckStore, open: true, onClose() {}, onOpenNote() {}, onAdd() {}, onSettings() {} },
  });
  for (let i = 0; i < 5; i++) await tick();
  then?.();
  await tick();
}

async function editor(make: () => EditorStore, then?: (s: EditorStore) => void) {
  await study(store([short]));
  const s = make();
  mount(NoteEditor, { target: document.body, props: { store: s, onLeave() {} } });
  for (let i = 0; i < 5; i++) await tick();
  then?.(s);
  await tick();
}

const editorApi = {
  note: () => Promise.reject(new ApiError("notFound")),
  addNote: () => new Promise<Note>(() => {}),
  updateNote: () => new Promise<Note>(() => {}),
  deleteNote: () => Promise.resolve(),
};
const editorEnv = { onSignedOut() {}, onSaved() {}, onDeleted() {} };

// ---------- Settings and access tokens (phase 3) ----------

async function settings(theme: string | null, then?: (s: SettingsStore) => void) {
  await study(store([short]));
  const saved = new Map(theme ? [["theme", theme]] : []);
  const s = new SettingsStore(
    {
      me: async () => ({ id: "u", email: "ada@example.com", provider: "google", created_at: "" }),
      deleteMe: () => Promise.reject(new ApiError("offline")),
    },
    {
      storage: { getItem: (key) => saved.get(key) ?? null, setItem: (key, value) => void saved.set(key, value) },
      root: document.documentElement,
      cardStyle,
      signOut: async () => {},
      onSignedOut() {},
    },
  );
  s.load();
  mount(Settings, {
    target: document.body,
    props: { store: s, open: true, onBack() {}, onTokens() {}, onImport() {} },
  });
  for (let i = 0; i < 5; i++) await tick();
  then?.(s);
  await tick();
}

const ago = (days: number) => new Date(Date.now() - days * day).toISOString();
const tokenList: PersonalToken[] = [
  {
    id: "t1",
    name: "Laptop script",
    scope: "deck",
    created_at: ago(18),
    expires_at: new Date(Date.now() + 72 * day).toISOString(),
    last_used_at: ago(0.1),
  },
  { id: "t2", name: "Home server", scope: "deck", created_at: ago(59), expires_at: null, last_used_at: null },
  { id: "t3", name: "Widget", scope: "stats", created_at: ago(30), expires_at: null, last_used_at: ago(0.01) },
];

async function tokens(list: PersonalToken[], then?: (s: TokensStore) => void | Promise<void>) {
  await study(store([short]));
  const s = new TokensStore(
    {
      listTokens: async () => list,
      createToken: async (name, days) => ({
        id: "t9",
        name,
        scope: "deck",
        created_at: new Date().toISOString(),
        expires_at: days === null ? null : new Date(Date.now() + days * day).toISOString(),
        last_used_at: null,
        token: "lc_pat_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx",
      }),
      revokeToken: async () => {},
    },
    { onSignedOut() {}, copy: async () => {} },
  );
  s.load();
  mount(AccessTokens, { target: document.body, props: { store: s, onBack() {} } });
  for (let i = 0; i < 5; i++) await tick();
  await then?.(s);
  for (let i = 0; i < 5; i++) await tick();
}

// ---------- Import from Anki (spec 053) ----------

/** The import state of an `import-<state>` or `app-import-<state>` screen. */
const importState = screen.replace(/^(app-)?import-/, "");
const never = () => new Promise<never>(() => {});

/** The fake `POST /import/anki` for `importState`: a request held in flight never answers. */
function importAnki(file: Blob, dryRun: boolean): Promise<AnkiImportReport> {
  void file;
  const fixtures: Record<string, unknown> = { nothing: ankiDuplicates, unimportable: ankiUnimportable };
  const preview = structuredClone(fixtures[importState] ?? ankiPreview) as AnkiImportReport;
  if (importState === "noschedule") preview.scheduling_included = false;
  if (dryRun) {
    if (importState === "reading") return never();
    if (importState === "error") {
      return Promise.reject(new ApiError("invalid", "This is not an Anki export (.apkg or .colpkg)."));
    }
    return Promise.resolve(preview);
  }
  if (importState === "importing") return never();
  if (importState === "importerror") return Promise.reject(new ApiError("failed"));
  return Promise.resolve(ankiDone as AnkiImportReport);
}

/** Chooses a file in the page and goes on to `importState`, as a user does. */
async function driveImport() {
  if (importState === "empty") return;
  const input = document.querySelector<HTMLInputElement>('[data-testid="import.file"]')!;
  const transfer = new DataTransfer();
  const name = importState === "error" ? "notes.zip" : "French vocabulary.apkg";
  transfer.items.add(new File([new Uint8Array(2_400_000)], name));
  input.files = transfer.files;
  input.dispatchEvent(new Event("change", { bubbles: true }));
  for (let i = 0; i < 10; i++) await tick();
  if (["importing", "done", "importerror"].includes(importState)) {
    document.querySelector<HTMLButtonElement>('[data-testid="import.confirm"]')!.click();
    for (let i = 0; i < 10; i++) await tick();
  }
}

async function importPage() {
  await study(store([short]));
  const s = new AnkiImportStore({ importAnki }, { onSignedOut() {}, onImported() {} });
  mount(AnkiImport, { target: document.body, props: { store: s, onBack() {}, onOpenCards() {} } });
  for (let i = 0; i < 5; i++) await tick();
  await driveImport();
}

// ---------- The whole app (phase 4: the desktop shell) ----------

/** `select`: a row's note, opened as a click does (from the loaded list, as the harness's ids aren't UUIDs).
 *  `due`: the cards Study shows. */
async function app(path: string, then?: () => void, select?: string, due: Card[] = [short]) {
  history.replaceState(null, "", path);
  const api = {
    dueCards: async () => due,
    stats: async () => ladder,
    notes: async () => notes,
    note: async (id: string) => notes.find((n) => n.id === id) ?? Promise.reject(new ApiError("notFound")),
    me: async () => ({ id: "u", email: "ada@example.com", provider: "google", created_at: "" }),
    listTokens: async () => tokenList,
    networkMap: async () => parisNetworkMap,
    areaMap: async (id: string) => areaMaps[id],
    importAnki,
  };
  const session = { refresh: async () => "ok" };
  mount(App, {
    target: document.getElementById("app")!,
    props: { api: api as unknown as Api, session: session as unknown as Session },
  });
  // Microtasks only: the renderer captures after load and two frames, not after a timer.
  for (let i = 0; i < 50; i++) await tick();
  if (select) {
    navigate(`/app/cards/${select}`);
    for (let i = 0; i < 20; i++) await tick();
  }
  then?.();
  for (let i = 0; i < 5; i++) await tick();
}

const typeInto = (testid: string, text: string) => {
  const field = document.querySelector<HTMLTextAreaElement>(`[data-testid="${testid}"]`)!;
  field.value = text;
  field.dispatchEvent(new Event("input", { bubbles: true }));
};

const press = (key: string) => void window.dispatchEvent(new KeyboardEvent("keydown", { key }));

/** A tap on a station's dot of the fitted place map, as a pointer does. */
function tapStation(name: string) {
  const map = document.querySelector<SVGSVGElement>('[data-testid="study.place"]')!;
  const box = map.getBoundingClientRect();
  const p = toScreen(fittedViewport, box, stationNamed(parisNetworkMap as NetworkMap, name)!);
  const init = { pointerId: 1, button: 0, isPrimary: true, clientX: box.left + p.x, clientY: box.top + p.y };
  map.dispatchEvent(new PointerEvent("pointerdown", { ...init, bubbles: true }));
  map.dispatchEvent(new PointerEvent("pointerup", { ...init, bubbles: true }));
}
/** study-place-central-panned's drag (px). */
const PANNED = { x: 275, y: 0 };
/** The place card zoomed by the wheel from its start view to `zoom`, at Châtelet's dot, then dragged by `pan` px. */
function zoomAtChatelet(zoom: number, pan = { x: 0, y: 0 }) {
  const map = document.querySelector<SVGSVGElement>('[data-testid="study.place"]')!;
  const box = map.getBoundingClientRect();
  const network = parisNetworkMap as NetworkMap;
  const frame = { width: box.width, height: box.height, fades: placeFades };
  const start = placeStart(frame, network.stations);
  const p = toScreen(start, frame, stationNamed(network, "Châtelet")!);
  map.dispatchEvent(
    new WheelEvent("wheel", {
      deltaY: -Math.log(zoom / start.zoom) / 0.003,
      clientX: box.left + p.x,
      clientY: box.top + p.y,
      cancelable: true,
    }),
  );
  if (pan.x === 0 && pan.y === 0) return;
  const [x, y] = [box.left + box.width / 2, box.top + box.height / 2];
  const init = { pointerId: 1, button: 0, isPrimary: true, bubbles: true };
  map.dispatchEvent(new PointerEvent("pointerdown", { ...init, clientX: x, clientY: y }));
  map.dispatchEvent(new PointerEvent("pointermove", { ...init, clientX: x + pan.x, clientY: y + pan.y }));
  map.dispatchEvent(new PointerEvent("pointerup", { ...init, clientX: x + pan.x, clientY: y + pan.y }));
}

/** The station map card's zoomable map (spec 052) once it has taken its start framing: zoomed by the wheel by
 *  `factor` at its centre, then dragged by `pan` px. */
async function moveStationMap(factor: number, pan = { x: 0, y: 0 }) {
  const map = document.querySelector<SVGSVGElement>('[data-testid="study.map"][data-value]')!;
  for (let i = 0; i < 5; i++) await tick();
  const box = map.getBoundingClientRect();
  const [x, y] = [box.left + box.width / 2, box.top + box.height / 2];
  map.dispatchEvent(
    new WheelEvent("wheel", { deltaY: -Math.log(factor) / 0.003, clientX: x, clientY: y, cancelable: true }),
  );
  if (pan.x !== 0 || pan.y !== 0) {
    const init = { pointerId: 1, button: 0, isPrimary: true, bubbles: true };
    map.dispatchEvent(new PointerEvent("pointerdown", { ...init, clientX: x, clientY: y }));
    map.dispatchEvent(new PointerEvent("pointermove", { ...init, clientX: x + pan.x, clientY: y + pan.y }));
    map.dispatchEvent(new PointerEvent("pointerup", { ...init, clientX: x + pan.x, clientY: y + pan.y }));
  }
  await tick();
}
/** A pin `eastKm` / `southKm` from the live location card's place. */
function pinNear(s: StudyStore, eastKm: number, southKm: number) {
  const card = s.card!;
  const map = areaMaps[card.geo!.map]!;
  const p = project(map, card.geo!);
  s.pinAt({ x: p.x + eastKm / kmPerUnit(map), y: p.y + southKm / kmPerUnit(map) });
}
/** A tap `eastKm` / `southKm` from `card`'s place on its map at the start view, as a pointer does (the desktop shell's
 *  scenes, where the study store isn't at hand). */
function tapGeo(card: Card, eastKm: number, southKm: number) {
  const svg = document.querySelector<SVGSVGElement>('[data-testid="study.geo"]')!;
  const box = svg.getBoundingClientRect();
  const map = areaMaps[card.geo!.map]!;
  const p = project(map, card.geo!);
  const unit = { x: p.x + eastKm / kmPerUnit(map), y: p.y + southKm / kmPerUnit(map) };
  const at = toScreen(startViewport(card.geo!.start, map.max_zoom), box, unit);
  const init = { pointerId: 1, button: 0, isPrimary: true, clientX: box.left + at.x, clientY: box.top + at.y };
  svg.dispatchEvent(new PointerEvent("pointerdown", { ...init, bubbles: true }));
  svg.dispatchEvent(new PointerEvent("pointerup", { ...init, bubbles: true }));
}
/** Study in the desktop shell with `due` first, revealed by Space as a reader does. */
const appStudy = (due: Card, reveal = false) => app("/app/", reveal ? () => press(" ") : undefined, undefined, [due]);

const screens: Record<string, () => unknown> = {
  "app-study": () => app("/app/"),
  "app-revealed": () => app("/app/", () => press(" ")),
  "app-study-person": () => appStudy(person(["photo"])),
  "app-study-person-revealed": () => appStudy(person(["photo"]), true),
  "app-study-map": () => appStudy(mapCard(chateletMap)),
  "app-study-map-revealed": () => appStudy(mapCard(chateletMap), true),
  "app-study-linesmap-revealed": () => appStudy(mapCard(chateletLinesMap), true),
  "app-study-long-revealed": () => appStudy(longAnswer, true),
  "app-study-place": () => appStudy(placeCard),
  "app-study-place-selected": () => app("/app/", () => tapStation("Les Halles"), undefined, [placeCard]),
  "app-study-place-wrong": () =>
    app(
      "/app/",
      () => {
        tapStation("Les Halles");
        press(" ");
      },
      undefined,
      [placeCard],
    ),
  "app-study-report": () =>
    app("/app/", () => {
      press(" ");
      press("r");
    }),
  "app-cards": () => app("/app/cards"),
  "app-basic": () => app("/app/cards", undefined, "n1"),
  "app-person": () => app("/app/cards", undefined, "ada"),
  "app-dirty": () => app("/app/cards", () => typeInto("editor.description", "Mathematician"), "ada"),
  "app-new": () => app("/app/cards/new", () => typeInto("editor.front", "serendipity")),
  "app-menu": () =>
    app("/app/cards", () =>
      document
        .querySelector('[data-testid="deck.row.n3"]')!
        .dispatchEvent(new MouseEvent("contextmenu", { bubbles: true, clientX: 520, clientY: 330 })),
    ),
  "app-settings": () => app("/app/settings"),
  "app-tokens": () => app("/app/settings/tokens"),
  "signin-idle": () =>
    mount(SignIn, { target: document.getElementById("app")!, props: { message: null, onSignIn() {} } }),
  "signin-error": () =>
    mount(SignIn, {
      target: document.getElementById("app")!,
      props: { message: "This account can't be used yet.", onSignIn() {} },
    }),
  "study-front": () => study(store([short])),
  "study-revealed": () => study(store([short]), (s) => s.reveal()),
  "study-long": () => study(store([long]), (s) => s.reveal()),
  "study-phrase": () => study(store([phrase]), (s) => s.reveal()),
  "study-planet": () => study(store([planet]), (s) => s.reveal()),
  "study-compound": () => study(store([compound]), (s) => s.reveal()),
  ...shapeScreens,
  "study-person-front": () => study(store([person(["photo"])])),
  "study-person-revealed": () => study(store([person(["photo"])]), (s) => s.reveal()),
  "study-person-caption": () => study(store([person(["photo"], longDescription)]), (s) => s.reveal()),
  "study-person-question": () => study(store([person(["description"], longDescription)])),
  "study-person-chain": () => study(store([person(["photo"], chainDescription)]), (s) => s.reveal()),
  "study-basic-long-answer": () => study(store([longAnswer]), (s) => s.reveal()),
  "study-basic-long-answer-layoutD": () => study(store([longAnswerLayoutD]), (s) => s.reveal()),
  "study-person-nophoto-description-long": () => study(store([personNoPhoto(descriptionP)]), (s) => s.reveal()),
  "study-person-nophoto-description-short": () =>
    study(store([personNoPhoto("Audio lead, North Radio.")]), (s) => s.reveal()),
  "study-person-photo-description": () => study(store([person(["name"], descriptionP)]), (s) => s.reveal()),
  "study-strip-front": () => study(store([station("Châtelet")])),
  "study-strip-revealed": () => study(store([station("Châtelet")]), (s) => s.reveal()),
  "study-strip-terminus": () => study(store([station("La Défense")])),
  "study-strip-longnames": () => study(store([station("Les Agnettes")])),
  "study-strip-bis": () => study(store([station("Pelleport")])),
  "study-lines-front": () => study(store([station("Montparnasse-Bienvenüe", "lines")])),
  "study-lines-revealed": () => study(store([station("Montparnasse-Bienvenüe", "lines")]), (s) => s.reveal()),
  "deck-stations": () => deck(deckStore([noteStation as Note, ...notes])),
  "editor-station": () => editor(() => new EditorStore(editorApi, editorEnv, "station", noteStation as Note)),
  "study-map-front": () => study(store([mapCard(chateletMap)])),
  "study-map-revealed": () =>
    study(store([mapCard(chateletMap)]), async (s) => {
      await moveStationMap(1 / 3);
      s.reveal();
    }),
  "study-map-zoomedout": () => study(store([mapCard(chateletMap)]), () => moveStationMap(1 / 20)),
  "study-map-panned": () => study(store([mapCard(chateletMap)]), () => moveStationMap(1 / 3, { x: 90, y: -60 })),
  "study-map-static": () => study(store([mapCard(chateletMap)], {}, null)),
  "study-map-terminus": () => study(store([mapCard(laDefenseMap)])),
  "study-map-shared": () => study(store([mapCard(grandsBoulevardsMap)])),
  "study-map-republique": () => study(store([mapCard(republiqueMap)])),
  "study-map-sentier": () => study(store([mapCard(sentierMap)])),
  "study-linesmap-front": () => study(store([mapCard(chateletLinesMap)])),
  "study-linesmap-revealed": () => study(store([mapCard(chateletLinesMap)]), (s) => s.reveal()),
  "study-map-menu": () =>
    study(store([mapCard(chateletMap)]), (s) => {
      s.reveal();
      s.openReportMenu();
    }),
  "study-place-front": () => study(store([placeCard])),
  "study-place-zoomed": () =>
    study(store([placeCard]), () => {
      const map = document.querySelector<SVGSVGElement>('[data-testid="study.place"]')!;
      const box = map.getBoundingClientRect();
      const [x, y] = [box.left + box.width / 2, box.top + box.height / 2];
      map.dispatchEvent(
        new WheelEvent("wheel", { deltaY: -Math.log(6) / 0.003, clientX: x, clientY: y, cancelable: true }),
      );
    }),
  // From the start view to 3.8×, 6× or 6.8× (laid out at 3.36×, 4.76×, 6.73×: spec 065's buckets), zoomed at
  // Châtelet's dot (spec 066).
  "study-place-central": () => study(store([placeCard]), () => zoomAtChatelet(3.8)),
  "study-place-central-6x": () => study(store([placeCard]), () => zoomAtChatelet(6)),
  "study-place-central-6-8x": () => study(store([placeCard]), () => zoomAtChatelet(6.8)),
  // 3.8× panned so a landmark straddles the fade (spec 066 decision 8: its marker and name fade as one).
  "study-place-central-panned": () => study(store([placeCard]), () => zoomAtChatelet(3.8, PANNED)),
  "study-place-selected": () => study(store([placeCard]), () => tapStation("Les Halles")),
  "study-place-right": () =>
    study(store([placeCard]), (s) => {
      s.selectPlace("Châtelet");
      s.reveal();
    }),
  "study-place-wrong": () =>
    study(store([placeCard]), (s) => {
      s.selectPlace("Les Halles");
      s.reveal();
    }),
  "study-place-gaveup": () => study(store([placeCard]), (s) => s.reveal()),
  "study-place-single-front": () => study(store([singlePlaceCard])),
  "study-place-single-revealed": () => study(store([singlePlaceCard]), (s) => s.reveal()),
  "study-place-loading": () => study(store([placeCard], {}, null)),
  "study-place-error": () => study(store([placeCard], {}, new ApiError("offline"))),
  "editor-station-place": () => {
    const note = noteStationMap as unknown as Note;
    const place = { ...note.cards[0]!, id: `${note.cards[0]!.id}-place`, prompt: ["place"] };
    return editor(() => new EditorStore(editorApi, editorEnv, "station", { ...note, cards: [...note.cards, place] }));
  },
  "editor-station-map": () =>
    editor(() => new EditorStore(editorApi, editorEnv, "station", noteStationMap as unknown as Note)),
  "study-geo-place-front": () => study(store([lyonCard!])),
  "study-geo-place-pinned": () => study(store([lyonCard!]), (s) => pinNear(s, 40, 20)),
  "study-geo-place-right": () =>
    study(store([lyonCard!]), (s) => {
      pinNear(s, 3, 2);
      s.reveal();
    }),
  "study-geo-place-close": () =>
    study(store([lyonCard!]), (s) => {
      pinNear(s, 30, 25);
      s.reveal();
    }),
  "study-geo-place-far": () =>
    study(store([lyonCard!]), (s) => {
      pinNear(s, 110, -100);
      s.reveal();
    }),
  "study-geo-place-gaveup": () => study(store([lyonCard!]), (s) => s.reveal()),
  "study-geo-coast-pinned": () => study(store([brestPlaceCard]), (s) => pinNear(s, 35, -15)),
  "study-geo-coast-close": () =>
    study(store([brestPlaceCard]), (s) => {
      pinNear(s, 35, -15);
      s.reveal();
    }),
  "study-geo-world-pinned": () => study(store([tokyoCard!]), (s) => pinNear(s, 250, 180)),
  "study-geo-name-front": () => study(store([brestCard!])),
  "study-geo-name-revealed": () => study(store([brestCard!]), (s) => s.reveal()),
  "study-geo-paris-place-front": () => study(store([eiffelCard!])),
  "study-geo-paris-name-revealed": () => study(store([arcCard!]), (s) => s.reveal()),
  "study-geo-world-front": () => study(store([tokyoCard!])),
  "study-geo-world-right": () =>
    study(store([tokyoCard!]), (s) => {
      pinNear(s, 0, 0);
      s.reveal();
    }),
  "study-geo-loading": () => study(store([lyonCard!], {}, parisNetworkMap, "loading")),
  "study-geo-error": () => study(store([lyonCard!], {}, parisNetworkMap, new ApiError("offline"))),
  "editor-location": () =>
    editor(() => new EditorStore(editorApi, editorEnv, "location", noteLocation as unknown as Note)),
  "app-study-geo": () => appStudy(lyonCard!),
  "app-study-geo-world": () => appStudy(tokyoCard!),
  "app-study-geo-coast-pinned": () => app("/app/", () => tapGeo(brestPlaceCard, 35, -15), undefined, [brestPlaceCard]),
  "app-study-geo-close": () =>
    app(
      "/app/",
      () => {
        tapGeo(lyonCard!, 30, 25);
        press(" ");
      },
      undefined,
      [lyonCard!],
    ),
  "app-study-geo-name": () => app("/app/", undefined, undefined, [brestCard!]),
  "deck-places": () => deck(deckStore([noteLocation as unknown as Note, ...notes])),
  // The "Places" filter on: only location rows, the filter button reads "Filter: Places".
  "deck-filter-places": () => {
    const brest = { ...(noteLocation as unknown as Note), id: "brest" };
    brest.fields = { name: "Brest", position: "48.3904, -4.4861", map: "france" };
    const tokyo = { ...(noteLocation as unknown as Note), id: "tokyo" };
    tokyo.fields = { name: "Tokyo", position: "35.6762, 139.6503", map: "world" };
    const store = deckStore([noteLocation as unknown as Note, brest, tokyo, ...notes]);
    return deck(store, () => store.setFilter("location"));
  },
  // The same, with the filter's menu open on "Places" (checked).
  "deck-filter-places-menu": () => {
    const store = deckStore([noteLocation as unknown as Note, ...notes]);
    return deck(store, () => {
      store.setFilter("location");
      (document.querySelector('[data-testid="deck.filter"]') as HTMLButtonElement).click();
    });
  },
  "study-milestones": () => study(store([short]), () => document.getElementById("milestones")?.showPopover()),
  "study-report": () =>
    study(store([short]), (s) => {
      s.reveal();
      s.openReportMenu();
    }),
  "study-report-other": () =>
    study(store([short]), (s) => {
      s.reveal();
      s.report("other");
    }),
  "study-edit": () =>
    study(store([short]), (s) => {
      s.reveal();
      s.startEdit("back");
    }),
  "study-caughtup": () => study(store([], { next_due: new Date(Date.now() + 23.5 * 3600e3).toISOString() })),
  "study-empty": () => study(store([], { total: 0 })),
  "study-offline": () => study(store(new ApiError("offline"))),
  "study-shortcuts": () =>
    study(store([short]), () => window.dispatchEvent(new KeyboardEvent("keydown", { key: "?", bubbles: true }))),
  "deck-list": () => deck(deckStore(notes)),
  "deck-search": () =>
    deck(
      deckStore(
        notes.filter((n) => n.id === "n1" || n.id === "n4"),
        "or",
      ),
      () => {
        (document.querySelector('[data-testid="deck.search"]') as HTMLInputElement).value = "or";
      },
    ),
  "deck-nomatch": () =>
    deck(deckStore([], "xylophone"), () => {
      (document.querySelector('[data-testid="deck.search"]') as HTMLInputElement).value = "xylophone";
    }),
  "deck-menu": () =>
    deck(deckStore(notes), () =>
      document
        .querySelector('[data-testid="deck.row.n1"]')!
        .dispatchEvent(new MouseEvent("contextmenu", { bubbles: true })),
    ),
  "deck-empty": () => deck(deckStore([])),
  "deck-offline": () => deck(deckStore(new ApiError("offline"))),
  "editor-new-basic": () =>
    editor(
      () => new EditorStore(editorApi, editorEnv, null),
      (s) => {
        s.setField("front", "serendipity");
        s.setField("back", "finding something good without looking for it");
      },
    ),
  "editor-new-person": () =>
    editor(
      () => new EditorStore(editorApi, editorEnv, null),
      (s) => s.setType("person"),
    ),
  "editor-edit-person": () => editor(() => new EditorStore(editorApi, editorEnv, "ada", ada)),
  "editor-invalid": () =>
    editor(
      () => new EditorStore(editorApi, editorEnv, null),
      (s) => {
        s.setField("front", "serendipity");
        s.toggle(s.catalog[0]!);
        s.toggle(s.catalog[1]!);
      },
    ),
  "editor-discard": () =>
    editor(
      () => new EditorStore(editorApi, editorEnv, "ada", ada),
      (s) => {
        s.setField("description", "Mathematician");
        s.requestClose();
      },
    ),
  "editor-notfound": () => editor(() => new EditorStore(editorApi, editorEnv, "missing")),
  settings: () => settings(null),
  // The forest theme selected in Settings (the hash's ".forest" sets data-theme; the store reads the stored choice).
  "settings-forest": () => settings("forest"),
  "settings-delete": () => settings(null, (s) => s.requestDelete()),
  "settings-error": () =>
    settings(null, (s) => {
      s.requestDelete();
      void s.deleteAccount();
    }),
  ...Object.fromEntries(
    [
      "empty",
      "reading",
      "preview",
      "noschedule",
      "nothing",
      "unimportable",
      "importing",
      "done",
      "error",
      "importerror",
    ].flatMap((state) => [
      [`import-${state}`, importPage],
      [`app-import-${state}`, () => app("/app/settings/import").then(driveImport)],
    ]),
  ),
  "tokens-list": () => tokens(tokenList),
  "tokens-empty": () => tokens([]),
  "tokens-revoke": () => tokens(tokenList, (s) => s.requestRevoke(tokenList[0]!)),
  "tokens-create": () =>
    tokens(tokenList, (s) => {
      s.openForm();
      s.form!.setName("Laptop script");
    }),
  "tokens-created": () =>
    tokens(tokenList, async (s) => {
      s.openForm();
      s.form!.setName("Home server");
      await s.form!.create();
    }),
};

(screens[screen] ?? screens["study-front"]!)();
