// Render harness (never in dist/): mounts one screen in one state with a fake api, for scripts/web-render.sh.
//   vite build --mode render && vite preview --mode render --outDir dist-render
//   http://127.0.0.1:<port>/app/render.html#<screen>[.forest]   (a trailing "/" is ignored)
// Screens: signin-idle, signin-error, study-front, study-revealed, study-long, study-person-front,
// study-person-revealed, study-milestones, study-report, study-report-other, study-edit, study-caughtup, study-empty,
// study-offline, study-shortcuts; deck-list, deck-search, deck-nomatch, deck-menu, deck-empty, deck-offline,
// editor-new-basic, editor-new-person, editor-edit-person, editor-invalid, editor-discard, editor-notfound.
import { mount, tick } from "svelte";
import "../src/app.css";
import Deck from "../src/components/Deck.svelte";
import NoteEditor from "../src/components/NoteEditor.svelte";
import SignIn from "../src/components/SignIn.svelte";
import Study from "../src/components/Study.svelte";
import { ApiError } from "../src/lib/api";
import type { Card, DeckStats, Note } from "../src/lib/types";
import { DeckStore } from "../src/state/deck.svelte";
import { EditorStore } from "../src/state/editor.svelte";
import { StudyStore } from "../src/state/study.svelte";
import portrait from "./portrait.svg";

const [screen = "", theme] = location.hash.slice(1).replace(/\/$/, "").split(".");
if (theme === "forest") document.documentElement.dataset.theme = "forest";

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
  };
}

function person(prompt: string[]): Card {
  const fields = { photo: portrait, name: "Ada Lovelace", description: "Wrote the first program" };
  const answer = ["photo", "name", "description"].filter((name) => !prompt.includes(name));
  return { ...card("p", "", ""), type: "person", prompt, answer, fields };
}

const short = card("a", "serendipity", "finding something good without looking for it");
const long = card(
  "l",
  "In the forgetting curve, what happens to how quickly you forget a fact each time you successfully review it " +
    "just before you would have lost it?",
  "You forget it more slowly: each well-timed review makes the memory more stable, so the next interval can be longer.",
);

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

function store(cards: Card[] | ApiError, stats: Partial<DeckStats> = {}) {
  const answer = <T>(value: T | ApiError) =>
    value instanceof ApiError ? Promise.reject(value) : Promise.resolve(value);
  const api = {
    dueCards: () => answer(cards),
    stats: () => answer({ ...ladder, ...stats }),
    review: () => answer(short),
    updateCard: () => answer(short),
    reportCard: () => answer({}),
  };
  const env = { onSignedOut() {}, aiApp: () => "vibe" as const, copy: async () => {}, open() {} };
  return new StudyStore(api as never, env);
}

async function study(s: StudyStore, then?: (s: StudyStore) => void) {
  mount(Study, { target: document.getElementById("app")!, props: { store: s, onDeck() {}, onAdd() {} } });
  for (let i = 0; i < 5; i++) await tick();
  then?.(s);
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
    notes: () => (answer instanceof ApiError ? Promise.reject(answer) : Promise.resolve(answer)),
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
    props: { store: deckStore, open: true, onClose() {}, onOpenNote() {}, onAdd() {} },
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

const screens: Record<string, () => unknown> = {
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
  "study-person-front": () => study(store([person(["photo"])])),
  "study-person-revealed": () => study(store([person(["photo"])]), (s) => s.reveal()),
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
};

(screens[screen] ?? screens["study-front"]!)();
