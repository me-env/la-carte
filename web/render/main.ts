// Render harness (never in dist/): mounts one screen in one state with a fake api, for scripts/web-render.sh.
//   vite build --mode render && vite preview --mode render --outDir dist-render
//   http://127.0.0.1:<port>/app/render.html#<screen>[.forest]   (a trailing "/" is ignored)
// Screens: signin-idle, signin-error, study-front, study-revealed, study-long, study-person-front,
// study-person-revealed, study-milestones, study-report, study-report-other, study-edit, study-caughtup, study-empty,
// study-offline, study-shortcuts.
import { mount, tick } from "svelte";
import "../src/app.css";
import SignIn from "../src/components/SignIn.svelte";
import Study from "../src/components/Study.svelte";
import { ApiError } from "../src/lib/api";
import type { Card, DeckStats } from "../src/lib/types";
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
  mount(Study, { target: document.getElementById("app")!, props: { store: s } });
  for (let i = 0; i < 5; i++) await tick();
  then?.(s);
  await tick();
}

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
};

(screens[screen] ?? screens["study-front"]!)();
