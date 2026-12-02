# Proposal: subway cards (Paris metro first)

Status: **superseded by `docs/specs/039-transit-stations.md`** (user decisions 2026-12-02: station-centric notes,
angles, visual strip first, six French metros bundled under ODbL). Kept for its research. Originally: proposal for
discussion with the user, not a spec. Once the user answers
the questions at the end, the architect turns the chosen slice into a numbered spec.

Goal: let the user learn a city's subway (Paris metro first) with la carte, and later "know the city".

---

## 1. Recommendation (read this first)

**Try it today with zero code, then build one new card kind: the line strip.**

1. **Step 0, no code (this week).** An agent can already add `basic` notes through MCP for the two text angles
   that need no picture: *station → its lines* (interchanges only, ~60 notes) and *line → its two ends*
   (16 notes). The user studies them for a week and tells us whether the subject sticks. Cost: one prompt.
2. **Step 1, the first real feature: a `line` note type drawn as a line strip.** One note per metro line holds
   the ordered list of its stops; it makes one card per stop. The card shows a short vertical strip of that line
   in its own colour, two stops on each side, the direction ("→ Château de Vincennes") and a gap; the answer
   fills the gap. This one design teaches the three things the literature says route knowledge is made of
   (order, neighbours, direction) and, passively, the line's number and colour. ~16 notes, ~400 cards for all of
   Paris (estimate below).
3. **Step 1 ships with a bundled open-data file** of Paris lines (built once from Île-de-France Mobilités open
   data, attribution shown) and an MCP tool/prompt that adds a line from it, so the stop order is never typed or
   guessed by a language model.
4. **Defer:** the map (tap-to-locate, hidden labels on a network map), route questions ("Gare du Nord →
   Bastille?"), and "know the city" cards. The map is the most attractive design and the most expensive one:
   we must draw our own map (the RATP map is copyrighted), and a good schematic layout is a research problem
   in itself. It earns its cost only if the user's goal is a mental *map* (survey knowledge), not navigation.

Why this order: the research (section 6) says people first learn networks as **sequences and routes**, and only
later, with more exposure, as a **map**; that testing beats re-reading for maps as for words; and that a picture
plus a label is remembered better than either alone. The line strip is the cheapest design that is both a
sequence and a picture, and it fits la carte's "one thing on screen" style.

---

## 2. Angles: what a user may want to know → card

Counts are for the Paris metro: 16 lines (1–14, 3bis, 7bis), ~321 stations (Wikipedia list, Jan 2025; the often-quoted 308 predates the 2022–25
extensions of lines 4, 12, 11 and 14), ~400 line-stops (a station counted once per line serving it), ~65 interchange stations (≥ 2 metro lines). If line 18 (Grand Paris Express, due to open early
December 2026, not confirmed) counts as "Paris metro", that is 17 lines.
Estimates, rounded.

| # | Goal ("I want to…") | Card angle | Example (Paris) | Knowledge built | Cards for all Paris | Best design |
|---|---|---|---|---|---|---|
| A | …know what comes next on my line | **Next / neighbour stop** | Line 1 → Château de Vincennes: `Louvre–Rivoli → ?` · **Châtelet** | sequence, adjacency, direction | ~400 (one per line-stop, gap with both neighbours shown) or ~800 (one per stop *and* direction) | **line strip with a gap** |
| B | …recite a whole line in order | **Line order** | `Line 4, from Porte de Clignancourt` · *the 29 stops* | serial order | 16 if one card per line (too big to review: fails "one fact per card"); in practice = A | line strip, chunked (A) |
| C | …read the signs ("Direction …") | **Line → its ends** | `Line 1` · **La Défense ↔ Château de Vincennes** | termini, direction names | 16 (+16 reverse "Château de Vincennes is the end of line?" · **1**); lines 7, 13 have three ends | text (roundel + text); also shown passively on every strip |
| D | …know where I can change | **Station → lines** | `République` · **3 · 5 · 8 · 9 · 11**; `Châtelet` · **1 · 4 · 7 · 11 · 14** | interchanges, the network's skeleton | ~65 (interchanges only; all 321 adds ~255 single-line stations of low value) | text with line roundels |
| E | …know where two lines meet | **Line pair → connecting station(s)** | `Lines 1 and 4 meet at?` · **Châtelet** | interchanges seen from the lines | ~70–90 crossing pairs; some have several answers (lines 4 and 5: Gare du Nord, Gare de l'Est) → ambiguity | text; later the map with both lines drawn |
| F | …recognise a line | **Number ↔ colour** | `●` (yellow) · **Line 1** | line identity | 16 | colour swatch; better learned passively through A/C/D |
| G | …see where a station is | **Locate on the map** | map with one dot highlighted · **République**; or `République` → tap its place | survey knowledge, geography | ~321 | **map** (our own drawing) |
| H | …plan a trip without the map | **Route** | `Gare du Nord → Bastille` · **Line 5, direct** | route planning | combinatorial (~51 000 station pairs); must be generated, not stored | text, generated; out of the note model |
| I | …know the city (later) | **Place → station / area** | `Louvre (museum)` · **Palais Royal–Musée du Louvre**; `Bastille` · **4th/11th/12th arr.** | city geography, landmarks | open-ended, user-picked | text, later a geographic map |

What each design is good for:

| Design | Good for | Weak for | Cost to build |
|---|---|---|---|
| Text only (`basic` notes) | C, D, E, H, I | order and geography; long answers | **zero** (works today via MCP) |
| Line strip with a gap | A, B, C, F | where the line is in the city | one note type, one small drawing in iOS + web |
| Map, hidden label (dot → name) | G, E, D | order along a line (map is dense, names cramped) | our own map drawing + data + layout work |
| Map, tap to locate (name → dot) | G | anything else; tap targets on a phone-sized dense map are small | the map above + hit testing + "how close is close enough" grading |
| Map with one line highlighted, others grey | A, C, G together | dense centre on a phone | the map above |

---

## 3. Card designs (sketches)

All designs keep la carte's rules (`docs/design-system.md`): one thing on screen, paper background, card text
centred and large, no chrome. New: a metro line's own colour, used only for its stroke and roundel (see 4.3).

### 3.1 Text with roundels (angles C, D, E) — works with `basic` today

```
 ┌──────────────────────────────┐        ┌──────────────────────────────┐
 │                              │        │                              │
 │                              │        │          République          │  question, receded
 │          République          │        │                              │
 │                              │  tap   │   (3) (5) (8) (9) (11)       │  answer: line roundels
 │                              │  ──▶   │                              │  (plain "3 · 5 · 8 · 9 · 11"
 │                              │        │                              │   until roundels exist)
 └──────────────────────────────┘        └──────────────────────────────┘
```

### 3.2 Line strip with a gap (angles A, B, C, F) — the recommended first design

The strip is vertical (reads top → bottom in the travel direction, fits a phone in portrait), five stops, the
middle one hidden. The direction header names the terminus, as the platforms do.

```
 ┌──────────────────────────────┐        ┌──────────────────────────────┐
 │  (1)  → Château de Vincennes │        │  (1)  → Château de Vincennes │
 │                              │        │                              │
 │   ●  Palais Royal–Musée du   │        │   ●  Palais Royal–Musée du   │
 │   │  Louvre                  │        │   │  Louvre                  │
 │   ●  Louvre–Rivoli           │        │   ●  Louvre–Rivoli           │
 │   │                          │  tap   │   │                          │
 │   ◯  ?                       │  ──▶   │   ◉  Châtelet                │  answer, ink, .cardAnswer
 │   │                          │        │   │                          │
 │   ●  Hôtel de Ville          │        │   ●  Hôtel de Ville          │
 │   │                          │        │   │                          │
 │   ●  Saint-Paul              │        │   ●  Saint-Paul              │
 └──────────────────────────────┘        └──────────────────────────────┘
   line + dots in line 1's yellow; names in secondary ink; the gap is the one strong element
```

Variants to decide with the user (one is enough for v1):
- **Gap in the middle** (above): adjacency, both neighbours visible. Easiest; one card per stop.
- **Gap at the bottom** (`… → Louvre–Rivoli → ?`): pure "what comes next" (forward chaining). Harder; closer to
  riding the train. Needs one card per stop *per direction* to cover both ways (×2 cards): Liu & Yang (2025)
  found that testing a route one way helps that way and can *hurt* the reverse, unless the whole path is shown
  during practice. The middle gap shows both sides, which is the cheap way around this.
- **Terminus hidden** (`(1) → ?` with the first stops shown): angle C as a strip.

Answer side: show the whole line, small, with the answer's place marked (one glance at the full path; Liu & Yang
2025 found that showing the path protected the reverse direction). Optional, a spec detail.

Interchange hint (optional, later): small roundels of the other lines next to a stop (`● Châtelet (4)(7)(11)(14)`)
teaches D passively, at the price of a busier card.

### 3.3 Map with a hidden label (angle G, deferred)

Our own drawing from open-data coordinates, always north-up (Levine 1982): all lines thin and grey, the card's line in its colour, one station
dot ringed, its name hidden.

```
 ┌──────────────────────────────┐
 │        ·    ·   ·            │
 │    ·──·──·──·──·──·          │   other lines: hairline grey
 │   ╱      ╲     │  ·          │
 │  ·   ━━━━━━◎━━━━━━━          │   card's line in its colour,
 │       ·   │ ╲    ·           │   ◎ = the station to name
 │        ·──·  ·──·            │
 │                              │
 │           Which station?     │   small, secondary ink
 └──────────────────────────────┘
```

Reverse ("tap where République is") is the same map with the name as the question and a tap-to-answer; it needs a
"how close counts as right" rule and fights small tap targets in the centre of Paris. Both need pinch/zoom or a
cropped window, which goes against "one thing on screen". This is why it is deferred.

### 3.4 Route (angle H, deferred)

```
   Gare du Nord → Bastille          ·        (5)  direct, → Place d'Italie
```
Text is fine; the problem is data (many valid routes, "best" depends on taste), not design.

---

## 4. Fit with la carte's model

### 4.1 What works today, unchanged

A `basic` note per fact, added by an agent through MCP (`add_notes`), one direction each:
- D: `{front: "République", back: "3 · 5 · 8 · 9 · 11"}`, direction `front → back` only (the reverse is
  angle E and has several answers).
- C: `{front: "Line 1 — ends", back: "La Défense ↔ Château de Vincennes"}`, plus `back → front` if wanted.
- A as text: `{front: "Line 1 → Château de Vincennes: after Louvre–Rivoli?", back: "Châtelet"}`. Works, but
  long, wordy questions break the "short front" rule, and nothing ties the ~400 notes together when a line
  changes. This is the gap the `line` note type fills.

Risk of step 0: the agent writes station order from its own memory. Ask it to read the open data or Wikipedia
first; still, expect a few wrong cards (reports "wrong" exist for that).

### 4.2 A new note type: `line` (step 1)

| Field | Required | Example | Notes |
|---|---|---|---|
| `network` | yes | `Paris metro` | groups lines; shown small; part of the key |
| `line` | yes | `1` | shown in the roundel; key = `network` + `line` (+ branch) |
| `color` | yes | `#FFCD00` | official open-data colour (IDFM line reference); content, not a theme token |
| `stops` | yes | `La Défense\nEsplanade de la Défense\n…\nChâteau de Vincennes` | ordered, one per line, first → last terminus |

Cards: **one card per stop** (like Anki's "overlapping cloze"), not one card per field. That is the one real
change to the model ("a card = one prompt field → the other fields"): a `line` card is identified by
`(note, stop name)`, its question is "the strip around that stop with that stop hidden", its answer is that
stop. Keyed by **name, not position**, so an extension (line 14 grew at both ends in 2024) adds cards and keeps
every existing schedule; a renamed station is an `update_note` that keeps the card if we map old → new name, or
a delete + add if we don't (spec decision).

Things the spec must settle:
- **Siblings.** Today a note's cards are siblings: at most one in the queue at a time and the others held up to
  6 h after a review. For a 25-stop line that means ~1 stop of line 1 per sitting, which is slow, *but* it also
  stops a card from showing the answer to its neighbour a minute later (each strip shows four sibling answers).
  Options: keep the rule (simple, slow), or hold only the two neighbouring stops (more rules). Proposal: keep it,
  learn lines in parallel (16 notes → 16 cards per sitting), revisit after use.
- **Branches.** Lines 7 and 13 fork; 7bis and 10 have one-way loops. Simplest: a branch is its own note
  (`line: "7", branch: "Mairie d'Ivry"`, stops from the fork to the end), the trunk is another; one-way loop
  stops are listed in travel order. Rare enough to defer: v1 can ship the 12 lines without branches or loops.
- **Directions.** v1: one direction (first → last stop as stored), gap in the middle so it reads both ways.
  A reverse direction would be an option per note (`directions: ["forward", "backward"]`), ×2 cards.
- **Rendering.** The API stays the source of truth (fields, cards, scheduling); iOS and web draw the strip from
  the note's fields (`StudyCardView` already renders per type, e.g. `person`). No server-side image rendering.
- **Editor.** The note editor shows the four fields; `stops` is a multi-line text field. Editing by hand is rare
  (the data file fills it).

### 4.3 Design-system change it needs (design-lead decision)

Today the only colour besides ink is the pink accent, in six listed places. A line strip needs **transit
line colours**. Proposal for a seventh rule: "A transit line's own colour may appear only as that line's stroke,
stop dots and roundel on a `line` card. It is content, like a photo's pixels, not UI." Open points for
design-lead: line 1's yellow and line 6's light green on the paper background (contrast of a stroke, not text;
roundel digits need a dark or light ink chosen per colour), dark/forest themes, and never pink-adjacent
confusion with the accent (line 4 and 11 are magenta-ish/brown, line 14 purple). The RATP typeface (Parisine)
is proprietary: we use the system font. Roundels: a plain circle with the number, our own drawing.

### 4.4 Data: open only, drawn by us

- **Source:** Île-de-France Mobilités (IDFM) open data (station list with coordinates, line reference with
  official colours, line traces); OpenStreetMap as a fallback. Licences and exact datasets in section 6.4. Use the two
  **Licence Ouverte 2.0** datasets (stations per line, line traces with official colours): attribution only, no
  share-alike. Avoid ODbL sources (OSM, IDFM's line referential, `arrets-lignes`) for bundled data: serving a
  derived database from our API would oblige us to publish it under ODbL. Wikidata (CC0) has "adjacent station"
  links, useful to cross-check stop order.
- **Never** the RATP map artwork or derived tracings of it; never the Parisine font. We draw strips (and later a
  map) from coordinates and order only.
- **Where it lives:** a small JSON file in the API (`network → lines → {color, stops[]}`), generated once by a
  script from the open data, refreshed when the network changes (a few times a year at most), with the licence
  attribution next to it and on the about/privacy page if the licence asks for it.
- **How it gets into the deck:** an MCP tool, e.g. `add_transit_line(network="Paris metro", line="1")`, and the
  same button in the app later. It creates the `line` note from the file. The agent never types stop order.
- **Map (deferred):** the same file plus station coordinates and line traces is enough to draw a *geographic*
  map automatically. An octilinear (45°) schematic like the official one needs a layout algorithm or hand
  layout (Nöllenburg & Wolff 2011): far more work, and the research does not say it is better for learning
  where things are (6.2).

---

## 5. Questions for the user

1. **What do you want to be able to do?** (a) ride without looking: know the next stops and the direction
   names; (b) plan trips in your head: know where lines meet; (c) picture the network as a map; (d) all, in
   that order? The answer picks the first design (a → strip, b → text interchanges, c → map).
2. **Whole network or your lines?** All 16 lines (~400 strip cards + ~65 interchanges + 16 ends) or only the
   lines you ride, then grow?
3. **Gap in the middle or "what comes next"?** Middle is easier and halves the cards; "next" is closer to
   riding and needs both directions.
4. **Step 0 now?** OK to have an agent add the interchange and line-ends cards as plain text cards today, to try
   the subject before we build anything?
5. **Line colours in the app:** fine to bring the metro's colours into the minimalist palette (only on these
   cards)?
6. **"Know the city" later:** what does it mean to you: landmarks → nearest station, arrondissements, streets,
   neighbourhoods on a map?
7. **Other cities:** Paris only for now, or should the data format be city-agnostic from day one (London, NYC)?
   (Proposal: city-agnostic format, Paris data only.)

---

## 6. Research summary

Strength of evidence: **strong** = replicated experiments or major reviews; **moderate** = solid but single-lab,
short delays, or a theory with mixed support; **weak** = observational or qualitative; **speculative** =
practitioner advice or our extrapolation. Links checked on 2026-12-02 by research sub-agents; unverified DOIs are
marked. **No study we found tests flashcards for transit networks directly**: everything below is transferred from
neighbouring questions.

### 6.1 How people learn a network: landmarks, routes, maps

| Finding | Source | Strength | For us |
|---|---|---|---|
| Spatial knowledge has three kinds: landmarks, routes (ordered sequences), survey (map-like). Classic view: learned in that order. | Siegel & White 1975, *Adv. Child Dev. Behav.* 10 (no link verified; summary: <https://link.springer.com/article/10.1007/s00426-020-01384-3>) | moderate (theory; strict stages contested) | station = landmark; line order = route; interchanges + layout = survey |
| All three kinds start from the first exposure and get more precise with practice; large individual differences. | Montello 1998, in Egenhofer & Golledge (eds.), *Spatial and Temporal Reasoning in GIS*, OUP, 143–154 (book chapter, no DOI) | moderate (supported by Ishikawa & Montello 2006) | mix strip cards and interchange cards from the start, rather than "finish line 1 first" |
| Studying a map gives survey knowledge fast (relative positions, straight-line distances); navigating gives better route knowledge; map learners' edge fades with long experience. | Thorndyke & Hayes-Roth 1982, *Cognitive Psychology* 14 (DOI 10.1016/0010-0285(82)90019-6, not verified); RAND version <https://www.rand.org/pubs/notes/N1595.html> | strong | **the answer to the user's question**: if the goal is the *topology as a map*, map-based cards help; if the goal is riding, sequence cards are closer to the real task |
| Maps not aligned with the viewer's heading cause orientation errors. | Levine 1982, *Environment and Behavior* 14(2), 221–237 (DOI not verified) | moderate (wayfinding, not memory) | any map card: always north-up, same framing every time |

### 6.2 Schematic metro maps

| Finding | Source | Strength | For us |
|---|---|---|---|
| On the Paris metro, people planned journeys faster with a curvilinear map than with the official octilinear one; what they *preferred* did not predict how well they did. | Roberts, Newton, Lagattolla, Hughes & Hasler 2013, *Int. J. Human-Computer Studies* 71, 363–386, DOI 10.1016/j.ijhcs.2012.09.004, <https://repository.essex.ac.uk/5709/>; replication Roberts, Gray & Lesnik 2016, <https://repository.essex.ac.uk/17237/> | moderate–strong (lab; measures planning, not memory; author designed the curvy map) | no need to copy the 45° look; a simple map drawn from real coordinates is defensible; judge maps by tests, not taste |
| London riders weigh distance *on the Tube map* about twice as much as real travel time, even experienced ones: the map's distortions become the mental model. | Guo 2011, *Transportation Research A* 45(7), 625–639, DOI 10.1016/j.tra.2011.04.001, <https://ideas.repec.org/a/eee/transa/v45y2011i7p625-639.html> | strong for behaviour (large real-trip data, observational) | cards teach whatever geometry they draw. A straight strip teaches order, not geography, which is fine as long as we don't claim otherwise |
| People's own sketches of London follow the Tube map's layout mixed with street knowledge. | Vertesi 2008, *Social Studies of Science* 38(1), DOI 10.1177/0306312707084153, <https://journals.sagepub.com/doi/abs/10.1177/0306312707084153> | weak–moderate (qualitative) | same as above |
| Good octilinear layout is a hard optimisation problem (mixed-integer programming). | Nöllenburg & Wolff 2011, *IEEE TVCG* 17(5), "Drawing and labeling high-quality metro maps by mixed-integer programming" (cited from the architect's knowledge, not re-fetched) | strong (as a cost signal) | the reason the map is the expensive option |

### 6.3 Testing, spacing, order, pictures

| Finding | Source | Strength | For us |
|---|---|---|---|
| Quizzing a map with one feature removed at a time (then feedback) beat re-studying the whole map, even when the final test was drawing the map. | Carpenter & Pashler 2007, *Psychonomic Bulletin & Review* 14(3), 474ff, <https://escholarship.org/uc/item/6hp881r6> (DOI 10.3758/BF03194092) | moderate (clean, small, ~30 min delay) | "hide one thing" cards (strip gap, hidden map label) are the right shape |
| Testing a route improved recall forward but made backward navigation *worse* than restudy; showing the travelled path during practice removed the harm. | Liu & Yang 2025, *Journal of Intelligence* 13(4):49, DOI 10.3390/jintelligence13040049, <https://mdpi.com/2079-3200/13/4/49> | moderate (one lab, three experiments) | retrieval is direction-specific: middle gap (both neighbours shown) or both directions; show the full line on the answer side |
| Overlearning in one session fades; spacing wins. | Rohrer, Taylor, Pashler, Wixted & Cepeda 2005, *Applied Cognitive Psychology* 19, 361–374, DOI 10.1002/acp.1083, <https://digitalcommons.usf.edu/psy_facpub/1772/> | strong (general; materials were vocabulary and geography facts, not maps) | FSRS already does this; no reason to cram a line in one sitting (supports keeping sibling burying) |
| Memory for serial order is best explained by *position* coding with competition, not pure chaining; most errors swap neighbours. | Hurlstone, Hitch & Baddeley 2014, *Psychological Bulletin* 140(2), 339–373, DOI 10.1037/a0034221, <https://eprints.lancs.ac.uk/id/eprint/145547> | strong (but short lists in working memory; long-term lines are an extrapolation) | short overlapping windows; neighbour swaps will be the typical mistake, so the strip's context matters |
| Overlapping cloze (one card per list item, neighbours as context) is the Anki community's answer to ordered lists. | Cloze Overlapper docs <https://github.hscsec.cn/glutanimate/cloze-overlapper/blob/master/docs/description.md> (mirror); AnKing note type <https://forums.ankiweb.net/t/new-cloze-overlapping-note-type/47265> | speculative (practice, no trials; fits the serial-order research) | the `line` note type is this, drawn as a strip |
| Six weeks of method-of-loci training raised word-list recall in novices vs active and passive controls; lasted ~4 months. | Dresler et al. 2017, *Neuron* 93(5), 1227–1235, DOI 10.1016/j.neuron.2017.02.003, <https://pmc.ncbi.nlm.nih.gov/articles/PMC5439266> | strong | a metro line *is* a ready-made memory palace (ordered places); we don't need to teach the technique, the strip is the path |
| Coding information both as a picture and words improves memory. | Clark & Paivio 1991, *Educational Psychology Review* 3, 149–210, DOI 10.1007/BF01320076, <https://link.springer.com/doi/10.1007/BF01320076> | moderate (well supported, mechanism debated) | colour + strip + name beats a text-only question |
| Sketch maps drawn a week apart are consistent, so drawing works as a *test*; we found no study of drawing as a *learning* method for transit maps. | Blades 1990, *J. Environmental Psychology*, DOI 10.1016/S0272-4944(05)80032-5 (seen on an aggregator only) | moderate (as a test); speculative as a learning method | not a card type; maybe a self-check the user does on paper |
| London taxi trainees who passed "the Knowledge" grew posterior hippocampal grey matter over 3–4 years; those who failed or didn't train did not. | Maguire et al. 2000, *PNAS* 97(8), 4398–4403, DOI 10.1073/pnas.070039597, <https://pmc.ncbi.nlm.nih.gov/articles/PMC18253>; Woollett & Maguire 2011, *Current Biology* 21(24), 2109–2114, DOI 10.1016/j.cub.2011.11.018, <https://pmc.ncbi.nlm.nih.gov/articles/PMC3268356> | strong for the brain change; weak as study advice (no method tested) | "knowing the city" is learnable, slowly; trainees learn standard routes ("runs") first, which again points to routes before maps |

**So, to the user's question** ("if the goal is the topology, what's the best way?"): there is no direct study.
The closest evidence says (1) retrieval with one element hidden beats looking at the map (Carpenter & Pashler),
(2) map study is the fastest route to map-like knowledge, navigation/sequence practice to route knowledge
(Thorndyke & Hayes-Roth), (3) practise both directions or show the whole path (Liu & Yang), (4) space it (FSRS
does). For *topology* specifically (what connects to what, not where it is), order + interchanges carry most of
it; the map adds geography.

### 6.4 Existing apps and data

**Apps.**
- **Metro Memory** (<https://metro-memory.com>, a **web game**, not an iOS app; its Paris version is "Paris de tête" at
  <https://memory.pour.paris>; MIT code <https://github.com/benjamintd/metro-memory.com>): type station names, each appears on a map; free recall, no
  timer, 30 cities. Praised as addictive and good at showing gaps
  (<https://www.theweek.com/tech/why-the-metro-memory-game-is-so-addictive>,
  <https://www.timeout.fr/paris/actualites/ce-jeu-vous-defie-de-retrouver-le-maximum-de-stations-de-metro-de-tete-100923>).
  The common wall: you name your own commute, then can't "think further down the lines". That is a recall-cue
  problem a per-line strip addresses. Metro Memory is the natural "test yourself" companion to our cards.
- **JetPunk / Sporcle** quizzes (e.g. <https://www.jetpunk.com/user-quizzes/236421/paris-metro-all-stations-with-a-map>):
  recurring complaint is **stale data** after extensions (lines 4, 12, 14), and tedium. Argues for a data file we
  can refresh and notes that update in place (`update_note` keeps schedules).
- **Paris iOS quiz apps** (Subway Quiz – Paris, Métropolitain): niche, almost no reviews; nothing to learn.
- **Anki shared decks:** none found for Paris or London on AnkiWeb, no Reddit discussion. One author deleted his
  geography decks as doing "more harm than good" (<https://www.patrickstevens.co.uk/anki-decks/>). Image-occlusion
  complaints on the Anki forum are about tooling, not metro content. Weak signal: nobody has nailed this.
- **Pitfalls collected:** branches (7 at Maison Blanche, 13 at La Fourche) and loops (7bis, 10) need the
  terminus in the prompt; "next after X" is ambiguous without "→ terminus"; 3bis/7bis are separate lines;
  multi-answer cards ("lines at Châtelet") are harder to grade honestly; volume (introduce line by line); spelling
  variants matter for typed answers (la carte is self-rated, so this does not apply).

**Open data and licences** (read from the IDFM portal, 2026-12-02).

| Dataset (IDFM id) | Licence | What it gives |
|---|---|---|
| Gares et stations du réseau ferré, par ligne (`emplacement-des-gares-idf`) | **Licence Ouverte 2.0** (Etalab): attribution only | station names per line, mode, opening date, coordinates (<https://www.data.gouv.fr/datasets/gares-et-stations-du-reseau-ferre-dile-de-france-par-ligne>) |
| Tracés du réseau ferré (`traces-du-reseau-ferre-idf`) | **Licence Ouverte 2.0** | line geometry and official colour `colourweb_hexa` → stop order can be derived along the trace |
| Référentiel des lignes (`referentiel-des-lignes`) | ODbL (French) | colours, text colour, short names (same colour available above without ODbL) |
| Arrêts et lignes associées (`arrets-lignes`) | ODbL (French) | stop ↔ route |
| GTFS (`offre-horaires-tc-gtfs-idfm`) | Licence Mobilités (ODbL-based) | full timetables, not needed |
| OpenStreetMap | ODbL 1.0: attribution + share-alike for a derived database served publicly (<https://osmfoundation.org/wiki/Licence/Licence_and_Legal_FAQ>) | fallback only |
| Wikidata | CC0 | P197 "adjacent station" (e.g. <https://www.wikidata.org/wiki/Q1417199>); completeness not verified → cross-check only |

**RATP map:** protected. In 2011 RATP had Apple pull the CheckMyMetro app until it removed the plan
(<https://www.presse-citron.net/ratp-et-propriete-des-donnees-ne-font-pas-bon-menage/>); the plans RATP later
opened come under a "licence spécifique RATP" that forbids altering graphic elements and charges commercial reuse
(<https://www.presse-citron.net/la-ratp-libere-enfin-le-plan-du-metro-parisien/>). We never bundle, trace or
imitate it, and never use the Parisine typeface.

**Network facts:** 16 lines; 321 stations (January 2025,
<https://en.wikipedia.org/wiki/List_of_Paris_M%C3%A9tro_stations>); line 11 to Rosny-Bois-Perrier and line 14 to
Saint-Denis Pleyel / Aéroport d'Orly opened June 2024, Villejuif–Gustave Roussy (14) January 2025. Line 18's
first section was due early December 2026 (not confirmed open); line 15 South slipped to autumn 2027.

---

## 7. What happens next

1. The user answers section 5.
2. Step 0 (if yes): an agent adds the interchange and line-ends `basic` notes through MCP; no spec needed.
3. Architect writes the spec for the `line` note type + strip card (API: note type, per-stop cards, data file,
   MCP tool; iOS + web: strip view, editor), with design-lead's note on line colours. The map stays in the
   backlog until the user says the mental map is the goal.
