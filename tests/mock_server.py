#!/usr/bin/env python3
"""A scripted stand-in for the Namefi API, for tests only.

Reads a plan from the file named by --plan, logs every request as JSONL to
--log, and writes the bound port to --port-file so the runner can point the
curl shim at it.

Plan shape:

    {"POST /v-next/dns/records/batch": [{"status": 200, "body": {...}},
                                        {"status": 429, "body": {...}}]}

Each entry is consumed in order; the last entry repeats. A request whose key is
missing gets 404 with a JSON body, which fails the script under test.
"""

import argparse
import json
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit


class State:
    def __init__(self, plan, log_path):
        self.lock = threading.Lock()
        self.plan = plan
        self.counts = {}
        self.log_path = log_path

    def next_response(self, key):
        with self.lock:
            entries = self.plan.get(key)
            if not entries:
                return 404, {"error": "no plan for %s" % key}
            index = self.counts.get(key, 0)
            self.counts[key] = index + 1
            entry = entries[min(index, len(entries) - 1)]
            return entry.get("status", 200), entry.get("body", {})

    def record(self, record):
        with self.lock:
            with open(self.log_path, "a", encoding="utf-8") as handle:
                handle.write(json.dumps(record) + "\n")


def make_handler(state):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def _handle(self):
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length) if length else b""
            url = urlsplit(self.path)
            key = "%s %s" % (self.command, url.path)
            state.record(
                {
                    "method": self.command,
                    "path": self.path,
                    "path_only": url.path,
                    "query": url.query,
                    "headers": {k.lower(): v for k, v in self.headers.items()},
                    "body": raw.decode("utf-8", "replace"),
                }
            )
            status, body = state.next_response(key)
            if (
                status == 200
                and raw
                and self.headers.get("Content-Type", "").startswith("application/json")
            ):
                try:
                    json.loads(raw)
                except ValueError:
                    # A real API rejects a malformed document; the mock must
                    # too, or a string-interpolated body would look fine here.
                    status, body = 400, {"error": "invalid json"}
            payload = json.dumps(body).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        do_GET = do_POST = do_PUT = do_DELETE = _handle

        def log_message(self, *args):
            pass

    return Handler


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--plan", required=True)
    parser.add_argument("--log", required=True)
    parser.add_argument("--port-file", required=True)
    args = parser.parse_args()

    with open(args.plan, encoding="utf-8") as handle:
        plan = json.load(handle)

    state = State(plan, args.log)
    server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(state))
    with open(args.port_file, "w", encoding="utf-8") as handle:
        handle.write(str(server.server_address[1]))
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
