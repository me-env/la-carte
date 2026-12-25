# /// script
# requires-python = ">=3.13"
# dependencies = ["pyjwt[crypto]"]
# ///
"""Sync the pending App Store version with a TestFlight build (docs/release-app-store.md "Pending version sync").

    uv run ci/asc-sync.py --version 1.0.11 [--build 202612171200] [--media DIR] [--dry-run]

After each TestFlight upload, the App Store version waiting for submission (PREPARE_FOR_SUBMISSION or another
editable state; created if there is none) gets:
  1. versionString = --version, and the build attached once App Store Connect has processed it
     (--build, else the newest build of that version);
  2. What's New = the listing's What's New block when it says "Version X.Y.Z" for this version (marketing's
     text), else the docs/release-notes.md bullets added since the live App Store version's tag;
     TestFlight "What to Test" on the build = the bullets added since the previous v* tag;
  3. description, promotional text, keywords and subtitle from docs/marketing/app-store-listing.md;
  4. with --media DIR (marketing/build-app-store.py's out_dir): the 6.9" screenshot set becomes exactly
     DIR/manifest.json's list, in order, and the App Preview its preview (if any), unless the MD5s already match.
It never submits for review and never touches pricing, privacy, age rating, URLs or the account.
A version already submitted (waiting for review, in review, pending release) is left alone.

Idempotent: every field is compared first and only changes are written. --dry-run reads App Store Connect and
prints what it would change, writing nothing.

Key: AC_API_KEY_PATH (a .p8 file) or AC_API_KEY_BASE64 (CI secret, decoded in memory, never written). Key ID and
issuer: ASC_KEY_ID / ASC_ISSUER_ID, else the defaults in ci/_env.sh. Nothing secret is printed (no token, key,
key ID, issuer, upload URL or the app's URLs).
"""

import argparse
import base64
import hashlib
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import jwt

ROOT = Path(__file__).resolve().parent.parent
API = "https://api.appstoreconnect.apple.com"
LISTING = ROOT / "docs/marketing/app-store-listing.md"
NOTES = "docs/release-notes.md"
SCREENSHOT_TYPE = "APP_IPHONE_67"  # 6.9" (1320 x 2868); smaller iPhones are scaled from it
PREVIEW_TYPE = "IPHONE_67"
POSTER = "00:00:00:09"  # default poster frame (0.3 s); the manifest's poster_frame wins
# appVersionState values in which the version's metadata and build can still change.
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
LIVE = "READY_FOR_DISTRIBUTION"
FALLBACK_NOTES = "- Bug fixes and improvements."

DRY = False
CHANGES: list[str] = []


def log(msg: str) -> None:
    print(msg, flush=True)


def warn(msg: str) -> None:
    print(f"::warning::{msg}" if os.environ.get("CI") else f"warning: {msg}", flush=True)


def fail(msg: str) -> None:
    print(f"::error::{msg}" if os.environ.get("CI") else f"error: {msg}", file=sys.stderr, flush=True)
    sys.exit(1)


# --- App Store Connect API -------------------------------------------------------------------------------------

def _env_default(name: str) -> str:
    m = re.search(rf'{name}="\$\{{{name}:-([^}}]+)\}}"', (ROOT / "ci/_env.sh").read_text())
    return m[1] if m else ""


def _key() -> str:
    if path := os.environ.get("AC_API_KEY_PATH"):
        return Path(path).read_text()
    if b64 := os.environ.get("AC_API_KEY_BASE64"):
        return base64.b64decode(b64).decode()
    fail("set AC_API_KEY_PATH (a .p8 file) or AC_API_KEY_BASE64")


KEY = None
TOKEN = ("", 0)


def token() -> str:
    global KEY, TOKEN
    if TOKEN[1] - time.time() > 120:
        return TOKEN[0]
    KEY = KEY or _key()
    kid = os.environ.get("ASC_KEY_ID") or _env_default("ASC_KEY_ID")
    iss = os.environ.get("ASC_ISSUER_ID") or _env_default("ASC_ISSUER_ID")
    now = int(time.time())
    tok = jwt.encode({"iss": iss, "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"}, KEY,
                     algorithm="ES256", headers={"kid": kid, "typ": "JWT"})
    TOKEN = (tok, now + 1200)
    return tok


def call(method: str, path: str, body: dict | None = None, allow: tuple[int, ...] = ()) -> dict | None:
    """allow: HTTP codes that return None instead of failing the run."""
    req = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": f"Bearer {token()}", "Content-Type": "application/json"})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                data = r.read()
                return json.loads(data) if data else {}
        except urllib.error.HTTPError as e:
            if e.code in allow:
                return None
            if e.code in (429, 500, 502, 503, 504) and attempt < 2:
                time.sleep(5 * (attempt + 1))
                continue
            try:
                detail = "; ".join(x.get("detail") or x.get("title", "") for x in json.loads(e.read())["errors"])
            except Exception:
                detail = ""
            fail(f"{method} {path.split('?')[0]}: HTTP {e.code} {detail}")
        except urllib.error.URLError as e:
            if attempt < 2:
                time.sleep(5)
                continue
            fail(f"{method} {path.split('?')[0]}: {e.reason}")
    return {}


def get(path: str) -> dict:
    return call("GET", path)


def write(what: str, method: str, path: str, body: dict | None = None) -> dict | None:
    """A change: logged, and only sent without --dry-run (then returns None)."""
    CHANGES.append(what)
    log(f"{'would ' if DRY else ''}{what}")
    return None if DRY else call(method, path, body)


# --- Inputs from the repo --------------------------------------------------------------------------------------

def listing() -> dict[str, str]:
    """The fields synced from the listing doc: the first ``` block under each heading."""
    text = LISTING.read_text()
    out = {}
    for field, heading in [("subtitle", "Subtitle"), ("promotionalText", "Promotional text"),
                           ("description", "Description"), ("keywords", "Keywords")]:
        m = re.search(rf"^## {heading}\b.*?\n```\n(.*?)\n```", text, re.M | re.S)
        if not m:
            fail(f"{LISTING.relative_to(ROOT)}: no ``` block under '## {heading}'")
        value = m[1].strip()
        if "<PUBLIC>" in value:
            fail(f"{LISTING.relative_to(ROOT)} '{heading}' contains <PUBLIC>: write the text without a URL")
        out[field] = value
    return out


def listing_whats_new(version: str) -> str | None:
    """The listing's What's New block when marketing wrote it for this version ("Version X.Y.Z." under the heading)."""
    m = re.search(r"^## What's New\b.*?\n(.*?)\n```\n(.*?)\n```", LISTING.read_text(), re.M | re.S)
    if m and re.search(rf"\bVersion {re.escape(version)}\b", m[1]):
        return m[2].strip()[:4000]
    return None


def semver(v: str) -> tuple[int, ...]:
    return tuple(int(x) for x in v.split("."))


def git(*args: str) -> str:
    return subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, text=True).stdout


def bullets_at(ref: str | None) -> list[str]:
    """The release-notes bullets at a git ref (None: the working tree). A missing file has none."""
    text = (ROOT / NOTES).read_text() if ref is None else git("show", f"{ref}:{NOTES}")
    changes = text.split("\n## Changes\n", 1)[1] if "\n## Changes\n" in text else ""
    return [line.rstrip() for line in changes.splitlines() if line.startswith("- ")]


def notes_since(base: str | None, ref: str | None) -> str:
    """Bullets present at ref but not at base (the tag of an earlier version), in file order."""
    old = set(bullets_at(base)) if base else set()
    # A tag older than this file (the first synced versions): the working tree's bullets.
    new = [b for b in (bullets_at(ref) or bullets_at(None)) if b not in old]
    text = "\n".join(new)
    return text[:4000] if new else FALLBACK_NOTES


def tag_ref(version: str) -> str | None:
    tag = f"v{version}"
    return tag if git("tag", "-l", tag).strip() else None


def previous_tag(version: str) -> str | None:
    """The highest vX.Y.Z tag below version."""
    tags = [t for t in git("tag", "-l", "v*.*.*").split() if re.fullmatch(r"v\d+\.\d+\.\d+", t)]
    lower = [t for t in tags if semver(t[1:]) < semver(version)]
    return max(lower, key=lambda t: semver(t[1:])) if lower else None


# --- Steps -----------------------------------------------------------------------------------------------------

def find_app() -> dict:
    xc = (ROOT / "ios/Config/Signing.xcconfig").read_text()
    prefix = re.search(r"^\s*LA_CARTE_BUNDLE_ID_PREFIX\s*=\s*(\S+)", xc, re.M)[1]
    bundle = f"{prefix}.app"
    apps = [a for a in get(f"/v1/apps?filter[bundleId]={bundle}&fields[apps]=bundleId,primaryLocale")["data"]
            if a["attributes"]["bundleId"] == bundle]
    if not apps:
        fail(f"no App Store Connect app for {bundle}")
    return apps[0]


def versions(app_id: str) -> list[dict]:
    return get(f"/v1/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=50"
               "&fields[appStoreVersions]=versionString,appVersionState,build&include=build")["data"]


def find_build(app_id: str, version: str, number: str | None, wait_min: int) -> dict | None:
    q = f"/v1/builds?filter[app]={app_id}&filter[preReleaseVersion.version]={version}&sort=-uploadedDate&limit=1" \
        "&fields[builds]=version,processingState"
    if number:
        q += f"&filter[version]={number}"
    deadline = time.time() + wait_min * 60
    while True:
        data = get(q)["data"]
        state = data[0]["attributes"]["processingState"] if data else "not listed yet"
        if state == "VALID":
            return data[0]
        if state in ("FAILED", "INVALID"):
            fail(f"build {number or '(newest)'} of {version} is {state}")
        if time.time() >= deadline:
            log(f"! build {number or '(newest)'} of {version} not processed after {wait_min} min ({state})")
            return None
        log(f"  waiting for build processing ({state})")
        time.sleep(30)


def sync_version(app_id: str, version: str, vs: list[dict]) -> dict | None:
    """The editable version, renamed to `version` or created. None: a submitted version blocks it."""
    pending = [v for v in vs if v["attributes"]["appVersionState"] in EDITABLE]
    others = [v for v in vs if v["attributes"]["appVersionState"] not in EDITABLE | {LIVE}
              and v["attributes"]["appVersionState"] != "REPLACED_WITH_NEW_VERSION"]
    if others:
        o = others[0]["attributes"]
        log(f"! version {o['versionString']} is {o['appVersionState']}: the App Store side is left alone "
            "(it was submitted; sync again once it is released or rejected)")
        return None
    if not pending:
        write(f"create App Store version {version}", "POST", "/v1/appStoreVersions", {"data": {
            "type": "appStoreVersions", "attributes": {"platform": "IOS", "versionString": version},
            "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})
        return None if DRY else next(v for v in versions(app_id) if v["attributes"]["versionString"] == version)
    v = pending[0]
    current = v["attributes"]["versionString"]
    if semver(current) > semver(version):
        log(f"! the pending version is {current}, newer than {version}: left alone")
        return None
    if current != version:
        write(f"version {current} → {version}", "PATCH", f"/v1/appStoreVersions/{v['id']}", {"data": {
            "type": "appStoreVersions", "id": v["id"], "attributes": {"versionString": version}}})
    return v


def attach_build(v: dict, build: dict) -> None:
    current = (v.get("relationships", {}).get("build", {}).get("data") or {}).get("id")
    if current == build["id"]:
        log(f"= build {build['attributes']['version']} already attached")
        return
    write(f"attach build {build['attributes']['version']}", "PATCH",
          f"/v1/appStoreVersions/{v['id']}/relationships/build", {"data": {"type": "builds", "id": build["id"]}})


def sync_localization(v: dict, locale: str, fields: dict[str, str]) -> dict | None:
    locs = get(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]
    loc = next((x for x in locs if x["attributes"]["locale"] == locale), None)
    if not loc:
        fail(f"version {v['attributes']['versionString']} has no {locale} localization")
    changed = {k: val for k, val in fields.items() if (loc["attributes"].get(k) or "").strip() != val}
    for k in fields:
        log(f"{'~' if k in changed else '='} {k}")
    if changed:
        write(f"update {', '.join(changed)}", "PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}",
              {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": changed}})
    return loc


def sync_subtitle(app_id: str, locale: str, subtitle: str) -> None:
    infos = get(f"/v1/apps/{app_id}/appInfos?fields[appInfos]=appStoreState,state")["data"]
    editable = [i for i in infos if (i["attributes"].get("state") or i["attributes"].get("appStoreState"))
                not in ("READY_FOR_DISTRIBUTION", "READY_FOR_SALE", "REPLACED_WITH_NEW_INFO")]
    if not editable:
        log("! no editable app info: subtitle left alone")
        return
    locs = get(f"/v1/appInfos/{editable[0]['id']}/appInfoLocalizations")["data"]
    loc = next((x for x in locs if x["attributes"]["locale"] == locale), None)
    if loc and (loc["attributes"].get("subtitle") or "") != subtitle:
        write("update subtitle", "PATCH", f"/v1/appInfoLocalizations/{loc['id']}", {"data": {
            "type": "appInfoLocalizations", "id": loc["id"], "attributes": {"subtitle": subtitle}}})
    else:
        log("= subtitle")


def md5(p: Path) -> str:
    return hashlib.md5(p.read_bytes()).hexdigest()


def upload(kind: str, set_rel: str, set_id: str, f: Path, extra: dict | None = None) -> str:
    """Reserve, upload the parts, commit. Returns the asset id."""
    data = f.read_bytes()
    attrs = {"fileName": f.name, "fileSize": len(data)} | (extra or {})
    res = call("POST", f"/v1/{kind}", {"data": {"type": kind, "attributes": attrs, "relationships": {
        set_rel: {"data": {"type": f"{set_rel}s", "id": set_id}}}}})["data"]
    for op in res["attributes"]["uploadOperations"]:
        part = data[op["offset"]:op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=part, method=op["method"],
                                     headers={h["name"]: h["value"] for h in op["requestHeaders"]})
        try:
            urllib.request.urlopen(req, timeout=300).read()
        except urllib.error.HTTPError as e:
            fail(f"upload of {f.name}: HTTP {e.code}")
    commit = {"uploaded": True, "sourceFileChecksum": md5(f)}
    call("PATCH", f"/v1/{kind}/{res['id']}", {"data": {"type": kind, "id": res["id"], "attributes": commit}})
    return res["id"]


def set_poster(ids: list[str], poster: str, minutes: int = 5) -> None:
    """App Store Connect keeps its own poster frame (5 s) until a preview is processed: set ours after. It answers
    409 "Asset Not in Complete state" while the preview image is still being made: retry, then leave it to the next
    run (same files: it only sets the poster, no re-upload)."""
    deadline = time.time() + minutes * 60
    for i in ids:
        delay = 15
        while call("PATCH", f"/v1/appPreviews/{i}", {"data": {"type": "appPreviews", "id": i, "attributes": {
                "previewFrameTimeCode": poster}}}, allow=(409,)) is None:
            if time.time() >= deadline:
                warn(f"App Preview poster frame not set: still processing after {minutes} min (the next run sets it)")
                return
            time.sleep(delay)
            delay = min(delay * 2, 60)


def wait_delivered(kind: str, ids: list[str], minutes: int) -> bool:
    # A preview's assetDeliveryState is COMPLETE once the upload is received; videoDeliveryState once it's processed.
    field = "videoDeliveryState" if kind == "appPreviews" else "assetDeliveryState"
    deadline = time.time() + minutes * 60
    pending = set(ids)
    while pending:
        for i in list(pending):
            st = get(f"/v1/{kind}/{i}?fields[{kind}]={field},fileName")["data"]["attributes"]
            state = (st.get(field) or {}).get("state")  # none yet: still pending
            if state == "COMPLETE":
                pending.discard(i)
            elif state == "FAILED":
                errs = "; ".join(e.get("description", "") for e in st[field].get("errors") or [])
                fail(f"{st['fileName']}: App Store Connect rejected it ({errs})")
        if pending and time.time() >= deadline:
            log(f"! {len(pending)} {kind} still processing after {minutes} min (they finish on Apple's side)")
            return False
        if pending:
            time.sleep(15)
    return True


def timecode(poster: str) -> str:
    """The manifest's "HH:MM:SS.ss" → App Store Connect's "HH:MM:SS:FF" (frames at 30 fps)."""
    h, m, sec = poster.split(":")
    whole, _, frac = sec.partition(".")
    return f"{int(h):02d}:{int(m):02d}:{int(whole):02d}:{round(float('0.' + (frac or '0')) * 30):02d}"


def sync_media(loc: dict, media: Path) -> tuple[int, bool]:
    """The 6.9" screenshot set becomes exactly the manifest's list, in order; the App Preview too when the manifest
    has one (none: the current one stays). Nothing is uploaded when the MD5s already match. Returns (screenshots,
    preview)."""
    mf = json.loads((media / "manifest.json").read_text()) if (media / "manifest.json").is_file() else None
    if not mf:
        fail(f"{media}: no manifest.json (marketing/build-app-store.py's output, docs/marketing/app-store-media.md)")
    shots = [media / f for f in mf["screenshots"].get(SCREENSHOT_TYPE, [])]
    previews = mf.get("previews", {}).get(SCREENSHOT_TYPE, [])
    preview = [media / x["file"] for x in previews]
    poster = timecode(previews[0].get("poster_frame", "00:00:00.30")) if previews else POSTER
    if not shots or not 1 <= len(shots) <= 10:
        fail(f"{media}/manifest.json: {len(shots)} {SCREENSHOT_TYPE} screenshots (App Store Connect takes 1 to 10)")
    if missing := [f.name for f in shots + preview if not f.is_file()]:
        fail(f"{media}: listed in manifest.json but missing: {', '.join(missing)}")

    for kind, set_kind, type_attr, type_value, files in [
        ("appScreenshots", "appScreenshotSet", "screenshotDisplayType", SCREENSHOT_TYPE, shots),
        ("appPreviews", "appPreviewSet", "previewType", PREVIEW_TYPE, preview),
    ]:
        sets = get(f"/v1/appStoreVersionLocalizations/{loc['id']}/{set_kind}s?filter[{type_attr}]={type_value}"
                   f"&include={kind}&limit[{kind}]=10")
        s = sets["data"][0] if sets["data"] else None
        existing = [x for x in sets.get("included", []) if x["type"] == kind]
        if s:  # included isn't ordered: the set's relationship is
            order = [r["id"] for r in s["relationships"][kind]["data"]]
            existing.sort(key=lambda x: order.index(x["id"]))
        if not files:
            log(f"= {type_value}: no {kind} in the manifest, current ones kept ({len(existing)})")
            continue
        if [x["attributes"]["sourceFileChecksum"] for x in existing] == [md5(f) for f in files] and all(
                x["attributes"]["assetDeliveryState"]["state"] == "COMPLETE" for x in existing):
            off = [x["id"] for x in existing if x["attributes"].get("previewFrameTimeCode", poster) != poster]
            if off:  # same files, only the poster frame differs (e.g. the upload run timed out before setting it)
                CHANGES.append(f"{type_value} poster frame")
                log(f"{'would ' if DRY else ''}set {type_value} poster frame to {poster}")
                if not DRY:
                    set_poster(off, poster)
            else:
                log(f"= {type_value}: {len(files)} {kind} unchanged")
            continue
        names = ", ".join(f.name for f in files)
        CHANGES.append(f"replace {type_value}")
        log(f"{'would ' if DRY else ''}replace {type_value} {kind}: {len(existing)} → {len(files)} ({names})")
        if DRY:
            continue
        if not s:
            s = call("POST", f"/v1/{set_kind}s", {"data": {"type": f"{set_kind}s", "attributes": {
                type_attr: type_value}, "relationships": {"appStoreVersionLocalization": {"data": {
                    "type": "appStoreVersionLocalizations", "id": loc["id"]}}}}})["data"]
        for x in existing:  # a set holds at most 10: free it first (a failed run is fixed by the next one)
            call("DELETE", f"/v1/{kind}/{x['id']}")
        extra = {"mimeType": "video/mp4"} if kind == "appPreviews" else None
        ids = [upload(kind, set_kind, s["id"], f, extra) for f in files]
        call("PATCH", f"/v1/{set_kind}s/{s['id']}/relationships/{kind}",
             {"data": [{"type": kind, "id": i} for i in ids]})
        if wait_delivered(kind, ids, 20 if kind == "appPreviews" else 10) and kind == "appPreviews":
            set_poster(ids, poster)  # not delivered yet: the next run sets it
        log(f"✓ {type_value}: {len(ids)} {kind} uploaded")
    return len(shots), bool(preview)


def sync_what_to_test(build: dict, locale: str, text: str) -> None:
    locs = get(f"/v1/builds/{build['id']}/betaBuildLocalizations")["data"]
    loc = next((x for x in locs if x["attributes"]["locale"] == locale), None)
    if loc and (loc["attributes"].get("whatsNew") or "").strip() == text:
        log("= What to Test")
    elif loc:
        write("update What to Test", "PATCH", f"/v1/betaBuildLocalizations/{loc['id']}", {"data": {
            "type": "betaBuildLocalizations", "id": loc["id"], "attributes": {"whatsNew": text}}})
    else:
        write("set What to Test", "POST", "/v1/betaBuildLocalizations", {"data": {
            "type": "betaBuildLocalizations", "attributes": {"locale": locale, "whatsNew": text},
            "relationships": {"build": {"data": {"type": "builds", "id": build["id"]}}}}})


def main() -> None:
    global DRY
    p = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    p.add_argument("--version", required=True, help="X.Y.Z, the TestFlight build's marketing version")
    p.add_argument("--build", help="build number (CFBundleVersion); default: the newest of --version")
    p.add_argument("--media", type=Path, help="marketing/build-app-store.py out_dir; default: media left alone")
    p.add_argument("--wait", type=int, default=30, help="minutes to wait for build processing (default 30)")
    p.add_argument("--dry-run", action="store_true", help="read only: print what would change")
    a = p.parse_args()
    DRY = a.dry_run
    version = a.version.removeprefix("v")
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        fail(f"version '{a.version}' is not X.Y.Z")
    if a.media and not a.media.is_dir():
        fail(f"--media {a.media}: not a directory")

    fields = listing()
    app = find_app()
    locale = app["attributes"]["primaryLocale"]
    vs = versions(app["id"])
    live = max((v["attributes"]["versionString"] for v in vs if v["attributes"]["appVersionState"] == LIVE),
               key=semver, default=None)
    # Notes: the tag being released (or the working tree for a version not tagged yet).
    ref = tag_ref(version)
    whats_new = listing_whats_new(version) or notes_since(tag_ref(live) if live else None, ref)
    what_to_test = "Thanks for testing! New in this build:\n\n" + notes_since(previous_tag(version), ref) + \
        "\n\nAnything confusing, slow or broken? Send feedback from TestFlight (take a screenshot) and say what " \
        "you expected."
    log(f"==> {'DRY RUN: ' if DRY else ''}App Store version {version} (live: {live or 'none'}; notes from "
        f"{ref or 'the working tree'})")

    build = find_build(app["id"], version, a.build, 0 if DRY else a.wait)
    if build:
        sync_what_to_test(build, locale, what_to_test)
    v = sync_version(app["id"], version, vs)
    shots = preview = None
    if v is not None:
        if build:
            attach_build(v, build)
        loc = sync_localization(v, locale, {k: fields[k] for k in ("description", "promotionalText", "keywords")}
                                | ({"whatsNew": whats_new} if live else {}))
        sync_subtitle(app["id"], locale, fields["subtitle"])
        if a.media:
            shots, preview = sync_media(loc, a.media)

    log("")
    log(f"Summary{' (dry run, nothing written)' if DRY else ''}: version {version}, "
        f"build {build['attributes']['version'] if build else 'not processed yet'}, "
        f"screenshots {shots if shots is not None else 'unchanged'}, "
        f"App Preview {'from the set' if preview else 'unchanged'}, {len(CHANGES)} change(s)")
    log("What's New:\n" + (whats_new if live else "(first version: none)"))
    if not build:
        fail(f"no processed build of {version}: run again once it is VALID")


if __name__ == "__main__":
    main()
