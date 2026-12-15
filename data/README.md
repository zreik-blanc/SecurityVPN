# Recorded traffic

The traffic the AI censor was trained and tested on for the published
results in `benchmarks/results/ai-censor.md`. `scripts/ai.sh collect`
recorded it in the lab, and `scripts/ai.sh train` reads it.

| File | What the client did | Connections |
|---|---|---|
| `web.txt` | ordinary browsing | 137 |
| `wireguard.txt` | browsing through WireGuard | 100 |
| `ssh.txt` | browsing through the SSH proxy | 101 |

Each line is one packet as the censor's `tcpdump -tt -n -q -i any` printed
it: time, interface, direction, source and destination address and port, and
payload length. There is no payload, and the only addresses are the lab's
client, VPN server and web server, so the files hold no personal data.

`collect` overwrites these files. `git checkout data/` brings the published
recording back.
