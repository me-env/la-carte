# Release notes

What users see in the App Store's "What's New" and in TestFlight's "What to Test". `ci/asc-sync.py` builds them
from the bullets under "Changes" after each TestFlight upload (`docs/release-app-store.md` "Pending version sync").
What's New gets the bullets added since the tag of the version live on the App Store, What to Test the bullets
added since the previous `vX.Y.Z` tag. Marketing can override What's New for one version with the What's New block
of `docs/marketing/app-store-listing.md` ("Version X.Y.Z" above it).

When a change users will notice in the iOS app (or the service behind it) merges to main, add **one bullet at the
top**: plain English, short, what the user can now do. No spec numbers, file names or internal words ("MCP" is
fine: it's in the listing). Bug fixes only when users noticed the bug. Don't edit bullets already released: a
reworded bullet counts as new.

## Changes

- Opening the app without a connection now says "No internet connection" within 10 seconds instead of showing a blank screen, and a spinner appears when loading takes more than 2 seconds.
- Maps: landmarks now have a small monument marker next to their name, so they no longer look like station names.
- Maps: names stay put while you move the map instead of rearranging themselves.
- People cards: a long description now shows the role as a headline and each detail on its own line.
- Placing a station: the card shows one of its lines and a "+" when there are others, so you can't just look for where lines cross.
- Map cards: the map is bigger and starts zoomed in closer.
- Swiping a card to rate it right after tapping it no longer gets ignored.
- Map cards share one layout: the title, the map and your answer always sit in the same place, and nothing jumps when the answer shows.
- Coming back to the app is faster: it loads your cards once instead of several times at once.
- Opening the app no longer flashes "Can't reach your deck" when a load failed while your phone was asleep; a brief network blip is retried quietly.
- Cards list: a spinner while your cards load, and closing a search no longer jumps. The "Questions" filter is now "Q&A".
- Places on a map: add a city or landmark, then place it on a map of France, the world or Paris, or name the marked spot.
- Station cards: one tap on a station answers; only a pin dropped freely on a map asks you to confirm.
- Get a daily streak reminder: turn it on in Settings › Reminder and pick the time.
- Station map cards: zoom out and move around the map to find the station.
- Import your Anki deck from the web app (Settings › Import from Anki): your cards keep their schedule.
- Place stations on the Paris metro map: zoom and pan, tap a station to pick it, tap again to confirm.
- Maps blend softly into the page: no more boxed frame; every line serving the station carries its badge.
- Behind the scenes: the app now reports slow loading and duplicate requests, so problems get found and fixed sooner.
