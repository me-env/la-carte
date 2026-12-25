# Release: TestFlight and the App Store

Owner: `release-engineer`. This is the checklist for going from today's Ad Hoc builds (`docs/release.md`) to
TestFlight (a small group of friends as **external testers**) and then App Store review. It's an audit, written
2026-11-25, updated 2026-11-28 for the user's App Store decisions and 2026-11-29 for what branch
`release-accounts` contains, and 2026-11-30 for the listing set in App Store Connect. Apple requirements were checked that day on
developer.apple.com (links next to each item). Out of scope for now: VoiceOver, Dynamic Type, localisation.

Status: **done**, **missing** (an agent can do it), **needs the user** (Apple account, App Store Connect,
legal answers; the smallest action is given).

## User decisions this checklist follows

- **No passwords, ever.** Sign-in is OAuth only.
- **Sign in with Apple next to Google** (2026-11-28, guideline 4.8): specs 030e (server), 030f (app), 030g (agents
  on the web, not a blocker).
- **Account deletion in the app** deletes everything and revokes the Apple and Google grants (030a, 030c, 030e).
- **Privacy policy, support page and a minimal landing page** are served by the API on its domain (030h).
- **Open sign-up by default** (`LA_CARTE_SIGNUP=open`): App Review uses the App Store build with its own Apple ID;
  no demo account.
- **App Store Connect setup is the user's job** when the build is ready; this checklist is what they follow.

## Top blockers, in order

1. **Accounts (spec 030) and encryption at rest (032a): built, not deployed.** Branch `release-accounts` holds
   030a–030h and 032a: a multi-user server, Sign in with Apple and Google (app and agents' web consent), open
   sign-up, in-app account deletion, access tokens, the landing, privacy and support pages, and the encrypted
   database. Left: merge and deploy it once the user has set the Dokploy env (spec 030 "What the user provides",
   upgrade checklist in `docs/deploy.md`), then the on-device checks against the deployed server (030 Rollout
   step 3, 030f AC 11).
2. ~~**No privacy manifest** for the app or the widget.~~ Fixed: both have one. App Store Connect has refused uploads without one since
   2024-05-01, so this blocks every upload, internal TestFlight included.
3. ~~**No App Store Connect app record.**~~ Created 2026-11-29 ("Alfred la Carte").
4. ~~**CI key role.**~~ Done 2026-11-29: CI uses the Admin key `NN43S395F6` (`docs/release.md` "TestFlight"). Cloud signing for App Store distribution needs an **Admin** key. It's the same issue that broke
   Ad Hoc export in CI on 2026-11-21 (`docs/release.md`, one-time setup step 3).
5. **Privacy policy and support URL not live.** Both are needed for App Store review: built in 030h
   (`<PUBLIC>/privacy`, `<PUBLIC>/support`), live with the blocker 1 deploy, waiting on the support email
   (`LA_CARTE_SUPPORT_EMAIL`). External TestFlight needs a feedback email and a beta description.
6. **No rate limiting** on sign-up and token endpoints (backlog #61): open sign-up lets anyone create accounts.
   Needs a spec (architect) before App Store review; not before a small friends TestFlight.

## Checklist

### Identity and signing

| Item | Status | Notes / smallest action |
|---|---|---|
| Team and bundle IDs | **done** | Team and prefix from `ios/Config/Signing.xcconfig` (`docs/release.md`). App `fr.lacarte.app`, widget `fr.lacarte.app.widget`, App Group `group.fr.lacarte.app`. The app ID exists on the team (Ad Hoc build signed and installed on 2026-11-21). The widget ID and the App Group follow the spec 007 one-time steps in `docs/release.md`. |
| Sign in with Apple capability | **done in the app** (030f) / **needs the user** | Entitlement `com.apple.developer.applesignin` in `ios/Config/LaCarte.entitlements` (030f). The App ID needs the capability once: one checkbox in the portal, steps in `docs/release.md` "Sign in with Apple" (automatic signing may add it, but Apple doesn't document that for a file-only entitlement); plus a Sign in with Apple **key** (.p8) for the server (spec 030 "What the user provides" 4). Profiles regenerate after the change. |
| App Store Connect app record | **done** (2026-11-29, "Alfred la Carte") | App Store Connect → Apps → + → New App: platform iOS, name (must be unique on the store; "la carte" may be taken, so have a fallback such as "la carte: flashcards"), primary language English, bundle ID `fr.lacarte.app`, SKU (any string, e.g. `lacarte-ios`), User Access Full. Role: Account Holder, Admin or App Manager. The Account Holder must first accept the latest agreements (Business → Agreements). [Add a new app](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app) |
| Apple Distribution certificate | **done (Mac)** / **needs the user (CI)** | Already exists from the Ad Hoc setup (same certificate for Ad Hoc and App Store). For CI, cloud signing needs an **Admin**-role API key (or a user with "Access to Cloud Managed Distribution Certificate"). Smallest action: App Store Connect → Users and Access → Integrations → change the existing key's role to Admin, or create a new Admin key and update the `prod` secret ([WWDC21 10204](https://developer.apple.com/videos/play/wwdc2021/10204/)). |
| App Store provisioning profiles (app + widget) | **missing (automatic)** | Nothing to commit. `-allowProvisioningUpdates` with an Admin key or the Xcode account creates "iOS Team Store Provisioning Profile" for both bundle IDs, with the App Group, on the first `app-store-connect` export. |
| App Group on the App Store profiles | **done once Ad Hoc works with the widget** | App Store profiles pick up the group from the App IDs, so the spec 007 registration (`docs/release.md`) covers both. Not re-checked in the portal for this audit. |

### Build and versioning

| Item | Status | Notes / smallest action |
|---|---|---|
| Minimum SDK | **done** | Since 2026-04-28, uploads must be built with Xcode 26+ and the iOS 26 SDK. The `macos-26` runner (Xcode 26.x) and the Mac (Xcode 27.2) both qualify. [Upcoming requirements](https://developer.apple.com/news/upcoming-requirements/) |
| Version (`CFBundleShortVersionString`) | **done** | TestFlight builds: the `vX.Y.Z` tag (tag push) or `-f version=X.Y.Z` (manual run); no default (`docs/release.md` "Releasing a version"). It must equal the App Store version for the build to attach to it. Ad Hoc builds use `0.0.<run>` (never uploaded). |
| Build number (`CFBundleVersion`) | **missing** | Each upload needs a unique build number for its version: digits and up to three dot-separated integers ([CFBundleVersion](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundleversion)). Ad Hoc uses the Ad Hoc workflow's `run_number`. The TestFlight workflow should use **its own** `run_number`, the only builds App Store Connect sees, so numbers only go up. Set `manageAppVersionAndBuildNumber = NO` in ExportOptions so Xcode doesn't rewrite it and the .ipa matches the logs. |
| Export compliance (`ITSAppUsesNonExemptEncryption`) | **done** | The app only uses OS encryption (HTTPS via URLSession, Keychain; Google OAuth over HTTPS). Apple: that "is exempt from export documentation upload requirements". `ITSAppUsesNonExemptEncryption = NO` is in the app and widget Info.plist (`ios/Config/`), so App Store Connect stops showing "Missing Compliance" and asking on every build. France also controls encryption apps, but its categories (secure storage or communications, anti-virus) don't fit a flashcard app; Apple points to ANSSI. That's our reading, so the user confirms it once by answering the questionnaire. [Complying with encryption export regulations](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations), [Export compliance overview](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance) |
| ATS exception | **done** | `NSAllowsLocalNetworking` (local dev/E2E only) is a narrow exception that needs no justification. Once accounts point at a fixed HTTPS server, consider dropping it from Release. |

### Privacy

| Item | Status | Notes / smallest action |
|---|---|---|
| `PrivacyInfo.xcprivacy` for the app | **done** (`ios/LaCarte/PrivacyInfo.xcprivacy`) | "Apps that don't describe their use of required reason API in their privacy manifest file aren't accepted by App Store Connect" (since 2024-05-01). The app uses `UserDefaults` (standard: Settings, Study, `@Shared(.appStorage)`) and the App Group suite (`AppGroup.swift`). Declare `NSPrivacyAccessedAPICategoryUserDefaults` with **CA92.1** (app-only defaults) and **1C8F.1** (App Group defaults), `NSPrivacyTracking = false`, and `NSPrivacyCollectedDataTypes` matching the App Privacy answers below. No file-timestamp, boot-time or disk-space APIs found in `ios/LaCarteKit/Sources`. Keychain isn't a required-reason API. TCA and swift-sharing ship their own manifests. Owner: ios-engineer (new resource in `ios/LaCarte/`). [Required reason API](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api), [Privacy manifest files](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files) |
| `PrivacyInfo.xcprivacy` for the widget | **done** (`ios/LaCarteWidget/PrivacyInfo.xcprivacy`) | The widget is its own executable and reads the App Group defaults (`DeckWidgetProvider`), so it needs its own manifest with **1C8F.1**. Apple says "each executable", not "extensions" by name, so this is our reading; it costs nothing. |
| App Privacy answers (App Store Connect) | **needs the user** (agent drafts) | "Collected" means sent off the device and kept longer than needed to serve the request. Once accounts exist, everything below goes to the developer's server, so it counts as collected and **linked to the user**. **Not used for tracking** (no ads, no data brokers). Expected answers: **Email Address** only, never a name (Google asks for openid + email only, Apple for email only, possibly a Hide My Email relay; App Functionality); **User ID** (App Functionality); **Product Interaction**: card shown, revealed, rated, app foreground (spec 029 activity log, App Functionality, plus Analytics if it's used for debugging feedback); **Other Diagnostic Data**: `api_error`, `photo_failed`, app and OS version (App Functionality); **Other User Content**: the cards and notes themselves (App Functionality). No crash or performance data unless added. Smallest action: the user pastes the agent's draft into App Store Connect → App Privacy. [App privacy details](https://developer.apple.com/app-store/app-privacy-details/) |
| Activity log (spec 029) | **done** (built) | Its rules (no free text, ids/enums/counts only) fit the answers above. The 90-day retention is stated in `/privacy` (030h), and its rows are deleted with the account (030a). |
| Privacy policy URL | **built** (030h, not deployed) / **needs the user** | Required in App Store Connect (App Privacy) and **inside the app**, easy to find (guideline 5.1.1(i)). `<PUBLIC>/privacy`, served by the API; the text is drafted in spec 030h and must match `PrivacyInfo.xcprivacy`. Linked from the sign-in screen and Settings (030c). Smallest action: approve the text and give the support email. |
| Support URL | **built** (030h, not deployed) / **needs the user** | Required. It "must lead to actual contact information" ([platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information)). `<PUBLIC>/support` shows `LA_CARTE_SUPPORT_EMAIL`. Smallest action: choose the contact email. |
| Marketing URL | **built** (030h, not deployed) | Optional field: `<PUBLIC>/`, the landing page (screenshots, demo videos, App Store badge once `LA_CARTE_APP_STORE_URL` is set). |

### Accounts and review access (spec 030)

| Item | Status | Notes / smallest action |
|---|---|---|
| Hosted multi-user server | **built** (030a, 030b, 032a on `release-accounts`) / **needs the user** (Dokploy env) | Each user has their own deck on the hosted API, encrypted at rest. Live after the accounts deploy (blocker 1). |
| Sign in with Apple and Google, no passwords | **built** (030b, 030c, 030e, 030f; 030g for agents) / **needs the user** (Google client, Apple key) | OAuth only (user decision). The Google client secret and the Apple key stay in Dokploy env, out of git. |
| Open sign-up | **built** (030b) | `LA_CARTE_SIGNUP=open` is the default; it must stay open for review (a reviewer's Apple ID, often a Hide My Email address, can't be allowlisted). |
| In-app account deletion | **built** (030a, 030c, 030e) | Settings → Delete Account; `DELETE /me` accepts only the app's own session. Checked on device after the deploy (030 Rollout step 3). Guideline 5.1.1(v): apps that create accounts "must also let people initiate deletion of their account within the app"; deactivation alone "is insufficient". It must delete the deck, review logs, notes, activity events and feedback, and say how long that takes if it isn't immediate. A link to a web page that finishes the deletion is allowed. Revoking the Google grant is good practice. Sign in with Apple tokens are revoked through Apple's REST API on deletion (030e); Google's access token is revoked right after each sign-in, so no Google grant is left. Deletion is immediate; backups age out within 30 days (said in `/privacy`). [Offering account deletion](https://developer.apple.com/support/offering-account-deletion-in-your-app/) |
| Reviewer demo account | **not needed** | Decision 2026-11-28: the reviewer uses the App Store build and signs in with their own Apple ID (open sign-up), getting an empty deck. In App Store Connect → App Review Information, leave "Sign-in required" unchecked or explain in the notes that Sign in with Apple creates an account. If review asks for a demo account anyway, fall back to a dedicated Google account seeded with marketing's demo deck. |
| Review notes | **done** 2026-11-30 (API, from `docs/marketing/app-store-listing.md`); "Sign-in required" unchecked | Up to 4000 bytes: what the app does; "Sign in with Apple (or Google) creates a free account; there is no demo account"; how to add a first card (Deck → +) and study it; account deletion in Settings → Delete Account; that the MCP server and "Ask AI" are optional extras; that the widget needs a signed-in app. |

### Guideline 4.8 (Sign in with Apple)

**Status: decided 2026-11-28: Sign in with Apple next to Google** (specs 030e, 030f; 030g for agents on the web).

What the guideline says (checked 2026-11-25, [App Review Guidelines 4.8](https://developer.apple.com/app-store/review/guidelines/)):
an app that uses a third-party login service such as Google to set up or authenticate the user's primary account
"must also offer as an equivalent option another login service" that limits data collection to name and email,
lets users keep their email private, and doesn't collect app interactions for advertising without consent. Sign in
with Apple meets all three. None of the exceptions fits la-carte.

What it takes: the capability on the App ID and the entitlement (030f, release-engineer), a Sign in with Apple key
for the server (Dokploy env), server-side identity token validation against Apple's JWKS and token revocation on
account deletion (030e). Apple's button sits above Google's, same size (030c design note).

### Store listing and assets

| Item | Status | Notes / smallest action |
|---|---|---|
| App icon | **done** | `AppIcon.appiconset`: light, dark and tinted 1024×1024, no alpha (checked with `sips`). design-lead may move to an Icon Composer icon later (HIG recommendation, not required). |
| Launch screen | **done** | `INFOPLIST_KEY_UILaunchScreen_Generation = YES` (generated launch screen). Nothing else required. |
| Screenshots and App Preview | **automated** 2026-12-17 ("Pending version sync"): captured in CI from each release tag and uploaded with the API (`APP_IPHONE_67`, 1320×2868, the 6.9" type; App Preview `IPHONE_67`) | iPhone only (`TARGETED_DEVICE_FAMILY = 1`). Upload the large Dynamic Island set (6.9", e.g. 1320×2868 portrait); smaller sizes are scaled from it. Then the 6.5" set isn't required. 1 to 10 PNG/JPEG, no alpha. Owner: marketing (demo deck, simulator `iPhone 17 Pro Max`), dark mode, no real URLs or tokens. [Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications) |
| Name, subtitle, description, keywords, promotional text, URLs, category | **done** 2026-11-30 (API, from `docs/marketing/app-store-listing.md`, approved by the user) | Primary Education, secondary Productivity. Support `<PUBLIC>/support`, marketing `<PUBLIC>/`, privacy policy `<PUBLIC>/privacy`. Copyright left blank. |
| Age rating | **done** 2026-11-30 (API: every answer None / No, result **4+**) | Answer the updated questionnaire (tiers 4+, 9+, 13+, 16+, 18+; the new questions had a 2026-01-31 deadline). Expected answers: no user-generated content shared with others (each deck is private), no messaging, no ads. "Unrestricted web access": no, because "Ask AI" opens the AI site or app outside la-carte and there's no in-app browser. Likely **4+**. [Age ratings](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions) |
| Copyright, contact for App Review | **needs the user** (left blank on purpose) | Name, email and phone for App Review ([App Review information](https://developer.apple.com/help/app-store-connect/reference/app-review-information)). |

### TestFlight (external testers)

| Item | Status | Notes / smallest action |
|---|---|---|
| Internal group | **needs the user** | An internal group must exist before an external one. The user alone is enough. [Invite external testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers) |
| Test Information | **partly done** 2026-11-30: beta description, feedback email (the support email), "What to Test" on build 202611292314; **needs the user**: the beta review contact (name, email, phone: the API refuses the beta review details without them) | Beta App Description (required), feedback email, contact info, and sign-in details (none needed: Sign in with Apple creates an account, see "Reviewer demo account") for TestFlight App Review. [Provide test information](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-test-information) |
| External group and public link | **needs the user** | Up to 10,000 external testers; the public link can be capped (e.g. 20). The first build goes through TestFlight App Review; later builds may not. Builds expire after **90 days**. Testers can't be paid or rewarded (guideline 2.2). |
| Export compliance answered | **done** | Covered by `ITSAppUsesNonExemptEncryption = NO` (above). Otherwise each build shows "Missing Compliance". |

## CI: TestFlight builds next to Ad Hoc

Done: `scripts/ios-testflight.sh` on the Mac (2026-11-29) and the `iOS TestFlight` workflow
(`.github/workflows/testflight.yml`, `vX.Y.Z` tags or manual dispatch). Both archive, export, verify, upload with
`xcodebuild -exportArchive` (Admin key, cloud signing) and add the build to every internal TestFlight group.
How to run them, versions and build numbers: `docs/release.md` "TestFlight". Distribution to an external group
stays a manual step in App Store Connect (it needs TestFlight App Review first).

## Pending version sync

Since 2026-12-17 (user: "always have an up-to-date version of the equivalent TestFlight version with the correct
screenshots and the right marketing"), every TestFlight upload also brings the App Store version waiting for
submission in line with it. `testflight.yml` calls `.github/workflows/app-store-sync.yml` once the upload job is
done; it runs `ci/asc-sync.py` (uv, ASC REST API, JWT from the `prod` secret `AC_API_KEY_BASE64`, decoded in memory).

| What | From | Rule |
|---|---|---|
| Version | the tag (`vX.Y.Z`) | The editable version (`PREPARE_FOR_SUBMISSION`, or rejected) is renamed to it; none → created. A newer pending version, or one already submitted (waiting for review, in review, pending release), is left alone with a warning. |
| Build | the upload's build number | Waits until `VALID` (up to 30 min), then attached. |
| What's New | `docs/marketing/app-store-listing.md`, else `docs/release-notes.md` | Marketing's block when the text above it says "Version X.Y.Z" for the synced version; otherwise the release-notes bullets added since the tag of the version live on the App Store (`READY_FOR_DISTRIBUTION`). None: "Bug fixes and improvements." |
| TestFlight What to Test | `docs/release-notes.md` | The bullets added since the previous `vX.Y.Z` tag, between a thank-you line and the feedback line, on the build. |
| Description, promotional text, keywords, subtitle | `docs/marketing/app-store-listing.md` | The first code block under each heading (marketing owns the text; a block with `<PUBLIC>` fails the sync). |
| Screenshots (`APP_IPHONE_67`) and App Preview (`IPHONE_67`) | captured from the tagged commit | Job `media` (`xcode-27`, CI's iPhone 17, scaled up to 1320 × 2868 by the builder: the image's runtimes can't create an iPhone 17 Pro Max): `testMarketing_5_appStore` and `testAppStorePreview` in one `--record` run, then `marketing/build-app-store.py` → artifact `app-store-media` (30 days) with `manifest.json` (contract: `docs/marketing/app-store-media.md` "Output contract"). The set becomes exactly the manifest's list, in order; the preview too, with its poster frame (`00:00:00.30` → ASC `00:00:00:09`, 30 fps), set once App Store Connect has processed the preview (`videoDeliveryState` COMPLETE; `assetDeliveryState` only means received. It keeps its own 5 s frame when the frame comes with the upload, and answers 409 "Asset Not in Complete state" while the poster image is still made: retried for up to 5 min, then a warning. A run that times out leaves it to the next run, which only sets the frame); no preview in the manifest keeps the current one. Nothing is uploaded when the MD5s match App Store Connect's `sourceFileChecksum`s; a failed media job keeps the current media (warning). |

Never touched: submission for review (the user says go), pricing and availability, App Privacy, age rating, URLs,
review information, the account. Every field is compared first and only changes are written, so a re-run is safe.

```bash
gh workflow run app-store-sync.yml --ref v1.0.11 -f version=1.0.11               # re-sync (e.g. after a listing change)
gh workflow run app-store-sync.yml --ref v1.0.11 -f version=1.0.11 -f media=false  # text and build only (no macOS runner)
AC_API_KEY_PATH=…/AuthKey_<KEY_ID>.p8 uv run ci/asc-sync.py --version 1.0.11 --dry-run   # Mac: what would change (reads only)
AC_API_KEY_PATH=…/AuthKey_<KEY_ID>.p8 uv run ci/asc-sync.py --version 1.0.11 [--media <dir>]  # Mac: sync
```

Run from the tag so the listing, notes and screenshots are the release's. Locally `--media` takes a folder built
by `marketing/build-app-store.py` (with its `manifest.json`); without it media are left alone (the Mac can't run
the simulator today).

## User actions, smallest first

The accounts-side values (support email, Google client, Apple key and capability, Dokploy env, repo variable) are
one consolidated list in spec 030, "What the user provides"; the manager asks for it once. App Store Connect
actions, when the build is ready:

1. Make the CI API key **Admin** (App Store Connect → Users and Access → Integrations). This also fixes Ad Hoc CI.
2. Accept the agreements and **create the app record** (fields above).
3. Listing, URLs, categories, age rating, price (free, all territories), media, review notes and TestFlight
   Test Information were set through the API on 2026-11-30 (`docs/release.md` "App Store Connect metadata").
   Left for the user in the web UI: **App Privacy** (answers in `docs/marketing/app-store-listing.md`), the
   **App Review contact** (name, email, phone) and the TestFlight beta review contact.
4. Once the app is live: set `LA_CARTE_APP_STORE_URL` in Dokploy so the landing page shows the badge.
