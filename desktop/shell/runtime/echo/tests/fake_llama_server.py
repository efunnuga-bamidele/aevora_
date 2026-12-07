#!/usr/bin/env python3
"""A stand-in for llama-server: the same flags, /health, and an SSE /v1/chat/completions.

Behaviour is chosen by environment variables:
  FAKE_LLAMA_LOAD_SECONDS  /health answers 503 for this long (default 0.3)
  FAKE_LLAMA_MODE          normal | crash (exit 3 while "loading") | slow (one piece every
                           0.2 s, 200 pieces) | stubborn (ignores SIGTERM) | hang (slow, and keeps
                           generating for 30 s after the client hangs up, as a stuck server would)
  FAKE_LLAMA_ARGV          file to write the received argv to (JSON)
  FAKE_LLAMA_TPS           predicted_per_second to report in the final chunk's timings
  FAKE_LLAMA_REQUESTS      file each chat request body is appended to (JSON lines)
GET /slots reports is_processing while an answer is being generated.
"""
import argparse
import json
import os
import signal
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PIECES = ["Hello", ",", " Dele", "!", " 2 + 2", " = 4", "."]

parser = argparse.ArgumentParser()
parser.add_argument("-m", required=True)
parser.add_argument("--host", required=True)
parser.add_argument("--port", type=int, required=True)
parser.add_argument("--api-key-file", required=True)
parser.add_argument("-c")
parser.add_argument("-t")
parser.add_argument("--no-webui", action="store_true")
parser.add_argument("--offline", action="store_true")
parser.add_argument("--mmproj")
args = parser.parse_args()

mode = os.environ.get("FAKE_LLAMA_MODE", "normal")
if os.environ.get("FAKE_LLAMA_ARGV"):
    with open(os.environ["FAKE_LLAMA_ARGV"], "w") as f:
        json.dump(sys.argv[1:], f)
if mode == "crash":
    time.sleep(0.2)
    sys.exit(3)
if mode == "stubborn":
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
with open(args.api_key_file) as f:
    KEY = f.read().strip()
BUSY = [0]
READY_AT = time.monotonic() + float(os.environ.get("FAKE_LLAMA_LOAD_SECONDS", "0.3"))


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def _send(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/slots":
            if self.headers.get("Authorization") != f"Bearer {KEY}":
                return self._send(401, {"error": {"message": "Invalid API Key"}})
            return self._send(200, [{"id": 0, "is_processing": BUSY[0] > 0}])
        if self.path != "/health":
            return self._send(404, {"error": {"message": "not found"}})
        if time.monotonic() < READY_AT:
            return self._send(503, {"error": {"message": "Loading model"}})
        self._send(200, {"status": "ok"})

    def do_POST(self):
        if self.headers.get("Authorization") != f"Bearer {KEY}":
            return self._send(401, {"error": {"message": "Invalid API Key"}})
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert request["stream"] is True
        if os.environ.get("FAKE_LLAMA_REQUESTS"):
            with open(os.environ["FAKE_LLAMA_REQUESTS"], "a") as f:
                f.write(json.dumps(request) + "\n")
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Transfer-Encoding", "chunked")
        self.end_headers()

        def event(obj):
            data = f"data: {json.dumps(obj)}\n\n" if obj != "[DONE]" else "data: [DONE]\n\n"
            raw = data.encode()
            self.wfile.write(b"%x\r\n%s\r\n" % (len(raw), raw))
            self.wfile.flush()

        pieces = PIECES if mode not in ("slow", "hang") else ["word "] * 200
        limit = request.get("max_tokens") or len(pieces)
        BUSY[0] += 1
        try:
            event({"choices": [{"index": 0, "delta": {"role": "assistant", "content": None}}]})
            for piece in pieces[:limit]:
                event({"choices": [{"index": 0, "delta": {"content": piece}}]})
                time.sleep(0.2 if mode in ("slow", "hang") else 0.005)
            final = {"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            if os.environ.get("FAKE_LLAMA_TPS"):
                final["timings"] = {"predicted_per_second": float(os.environ["FAKE_LLAMA_TPS"])}
            event(final)
            event("[DONE]")
            self.wfile.write(b"0\r\n\r\n")
        except (BrokenPipeError, ConnectionResetError):
            if mode == "hang":
                time.sleep(30)
        finally:
            BUSY[0] -= 1


ThreadingHTTPServer((args.host, args.port), Handler).serve_forever()
