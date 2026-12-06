"""Write <recording>.activities.tsv next to each exported screen recording (failed tests; every test with --record;
scripts/ios-ui-test.sh, --split).

    python3 -I scripts/_ui-activities.py <result.xcresult> <test-id> <timestamp> <file.mp4> [<test-id> <timestamp> <mp4> ...]

<test-id> and <timestamp> are the recording attachment's, from `xcresulttool export attachments`' manifest.json. One
`xcresulttool get test-results activities` call per test; the test run holding that attachment is used (a retried
test has several). TSV: a `# offset uncertainty` comment line, the header `video_s<TAB>activity`, then one row per
XCTest activity in order (tap, wait, attachment, the tests' own XCTContext activities), nested ones indented two
spaces per level; video_s = activity start - the recording attachment's timestamp, 3 decimals (negative = before the
recording started).

Offset: the attachment timestamp is taken as the video's t = 0. Measured on two recordings (2026-11, iOS 27
simulator, 11 taps whose effect is instant, e.g. rating -> next card): the first changed frame comes 0.11-0.14 s after
the tap's "Synthesize event" activity and 0.16-0.18 s before its end. So times are consistent within a recording
(±0.015 s), and the absolute offset is within that tap window, ±0.16 s (the comment line in every TSV). Eased
animations show their first visible frame later than an instant change.

Best effort: anything missing (activities, timestamps, the recording) is one warning line on stderr; never fails.
"""

import json
import os
import subprocess
import sys

UNCERTAINTY = ("# offset uncertainty ±0.16 s (video t=0 = the recording attachment's timestamp; measured: a tap's "
               "instant on-screen change lands 0.11-0.14 s after its 'Synthesize event' and 0.16-0.18 s before its end, "
               "11 taps in 2 runs)")


def warn(msg):
    print(f"⚠️  activities: {msg}", file=sys.stderr)


def flatten(activities, depth=0):
    for a in activities:
        yield a, depth
        yield from flatten(a.get("childActivities", []), depth + 1)


def pick_run(runs, ts):
    """The test run whose activities hold an attachment at this timestamp (retries make several runs)."""
    for run in runs:
        for a, _ in flatten(run.get("activities", [])):
            if any(abs(att.get("timestamp", -1) - ts) < 0.002 for att in a.get("attachments", [])):
                return run
    return runs[0] if len(runs) == 1 else None


def write(result, test_id, ts, mp4):
    name = os.path.basename(mp4)
    if not os.path.isfile(mp4):
        return warn(f"{name}: no recording, skipped")
    try:
        ts = float(ts)
    except ValueError:
        return warn(f"{name}: the recording has no timestamp, skipped")
    try:
        out = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", "activities", "--test-id", test_id,
                              "--path", result], capture_output=True, text=True, timeout=60)
        runs = json.loads(out.stdout).get("testRuns", []) if out.returncode == 0 else []
    except (subprocess.TimeoutExpired, ValueError) as e:
        return warn(f"{name}: activities unreadable ({type(e).__name__}), skipped")
    run = pick_run(runs, ts)
    if run is None:
        return warn(f"{name}: no test run holds this recording ({len(runs)} runs), skipped")
    rows, untimed = [], 0
    for a, depth in flatten(run.get("activities", [])):
        if "startTime" not in a:
            untimed += 1
            continue
        title = " ".join(str(a.get("title", "")).split())  # no tabs or newlines in a cell
        rows.append(f"{a['startTime'] - ts:.3f}\t{'  ' * depth}{title}")
    if not rows:
        return warn(f"{name}: no timed activities, skipped")
    tsv = os.path.splitext(mp4)[0] + ".activities.tsv"
    with open(tsv, "w") as f:
        f.write(UNCERTAINTY + "\nvideo_s\tactivity\n" + "\n".join(rows) + "\n")
    if untimed:
        warn(f"{name}: {untimed} activities without a start time left out")


def main():
    result, rest = sys.argv[1], sys.argv[2:]
    for i in range(0, len(rest) - 2, 3):
        try:
            write(result, *rest[i:i + 3])
        except Exception as e:  # best effort: never fail the run
            warn(f"{os.path.basename(rest[i + 2])}: {type(e).__name__}: {e}, skipped")


if __name__ == "__main__":
    main()
