"""The live AI censor. Reads tcpdump text on stdin and judges each connection.

With --block, a connection judged to be a tunnel is dropped at the firewall.
Every packet it reads and every verdict it makes is also streamed to the
inspector page at http://localhost:$INSPECTOR_PORT.
"""
import json
import os
import pickle
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from flows import FEATURE_NAMES, WINDOW, features, parse_line

MODEL = "/data/model.pkl"
CHAIN = "AI_CENSOR"
BLOCK_CONFIDENCE = 0.9   # below this the censor lets the connection live
ALLOWED = "web"
PAGE = Path(__file__).with_name("inspector.html")
TOP_FEATURES = 5
KEEPALIVE_SECONDS = 15   # how soon a closed page is noticed and its thread ends

# Everything the page has to draw, kept so a page that opens late or reloads
# can catch up. ponytail: grows for the life of the run, fine for a demo.
events = []
changed = threading.Condition()


def publish(event):
    with changed:
        events.append(event)
        changed.notify_all()


def serve(port, hello):
    class Inspector(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path == "/":
                body = PAGE.read_bytes()
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
            elif self.path == "/events":
                self.stream()
            else:
                self.send_error(404)

        def stream(self):
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            sent = 0
            try:
                self.send(hello)
                while True:
                    with changed:
                        changed.wait_for(lambda: len(events) > sent, KEEPALIVE_SECONDS)
                        new = events[sent:]
                    for event in new:
                        self.send(event)
                    if not new:
                        self.wfile.write(b": keepalive\n\n")
                    self.wfile.flush()
                    sent += len(new)
            except (BrokenPipeError, ConnectionResetError):
                pass  # the page was closed

        def send(self, event):
            self.wfile.write(f"data: {json.dumps(event)}\n\n".encode())

        def log_message(self, format, *args):  # noqa: A002, the base class's name
            pass  # the terminal is for verdicts

    server = ThreadingHTTPServer(("", port), Inspector)
    threading.Thread(target=server.serve_forever, daemon=True).start()


def block(client_ip, key):
    transport, _, remote, remote_port = key
    subprocess.run(
        ["iptables", "-A", CHAIN, "-s", client_ip, "-d", remote,
         "-p", transport, "--dport", remote_port, "-j", "DROP"],
        check=True,
    )


def main():
    client_ip = os.environ["CLIENT_HOME_IP"]
    blocking = "--block" in sys.argv
    with open(MODEL, "rb") as saved:
        model = pickle.load(saved)

    ranked = sorted(zip(FEATURE_NAMES, model.feature_importances_), key=lambda f: -f[1])
    serve(int(os.environ["INSPECTOR_PORT"]), {
        "type": "hello",
        "features": [[name, round(float(weight), 3)] for name, weight in ranked[:TOP_FEATURES]],
        "hosts": {os.environ["SERVER_IP"]: "my VPN server",
                  os.environ["SITE_IP"]: os.environ["ALLOWED_SITE"]},
    })

    flows, blocked = {}, set()
    for line in sys.stdin:
        parsed = parse_line(line, client_ip)
        if not parsed:
            continue
        key, size = parsed
        transport, _, remote, remote_port = key
        # The firewall drops the whole destination, so new connections to it
        # never get through and need no verdict.
        if (transport, remote, remote_port) in blocked:
            continue
        sizes = flows.setdefault(key, [])
        sizes.append(size)
        if len(sizes) > WINDOW:
            continue
        flow_id = "/".join(key)
        publish({"type": "packet", "id": flow_id, "to": f"{remote}:{remote_port}",
                 "transport": transport, "n": len(sizes), "size": size})
        # Judge each connection once, on its opening packets. That is where
        # protocols differ most; mid-stream, every bulk download looks alike.
        if len(sizes) != WINDOW:
            continue

        odds = model.predict_proba([features(sizes)])[0]
        confidence = max(odds)
        label = model.classes_[list(odds).index(confidence)]
        verdict = "allowed"
        if blocking and label != ALLOWED and confidence >= BLOCK_CONFIDENCE:
            block(client_ip, key)
            blocked.add((transport, remote, remote_port))
            verdict = "BLOCKED"
        publish({"type": "verdict", "id": flow_id, "label": label,
                 "odds": {kind: round(float(p), 3) for kind, p in zip(model.classes_, odds)},
                 "blocked": verdict == "BLOCKED"})
        print(f"connection to {remote}  looks like {label:<9}  "
              f"{confidence:.0%} sure  ->  {verdict}", flush=True)


if __name__ == "__main__":
    main()
