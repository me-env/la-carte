# Release: getting la-carte onto the iPhone

Owner: `release-engineer` agent. Ad Hoc builds: a signed .ipa that installs on the iPhones registered
on your Apple Developer team. This page uses this project's values (team `5X9ZWT7KT3`, bundle ID
`fr.lacarte.app`); with your own team, read them as yours (see "Your own team" below).

## Your own team (forks)

You need a paid Apple Developer account. Locally, no tracked file needs editing:

1. `cp ios/Config/Signing.local.xcconfig.example ios/Config/Signing.local.xcconfig` (gitignored) and set
   `DEVELOPMENT_TEAM` (your team ID) and `LA_CARTE_BUNDLE_ID_PREFIX` (a reverse-DNS name you own). The app
   becomes `<prefix>.app`, the widget `<prefix>.app.widget`, the UI tests `<prefix>.app.uitests`, and the
   App Group shared by the app and the widget (settings, cached stats, and the token's keychain access group)
   `group.<prefix>.app`. The same prefix drives all four, so nothing else to rename.
2. Follow "One-time setup" and "First run" below with your team ID and your iPhone's UDID.
3. For CI on your fork: the `prod` environment secret `AC_API_KEY_BASE64` (your key), the variables
   `ASC_KEY_ID` / `ASC_ISSUER_ID` (`gh variable set ASC_KEY_ID --env prod --body <KEY_ID>`), and your server's
   `LA_CARTE_DEFAULT_API_URL` (see "The server URL"). CI checks out
   the repo, so the gitignored local file isn't there: commit your values in `ios/Config/Signing.xcconfig`
   on your fork instead.

Where each value comes from:

| Value | Source | Used by |
|---|---|---|
| Team ID | `ios/Config/Signing.xcconfig`, overridden by `Signing.local.xcconfig` | Xcode targets (base configuration), `ci/_env.sh` → `ci/archive.sh`, `teamID` added to ExportOptions by `ci/export-ipa.sh` |
| Bundle ID prefix | same files, `LA_CARTE_BUNDLE_ID_PREFIX` | `PRODUCT_BUNDLE_IDENTIFIER` of every target, the App Group in `ios/Config/*.entitlements` (Xcode expands build settings there); `ci/verify-ipa.sh` checks the bundle IDs and the group against it; `scripts/ios-install-device.sh` reads the bundle ID from the .ipa |
| Server URL | env `LA_CARTE_DEFAULT_API_URL` (CI: repository variable), else `Signing.local.xcconfig`; empty in `Signing.xcconfig` | `ci/archive.sh` → `LaCarteDefaultAPIURL` in the app's and the widget's Info.plist; `ci/verify-ipa.sh` fails if it's empty or not https |
| API key ID / issuer | env `ASC_KEY_ID` / `ASC_ISSUER_ID` (CI: GitHub variables), defaults in `ci/_env.sh` are this project's key | `auth_flags` in `ci/_env.sh` |

Simulator builds and tests (`scripts/ios-build.sh`, `ios-test.sh`, `ios-ui-test.sh`, CI) don't need an Apple
account or a valid team: the simulator signs locally. To check the device build and its bundle ID without
signing:
```bash
xcodebuild archive -project ios/LaCarte.xcodeproj -scheme LaCarte -configuration Release \
  -destination generic/platform=iOS -archivePath build/unsigned.xcarchive -skipMacroValidation CODE_SIGNING_ALLOWED=NO
plutil -extract CFBundleIdentifier raw build/unsigned.xcarchive/Products/Applications/LaCarte.app/Info.plist
```

Spec 007 (widget) extends the same scheme: the extension is `$(LA_CARTE_BUNDLE_ID_PREFIX).app.widget` and the
App Group `group.$(LA_CARTE_BUNDLE_ID_PREFIX).app`, both from the xcconfig (entitlements files expand build
settings). `Signing.xcconfig` defines `LA_CARTE_APP_GROUP = group.$(LA_CARTE_BUNDLE_ID_PREFIX).app`, used by
`Config/LaCarte.entitlements`, `Config/LaCarteWidget.entitlements` and the `LaCarteAppGroup` key of both Info.plists
(read by `AppGroup.id`; nothing is hard-coded). The Ad Hoc build signs **two** bundle IDs (app + widget), both
with that App Group; the App Group also serves as the token's keychain access group (no Keychain Sharing
capability). Automatic signing with `-allowProvisioningUpdates` should register the widget App ID, the App Group
and both profiles; if the API key can't create the App Group, create it once at developer.apple.com
(Identifiers → App Groups) and enable it on both App IDs.

### Widget signing (spec 007): register the App Group once

What automatic signing does and doesn't do, from Apple's docs (checked 2026-11-21):

- `xcodebuild -allowProvisioningUpdates`: "For automatically signed targets, xcodebuild will create and update
  profiles, app IDs, and certificates" (`xcodebuild -help`). So the widget App ID `<prefix>.app.widget` and its
  Ad Hoc profile are created on the first signed build. ExportOptions needs nothing per target
  (`provisioningProfiles` is for manual signing only).
- App Groups on iOS "need to be registered" ([Configuring app groups](https://developer.apple.com/documentation/xcode/configuring-app-groups)),
  and [registering one](https://developer.apple.com/help/account/identifiers/register-an-app-group) requires
  **Account Holder or Admin**, in the portal or with the + of the App Groups capability in Xcode. Apple doesn't
  document xcodebuild registering a group that only appears in an `.entitlements` file, and the App Store
  Connect API has no app-group resource at all (`bundleIdCapabilities` can switch on `APP_GROUPS`, not
  register or assign a group). So **neither the Mac build nor CI's key can be relied on to create the group.**

One-time, per team (a fork does the same with its own prefix), before the first signed widget build:

1. developer.apple.com → Certificates, Identifiers & Profiles → Identifiers → + → **App Groups** →
   description "la carte", identifier `group.fr.lacarte.app` (`group.<prefix>.app` for a fork).
   (Equivalent: open the project in Xcode, LaCarte target → Signing & Capabilities → App Groups → +, same name.)
2. Run `scripts/ios-adhoc.sh` on the Mac (Xcode account, Admin). It creates the widget App ID and the two Ad Hoc
   profiles; `ci/verify-ipa.sh` fails with "profile doesn't include App Group" if the group isn't assigned to
   an App ID. If so, in Identifiers → `fr.lacarte.app` and `fr.lacarte.app.widget` → App Groups → Configure,
   tick the group, save, and re-run.
3. CI: the key already needs Admin for cloud signing (one-time setup step 3). Per Apple's
   [roles](https://developer.apple.com/help/account/access/roles/), registering App IDs and creating
   distribution profiles also need Admin (or App Manager with Certificates, Identifiers & Profiles access).
   A Developer-role key can't create Ad Hoc profiles; expect the same export failure as for the app on
   2026-11-21 ("No profiles for '<bundle ID>' were found"), now for the widget too.

### Sign in with Apple (spec 030f): the capability on the App ID, once

The app (not the widget) signs with `com.apple.developer.applesignin = ["Default"]` from
`ios/Config/LaCarte.entitlements`. A profile can only carry it once **Sign In with Apple** is on for the App ID
`fr.lacarte.app`. What Apple documents (checked 2026-11-28):

- [Configuring Sign in with Apple](https://developer.apple.com/documentation/xcode/configuring-sign-in-with-apple):
  after you add the capability in Xcode's Signing & Capabilities, "If you configure Xcode to automatically manage
  app signing, then at this point, Xcode also enables Sign in with Apple for your app's App ID". Our entitlement
  came in as a file edit, not through that pane, and Apple doesn't document `xcodebuild -allowProvisioningUpdates`
  doing the same from the file alone. The App Store Connect API can (`bundleIdCapabilities`, type
  `APPLE_ID_AUTH`), so an Admin key or the Xcode account may well do it on the next signed build, but don't rely
  on it.
- [Enable app capabilities](https://developer.apple.com/help/account/identifiers/enable-app-capabilities):
  "Provisioning profiles that contain a modified App ID become invalid. You'll need to regenerate the provisioning
  profiles that use that App ID." Required role: Account Holder or Admin. Our profiles are Xcode-managed
  ("iOS Team Ad Hoc Provisioning Profile: …"), so the next `-allowProvisioningUpdates` build regenerates them; nothing
  to click for the profiles. Same for the App Store and development profiles. The widget's App ID doesn't change.
- Native sign-in needs no Services ID (that's for Sign in with Apple on the web). The server's Sign in with Apple
  key is separate (spec 030 "What the user provides").

Steps (Account Holder or Admin; a fork uses its own prefix):

1. [developer.apple.com → Identifiers](https://developer.apple.com/account/resources/identifiers/list) → click
   `fr.lacarte.app` → tick **Sign In with Apple** (leave its Configure on the default, "Enable as a primary App
   ID") → **Save** → **Confirm** (the dialog says existing profiles become invalid; that's expected).
2. Rebuild: `scripts/ios-adhoc.sh` on the Mac, or the CI job. Xcode regenerates the Ad Hoc profiles, and
   `ci/verify-ipa.sh` prints `✓ Sign in with Apple signed and provisioned on the app only`.

Seen on 2026-11-29, after step 1: the API lists `APPLE_ID_AUTH` on `fr.lacarte.app` (that's the API's name for
Sign In with Apple) and the old Ad Hoc profile as `INVALID`. Building with our Developer-role key regenerated the
development profile (the archive signs `applesignin`), but export failed with "Cloud signing permission error" and
the stale Ad Hoc profile. Regenerating the Ad Hoc profile takes Admin: run step 2 with the Xcode account (Admin),
or give the key the Admin role. An agent's shell may not see the Xcode account ("No Accounts").

Without step 1, expect the archive to fail with "Provisioning profile … doesn't include the
com.apple.developer.applesignin entitlement", or, if the old profile is reused, `ci/verify-ipa.sh` to fail
with "profile doesn't include Sign in with Apple".

## How it works

```
Actions → iOS Ad Hoc → Run workflow   (manual only; version tags go to TestFlight, see "Releasing a version")
        │
        ▼
GitHub Actions "iOS Ad Hoc" (.github/workflows/adhoc.yml, xcode-27, environment: prod)
  ci/archive.sh     xcodebuild archive, automatic signing via the App Store Connect API key
  ci/export-ipa.sh  export method release-testing (= Ad Hoc) → build/export/LaCarte.ipa
  ci/verify-ipa.sh  for the app and the widget .appex: codesign OK, Ad Hoc profile for the right bundle ID,
                    same device UDIDs in both profiles, App Group signed + in both profiles,
                    Sign in with Apple signed + in the app's profile, absent from the widget,
                    LaCarteDefaultAPIURL https on every target (value not printed: public logs)
        │  artifact "la-carte-ipa"
        ▼
scripts/ios-install-device.sh   downloads the latest .ipa (gh) → xcrun devicectl install → launch
```

`ios-install-device.sh` picks the first paired, non-simulated iPhone in `devicectl list devices`, preferring connected ones
(since Xcode 27.2 that list also includes simulators). Override with `DEVICE=<udid or name>`.
Every devicectl call is bounded (install: 10 min). The script first checks that the device answers and isn't
"unavailable" (devicectl reports cached details for a disconnected phone); if it doesn't (seen over Wi-Fi:
tunnel stuck at "connecting"), it restarts your CoreDeviceService once and
retries, then fails with "unlock the iPhone (or plug it in by cable)". The launch step needs the phone
unlocked; if it's locked, the app is still installed.

There's no .p12 or provisioning profile to manage. With `-allowProvisioningUpdates`, Xcode creates or
downloads the Apple Distribution certificate and an Ad Hoc profile ("iOS Team Ad Hoc Provisioning
Profile: <bundle ID>") containing **every device registered on the team**. Both are valid
about **one year**; after that, re-run a build and Xcode renews them. Enabling a capability on the App ID
(Sign in with Apple, 2026-11-29) marks the existing profile "Invalid" in the portal; the next build whose
entitlements need it regenerates it (a build without the entitlement keeps using the cached copy, which still
works). Verified 2026-11-29 with the Admin key: the regenerated Ad Hoc profile carries `applesignin`.

Two ways to sign, chosen by `auth_flags` in `ci/_env.sh`:

| Where | Auth | Needs |
|---|---|---|
| CI | API key (`AC_API_KEY_BASE64`) | key with the **Admin** role, or "Access to Cloud Managed Distribution Certificate" |
| Mac, no key set | the account signed in to Xcode | a local "Apple Distribution: … (<TEAM_ID>)" certificate in the keychain |

CI never falls back to the Xcode account: if `CI` is set and the secret is missing, the job fails.
With a key, xcodebuild uses the key's role and ignores the local certificate.

### Certificates

Only the export signs with a real certificate (the cloud-managed Apple Distribution one with the key, or the
Mac's Apple Distribution certificate without). `ci/archive.sh` uses no certificate, profile or account: it builds
with `CODE_SIGNING_ALLOWED=NO`, then ad hoc signs (`codesign -s -`) the widget and the app with their
entitlements files, `$(LA_CARTE_APP_GROUP)` expanded from the target's build settings. Xcode refuses an ad hoc
identity itself for targets with an App Group or Sign in with Apple ("requires a provisioning profile"), hence
the separate `codesign`. `ci/verify-ipa.sh` checks that the exported signature still carries both entitlements.

Why: until 2026-12-07 the archive used automatic signing, which signs archives with an **Apple Development**
certificate. A CI runner starts with an empty keychain, so `-allowProvisioningUpdates` created a new
"Apple Development: Created via API" certificate through the key on **every** run (one per run from 2026-11-29,
creation times match each Archive step). Their private keys died with the runners. After 11 of them the team hit
Apple's certificate limit and the v1.0.6 TestFlight archive failed ("Choose a certificate to revoke",
[run 47730327076](https://github.com/me-env/la-carte/actions/runs/47730327076)). Revoking those certificates is
harmless (nothing can sign with them); developer.apple.com → Certificates.

Verified 2026-12-07 on the Mac (Xcode 27.2): the archive is ad hoc signed, `codesign --verify --deep --strict`
passes, and the app carries the App Group and `applesignin`, the widget the App Group. The export from such an
archive is not verified yet: the first Ad Hoc or TestFlight run with this change is the check (verify-ipa fails
loudly if an entitlement is lost).

`CI` (`.github/workflows/ci.yml`) runs on every PR and push to main: API tests, the API Docker image build (`docs/deploy.md`), iOS unit tests, UI tests
(mock deck), and live E2E. Before the UI tests, `ci/boot-simulator.sh` boots the simulator and switches its
appearance once with `simctl ui` (otherwise `XCUIDevice.shared.appearance` had no effect on the macos-26 runner and
every dark screenshot was light). Screenshots are uploaded as the `screenshots` artifact.

### The server URL (spec 030c)

The app talks to one server, baked in at build time as `LaCarteDefaultAPIURL` (build setting
`LA_CARTE_DEFAULT_API_URL`, empty in the repo). `ci/archive.sh` passes env `LA_CARTE_DEFAULT_API_URL` to
xcodebuild when it's set (an exported variable alone wouldn't win over the xcconfig); in CI it's required, so
the archive step fails without it. `ci/verify-ipa.sh` fails if the built app or widget has an empty or non-https
URL. No real hostname in the repo:

- **CI:** repository variable, read by `adhoc.yml` as `vars.LA_CARTE_DEFAULT_API_URL`:
  `gh variable set LA_CARTE_DEFAULT_API_URL --body https://<your API host>`.
- **Mac** (`scripts/ios-adhoc.sh`): one line in the gitignored `ios/Config/Signing.local.xcconfig`
  (`//` starts a comment in an xcconfig, hence `$()`):
  `LA_CARTE_DEFAULT_API_URL = https:/$()/<your API host>`.
  Or for one run: `LA_CARTE_DEFAULT_API_URL=https://<your API host> scripts/ios-adhoc.sh`.

## One-time setup

1. **Register the iPhone** on your team (developer.apple.com → Devices) with its UDID (Finder → the
   iPhone → click the line under its name, or Xcode → Devices). Ad Hoc builds only install on registered devices.
   Opening the project in Xcode with the phone connected and building to it also registers it.
2. **GitHub repo** with an environment named `prod` holding the secret `AC_API_KEY_BASE64`, your App Store
   Connect API key: `base64 -i AuthKey_<KEY_ID>.p8 | gh secret set AC_API_KEY_BASE64 --env prod`.
   Key ID and issuer: defaults in `ci/_env.sh` (this project's), or the `ASC_KEY_ID` / `ASC_ISSUER_ID`
   variables (they're identifiers, not secrets).
3. For CI, the API key needs the **Admin** role (or "Access to Cloud Managed Distribution Certificate").
   Found on 2026-11-21: with a key without it, archive succeeds but export fails with
   "Cloud signing permission error: You haven't been given access to cloud-managed distribution
   certificates" and "No profiles for '<bundle ID>' were found". A local Apple Distribution
   certificate doesn't help there. Change the key's role in App Store Connect → Users and Access →
   Integrations, or make a new key with that access.
4. The server URL: the repository variable and your local line (see "The server URL" above).
5. Developer Mode must be on on the iPhone (Settings → Privacy & Security), for both Ad Hoc and dev installs.

## First run (needs you)

Run these once on the Mac, with the iPhone unlocked and paired (USB or same Wi-Fi). They touch your
Apple account, so no agent runs them for you. This is what worked on 2026-11-21.

1. In Xcode → Settings → Accounts → your team → Manage Certificates, create an
   **Apple Distribution** certificate (once, valid about a year).
2. Plug in the iPhone (Developer Mode on, see one-time setup step 5).
   It must be registered on the team (one-time setup step 1).
3. Build the signed Ad Hoc .ipa with the Xcode account (no API key):
   ```bash
   scripts/ios-adhoc.sh
   ```
   It should print one `✓ <bundle> (<bundle ID>): Ad Hoc profile '…'` line per target (app, widget), then
   `✓ installs on:` followed by your iPhone's UDID. If the UDID is missing, the phone isn't registered:
   register it and re-run.
4. Install and launch it:
   ```bash
   scripts/ios-install-device.sh build/export/LaCarte.ipa
   ```
   The first launch of an Ad Hoc build may ask you to trust the developer: on the iPhone, Settings →
   General → VPN & Device Management.
5. For CI: one-time setup steps 2 to 4 (the `prod` secret, an Admin-role key, the server URL variable), then run the workflow (Actions → iOS Ad Hoc).

Verified 2026-11-21: signed with the Xcode account, `ci/verify-ipa.sh` passed, installed and launched on
the iPhone. (Local Ad Hoc builds are version 0.0.0 unless `VERSION` is set.)

## Everyday

| I want to… | Run |
|---|---|
| release a version to TestFlight | `git tag vX.Y.Z <commit of main with green CI> && git push origin vX.Y.Z` (see "Releasing a version") |
| ship an Ad Hoc build to my phone | `gh workflow run adhoc.yml --ref main`, then `scripts/ios-install-device.sh` |
| build the .ipa locally | `scripts/ios-adhoc.sh` (Xcode account) |
| reproduce CI signing locally | `AC_API_KEY_PATH=…/AuthKey_<KEY_ID>.p8 ASC_KEY_ID=… ASC_ISSUER_ID=… scripts/ios-adhoc.sh` |
| install a local .ipa | `scripts/ios-install-device.sh build/export/LaCarte.ipa` |
| debug on device | open `ios/LaCarte.xcodeproj`, choose the iPhone, Run |
| upload a TestFlight build without a tag | `gh workflow run testflight.yml --ref main -f version=X.Y.Z`, or locally `VERSION=X.Y.Z scripts/ios-testflight.sh` |

Versioning: Ad Hoc builds are never uploaded: `0.0.<run>` in CI (build number: run number), `0.0.0` on the Mac
(`scripts/ios-adhoc.sh`). TestFlight builds take the version from the `vX.Y.Z` tag (tag push) or the required
`version` input (manual run); on the Mac, `VERSION`, else the latest `v*` tag. Nothing falls back to a default
version: without one, `ci/archive.sh` fails ("not X.Y.Z"). The build number is a UTC timestamp (`YYYYMMDDHHMM`);
override with `BUILD_NUMBER=…`.

## Releasing a version

```bash
git fetch origin && git tag v1.0.2 origin/main   # a commit of main whose CI run is green
git push origin v1.0.2                           # → testflight.yml: builds, uploads and distributes 1.0.2
```

The tag push runs `testflight.yml` only (`ci.yml` runs on branch pushes, `adhoc.yml` is manual). The workflow
checks the tag is `vX.Y.Z`, that the commit is on `main`, and that a CI run on `main` for that commit succeeded;
if CI is still running, wait for it, then re-run the failed job. A version that App Store Connect already
closed (released) is rejected at upload: bump the version. The `prod` environment allows `main` and `v*` tags.

## TestFlight

App record: "Alfred la Carte", bundle ID `fr.lacarte.app`, created by the user on 2026-11-29. The store
checklist (privacy, review, external testers) is `docs/release-app-store.md`.

```bash
git push origin v1.0.2                                        # CI: release from a tag (see "Releasing a version")
gh workflow run testflight.yml --ref main -f version=1.0.1    # CI: manual run, version required
AC_API_KEY_PATH=…/AuthKey_<KEY_ID>.p8 ASC_KEY_ID=<KEY_ID> scripts/ios-testflight.sh   # Mac: archive, export, verify, upload, groups
scripts/ios-testflight.sh --no-upload   # stop after verify: App Store-signed build/export/LaCarte.ipa
```

The workflow (`.github/workflows/testflight.yml`, Actions → iOS TestFlight) runs on `vX.Y.Z` tag pushes and by hand, on the `prod`
environment like `adhoc.yml`: same secret `AC_API_KEY_BASE64`, variables `ASC_KEY_ID`/`ASC_ISSUER_ID` and
`LA_CARTE_DEFAULT_API_URL`, same "Remove API key" `always()` step. It checks out the full history (`fetch-depth: 0`) to
check a tagged commit is on `main`, runs one upload at a time (`concurrency: testflight`), and uploads no
artifact (an App Store-signed .ipa doesn't install on the phone directly). No local simulator or Xcode needed.
Jobs: `gate` (ubuntu: version, UTC build number, tagged commit green on `main`) → `upload` (xcode-27, the steps
below) → `app-store` (`app-store-sync.yml`: syncs the pending App Store version with the build, its What's New,
the listing and freshly captured screenshots; `docs/release-app-store.md` "Pending version sync").

Same steps as Ad Hoc, with `EXPORT_METHOD=appstore`:
- `ci/archive.sh` unchanged (same archive for both).
- `ci/export-ipa.sh` uses `ios/Config/ExportOptions-AppStore.plist` (`method app-store-connect`,
  `manageAppVersionAndBuildNumber = NO` so the uploaded build number is the archive's). It exports the .ipa;
  with `UPLOAD=1` it runs the export again with `destination upload`: `xcodebuild -exportArchive` signs and sends
  it to App Store Connect with the same `auth_flags` (no altool, no extra secret).
- `ci/verify-ipa.sh` checks "iOS Team Store Provisioning Profile" on the app and the widget (no device list,
  `beta-reports-active`), plus the App Group, as for Ad Hoc.
- With `UPLOAD=1`, `ci/export-ipa.sh` uploads (see above).
- `ci/testflight-groups.sh` (needs the API key; the Mac script runs it when a key is given) waits until App Store
  Connect has processed the build (`VALID`, up to `WAIT_MINUTES=30`), then adds it to **every internal group**
  of the app that doesn't already get all builds (`POST /v1/betaGroups/<id>/relationships/builds`). It finds the app by bundle ID and the build by
  version and build number from `build/LaCarte.xcarchive` (or `VERSION`/`BUILD_NUMBER`). It signs a 10-minute
  ES256 JWT with `openssl` (no extra tool), never prints it, and logs only a group count: group names can be
  people's names and the CI logs are public.

Automatic signing creates the Store profiles on the first export; the key needs the **Admin** role (cloud
signing). Without a key, the Xcode account signs, as for Ad Hoc.

**Build numbers must go up** for a given version, or App Store Connect rejects the upload. Every upload uses
the UTC timestamp (`YYYYMMDDHHMM`), in CI and on the Mac, never `run_number`: CI Ad Hoc builds use the run
number (small), which is fine because they're never uploaded. The first upload (202611292314, 2026-11-29) used
Mac local time (UTC+1); UTC stamps passed it at 23:14 UTC that day. Two uploads in the same minute collide:
the workflow's concurrency group queues runs, so that only happens if the Mac uploads at the same minute.

`ITSAppUsesNonExemptEncryption = NO` is in both Info.plists, so builds don't stop at "Missing Compliance".
After the upload, App Store Connect processes the build (minutes). Internal testers (team members in an
internal group) get it in the TestFlight app once processing ends; external testers need TestFlight App Review
first.

Verified 2026-11-29 with the Admin key: `scripts/ios-testflight.sh` built 0.1.0 (202611292314), verify-ipa passed
on the Store profiles, the upload processed to `VALID` in about 2 minutes, internal state `IN_BETA_TESTING`,
external `READY_FOR_BETA_SUBMISSION`, no compliance question. The build expires after 90 days.

Internal groups: two. One has `hasAccessToAllBuilds` on and gets every build automatically; Apple rejects adding
a build to such a group (`422 Cannot add internal group to a build`), so `ci/testflight-groups.sh` skips those
and adds the build to the others, logging both counts (the script is idempotent: re-adding is fine). Without a
key (Mac, Xcode account), add it by hand: App Store Connect → TestFlight → group → Builds (+). Builds
202611292314 and 202611300504 are in both groups (checked through the API, `GET /v1/betaGroups/<id>/builds`).

CI uses the **Admin key** `NN43S395F6` since 2026-11-29 (`prod` secret `AC_API_KEY_BASE64` and variable
`ASC_KEY_ID`, also the default in `ci/_env.sh`). Verified with an Ad Hoc run on main: archive, export and
verify passed ([run 46317389696](https://github.com/me-env/la-carte/actions/runs/46317389696)), so the cloud
signing failure of 2026-11-21 is fixed. The TestFlight workflow was added 2026-11-30. Its first run
([46357141555](https://github.com/me-env/la-carte/actions/runs/46357141555)) uploaded 0.1.0 (202611300504) to
`VALID`, then failed on the 422 above (fixed since).

Uploads must be built with the iOS 27 SDK (Xcode 27), or App Store Connect sends ITMS-90725. All macOS workflows
run on GitHub's `xcode-27` image and use `setup-xcode` with `latest-stable` (Xcode 27.2 as of 2026-11, the same build
as the Mac; `docs/ci-cd.md` "Runner and Xcode"). `testflight.yml` fails before archiving if the SDK is older than
27. The deployment target stays **iOS 26.0**, so Xcode 26.x can still build the app. Keep the project
format at `objectVersion = 77` (Xcode 16 format) so Xcode 26 can open it. If Xcode 27 on the Mac bumps it
to 90 when saving the project, set it back.

## App Store Connect metadata

Set through the App Store Connect API with the Admin key on 2026-11-30 (version 1.0, renamed 1.0.0 the same day so it matches the build versions; English (U.S.)), from
`docs/marketing/app-store-listing.md` with `<PUBLIC>` replaced by the server's public URL: description,
keywords, promotional text, support and marketing URLs; subtitle and privacy policy URL; categories Education /
Productivity; age rating declaration (all None / No, 4+); price free (base territory USA) and available in all
175 territories plus new ones; App Review notes with "sign-in required" off; TestFlight beta description,
feedback email and "What to Test" on the existing build. Media from `marketing/build-app-store.py`
(`docs/marketing/app-store-media.md`): 5 screenshots in the `APP_IPHONE_67` set (Apple's 6.9" type, accepts
1320×2868) and the App Preview in `IPHONE_67`, poster frame `00:00:01:00`.

API notes: a new `appAvailabilities` (v2) needs one inline `territoryAvailabilities` per territory with local
ids like `${ta0}` (ids named after the territory, `${USA}`, are rejected); `betaAppReviewDetails` can't be
saved without the contact name, email and phone; "What to Test" is per build (`betaBuildLocalizations.whatsNew`),
set on each new upload by `ci/asc-sync.py` from `docs/release-notes.md` (since 2026-12-17). Not possible through the API: App Privacy (web UI only). A build attaches to the
App Store version only if its marketing version is the same (`1.0.0`).

Submission (2026-11-30): App Review contact and TestFlight beta review contact (name, email, phone; values only
in App Store Connect), beta `demoAccountRequired` false with the App Review notes, copyright (`2026 <owner name>`)
and build 202611300537 attached to version 1.0.0. Release type: `AFTER_APPROVAL` (automatic, the default). Submitting
uses `reviewSubmissions` (platform `IOS`) → `reviewSubmissionItems` (the `appStoreVersion`) → PATCH
`submitted: true`. Adding the item failed with `STATE_ERROR.APP_DATA_USAGES_REQUIRED` ("You must have published
answers to your app's data usages."): App Privacy must be **published** in the web UI first (saved isn't enough).
An empty review submission in `READY_FOR_REVIEW` is left open and gets reused on the next attempt.

## The API the phone talks to
The simulator reaches `127.0.0.1:8000` on the Mac, but a phone can't. Deploy the API with HTTPS
(`docs/deploy.md`; any Docker host behind an HTTPS reverse proxy works). Its URL is baked into the build (see
"The server URL"); the user signs in with Google or Apple (spec 030), no URL or token to type.
