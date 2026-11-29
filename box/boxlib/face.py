"""A tiny web server on the Pi that feeds the face on the screen (this computer only)."""
import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PAGE = Path(__file__).resolve().parent.parent / "face" / "index.html"


class Face:
    def __init__(self, port: int = 8765):
        self.state: dict = {"mode": "idle", "mood": "neutral", "heard": "", "reply": "", "speech": None,
                            "screen": None, "stats": None, "shop": "Munim", "calling": None, "online": True}
        self.changed = threading.Condition()
        self.version = 0
        self.listen_requested = threading.Event()
        self.server = ThreadingHTTPServer(("127.0.0.1", port), self._handler())
        self.server.daemon_threads = True
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def update(self, **values) -> None:
        with self.changed:
            if all(self.state.get(k) == v for k, v in values.items()):
                return
            self.state.update(values)
            self.version += 1
            self.changed.notify_all()

    def _handler(self):
        face = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def _local(self) -> bool:
                host = (self.headers.get("Host") or "").split(":")[0]
                return host in ("127.0.0.1", "localhost")

            def do_GET(self):
                if not self._local():
                    return self.send_error(403)
                if self.path == "/":
                    body = PAGE.read_bytes()
                    self.send_response(200)
                    self.send_header("Content-Type", "text/html; charset=utf-8")
                    self.send_header("Content-Length", str(len(body)))
                    self.send_header("Cache-Control", "no-store")
                    self.end_headers()
                    self.wfile.write(body)
                elif self.path == "/events":
                    self._stream()
                else:
                    self.send_error(404)

            def _stream(self):
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                seen = -1
                try:
                    while True:
                        with face.changed:
                            face.changed.wait_for(lambda: face.version != seen, timeout=10)
                            message = ": ping\n\n"
                            if face.version != seen:
                                seen = face.version
                                message = f"data: {json.dumps(face.state, ensure_ascii=False)}\n\n"
                        self.wfile.write(message.encode())
                        self.wfile.flush()
                except (BrokenPipeError, ConnectionError, OSError):
                    pass

            def do_POST(self):
                # The custom header stops other web pages from triggering the microphone.
                if not self._local() or self.path != "/listen" or self.headers.get("X-Munim") != "face":
                    return self.send_error(403)
                face.listen_requested.set()
                self.send_response(204)
                self.end_headers()

        return Handler
