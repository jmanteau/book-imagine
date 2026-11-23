#!/usr/bin/env python3
"""Mock mlx-serve server for the book-imagine plugin (stdlib only)."""

import argparse
import base64
import json
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MOSS_ID = "MOSS-Image-SFT-bf16"
PNG_B64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg=="

CHAT_CONTENT = {
    "scene": "A mock scene",
    "image_prompt": "A quiet library at dusk",
    "present": [],
    "bible_updates": {"characters": {}, "places": {}},
}


class State:
    def __init__(self):
        self.moss_loaded = False
        self.lock = threading.Lock()


def make_handler(state, delay, fail):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            pass

        def _reply(self, code, obj):
            body = json.dumps(obj).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.path == "/health":
                self._reply(200, {"status": "ok"})
            elif self.path == "/v1/models":
                if fail == "models":
                    self._reply(500, {"error": "mock models failure"})
                    return
                data = [
                    {"id": MOSS_ID, "loaded": state.moss_loaded},
                    {"id": "qwen", "loaded": True},
                ]
                self._reply(200, {"object": "list", "data": data})
            else:
                self._reply(404, {"error": "not found"})

        def do_POST(self):
            length = int(self.headers.get("Content-Length", 0))
            self.rfile.read(length)
            if self.path == "/v1/load-model":
                with state.lock:
                    state.moss_loaded = True
                self._reply(200, {"ok": True})
            elif self.path == "/v1/chat/completions":
                if fail == "chat":
                    self._reply(500, {"error": "mock chat failure"})
                    return
                self._reply(200, {"choices": [{"message": {"content": json.dumps(CHAT_CONTENT)}}]})
            elif self.path == "/v1/images/generations":
                if fail == "image":
                    self._reply(500, {"error": "mock image failure"})
                    return
                if delay > 0:
                    time.sleep(delay)
                self._reply(200, {"created": int(time.time()), "data": [{"b64_json": PNG_B64}]})
            else:
                self._reply(404, {"error": "not found"})

    return Handler


def serve(port, delay, fail):
    state = State()
    httpd = ThreadingHTTPServer(("127.0.0.1", port), make_handler(state, delay, fail))
    httpd.serve_forever()
    return httpd


def http_json(url, data=None):
    body = None
    if data is not None:
        body = json.dumps(data).encode("utf-8")
    req = urllib.request.Request(url, data=body, method="POST" if data is not None else "GET")
    with urllib.request.urlopen(req) as resp:
        return json.loads(resp.read().decode("utf-8"))


def selftest(port):
    httpd = ThreadingHTTPServer(("127.0.0.1", port), make_handler(State(), 0, "none"))
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    base = "http://127.0.0.1:%d" % port
    try:
        assert http_json(base + "/health") == {"status": "ok"}
        models = http_json(base + "/v1/models")
        moss = [m for m in models["data"] if m["id"] == MOSS_ID][0]
        assert moss["loaded"] is False
        assert http_json(base + "/v1/load-model", {}) == {"ok": True}
        models = http_json(base + "/v1/models")
        moss = [m for m in models["data"] if m["id"] == MOSS_ID][0]
        assert moss["loaded"] is True
        chat = http_json(base + "/v1/chat/completions", {"messages": []})
        content = json.loads(chat["choices"][0]["message"]["content"])
        assert content["scene"] == "A mock scene"
        img = http_json(base + "/v1/images/generations", {"prompt": "x"})
        png = base64.b64decode(img["data"][0]["b64_json"])
        assert png.startswith(b"\x89PNG")
    finally:
        httpd.shutdown()
        httpd.server_close()
    print("selftest ok")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=11299)
    parser.add_argument("--delay", type=float, default=0)
    parser.add_argument("--fail", choices=["none", "chat", "image", "models"], default="none")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        try:
            selftest(args.port)
        except Exception as exc:
            print("selftest failed: %r" % (exc,))
            raise SystemExit(1)
        raise SystemExit(0)
    serve(args.port, args.delay, args.fail)


if __name__ == "__main__":
    main()
