# App Store listing: Alfred la Carte

Copy for App Store Connect, ready to paste. Release scope: branch `release-accounts` (accounts with Sign in with
Apple or Google, encryption at rest, the web pages). Limits are App Store Connect's; the counts were measured with
`uv run marketing/build-app-store.py --check-listing` (characters, not bytes).

`<PUBLIC>` is the hosted server's public base URL (the same one as the privacy policy). It is left as a placeholder
here because this repo is public: replace it when pasting.

## Names

| Field | Value |
|---|---|
| App Store name | Alfred la Carte |
| Home Screen name (`CFBundleDisplayName`) | La Carte |
| Bundle ID | `fr.lacarte.app` |
| Primary language | English (U.S.) |

## Subtitle (≤ 30)

```
Flashcards your AI agents fill
```

(30 characters.) Fallback if review finds "AI" misleading (the app itself runs no AI): `Spaced repetition flashcards`
(28); then move `ai,agent` into the keywords and drop `spaced,repetition` from them.

## Promotional text (≤ 170)

```
New: learn the Paris metro on a real map, place each station on the network, and a gentle reminder that keeps your streak alive.
```

## Description (≤ 4000)

```
One deck of flashcards. Open the app and you are already reviewing: one card in the middle of the screen. Tap to see the answer, then Forgot or Got it. Each card comes back just before you would forget it.

ONE DECK
Words, facts and people: a face, a name, who they are. Search the deck, add and edit cards. No folders, no decks to manage.

SPACED REPETITION
Scheduling uses FSRS, a modern open-source spaced repetition algorithm. Tap or drag: left if you forgot, right if you got it.

YOUR AI AGENT MAKES THE CARDS
Making cards is the chore that stops most people. The server speaks MCP, the open protocol AI assistants use to connect to apps. Connect any assistant that supports MCP, then say "add these words to my deck", and the cards are on your phone the next time you look. An agent can add, find, edit and delete cards, quiz you (its reviews count toward the same schedule) and fix the cards you reported. AI assistants are separate apps and services, not part of Alfred la Carte.

METRO LINES
Ask your agent to add a metro network, then learn it station by station: in Paris, a map of the streets around a station with its name hidden (pinch out to see where it sits in the whole network); elsewhere, the line around it. Name the lines that stop there, or find a station on the Paris network map and tap it. Paris, Lyon, Marseille, Lille, Toulouse and Rennes are built in; for another city your agent builds the cards from the transit authority's open data.

FIX IN PLACE
Double-tap or hold a revealed answer to edit it. Double-tap beside it to report it as wrong; hold beside it to ask your AI app about it: the card is copied and the AI app you chose (or its website) opens.

CALM
Large centered text, native controls, light, dark or forest. Nothing else on screen.

STREAK
What is left to review and your streak, on a Home Screen widget. Turn on the streak reminder in Settings and pick a time: if you have a streak going and haven't reviewed that day, one notification. Missing one day a week doesn't end your streak.

COMING FROM ANKI
Import an Anki deck on the web app: basic and reversed cards come over with their review history, so nothing starts from zero.

ACCOUNT AND PRIVACY
Sign in with Apple or Google. No password. Your deck is stored on our server, encrypted at rest. No ads, no tracking, no third-party analytics. Delete your account and all its data from Settings at any time.

Alfred la Carte is open source.

Alfred la Carte is not affiliated with Alfred, the Mac productivity app.

Metro data: contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0), SYTRAL Mobilités / data.grandlyon.com, Métropole Aix-Marseille-Provence / RTM, Métropole Européenne de Lille / Ilévia (Licence Ouverte 2.0), Tisséo and STAR / Rennes Métropole (ODbL). Each station shows its source in the app.
```

## What's New (≤ 4000)

Version 1.0.11. Everything since 1.0.8, the last version this file records as live on the App Store (git tags
v1.0.9..v1.0.11). When a later version goes live, the next What's New keeps only what came after it:

```
- Streak reminder: turn it on in Settings and pick a time. If you have a streak going and haven't reviewed that day, you get one notification. Missing one day a week doesn't end your streak.
- Station maps zoom: pinch out to see where the area sits in the whole network, pan around, pinch back in.
- Place stations on the Paris metro map: zoom and pan, tap a station to pick it, tap again to confirm.
- On the web app: import your Anki decks, with their review history.
```

## Keywords (≤ 100, comma-separated, no spaces)

```
spaced,repetition,fsrs,srs,mcp,vocabulary,memorize,study,metro,map,streak,words,language,quiz,widget
```

None repeats a word from the name (Alfred, la, Carte) or the subtitle (Flashcards, your, AI, agents, fill).
No trademarks (no app or assistant names: guideline 2.3.7).

## URLs

| Field | Value |
|---|---|
| Privacy Policy URL | `<PUBLIC>/privacy` |
| Support URL | `<PUBLIC>/support` |
| Marketing URL (optional) | `<PUBLIC>/` |

## Category

- Primary: **Education**
- Secondary: **Productivity**

## Age rating

Answer **None / No** to every question. Expected rating: **4+**.

| Question (App Store Connect → App Information → Age Rating) | Answer | Why |
|---|---|---|
| Parental controls | No | None in the app. |
| Age assurance | No | None in the app. |
| Unrestricted web access | No | No in-app browser. The privacy policy link and "Ask about this card" open Safari or the chosen AI app, outside the app. |
| User-generated content | No | Cards are private to their owner: nobody else can see, search or receive them. |
| Messaging and chat | No | None. |
| Advertising | No | No ads. |
| Profanity or crude humor; horror or fear themes; alcohol, tobacco or drugs; mature or suggestive themes; sexual content or nudity; graphic or cartoon violence; realistic violence; guns or other weapons | None | The app ships no content: each deck starts empty and holds only what its owner adds. |
| Medical or treatment information; health or wellness topics | None | Not about health. |
| Simulated gambling; gambling; contests; loot boxes | None / No | None. |

## App Review information

- Sign-in required: **unchecked** (no demo account; the notes explain sign-up).
- Contact name, email and phone: the user fills these in.

### Notes (≤ 4000 bytes)

```
Alfred la Carte (shown as "La Carte" on the Home Screen) is a minimalist flashcard app: one deck, spaced repetition.

SIGN IN
No demo account is needed. Sign-up is open: tap "Continue with Apple" (or "Continue with Google") on the first screen and an account is created with an empty deck. We only receive an email address (Hide My Email works).

TRY THE APP
1. Tap the list button (top left, "Deck"), then + to add a card (for example "petrichor" / "the smell of rain on dry earth").
2. Go back: the card is in the middle of the screen. Tap it to see the answer, then tap Got it or Forgot (or drag right or left).
3. Double-tap the revealed text to edit it in place. Hold a finger still on the card beside the text for half a second to report it or "Ask about this card" (copies the card and opens the AI app picked in Settings, or its website in Safari; set it to "Copy only" to stay in the app).
4. Widget: add "la carte" from the Home Screen widget gallery. It shows the cards left to review and the streak, and needs a signed-in app.
5. Account deletion: Deck -> Settings (gear) -> Delete Account. It deletes the account and all its data immediately.

AI AGENTS (OPTIONAL)
The app works on its own. Its server also speaks MCP, so an AI assistant can add cards to the deck and quiz the user. The app itself runs no AI. To try it:
- In an assistant that supports remote MCP servers with sign-in (for example a "custom connector"), add the server URL <PUBLIC>/mcp and sign in with the same Apple or Google account. Then ask: "Add these to my deck: aurora, zenith, solace."
- Or, for MCP clients without sign-in: in the app, Settings -> Access Tokens -> + creates a token to use as "Authorization: Bearer <token>" with the same URL.
The new cards appear in the app the next time it comes to the foreground.

PRIVACY
Data is stored on our server and encrypted at rest (not end-to-end). No ads, no tracking, no third-party analytics. Privacy policy: <PUBLIC>/privacy

Alfred la Carte is not affiliated with Alfred, the Mac productivity app.
```

## TestFlight

### Beta App Description

```
Alfred la Carte is a minimalist flashcard app: one deck, spaced repetition, and any AI agent can add cards to it over MCP. Sign in with Apple or Google.
```

### What to Test

```
Thanks for testing! This build adds a streak reminder and zoomable station maps.

- Settings -> Reminder: turn on the streak reminder and pick a time a few minutes ahead. With a streak going and no review today, one notification should arrive at that time.
- Ask your AI assistant (over MCP) to add the Paris metro to your deck. A station card shows a real map of the area around the station: pinch out to see the whole network, then name the station. On a "lines" card, name the lines that serve it. On a "place" card, tap the station on the network map.
- Double-tap or hold a card's text to edit it. Double-tap beside the revealed answer for quick report options. Hold beside the text to open the full menu. A single tap on the text does nothing.
- Filter your deck by card type.
- Add the widget to your Home Screen: its count should match the app.
- Cards due in a few seconds show right away.
- Tap the logo for the forgetting-curves chart, tap again to go back.

Anything confusing, slow or broken? Send feedback from TestFlight (take a screenshot) and say what you expected.
```

Sign-in details for TestFlight review: none needed (same as App Review: Sign in with Apple creates an account).

## App Privacy

Derived from the privacy policy (`api/src/la_carte_api/site/privacy.html` on `release-accounts`, "In App Store
terms…"), spec 030h and `ios/LaCarte/PrivacyInfo.xcprivacy` (the five types below, each linked, not tracking, App
Functionality). App Store Connect → App Privacy → Get Started:

1. **Do you or your third-party partners collect data from this app?** Yes, we collect data from this app.
2. **Data types:** tick exactly these five, nothing else.

| Category | Data type | What it is in la carte |
|---|---|---|
| Contact Info | **Email Address** | From Sign in with Apple (possibly a Hide My Email relay) or Google. Never a name. |
| Identifiers | **User ID** | Our account id, and Apple's or Google's identifier for the account. |
| Usage Data | **Product Interaction** | App activity: card shown, revealed, rated (and how long it took), notes created, edited or deleted, report sent, app opened or closed. Never card text. Kept 90 days. |
| Diagnostics | **Other Diagnostic Data** | Errors, a photo that failed to load, app and iOS version, time zone, a random session id. |
| User Content | **Other User Content** | The deck: notes, cards, photo links, settings, review history, card reports and their comments. |

3. **For each of the five**, the same three answers:
   - Purposes: **App Functionality** only (not Analytics, Product Personalization, Developer's Advertising,
     Third-Party Advertising or Other).
   - Linked to the user's identity: **Yes**.
   - Used for tracking: **No**.
4. **Privacy Policy URL:** `<PUBLIC>/privacy`.

Result on the product page: "Data Linked to You: Contact Info, Identifiers, Usage Data, Diagnostics, User Content";
no "Data Used to Track You".

Not declared, and why:
- **Crash Data, Performance Data:** not collected (no crash reporter, no metrics SDK).
- **Name, Photos or Videos, Contacts, Location, Payment Info, Advertising Identifier:** not collected (the policy
  says so). The time zone is not location data. Person photos are links the user adds, under User Content.
- **Search History:** a deck search is sent to the server to filter the deck, then dropped: never stored or logged
  (server logs omit the query string).
- **Server logs** (IP address, time, path): kept only to run and secure the service, rotated after a few
  megabytes, not tied to an account. Our reading: not "collected" in Apple's sense. If review disagrees, it fits
  Other Diagnostic Data, which is already declared.
- **Feedback** sent by an AI agent over MCP doesn't come from the app.

## Screenshots and App Preview

See [`docs/marketing/app-store-media.md`](app-store-media.md).
