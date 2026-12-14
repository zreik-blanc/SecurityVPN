# Architecture

![The client's only path to the Internet runs through the censor](architecture.svg)

Four containers on two Docker bridge networks, defined in
`docker/compose.yaml`. Every address and port is in `docker/.env`.

| Container | Address | Stands for | Code |
|---|---|---|---|
| client | 10.77.1.10 | the user's laptop at home | `src/client.sh` |
| censor | 10.77.1.2 and 10.77.2.2 | the ISP | `src/censor.sh`, `src/ai/` |
| server | 10.77.2.20 | the user's VPN server abroad | `src/server.sh` |
| site | 10.77.2.30 | a web server hosting both sites | `src/site.conf`, `src/site-init.sh` |

The client's default route points at the censor, which forwards its traffic
to the Internet network with address translation. Both site names,
`allowed.test` and `blocked.test`, resolve to the same address, as on a
shared content delivery network, so the censor has to read the name to block
one of them.

## What the censor does

- **Name rule.** An iptables string match resets any forwarded TCP connection
  whose packets contain `blocked.test`. The name is in plaintext in an HTTP
  `Host` header and in the server name (SNI) of a TLS handshake.
- **Port rule.** In step 5 of the demo, `tests/demo.sh` adds a rule that drops
  UDP port 51820, WireGuard's port.
- **AI censor.** A third chain, `AI_CENSOR`, is filled while
  `scripts/ai.sh demo` or `watch` runs.

What each way of reaching `blocked.test` looks like to the censor:

| Way | What the censor sees | Name rule | Port rule | AI censor |
|---|---|---|---|---|
| Direct | the site name in plaintext | reset | not affected | allowed as web traffic |
| WireGuard | encrypted UDP to the server's port 51820 | passes | dropped | blocked |
| SSH proxy | encrypted TCP to the server's port 443 | passes | passes | blocked |

## The AI censor

1. `tcpdump -q` on the censor prints one line per packet: addresses, ports
   and payload length, never the payload.
2. `src/ai/detect.py` groups the lines into connections with
   `src/ai/flows.py` and keeps each packet as a signed size, positive when the
   client sent it.
3. At a connection's 16th packet it computes 23 features: the 16 sizes, the
   share sent by the client, the mean and largest size in each direction, and
   the shares of empty and full packets. Addresses, ports and the protocol
   are never given to the model.
4. A random forest (`src/ai/train.py`) names the kind of traffic. If it is a
   tunnel with a probability of at least 0.9, the censor adds a DROP rule for
   that connection's destination to `AI_CENSOR`.
5. The detector also serves the live page (`src/ai/inspector.html`) on
   http://localhost:8090.

`src/ai/generate.sh` produces the training traffic: scripted sessions that
fetch the same mix of pages directly, through WireGuard and through the SSH
proxy. `train.py` splits whole connections, 70% for training and 30% for
testing, so windows of one connection never land on both sides.

## Realistic packets

Docker's virtual network cards normally merge TCP segments into chunks of up
to 64 KB, which no physical link carries. `src/real-packets.sh` switches
these offloads off on every container, so the censor sees the packet sizes a
real network would carry and the classifier learns the protocols rather than
Docker.

## Design choices

- **Docker on one laptop instead of cloud servers.** Free, works offline and
  touches no real network, at the cost of an emulated network path.
- **A string match instead of a DPI engine.** One iptables rule reproduces
  name-based censorship for HTTP and HTTPS, but unlike real DPI it misses a
  name split across two packets.
- **SSH on port 443 as the fallback.** Available on every server without
  extra software. Transports built against censorship resist detection
  better but need more infrastructure.
- **A random forest on the first 16 packets.** With a few hundred
  connections, a deep model would overfit. A random forest trains in seconds
  and reports which features mattered, and an early decision blocks a tunnel
  before it carries much data.
