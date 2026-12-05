"""The live AI censor. Reads tcpdump text on stdin and judges each connection.

With --block, a connection judged to be a tunnel is dropped at the firewall.
"""
import os
import pickle
import subprocess
import sys

from flows import WINDOW, features, parse_line

MODEL = "/data/model.pkl"
CHAIN = "AI_CENSOR"
BLOCK_CONFIDENCE = 0.9   # below this the censor lets the connection live
ALLOWED = "web"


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

    flows, blocked = {}, set()
    for line in sys.stdin:
        parsed = parse_line(line, client_ip)
        if not parsed:
            continue
        key, size = parsed
        if key in blocked:
            continue
        sizes = flows.setdefault(key, [])
        sizes.append(size)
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
            blocked.add(key)
            verdict = "BLOCKED"
        print(f"connection to {key[2]}  looks like {label:<9}  "
              f"{confidence:.0%} sure  ->  {verdict}", flush=True)


if __name__ == "__main__":
    main()
