# App Store screenshots and App Preview

**Status (2026-11-29): not rendered yet.** The simulator service failed during the runs: `simctl create` for an
iPhone 17 Pro Max hung (0% CPU, 10 min), and iPhone 17 Pro boots timed out ("Timed out trying to boot simulator
after waiting 60.00s"), with other agents' devices stuck in "Booting". Rerun "Reproduce" once simulators boot again.
Without a Pro Max simulator, an iPhone 17 Pro run (1206 × 2622) also works: the script scales it up to 1320 × 2868
(same aspect, slightly softer).

Real app screens from the simulator (iPhone 17 Pro Max, light, `release-accounts` build), on the in-process stub
deck of `MarketingUITests` (demo deck words, the made-up person "Nora Vale, runs the corner bakery" with the stub's
generated silhouette) and the app's mock account (`you@example.com`). No real server, URL, token or person: the
stub listens on 127.0.0.1 and no screen shows a URL. The status bar is painted over in the colour below it (no
`simctl status_bar` override: it needs the user at the Mac).

## Screenshots: 6.9" iPhone, 1320 × 2868

Upload in this order (the first three show in search results). Smaller iPhones are scaled from this set, so no
6.5" set is needed.

| # | File | Screen |
|---|---|---|
| 1 | `iphone-6.9-1-study.png` | petrichor, answer revealed, Forgot / Got it |
| 2 | `iphone-6.9-2-person.png` | person card revealed: placeholder portrait, Nora Vale, runs the corner bakery |
| 3 | `iphone-6.9-3-deck.png` | the deck list |
| 4 | `iphone-6.9-4-widget.png` | the widget gallery (the same `DeckWidgetView` as the Home Screen widget) |
| 5 | `iphone-6.9-5-menu.png` | double-tap menu: edit, Ask about this card, report |
| 6 | `iphone-6.9-6-sign-in.png` | sign-in: Continue with Apple / Continue with Google |

## App Preview: 6.9" iPhone, 886 × 1920

`app-preview-6.9.mp4`: H.264 High 4.0, 30 fps, ~10 Mbps, silent stereo AAC 256 kbps 48 kHz track (App Store Connect
has rejected previews with no audio track; Apple's spec lists stereo AAC 256 kbps 44.1/48 kHz), 15–30 s. Content:
tap to reveal (a word, then a person), Forgot / Got it, drag to rate, "All caught up", then the sign-in screen held
3 s (Apple asks previews to disclose a login requirement). App footage only, no device frame, plain fades.
**Poster frame: 00:01** (the first card at rest; `app-preview-6.9-poster.png`).

## Reproduce

On a checkout of `release-accounts` that has `testMarketing_5_appStore` (branch `marketing/app-store-shots`):

```bash
export LACARTE_AGENT=marketing SIMULATOR="iPhone 17 Pro Max" UI_WORKERS=1
scripts/ios-ui-test.sh appstore -only-testing:LaCarteUITests/MarketingUITests/testMarketing_5_appStore
scripts/ios-ui-test.sh --record appstore-motion -only-testing:LaCarteUITests/MarketingUITests/testMotion_1_reveal \
  -only-testing:LaCarteUITests/MarketingUITests/testMotion_2_tap \
  -only-testing:LaCarteUITests/MarketingUITests/testMotion_3_drag \
  -only-testing:LaCarteUITests/MarketingUITests/testMotion_4_finish
uv run marketing/build-app-store.py qa/screenshots <out_dir>   # screenshots + preview
uv run marketing/build-app-store.py --check-listing            # listing field lengths
```
