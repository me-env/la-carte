"""Local PostHog capture fixture for live QA runs (spec 036/037): an ASGI app that answers every
request 200 and records it (method, path, decompressed body) as one JSON line in --out.

    uv run --project api python qa/tools/posthog-capture.py --port N --out FILE

Point the API at it with LA_CARTE_POSTHOG_KEY=phc_test LA_CARTE_POSTHOG_HOST=http://127.0.0.1:N.
`GET /captured` returns every captured event (any dict with an "event" key found in a JSON body),
so a UI test can assert on them. OTLP log bodies (protobuf) are kept as latin-1 text (`raw`) so a
grep finds their strings. uvicorn, not http.server: the latter never accepted connections from the
agents' sandbox (036 QA report).
"""

import argparse
import gzip
import json
import threading
import zlib

import uvicorn

lock = threading.Lock()
captured: list[dict] = []


def decode(body: bytes, encoding: str) -> bytes:
    if encoding == "gzip" or body[:2] == b"\x1f\x8b":
        return gzip.decompress(body)
    if encoding == "deflate":
        return zlib.decompress(body)
    return body


def events_in(value) -> list[dict]:
    if isinstance(value, dict):
        if "event" in value and isinstance(value["event"], str):
            return [value]
        return [e for v in value.values() for e in events_in(v)]
    if isinstance(value, list):
        return [e for v in value for e in events_in(v)]
    return []


def make_app(out: str):
    async def app(scope, receive, send):
        if scope["type"] != "http":
            return
        body = b""
        while True:
            message = await receive()
            body += message.get("body", b"")
            if not message.get("more_body"):
                break
        headers = {k.decode().lower(): v.decode() for k, v in scope["headers"]}
        if scope["method"] == "GET" and scope["path"] == "/captured":
            with lock:
                payload = json.dumps([e for r in captured for e in r.get("events", [])]).encode()
        else:
            raw = decode(body, headers.get("content-encoding", ""))
            record = {"method": scope["method"], "path": scope["path"], "size": len(raw)}
            try:
                record["json"] = json.loads(raw)
                record["events"] = events_in(record["json"])
            except ValueError:
                record["raw"] = raw.decode("latin-1")
            with lock:
                captured.append(record)
                with open(out, "a") as f:
                    f.write(json.dumps(record) + "\n")
            payload = b'{"results":{}}'  # capture v1: an event absent from the map is accepted
        await send({"type": "http.response.start", "status": 200,
                    "headers": [(b"content-type", b"application/json")]})
        await send({"type": "http.response.body", "body": payload})

    return app


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    uvicorn.run(make_app(args.out), host="127.0.0.1", port=args.port, log_level="warning")
