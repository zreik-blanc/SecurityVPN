# SecurityVPN

A censorship lab in Docker. A simulated ISP blocks a website by name, and a
self-deployed WireGuard VPN gets past the block. When the ISP blocks
WireGuard too, a SOCKS proxy over SSH on port 443 still gets through.

Built for a class presentation. The cryptography is WireGuard's and OpenSSH's.
This project is the deployment around them: the network, the configuration,
and a repeatable demo. It runs on one machine and needs no cloud account.

## Features

- A simulated ISP that resets any connection naming a blocked site.
- A WireGuard VPN that gets past the block, and an SSH SOCKS proxy on TCP
  port 443 for when the ISP blocks WireGuard's port.
- A seven-step demo that checks its own outcome at every step, so it is also
  the end-to-end test.
- An AI censor: a random forest that recognises WireGuard and SSH tunnels
  from the sizes and directions of a connection's first 16 packets and blocks
  them live, with a page that shows its decisions.
- A benchmark of no tunnel, WireGuard, OpenVPN and the SSH proxy over 10
  interleaved runs, with confidence intervals and rank tests.
- Everything in Docker on one machine. No real network is touched.

## The network

```
 home network                    internet
 ┌────────┐     ┌────────┐     ┌────────────┐
 │ client ├─────┤ censor ├──┬──┤ VPN server │
 └────────┘     │ (ISP)  │  │  └────────────┘
                └────────┘  │  ┌────────────┐
                            └──┤ web server │  allowed.test, blocked.test
                               └────────────┘
```

- **client** is the laptop at home. All its traffic goes through the ISP.
- **censor** is the ISP. It forwards traffic and resets any connection that
  mentions `blocked.test`, the way real censors match the site name in an
  HTTPS handshake.
- **server** is the VPN server abroad. It runs WireGuard and sshd, and
  OpenVPN while the benchmark runs.
- **site** is one web server answering for both names. Blocking is by name,
  not by address.

[docs/architecture.md](docs/architecture.md) has a fuller drawing with every
address, and how each part works.

## Run it

Needs Docker only.

```
scripts/up.sh       # build, generate keys, start the network
tests/demo.sh       # the presentation run, press Enter between steps
scripts/browser.sh  # optional: Chrome browsing from inside the lab
docker compose -f docker/compose.yaml down    # stop
```

`browser.sh` opens Chrome with `allowed.test` and `blocked.test`. Its traffic
leaves from the lab's client, so reloading a tab during the demo shows the
same block and the same bypass as the terminal. In step 6 the tab stays
blocked, because the SSH proxy only carries the one program pointed at it.
Step 7 points the browser at the proxy, and the tab loads.

## What the demo shows

1. An ordinary site loads, and the ISP can read its name on the wire.
2. The blocked site is cut off.
3. The WireGuard tunnel comes up.
4. The blocked site loads through the VPN. The request now comes from the
   server's address, and the ISP sees only encrypted UDP.
5. The ISP blocks WireGuard, and the VPN stops working.
6. The site loads through the SSH proxy instead.
7. The browser is pointed at the proxy, and the site loads there too.

Every step checks its own outcome. `DEMO_NO_PAUSE=1 tests/demo.sh` runs
without pauses and exits non-zero if any step did not behave as described.

## The AI censor

The censor in the main demo blocks WireGuard by its port. A real one cannot
rely on that, so the lab also has a censor that learns to recognise tunnels.
It is a random forest classifier that sees only packet sizes and directions:
no addresses, no ports, no protocol, no content.

```
scripts/ai.sh collect   # record 100 sessions each of web, WireGuard and SSH traffic
scripts/ai.sh train     # train, test on unseen connections, print the benchmark
scripts/ai.sh demo      # the live censor: allows browsing, blocks both tunnels
scripts/ai.sh watch     # leave it running and try things yourself
```

`train` writes the results to `benchmarks/results/ai-censor.md`: accuracy, a confusion matrix,
precision and recall per kind, the spread over 10 random splits, and which
features gave the traffic away. The live censor judges each connection
once, on its first 16 packets. Connections that end sooner are never
judged and get through.

While `demo` or `watch` runs, http://localhost:8090 shows what the censor
sees: each connection's packets, how sure the model is of each kind of
traffic, and its verdict. `ai.sh` opens it for you.

Every kind of traffic fetches the same mix of HTTP and HTTPS pages, so the
only difference the model can learn is how the traffic is carried.

The traffic behind the published results is in `data/`, so `train` alone
reproduces them. `collect` replaces it with a new recording.

## Benchmark

```
benchmarks/bench.sh    # about two and a half minutes, writes benchmarks/results/
```

It reaches the same site four ways: with no tunnel, through WireGuard,
through OpenVPN and through the SSH proxy. OpenVPN is the classic VPN to
compare WireGuard against. The server runs it only during the benchmark.

On my laptop (Docker Desktop, 4 cores). Each cell is the mean ± standard
deviation of 10 runs (50 for requests). `benchmarks/results/bench.md` also gives 95%
confidence intervals and Mann-Whitney U tests against WireGuard:

| Way | Setup to first page (ms) | One small request (ms) | Download (Mbit/s) | Extra bytes on the wire (%) |
|---|---|---|---|---|
| no tunnel | 88 ± 2 | 84.2 ± 1.8 | 3415 ± 402 | 4.81 ± 0.08 |
| WireGuard | 138 ± 2 | 84.9 ± 1.8 | 2578 ± 338 | 10.43 ± 0.41 |
| OpenVPN | 1550 ± 912 | 85.7 ± 2.9 | 887 ± 196 | 12.50 ± 0.22 |
| SSH proxy | 641 ± 35 | 120.6 ± 3.0 | 1589 ± 126 | 5.08 ± 0.10 |

Setup and requests ran with the ISP adding 20 ms each way, so a round trip
to the server takes 40 ms. The 50 MB downloads ran without the delay.

- **Setup.** WireGuard's handshake is one round trip, and it holds the first
  packet until the handshake is done. OpenVPN's TLS handshake takes several,
  and its client starts sending about 40 ms before the server is ready. The
  server drops that first packet ("Key not initialized (yet), dropping
  packet" in its log) and TCP sends it again after 1 s. That happens in
  some runs and not others, so OpenVPN's setup ranged from 572 to 2900 ms.
  SSH needs a key exchange and a login before the proxy is ready.
- **Requests.** Inside a VPN a request takes the same two round trips as
  without one. Through the SSH proxy it takes a third, but only when
  requests follow each other at once, as they do here: each new one waits
  for the previous connection to finish closing. Spaced 0.2 s apart, they
  take 85 ms.
- **Downloads.** OpenVPN and SSH were each limited by one process using a
  full core: the server's `openvpn` and `sshd`. WireGuard runs in the kernel
  and spread its work over several cores. This OpenVPN build cannot hand
  encryption to the kernel.
- **Extra bytes.** Each VPN adds its own headers to every packet. The SSH
  proxy carries a stream instead of packets, so it adds almost nothing.

## What is simplified

- The censor finds the site name with a plain string match on each packet.
  That catches the HTTP `Host` header and the name in an HTTPS handshake
  (SNI), but unlike a real DPI engine it misses a name split across two
  packets.
- The censor blocks WireGuard by its port. Real ones recognise the shape of
  its packets, which works on any port.
- The lab's SSH proxy would also be recognisable to a real censor. Tools that
  disguise traffic as ordinary HTTPS exist for that case.
- The AI censor is trained and tested on the lab's own traffic: one site, one
  browser, one network. Real traffic is far more varied, so its accuracy
  here is an upper bound, not what a real censor would get.
- Name lookup is a fixed hosts entry. Real censors also tamper with DNS.

## Layout

```
docker/.env            every address and port, defined once
docker/compose.yaml    the four containers and two networks
docker/Dockerfile      one image for the client, the censor and the VPN server
src/censor.sh          the ISP's forwarding and blocking rules
src/server.sh          WireGuard and sshd on the VPN server
src/client.sh          the client's route through the ISP, and the browser proxy
src/site.conf          the web server
src/real-packets.sh    makes Docker's network carry realistic packet sizes
src/ai/                the AI censor: traffic generator, parser, trainer, detector, live page
scripts/up.sh          keys, configs, start
scripts/browser.sh     Chrome, browsing as the lab's client
scripts/ai.sh          record, train and run the AI censor
tests/demo.sh          the presentation run, which is also the end-to-end test
tests/test_flows.py    unit tests of the AI censor's packet parsing
benchmarks/bench.sh    the benchmark: no tunnel, WireGuard, OpenVPN, SSH proxy
benchmarks/            the benchmark's measurement, statistics and chart
benchmarks/results/    published results: every run, the tables, the chart, the AI censor's report
data/                  the recorded traffic the AI censor learns from
docs/                  architecture and user guide
secrets/               generated keys and configs, never committed
```

## Citation

If you use this lab, please cite the chapter it was written for:

> M. E. Er and Ş. Sağıroğlu, "Evading and Detecting Network Censorship: A
> Reproducible Docker Testbed with WireGuard, SSH and Machine Learning," book
> chapter for *Hands-On Computer Security*, Gazi University, 2026.

[CITATION.cff](CITATION.cff) describes the software, and GitHub's "Cite this
repository" button turns it into APA or BibTeX.

## Licence

MIT. See [LICENSE](LICENSE).
